# lint-ignore-file: add-child-heavy,script-too-long,long-func (dev harness injects several session doubles)
extends Node

## Headless acceptance for the pre-match room screen: lobby no longer owns a
## ready button, the roster fills from validated room frames, ready toggles
## reach the session, auto-start hands off, and leave/disconnect clean up.

const ROOM_SCENE := preload("res://scenes/online/room/room.tscn")
const LOBBY_SCENE := preload("res://scenes/online/lobby/lobby.tscn")

var _fails := 0


class FakeRoomSession extends Node:
	signal room_message(message: Dictionary)
	signal room_state(state: Dictionary)
	signal match_start_received(data: Dictionary)
	signal error_received(code: String, message: String, seq: int)
	signal disconnected

	var seat := 0
	var player_name := "Kruno"
	var room_id := "RGG-42"
	var peer_name := ""
	var last_room_state: Dictionary = {}
	var last_match_start: Dictionary = {}
	var ready_sends: Array[bool] = []
	var leaves := 0
	var disconnect_calls := 0

	func send_ready(value: bool) -> void:
		ready_sends.append(value)

	func send_leave() -> void:
		leaves += 1

	func disconnect_from_server() -> void:
		disconnect_calls += 1


func _ready() -> void:
	_validator()
	_lobby_has_no_ready_ui()
	var session := FakeRoomSession.new()
	add_child(session)
	OnlineHandoff.set_handoff(session, 0, "RGG-42", "", false)
	var room := ROOM_SCENE.instantiate() as Room
	room.match_scene_path = ""
	room.lobby_scene_path = ""
	add_child(room)
	await get_tree().process_frame

	_check(room._cards.size() == 2, "room should instantiate two player cards")
	_check(room._ready_button.disabled, "ready must wait for the second seat")
	_check("Waiting" in room._status.text, "waiting status missing")

	# The real server sends ROOM_ROSTER on join and on every ready change.
	# ROOM_JOINED itself only carries {room, seat} — never a player name.
	session.room_message.emit(_roster_frame([false, false], "ready"))
	_check(not room._ready_button.disabled, "ready enabled once the room is full")
	_check(room._cards[1].get_node("Margin/VBox/Row/Identity/Name").text == "Ana",
		"peer name did not reach the second card")

	room._ready_button.pressed.emit()
	_check(session.ready_sends == [true], "ready press did not reach the session")
	_check(room._ready_button.text == "Not Ready", "ready button did not flip")

	session.room_message.emit(_roster_frame([true, false], "ready"))
	_check(not room._roster.both_ready(), "peer must not be marked ready by our own press")
	_check("You're ready" in room._status.text, "waiting-for-peer status missing")
	session.room_message.emit(_roster_frame([true, true], "ready"))
	_check(room._roster.both_ready(), "authoritative peer ready frame was ignored")
	_check("Both players ready" in room._status.text, "both-ready status missing")

	session.match_start_received.emit({"type": "MATCH_START", "room": "RGG-42",
		"breaker": 1})
	var carried := OnlineHandoff.take_handoff()
	_check(carried.get("session") == session, "MATCH_START lost the session")
	_check(int(carried.get("seat", -1)) == 0, "MATCH_START carried the wrong seat")
	_check(String(carried.get("peer_name", "")) == "Ana", "MATCH_START lost the peer name")

	# A fresh room: peer leaves, then the socket drops.
	var other := FakeRoomSession.new()
	add_child(other)
	OnlineHandoff.set_handoff(other, 0, "RGG-42", "Ana", true)
	var second := ROOM_SCENE.instantiate() as Room
	second.match_scene_path = ""
	second.lobby_scene_path = ""
	add_child(second)
	await get_tree().process_frame
	_check(not second._ready_button.disabled, "room_full handoff should enable ready")
	second._ready_button.pressed.emit()
	other.room_message.emit({"type": "ROOM_LEFT", "room": "RGG-42", "seat": 1})
	other.room_message.emit({"type": "ROOM_ROSTER", "room": "RGG-42",
		"phase": "waiting", "players": [
			{"seat": 0, "name": "Kruno", "ready": false, "connected": true, "rtt_ms": 12},
			{"seat": 1, "name": "", "ready": false, "connected": false, "rtt_ms": 0},
		]})
	_check(not second._roster.is_full(), "ROOM_LEFT should free the second seat")
	_check(not second._local_ready and not second._roster.both_ready(),
		"a departure must clear both ready flags")
	_check(second._cards[1].get_node("Margin/VBox/Row/Identity/Name").text == "Open seat",
		"an unoccupied seat must lose its name")
	other.disconnected.emit()
	await get_tree().process_frame
	_check("Disconnected" in second._status.text, "disconnect status missing")
	_check(not is_instance_valid(other), "disconnect did not tear down the session")

	# Leaving sends ROOM_LEFT once and clears the handoff.
	var third := FakeRoomSession.new()
	add_child(third)
	OnlineHandoff.set_handoff(third, 0, "RGG-42", "Ana", true)
	var leaving := ROOM_SCENE.instantiate() as Room
	leaving.match_scene_path = ""
	leaving.lobby_scene_path = ""
	add_child(leaving)
	await get_tree().process_frame
	leaving._leave_button.pressed.emit()
	_check(third.leaves == 1, "leave button did not send ROOM_LEFT")
	_check(OnlineHandoff.take_handoff().get("session") == null,
		"leave left a stale handoff behind")

	# A MATCH_START that landed during the scene switch is cached on the
	# session; the room must still hand off even though it missed the signal.
	var cached := FakeRoomSession.new()
	cached.last_match_start = {"seat": 1, "room": "RGG-42", "peer_name": "Ana"}
	add_child(cached)
	OnlineHandoff.set_handoff(cached, 1, "RGG-42", "Ana", true)
	var catchup := ROOM_SCENE.instantiate() as Room
	catchup.match_scene_path = ""
	catchup.lobby_scene_path = ""
	add_child(catchup)
	await get_tree().process_frame
	var caught := OnlineHandoff.take_handoff()
	_check(int(caught.get("seat", -1)) == 1, "cached MATCH_START was not honoured")

	if _fails == 0:
		print("ROOM OK: roster, ready, auto-start handoff, leave and disconnect hold")
	else:
		for failure in _messages:
			printerr("room said no: ", failure)
	get_tree().quit(_fails)


