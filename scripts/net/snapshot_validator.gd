class_name SnapshotValidator
extends RefCounted

## Untrusted-server boundary. The lobby accepts arbitrary ws:// URLs, so every
## snapshot is validated here BEFORE a RackState or MatchState exists, and
## before any signal hands it to the core. Nothing in this file simulates or
## rules anything: it only checks shape, finiteness, ranges and closed enums.
##
## `validate_rack(d, layout)` returns {"ok", "error", "rack"} with a (possibly
## empty) RackState always present, so a caller can handle rejection without a
## null check. Passing a null layout means permissive mode: structure,
## finiteness and a generous magnitude bound only, no bed placement test.

const MAX_BALLS := 16

## v1 rooms are two seats. A larger roster is malformed, not silently trimmed.
const SEAT_COUNT := 2

## Core-frame ball radius tolerance and the small positive lift allowed above
## the bed (balls can be momentarily off the cloth in a snapshot).
const Z_TOLERANCE := 0.005
const Z_LIFT_LIMIT := 0.05
const BOUND_EPSILON := 0.0001

## Reject absurd coordinates even when no layout is available.
const MAX_ABS_COORD := 1.0e6

## Closed vocabularies from protocol §6. Unknown values are malformed.
const ERROR_CODES: Array[String] = [
	"version_mismatch", "canary_mismatch", "not_your_turn", "wrong_phase",
	"bad_sequence", "shot_deadline", "invalid_params", "invalid_placement",
	"unknown_message", "rate_limited", "room_full", "room_gone", "malformed",
]

const REASON_WORDS: Array[String] = [
	"scratch", "ball_off_table", "wrong_group_first_contact", "no_contact",
	"no_rail_after_contact", "illegal_break", "miscue", "incomplete_shot",
]

const GAME_OVER_REASONS: Array[String] = ["rules", "forfeit", "disconnect"]

const SHOT_KEYS: Array[String] = [
	"speed", "level_aim_deg", "elevation_deg", "contact_x", "contact_y", "called_pocket",
]


static func is_known_error_code(code: String) -> bool:
	return code in ERROR_CODES


static func is_known_reason_word(reason: String) -> bool:
	return reason.is_empty() or reason in REASON_WORDS


static func is_known_game_over_reason(reason: String) -> bool:
	return reason in GAME_OVER_REASONS


static func _bad(error: String) -> Dictionary:
	return {"ok": false, "error": error, "rack": RackState.new()}


static func _finite_number(value: Variant) -> bool:
	var t := typeof(value)
	if t == TYPE_INT:
		return true
	if t != TYPE_FLOAT:
		return false
	return not is_nan(value) and not is_inf(value)


## JSON parses every number as a float, so integral wire values must be
## accepted in both shapes before a seat or a countdown can be read.
static func _integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) != TYPE_FLOAT:
		return false
	return not is_nan(value) and not is_inf(value) and floorf(value) == value


static func _printable(value: String) -> bool:
	for character in value:
		var code := character.unicode_at(0)
		if code < 32 or code == 127:
			return false
	return true


static func _clean_name(value: Variant) -> String:
	if typeof(value) != TYPE_STRING:
		return ""
	var name := String(value).strip_edges()
	if name.length() < 1 or name.length() > 24 or not _printable(name):
		return ""
	return name


## A JSON null (from NaN), INF (from a huge exponent) or a non-number is never
## allowed into a numeric field.
static func _numbers(values: Variant, label: String) -> String:
	if typeof(values) != TYPE_ARRAY and typeof(values) != TYPE_PACKED_FLOAT64_ARRAY \
			and typeof(values) != TYPE_PACKED_VECTOR3_ARRAY:
		if typeof(values) != TYPE_PACKED_INT32_ARRAY:
			return label + " is not an array"
	for v in values:
		if not _finite_number(v):
			return label + " contains a non-finite value"
		if abs(float(v)) > MAX_ABS_COORD:
			return label + " contains an out-of-range value"
	return ""


