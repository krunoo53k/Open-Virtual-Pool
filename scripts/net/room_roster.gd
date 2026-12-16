class_name RoomRoster
extends RefCounted

## The two seats the room screen shows. Frames arriving from the session are
## already validated; this class only folds them into display state and answers
## "full / both ready". No socket, no scene tree, no rule decisions.

signal changed

const SEAT_COUNT := 2

var seats: Array[RoomSeat] = []
var room_id := ""
var room_name := ""
var phase := ""
var starts_at_ms := -1
var local_index := -1


func _init() -> void:
	reset()


func reset() -> void:
	seats.clear()
	for i in SEAT_COUNT:
		var seat := RoomSeat.new()
		seat.seat = i
		seat.is_host = (i == 0)
		seats.append(seat)
	room_id = ""
	room_name = ""
	phase = ""
	starts_at_ms = -1
	local_index = -1
	changed.emit()


func at(index: int) -> RoomSeat:
	if index < 0 or index >= seats.size():
		return null
	return seats[index]


func opponent_of(index: int) -> int:
	return 1 - index if index == 0 or index == 1 else -1


func set_local(index: int, player_name: String) -> void:
	var seat := at(index)
	if seat == null:
		return
	local_index = index
	seat.is_local = true
	seat.connected = true
	seat.player_name = player_name
	changed.emit()


func mark_opponent_joined(player_name: String = "") -> void:
	var index := opponent_of(local_index)
	var seat := at(index)
	if seat == null:
		return
	seat.connected = true
	if not player_name.is_empty():
		# A later frame may replace the "Opponent" placeholder with the real
		# name once the server supplies it.
		seat.player_name = player_name
	changed.emit()


func set_ready(index: int, ready: bool) -> void:
	var seat := at(index)
	if seat == null:
		return
	seat.ready = ready
	changed.emit()


func set_connected(index: int, connected: bool) -> void:
	var seat := at(index)
	if seat == null:
		return
	seat.connected = connected
	if not connected:
		seat.ready = false
		seat.rtt_ms = -1
	changed.emit()


func clear_ready() -> void:
	for seat in seats:
		seat.ready = false
	changed.emit()


func apply(message: Dictionary) -> void:
	if message.has("room"):
		room_id = String(message["room"])
	if message.has("name") and room_name.is_empty():
		room_name = String(message["name"])
	if message.has("phase"): phase = String(message["phase"])
	if message.has("starts_at_ms"):
		starts_at_ms = int(message["starts_at_ms"])
	if message.has("peer_name"):
		mark_opponent_joined(String(message["peer_name"]))
	var players: Variant = message.get("players", null)
	if typeof(players) == TYPE_ARRAY:
		for player in players:
			if typeof(player) != TYPE_DICTIONARY:
				continue
			var seat := at(int(player.get("seat", -1)))
			if seat == null:
				continue
			if player.has("name"):
				seat.player_name = String(player["name"])
			if player.has("ready"):
				seat.ready = bool(player["ready"])
			if player.has("connected"):
				seat.connected = bool(player["connected"])
			if player.has("rtt_ms"):
				seat.rtt_ms = int(player["rtt_ms"])
	changed.emit()


func is_full() -> bool:
	return seats.size() == SEAT_COUNT \
			and seats[0].connected and seats[1].connected


func both_ready() -> bool:
	return is_full() and seats[0].ready and seats[1].ready