var _messages: Array[String] = []


## The exact shape the pinned server now broadcasts on join/ready/leave.
func _roster_frame(ready: Array, phase: String) -> Dictionary:
	return {
		"type": "ROOM_ROSTER", "room": "RGG-42", "phase": phase,
		"players": [
			{"seat": 0, "name": "Kruno", "ready": ready[0], "connected": true, "rtt_ms": 12},
			{"seat": 1, "name": "Ana", "ready": ready[1], "connected": true, "rtt_ms": 38},
		],
	}


func _check(ok: bool, message: String) -> void:
	if not ok:
		_fails += 1
		_messages.append(message)


func _lobby_has_no_ready_ui() -> void:
	_check(str(Lobby.ROOM_SCENE) == "res://scenes/online/room/room.tscn",
		"lobby does not target the room scene")
	var lobby := LOBBY_SCENE.instantiate() as Lobby
	add_child(lobby)
	_check(lobby.get_node_or_null("Panel/Margin/VBox/RoomActions/ReadyButton") == null,
		"lobby still owns a ready button")
	lobby.queue_free()


func _validator() -> void:
	var good := SnapshotValidator.validate_room({
		"type": "ROOM_STATE", "room": "r1", "name": "Green Room",
		"players": [{"seat": 0, "name": "Kruno", "ready": true, "connected": true, "rtt_ms": 24},
			{"seat": 1, "name": "Ana", "ready": false, "connected": true}],
		"ranked": false, "time_per_shot": 30,
	})
	_check(bool(good["ok"]), "valid roster with future options was rejected")
	var room: Dictionary = good["room"]
	var players: Array = room.get("players", [])
	_check(players.size() == 2 and bool(players[0]["ready"]),
		"valid roster did not normalise")
	var wire := SnapshotValidator.validate_room({
		"type": "ROOM_ROSTER", "room": "r1", "phase": "waiting",
		"players": [
			{"seat": 0, "name": "Kruno", "ready": false, "connected": true, "rtt_ms": 12},
			{"seat": 1, "name": "", "ready": false, "connected": false, "rtt_ms": 0},
		],
	})
	_check(bool(wire["ok"]) and str(wire["room"].get("phase", "")) == "waiting",
		"real ROOM_ROSTER shape with an unoccupied seat was rejected")
	_check(not SnapshotValidator.validate_room({"phase": "countdown"})["ok"],
		"unknown room phase should be malformed")
	_check(not SnapshotValidator.validate_room({"seat": 2})["ok"],
		"seat 2 should be malformed")
	_check(not SnapshotValidator.validate_room({"name": "Bad\nName"})["ok"],
		"control character in a name should be malformed")
	_check(not SnapshotValidator.validate_room({"players": [
		{"seat": 0}, {"seat": 1}, {"seat": 0}]})["ok"],
		"duplicate seat should be malformed")
	_check(not SnapshotValidator.validate_room({"players": [
		{"seat": 0, "rtt_ms": NAN}]})["ok"],
		"non-finite RTT should be malformed")
	var countdown := SnapshotValidator.validate_room({"countdown_ms": 3000})
	_check(bool(countdown["ok"]) and int(countdown["room"].get("starts_at_ms", 0)) > 0,
		"countdown_ms did not become a start time")