## Resolve one rack axis: base64 f64 (protocol 1.1) wins, the legacy plain
## array is still accepted. Returns {"ok", "error", "values"} with `values`
## the array every downstream shape check runs over.
static func _axis(d: Dictionary, b64_key: String, plain_key: String,
		optional: bool = false) -> Dictionary:
	var b64: Variant = d.get(b64_key, null)
	if b64 != null:
		if typeof(b64) != TYPE_STRING:
			return {"ok": false, "error": b64_key + " is not a string", "values": []}
		if String(b64).is_empty():
			return {"ok": true, "error": "", "values": []}
		var raw := Marshalls.base64_to_raw(String(b64))
		if raw.size() % 8 != 0:
			return {"ok": false, "error": b64_key + " is not a whole number of f64s",
				"values": []}
		var values: Array[float] = []
		for i in range(raw.size() / 8):
			values.append(raw.decode_double(i * 8))
		return {"ok": true, "error": "", "values": values}
	var plain: Variant = d.get(plain_key, null)
	if plain == null:
		# Rotations were optional in the legacy plain-array form; keep that
		# behavior when neither wire shape is present.
		if optional:
			return {"ok": true, "error": "", "values": []}
		return {"ok": false,
			"error": "rack is missing " + plain_key + " (or " + b64_key + ")",
			"values": []}
	return {"ok": true, "error": "", "values": plain}


## Validate a rack snapshot. Layout may be a TableLayout or a geometry
## Dictionary; when null only the permissive bounds are enforced.
static func validate_rack(d: Variant, layout_or_null) -> Dictionary:
	if typeof(d) != TYPE_DICTIONARY:
		return _bad("rack is not an object")
	var numbers: Variant = d.get("numbers", null)
	# Protocol 1.1: the f64 axes ride as base64 little-endian bytes; the
	# plain-array form is legacy input only.
	var pos_axis := _axis(d, "positions_b64", "positions")
	if not pos_axis["ok"]:
		return _bad(str(pos_axis["error"]))
	var rot_axis := _axis(d, "rotations_b64", "rotations", true)
	if not rot_axis["ok"]:
		return _bad(str(rot_axis["error"]))
	var positions: Variant = pos_axis["values"]
	var rotations: Variant = rot_axis["values"]
	if numbers == null:
		return _bad("rack is missing positions or numbers")
	var fail := _numbers(positions, "positions")
	if fail != "":
		return _bad(fail)
	fail = _numbers(rotations, "rotations")
	if fail != "":
		return _bad(fail)
	var count: int = _count(numbers)
	if count < 0:
		return _bad("numbers is not an array of integers")
	if count > MAX_BALLS:
		return _bad("rack has more than 16 balls")
	if _count(positions) != count * 3:
		return _bad("positions must hold three numbers per ball")
	if _count(rotations) != 0 and _count(rotations) != count * 3:
		return _bad("rotations must be empty or hold three numbers per ball")
	var seen := {}
	for i in count:
		var n := int(_element(numbers, i))
		if n < 0 or n > 15:
			return _bad("ball number out of range: " + str(n))
		if seen.has(n):
			return _bad("duplicate ball number: " + str(n))
		seen[n] = true
	var radius := 0.028575
	var length := 2.54
	var width := 1.267
	if layout_or_null != null:
		if typeof(layout_or_null) == TYPE_DICTIONARY:
			radius = float(layout_or_null.get("ball_radius", radius))
			length = float(layout_or_null.get("length", length))
			width = float(layout_or_null.get("width", width))
		else:
			radius = float(layout_or_null.get("ball_radius"))
			length = float(layout_or_null.get("length"))
			width = float(layout_or_null.get("width"))
	for i in count:
		var x := float(_element(positions, i * 3))
		var y := float(_element(positions, i * 3 + 1))
		var z := float(_element(positions, i * 3 + 2))
		if layout_or_null != null:
			if x < -radius - BOUND_EPSILON or x > length + radius + BOUND_EPSILON:
				return _bad("ball outside the bed in x: " + str(x))
			if y < -radius - BOUND_EPSILON or y > width + radius + BOUND_EPSILON:
				return _bad("ball outside the bed in y: " + str(y))
			if z < radius - Z_TOLERANCE or z > radius + Z_LIFT_LIMIT:
				return _bad("ball height is not near the bed: " + str(z))
	var rack := RackState.new()
	var pos_out: Array[float] = []
	for v in positions:
		pos_out.append(float(v))
	var rot_out: Array[float] = []
	for v in rotations:
		rot_out.append(float(v))
	rack.positions = pos_out
	rack.rotations = rot_out
	rack.numbers = _ints(numbers)
	return {"ok": true, "error": "", "rack": rack}


