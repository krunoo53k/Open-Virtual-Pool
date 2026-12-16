# lint-ignore-file: script-too-long (one composer owns session wiring, roster view, handoff and teardown)
class_name Room
extends Control

## Pre-match room screen: roster, ready toggling and the handoff to the match.
## The session is the only connection to the server; every roster frame has
## already been validated by NetworkSession before it reaches this composer.

const MATCH_SCENE := "res://scenes/online/online_match/online_match.tscn"
const LOBBY_SCENE := "res://scenes/online/lobby/lobby.tscn"
const CARD_SCENE := preload("res://scenes/online/room/player_card.tscn")

## Scene targets are composable so an embedded room (harness or menu) can keep
## the same script without switching scenes behind its host.
@export var match_scene_path: String = MATCH_SCENE
@export var lobby_scene_path: String = LOBBY_SCENE

@onready var _roster_list: VBoxContainer = $Panel/Margin/VBox/Roster
@onready var _room_name: Label = $Panel/Margin/VBox/RoomMeta/RoomName
@onready var _room_code: Label = $Panel/Margin/VBox/RoomMeta/Code
@onready var _ready_button: Button = $Panel/Margin/VBox/Actions/ReadyButton
@onready var _leave_button: Button = $Panel/Margin/VBox/Actions/LeaveButton
@onready var _status: Label = $Panel/Margin/VBox/Status
@onready var _hint: Label = $Panel/Margin/VBox/Hint

var session  # NetworkSession (duck-typed so a harness can inject a double).
var seat := -1
var peer_name := ""

var _roster := RoomRoster.new()
var _cards: Array[PlayerCard] = []
var _local_ready := false
var _error := ""
var _entering := false
var _leaving := false


func _ready() -> void:
	var handoff := OnlineHandoff.take_handoff()
	session = handoff.get("session")
	seat = int(handoff.get("seat", -1))
	peer_name = String(handoff.get("peer_name", ""))
	if session == null:
		_status.text = "No online session was handed to the room."
		return
	if seat != 0 and seat != 1:
		seat = int(session.get("seat")) if session.get("seat") != null else 0
	_ready_button.pressed.connect(_on_ready_pressed)
	_leave_button.pressed.connect(_on_leave_pressed)
	_roster.changed.connect(_refresh)
	for i in RoomRoster.SEAT_COUNT:
		var card := CARD_SCENE.instantiate() as PlayerCard
		_roster_list.add_child(card)
		_cards.append(card)
	_roster.room_id = String(handoff.get("room_id", ""))
	var local_name := String(session.get("player_name"))
	_roster.set_local(seat, local_name if not local_name.is_empty() else "Player")
	if bool(handoff.get("room_full", false)) or not peer_name.is_empty():
		_roster.mark_opponent_joined(
			peer_name if not peer_name.is_empty() else "Opponent")
	session.room_message.connect(_on_room_message)
	session.room_state.connect(_on_room_message)
	session.match_start_received.connect(_on_match_start)
	session.error_received.connect(_on_error)
	session.disconnected.connect(_on_disconnected)
	# A roster, opening snapshot or start can land between the lobby's handoff
	# and here; the session caches all three so none is lost to the switch.
	var roster: Variant = session.get("last_room_roster")
	if typeof(roster) == TYPE_DICTIONARY and not (roster as Dictionary).is_empty():
		_on_room_message(roster as Dictionary)
	var cached: Variant = session.get("last_room_state")
	if typeof(cached) == TYPE_DICTIONARY and not (cached as Dictionary).is_empty():
		_on_room_message(cached as Dictionary)
	var started: Variant = session.get("last_match_start")
	if typeof(started) == TYPE_DICTIONARY and not (started as Dictionary).is_empty():
		_on_match_start(started as Dictionary)
	_refresh()


func _process(_delta: float) -> void:
	if _roster.starts_at_ms <= 0:
		return
	var left := float(_roster.starts_at_ms - Time.get_ticks_msec()) / 1000.0
	_hint.text = "Starting in %d…" % int(ceil(maxf(0.0, left))) if left > 0.0 \
		else "Starting…"


# --------------------------------------------------------------- local intent

