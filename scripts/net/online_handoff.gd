class_name OnlineHandoff
extends RefCounted

## Carries the live session and seat across `change_scene_to_file`, which frees
## the lobby. GDScript static variables are the only hand-off available without
## an autoload; take_handoff() clears them so a stale match cannot be re-entered.

## Duck-typed like OnlineMatch.session so a headless harness can inject a
## session double without opening a socket.
static var session = null
static var seat: int = -1
static var room_id: String = ""
static var peer_name: String = ""
## Set by the lobby once the second seat binds, so the room screen can show
## "full" on its very first frame instead of waiting for another broadcast.
static var room_full: bool = false


static func set_handoff(new_session, new_seat: int,
		new_room_id: String, new_peer_name: String,
		new_room_full: bool = false) -> void:
	session = new_session
	seat = new_seat
	room_id = new_room_id
	peer_name = new_peer_name
	room_full = new_room_full


static func take_handoff() -> Dictionary:
	var carried := {
		"session": session,
		"seat": seat,
		"room_id": room_id,
		"peer_name": peer_name,
		"room_full": room_full,
	}
	session = null
	seat = -1
	room_id = ""
	peer_name = ""
	room_full = false
	return carried