static func _count(value: Variant) -> int:
	match typeof(value):
		TYPE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_VECTOR3_ARRAY:
			return value.size()
		_:
			return -1


static func _element(value: Variant, index: int) -> Variant:
	return value[index]


## Validate the between-shots match state (closed players 1/2, closed group
## owner 0/1/2, object numbers 1..15, booleans only).
static func validate_match(d: Variant) -> Dictionary:
	var state := MatchState.new()
	if typeof(d) != TYPE_DICTIONARY:
		return {"ok": false, "error": "match is not an object", "match": state}
	var player := int(d.get("player", 1))
	# 0 is the terminal value: the judge ends a match with `next_player: 0`
	# and apply copies it into `state.player`, so the final COMMIT and the
	# ROOM_STATE that follows GAME_OVER legitimately carry player 0.
	if player != 0 and player != 1 and player != 2:
		return {"ok": false, "error": "match player is not 0, 1 or 2", "match": state}
	var solids := int(d.get("solids_player", 0))
	if solids < 0 or solids > 2:
		return {"ok": false, "error": "match solids_player out of range", "match": state}
	var remaining: Variant = d.get("remaining", [])
	if _count(remaining) < 0:
		return {"ok": false, "error": "match remaining is not an array", "match": state}
	var seen := {}
	for i in _count(remaining):
		var n := int(_element(remaining, i))
		if n < 1 or n > 15:
			return {"ok": false, "error": "remaining ball number out of range", "match": state}
		if seen.has(n):
			return {"ok": false, "error": "duplicate remaining ball number", "match": state}
		seen[n] = true
	state.player = player
	state.solids_player = solids
	state.ball_in_hand = bool(d.get("ball_in_hand", false))
	state.break_next = bool(d.get("break_next", true))
	state.remaining = _ints(remaining)
	return {"ok": true, "error": "", "match": state}


static func _ints(value: Variant) -> PackedInt32Array:
	var out := PackedInt32Array()
	for item in value:
		out.append(int(item))
	return out


