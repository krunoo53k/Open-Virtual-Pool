class_name PlayerCard
extends PanelContainer

## Read-only view of one room seat. It never owns a session or decides a rule:
## the composer hands it a RoomSeat and it renders it.

@export var normal_style: StyleBoxFlat
@export var local_style: StyleBoxFlat

@onready var _avatar: Label = $Margin/VBox/Row/Avatar/Initial
@onready var _name: Label = $Margin/VBox/Row/Identity/Name
@onready var _sub: Label = $Margin/VBox/Row/Identity/Sub
@onready var _badge: Label = $Margin/VBox/Row/Badge
@onready var _conn: Label = $Margin/VBox/Foot/Connection

const READY_COLOR := Color("#D4AF37")
const WAIT_COLOR := Color("#CE6047")
const EMPTY_COLOR := Color("#A6B2A7")


func present(seat: RoomSeat) -> void:
	var name := seat.display_name()
	_avatar.text = "?" if name == "Open seat" else name.substr(0, 1).to_upper()
	_avatar.add_theme_color_override("font_color",
		EMPTY_COLOR if name == "Open seat" else READY_COLOR)
	_name.text = name
	_sub.text = _subtitle(seat)
	_badge.text = seat.badge()
	_badge.add_theme_color_override("font_color", _badge_color(seat))
	_conn.text = seat.connection_text()
	if normal_style != null and local_style != null:
		add_theme_stylebox_override("panel",
			local_style if seat.is_local else normal_style)


func _subtitle(seat: RoomSeat) -> String:
	if seat.player_name.is_empty():
		return "Waiting for opponent"
	var tags: Array[String] = ["Seat %d" % (seat.seat + 1)]
	if seat.is_local:
		tags.append("You")
	elif seat.is_host:
		tags.append("Host")
	return " · ".join(tags)


func _badge_color(seat: RoomSeat) -> Color:
	if seat.player_name.is_empty():
		return EMPTY_COLOR
	return READY_COLOR if seat.ready else WAIT_COLOR
