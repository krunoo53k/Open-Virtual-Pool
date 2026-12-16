class_name RoomSeat
extends Resource

## One seat as the room screen sees it. A view-only value: the composer fills
## it from validated room frames and hands it to a PlayerCard unchanged.

@export var seat: int = -1
@export var player_name: String = ""
@export var ready: bool = false
@export var connected: bool = false
@export var rtt_ms: int = -1
@export var is_local: bool = false
@export var is_host: bool = false


func display_name() -> String:
	return player_name if not player_name.is_empty() else "Open seat"


func badge() -> String:
	if not connected and player_name.is_empty():
		return "OPEN SEAT"
	return "READY" if ready else "NOT READY"


func connection_text() -> String:
	if not connected:
		return "Offline"
	return "Connected" if rtt_ms < 0 else "Connected · %d ms" % rtt_ms