## Validate the room-level fields carried by ROOM_CREATE / ROOM_JOIN /
## ROOM_JOINED / ROOM_LEFT / PLAYER_READY and by the roster part of ROOM_STATE.
## Unknown fields are deliberately ignored: future room options (clock,
## ranked, ruleset) stay additive and never break this boundary.
## Returns {"ok", "error", "room"} with the normalised dictionary always set.
static func validate_room(d: Variant) -> Dictionary:
	var out: Dictionary = {}
	if typeof(d) != TYPE_DICTIONARY:
		return {"ok": false, "error": "room frame is not an object", "room": out}
	if d.has("room"):
		var id := str(d["room"])
		if id.length() < 1 or id.length() > 64 or not _printable(id):
			return _bad_room("room id is empty, too long or has control characters")
		out["room"] = id
	for key in ["name", "peer_name"]:
		if not d.has(key):
			continue
		var name := _clean_name(d[key])
		if name.is_empty():
			return _bad_room(key + " is empty, too long or has control characters")
		out[key] = name
	if d.has("phase"):
		var phase := str(d["phase"])
		if phase != "waiting" and phase != "ready" and phase != "playing" \
				and phase != "finished":
			return _bad_room("unknown room phase: " + phase)
		out["phase"] = phase
	if d.has("seat"):
		if not _integral(d["seat"]):
			return _bad_room("room seat is not an integer")
		var seat := int(d["seat"])
		if seat != 0 and seat != 1:
			return _bad_room("room seat is not 0 or 1")
		out["seat"] = seat
	if d.has("ready") and typeof(d["ready"]) != TYPE_BOOL:
		return _bad_room("ready is not a boolean")
	if d.has("ready"):
		out["ready"] = d["ready"]
	if d.has("players"):
		var players: Variant = d["players"]
		if typeof(players) != TYPE_ARRAY or players.size() > SEAT_COUNT:
			return _bad_room("players is not an array of at most two seats")
		var seen := {}
		var entries: Array[Dictionary] = []
		for player in players:
			if typeof(player) != TYPE_DICTIONARY or not player.has("seat") \
					or not _integral(player["seat"]):
				return _bad_room("player seat is missing or not an integer")
			var seat := int(player["seat"])
			if seat != 0 and seat != 1 or seen.has(seat):
				return _bad_room("duplicate or out of range player seat")
			seen[seat] = true
			var entry: Dictionary = {"seat": seat}
			if player.has("name"):
				if typeof(player["name"]) != TYPE_STRING:
					return _bad_room("player name is not a string")
				# An unoccupied seat legitimately carries an empty name.
				var name := String(player["name"])
				if not name.is_empty():
					name = _clean_name(name)
					if name.is_empty():
						return _bad_room("player name is too long or has control characters")
				entry["name"] = name
			for boolean_key in ["ready", "connected"]:
				if player.has(boolean_key):
					if typeof(player[boolean_key]) != TYPE_BOOL:
						return _bad_room(boolean_key + " is not a boolean")
					entry[boolean_key] = player[boolean_key]
			if player.has("rtt_ms"):
				if not _finite_number(player["rtt_ms"]):
					return _bad_room("rtt_ms is not finite")
				var rtt := float(player["rtt_ms"])
				if rtt < 0.0 or rtt > 60000.0:
					return _bad_room("rtt_ms is out of range")
				entry["rtt_ms"] = int(rtt)
			entries.append(entry)
		out["players"] = entries
	if d.has("starts_at_ms"):
		if not _finite_number(d["starts_at_ms"]) or float(d["starts_at_ms"]) < 0.0:
			return _bad_room("starts_at_ms is not a non-negative number")
		out["starts_at_ms"] = int(d["starts_at_ms"])
	elif d.has("countdown_ms"):
		if not _finite_number(d["countdown_ms"]) or float(d["countdown_ms"]) < 0.0 \
				or float(d["countdown_ms"]) > 600000.0:
			return _bad_room("countdown_ms is out of range")
		out["starts_at_ms"] = Time.get_ticks_msec() + int(d["countdown_ms"])
	return {"ok": true, "error": "", "room": out}


static func _bad_room(error: String) -> Dictionary:
	return {"ok": false, "error": error, "room": {}}