func _on_ready_pressed() -> void:
	if not _roster.is_full() or _leaving:
		return
	_local_ready = not _local_ready
	session.call("send_ready", _local_ready)
	# Reflect the press immediately for feel; the ROOM_ROSTER broadcast that
	# the server sends on every ready change is the authoritative correction.
	_roster.set_ready(seat, _local_ready)


func _on_leave_pressed() -> void:
	if session != null and session.has_method("send_leave"):
		session.call("send_leave")
	_return_to_lobby()


# ------------------------------------------------------------- server pushes

func _on_room_message(message: Dictionary) -> void:
	var type := str(message.get("type", ""))
	_roster.apply(message)
	match type:
		"ROOM_JOINED", "ROOM_JOIN":
			if seat == 1 and message.has("seat"):
				_roster.mark_opponent_joined(peer_name)
		"ROOM_ROSTER":
			_apply_roster(message)
		"ROOM_LEFT":
			var other := _roster.opponent_of(seat)
			var left_seat := int(message.get("seat", other))
			if left_seat == other:
				_roster.set_connected(other, false)
				_roster.clear_ready()
				_local_ready = false
	_refresh()


## The server broadcasts this on join, ready, leave and disconnect. It is the
## only source of truth for the other seat's name and readiness; no guessing.
func _apply_roster(message: Dictionary) -> void:
	if not message.has("players"):
		return
	var local := _roster.at(seat)
	if local != null:
		_local_ready = local.ready


func _on_match_start(data: Dictionary) -> void:
	if _entering:
		return
	_entering = true
	var next_seat := int(data.get("seat", seat))
	if next_seat != 0 and next_seat != 1:
		next_seat = seat
	var peer := _roster.at(_roster.opponent_of(next_seat))
	var peer_label := peer_name
	if peer != null and not peer.player_name.is_empty():
		peer_label = peer.player_name
	OnlineHandoff.set_handoff(session, next_seat,
		String(data.get("room", _roster.room_id)),
		String(data.get("peer_name", peer_label)))
	if not match_scene_path.is_empty() and ResourceLoader.exists(match_scene_path):
		get_tree().change_scene_to_file(match_scene_path)


func _on_error(code: String, message: String, _seq: int) -> void:
	_error = code + ": " + message
	if code == "rate_limited":
		_error = "Too many ready changes — slow down."
	elif code == "room_gone":
		_error = "Room closed — returning to lobby."
		_return_to_lobby.call_deferred()
	_refresh()


func _on_disconnected() -> void:
	_roster.set_connected(seat, false)
	_roster.clear_ready()
	_local_ready = false
	_error = "Disconnected from the server."
	_return_to_lobby.call_deferred()


# ------------------------------------------------------------------- view

func _refresh() -> void:
	for i in _cards.size():
		var seat_state := _roster.at(i)
		if seat_state != null:
			_cards[i].present(seat_state)
	_room_name.text = _roster.room_name if not _roster.room_name.is_empty() \
		else "Private room"
	_room_code.text = "ROOM " + (_roster.room_id if not _roster.room_id.is_empty() else "—")
	_ready_button.disabled = not _roster.is_full() or _leaving
	_ready_button.text = "Not Ready" if _local_ready else "Ready"
	_status.text = _status_text()


func _status_text() -> String:
	if not _error.is_empty():
		return _error
	if _roster.phase == "playing" or _roster.phase == "finished":
		return "Match starting…"
	if not _roster.is_full():
		return "Waiting for a second player to join…"
	if _roster.both_ready():
		return "Both players ready — starting…"
	if _local_ready:
		var peer := _roster.at(_roster.opponent_of(seat))
		return "You're ready. Waiting for %s…" % (
			peer.display_name() if peer != null else "your opponent")
	return "Ready up when you're set."


func _return_to_lobby() -> void:
	if _leaving:
		return
	_leaving = true
	if session != null:
		if session.has_method("disconnect_from_server"):
			session.call("disconnect_from_server")
		session.queue_free()
	OnlineHandoff.take_handoff()
	_refresh()
	if lobby_scene_path.is_empty() or not ResourceLoader.exists(lobby_scene_path):
		return
	get_tree().change_scene_to_file(lobby_scene_path)