## Validate a COMMIT before it reaches the match composer. Checks the closed
## reason-word enum, the closed error-code enum (when an error is embedded),
## the closed GAME_OVER reasons, plus the same snapshot gates above.
static func validate_commit(d: Variant) -> Dictionary:
	var result := {"ok": false, "error": "", "commit": null, "params": {}, "place": {}}
	if typeof(d) != TYPE_DICTIONARY:
		result["error"] = "commit is not an object"
		return result
	# Godot's JSON parser returns every number as a float, including integer
	# literals. Require an integral, finite, non-negative number rather than
	# the Variant TYPE_INT, or every commit parsed off the socket is rejected.
	var seq_value: Variant = d.get("seq", null)
	if typeof(seq_value) != TYPE_INT and typeof(seq_value) != TYPE_FLOAT:
		result["error"] = "commit seq is missing or not a number"
		return result
	var seq := float(seq_value)
	if not is_finite(seq) or seq < 0.0 or floorf(seq) != seq:
		result["error"] = "commit seq is negative, non-finite or fractional"
		return result
	# Protocol 1.1: params and place ride as base64 f64 blobs; the legacy
	# plain-object forms are still accepted. Either way every value must be
	# finite, and the decoded dicts come back for the session to normalize.
	var params_b64: Variant = d.get("params_b64", null)
	var params: Variant = d.get("params", null)
	var decoded_params: Dictionary = {}
	if params_b64 != null:
		if typeof(params_b64) != TYPE_STRING:
			result["error"] = "commit params_b64 is not a string"
			return result
		decoded_params = ProtocolCodec.params_from_b64(String(params_b64))
		if decoded_params.is_empty():
			result["error"] = "commit params_b64 does not decode to six f64s"
			return result
	elif typeof(params) == TYPE_DICTIONARY:
		decoded_params = params
	else:
		result["error"] = "commit params is missing or not an object"
		return result
	for key in SHOT_KEYS:
		if not decoded_params.has(key) or not _finite_number(decoded_params[key]):
			result["error"] = "commit params field is missing or non-finite: " + key
			return result
	# An echoed placement is optional, but when present it must be two finite
	# numbers: it moves the cue in the opponent's replay before simulation.
	var place_b64: Variant = d.get("place_b64", null)
	var place: Variant = d.get("place", null)
	var decoded_place: Dictionary = {}
	if place_b64 != null:
		if typeof(place_b64) != TYPE_STRING:
			result["error"] = "commit place_b64 is not a string"
			return result
		decoded_place = ProtocolCodec.place_from_b64(String(place_b64))
		if decoded_place.is_empty():
			result["error"] = "commit place_b64 does not decode to two f64s"
			return result
	elif place != null:
		if typeof(place) != TYPE_DICTIONARY \
				or not _finite_number(place.get("x", null)) \
				or not _finite_number(place.get("y", null)):
			result["error"] = "commit place is present but is not {x, y} finite numbers"
			return result
		decoded_place = place
	# A b64 place bypasses the finiteness check on the plain form, and a
	# finite but absurd coordinate can move the cue off the table when the
	# replay respots it. Bound both wire shapes like the rack axes.
	for key: String in ["x", "y"]:
		var value: float = float(decoded_place.get(key, 0.0))
		if is_nan(value) or is_inf(value) or abs(value) > MAX_ABS_COORD:
			result["error"] = "commit place is out of range: " + key
			return result
	if str(d.get("hash", "")).is_empty():
		result["error"] = "commit hash is empty"
		return result
	var judgement: Variant = d.get("judgement", {})
	if typeof(judgement) != TYPE_DICTIONARY:
		result["error"] = "commit judgement is not an object"
		return result
	var reason := str(judgement.get("foul_reason", ""))
	if not is_known_reason_word(reason):
		result["error"] = "unknown judgement reason word: " + reason
		return result
	if bool(judgement.get("game_over", false)):
		var winner := int(judgement.get("winner", 0))
		if winner != 1 and winner != 2:
			result["error"] = "game over winner is not 1 or 2"
			return result
		# `reason` belongs to the GAME_OVER catalogue entry; COMMIT carries a
		# judgement without it. Validate it only when the server supplied one.
		var over_reason := str(judgement.get("reason", ""))
		if over_reason != "" and not is_known_game_over_reason(over_reason):
			result["error"] = "unknown game over reason: " + over_reason
			return result
	var match_check := validate_match(d.get("match", {}))
	if not match_check["ok"]:
		result["error"] = "commit " + str(match_check["error"])
		return result
	var rack_check := validate_rack(d.get("rack", {}), null)
	if not rack_check["ok"]:
		result["error"] = "commit " + str(rack_check["error"])
		return result
	for key in ["duration", "remaining_time"]:
		if d.has(key) and not _finite_number(d[key]):
			result["error"] = "commit " + key + " is non-finite"
			return result
	var events: Variant = d.get("events", [])
	if _count(events) >= 0:
		for event in events:
			if typeof(event) == TYPE_DICTIONARY and event.has("reason"):
				if not is_known_reason_word(str(event["reason"])):
					result["error"] = "unknown event reason word: " + str(event["reason"])
					return result
	var embedded: Variant = d.get("error", null)
	if embedded != null and typeof(embedded) == TYPE_DICTIONARY:
		var code := str(embedded.get("code", ""))
		if not is_known_error_code(code):
			result["error"] = "unknown embedded error code: " + code
			return result
	result["ok"] = true
	result["commit"] = d
	result["params"] = decoded_params
	result["place"] = decoded_place
	return result
