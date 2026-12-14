extends Node

## Golden message fixtures from the wire contract, kept inline so the harness
## has no external data file. Every frame is serialized with ProtocolCodec's
## full-precision JSON and parsed back to the same numeric frame.
##
## Godot 4.7's JSON parser returns every number as a float, so an integer 7 in
## the source fixture parses back as 7.0; `_same` compares numeric leaves by
## value (exactly, not approximately) rather than by Variant type. The f64
## value itself must still survive byte-exactly, which the long decimal below
## checks explicitly.
##
## Exit 0 = pass. Run: godot --headless --path . res://tools/protocol_fixtures_test.tscn

const HOSTILE := 0.1801463961601262

var _fails: Array[String] = []


func _ready() -> void:
	var fixtures := _fixtures()
	for key in fixtures.keys():
		var original: Dictionary = fixtures[key]
		var text := ProtocolCodec.stringify(original)
		var parsed: Variant = ProtocolCodec.parse(text)
		if typeof(parsed) != TYPE_DICTIONARY:
			_fail(key + ": parse did not return an object")
			continue
		if not _same(parsed, original):
			_fail(key + ": round trip changed the frame")
		if not parsed.has("type") or str(parsed["type"]) != str(original["type"]):
			_fail(key + ": type field changed")
	# The full-precision flag must keep the long decimal verbatim.
	var precision_text := ProtocolCodec.stringify({"v": HOSTILE})
	if not precision_text.contains("0.1801463961601262"):
		_fail("full precision lost the hostile value: " + precision_text)
	if float(ProtocolCodec.parse(precision_text)["v"]) != HOSTILE:
		_fail("hostile value changed on parse")
	# The catalogue's two error paths must both be present and closed.
	if not fixtures.has("ERROR_version_mismatch") or not fixtures.has("ERROR_canary_mismatch"):
		_fail("one of the two ERROR paths is missing")
	# Protocol 1.1: the b64 exact-transport shapes must round-trip and
	# decode bit-exactly on both the codec and the validator side.
	_b64_checks()
	if _fails.is_empty():
		print("PROTOCOL FIXTURES OK: %d golden frames round-trip at full precision" % fixtures.size())
	else:
		for failure in _fails:
			printerr("protocol fixture fail: ", failure)
	get_tree().quit(_fails.size())


## Exact numeric equality, allowing the engine's int -> float parse quirk.
func _same(a: Variant, b: Variant) -> bool:
	var ta := typeof(a)
	var tb := typeof(b)
	if ta == TYPE_DICTIONARY or tb == TYPE_DICTIONARY:
		if ta != TYPE_DICTIONARY or tb != TYPE_DICTIONARY or a.size() != b.size():
			return false
		for key in a.keys():
			if not b.has(key) or not _same(a[key], b[key]):
				return false
		return true
	var a_array := ta == TYPE_ARRAY or ta == TYPE_PACKED_INT32_ARRAY or ta == TYPE_PACKED_FLOAT64_ARRAY
	var b_array := tb == TYPE_ARRAY or tb == TYPE_PACKED_INT32_ARRAY or tb == TYPE_PACKED_FLOAT64_ARRAY
	if a_array or b_array:
		if not a_array or not b_array or a.size() != b.size():
			return false
		for i in a.size():
			if not _same(a[i], b[i]):
				return false
		return true
	var a_number := ta == TYPE_INT or ta == TYPE_FLOAT
	var b_number := tb == TYPE_INT or tb == TYPE_FLOAT
	if a_number or b_number:
		return a_number and b_number and float(a) == float(b)
	return a == b


func _fail(note: String) -> void:
	_fails.append(note)


## `x == y` cannot tell -0.0 from 0.0; only the encoded bits can.
func _same_bits(a: float, b: float) -> bool:
	var ba := PackedByteArray()
	ba.resize(8)
	ba.encode_double(0, a)
	var bb := PackedByteArray()
	bb.resize(8)
	bb.encode_double(0, b)
	return ba == bb


## Protocol 1.1 exact-transport checks: the b64 shapes the server emits must
## round-trip through stringify/parse as opaque strings and decode to values
## bit-identical to the originals - including the hostile decimal that a
## plain parse would move by an ULP.
func _b64_checks() -> void:
	# The interop vector both peers pin (Godot probe vs Rust to_le_bytes).
	if ProtocolCodec.encode_f64_array([1.0]) != "AAAAAAAA8D8=":
		_fail("b64 encoding of 1.0 diverges from the pinned interop vector")
	if ProtocolCodec.encode_f64_array([]) != "":
		_fail("empty f64 array must encode as the empty string")
	if not ProtocolCodec.decode_f64_array("").is_empty():
		_fail("empty b64 string must decode to an empty array")
	# Bit-exact round trip over values a naive decimal parse corrupts.
	# A GDScript `-0.0` literal folds to +0.0, so the signed zero rides in
	# as raw bytes: sign bit set, everything else zero.
	var neg_zero := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 128]).decode_double(0)
	var hostile_vals := [HOSTILE, 0.1 + 0.2, neg_zero, 1e-300, 0.9652000069618225]
	var back := ProtocolCodec.decode_f64_array(
		ProtocolCodec.encode_f64_array(hostile_vals))
	if back.size() != hostile_vals.size():
		_fail("f64 array round trip changed the length")
	else:
		for i in range(hostile_vals.size()):
			if not _same_bits(back[i], hostile_vals[i]):
				_fail("f64 array round trip changed element %d" % i)
	# The params and place blobs.
	var params := ShotParams.new()
	params.speed = HOSTILE
	params.level_aim_deg = 0.1 + 0.2
	params.elevation_deg = neg_zero
	params.contact_x = 1e-300
	params.contact_y = 0.9652000069618225
	params.called_pocket = 3
	var decoded_params := ProtocolCodec.params_from_b64(
		ProtocolCodec.params_to_b64(params))
	if decoded_params.size() != 6:
		_fail("params blob did not decode to six fields")
	else:
		if not _same_bits(float(decoded_params["speed"]), params.speed):
			_fail("params blob lost the hostile speed")
		if not _same_bits(float(decoded_params["elevation_deg"]), neg_zero):
			_fail("params blob lost signed zero")
		if int(decoded_params["called_pocket"]) != 3:
			_fail("params blob lost the called pocket")
	# Well-formed base64 of the wrong length must decode to empty, never crash.
	if not ProtocolCodec.params_from_b64("AAAA").is_empty():
		_fail("wrong-length params blob must decode to empty")
	# Trailing bytes must not be silently dropped: a 49-byte blob has six
	# whole doubles plus one stray byte and is malformed, like on the server.
	var raw49: PackedByteArray = Marshalls.base64_to_raw(
		ProtocolCodec.params_to_b64(params))
	raw49.append(0)
	if not ProtocolCodec.params_from_b64(Marshalls.raw_to_base64(raw49)).is_empty():
		_fail("params blob with trailing bytes was accepted")
	if not ProtocolCodec.decode_f64_array(Marshalls.raw_to_base64(raw49)).is_empty():
		_fail("f64 array with trailing bytes was accepted")
	# called_pocket is narrowed from f64 to int: reject non-finite and
	# fractional values on the raw f64, not after the lossy cast.
	var bad_called: Array[float] = [8.0, 90.0, 0.0, 0.0, 0.0, NAN]
	if not ProtocolCodec.params_from_b64(
			ProtocolCodec.encode_f64_array(bad_called)).is_empty():
		_fail("non-finite called_pocket was accepted")
	bad_called[5] = 2.5
	if not ProtocolCodec.params_from_b64(
			ProtocolCodec.encode_f64_array(bad_called)).is_empty():
		_fail("fractional called_pocket was accepted")
	var place := ProtocolCodec.place_from_b64(
		ProtocolCodec.place_to_b64(HOSTILE, 0.5625))
	if place.size() != 2 or float(place["x"]) != HOSTILE \
			or float(place["y"]) != 0.5625:
		_fail("place blob did not round-trip bit-exactly")
	# A COMMIT frame in the wire shape the server emits: stringify/parse must
	# leave the b64 strings untouched and the validator must accept the frame.
	var rack := RackState.new()
	rack.positions = [0.25, 0.5625, 0.028575, HOSTILE, 0.5, 0.028575]
	rack.numbers = PackedInt32Array([0, 1])
	rack.rotations = []
	var commit := {
		"type": "COMMIT",
		"room": "room-1",
		"seq": 7,
		"params_b64": ProtocolCodec.params_to_b64(params),
		"place_b64": ProtocolCodec.place_to_b64(HOSTILE, 0.5625),
		"hash": "77cb21802fe44b16",
		"state_hash": "c95a466c72b36337",
		"outcome": {
			"phase": "settled", "elapsed_time": 3.5, "foul": false,
			"miscue": false, "pocketed": [], "off_table": [], "error": "",
		},
		"events": [],
		"judgement": {
			"foul_reason": "", "next_player": 2, "ball_in_hand": false,
			"re_rack": false, "solids_player": 0, "game_over": false,
			"winner": 0,
		},
		"match": _match(),
		"rack": ProtocolCodec.rack_to_wire(rack),
		"duration": 3.5,
		"remaining_time": 26.5,
	}
	var parsed: Variant = ProtocolCodec.parse(
		ProtocolCodec.stringify(commit))
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("b64 COMMIT frame did not survive the wire")
		return
	var check := SnapshotValidator.validate_commit(parsed)
	if not check["ok"]:
		_fail("validator rejected the b64 COMMIT frame: " + str(check["error"]))
		return
	if not _same(check["params"], _params_from_b64_expected(params)):
		_fail("validator decoded the b64 params to different values")
	var rack_check := SnapshotValidator.validate_rack(parsed["rack"], null)
	if not rack_check["ok"]:
		_fail("validator rejected the b64 rack: " + str(rack_check["error"]))
		return
	var rack_out: RackState = rack_check["rack"]
	if rack_out.positions.size() != 6:
		_fail("b64 rack decoded to the wrong length")
	elif rack_out.positions[3] != HOSTILE:
		_fail("b64 rack lost the hostile position by an ULP")
	elif rack_out.numbers.size() != 2 or int(rack_out.numbers[1]) != 1:
		_fail("b64 rack lost the ball numbers")


func _params_from_b64_expected(params: ShotParams) -> Dictionary:
	return {
		"speed": params.speed,
		"level_aim_deg": params.level_aim_deg,
		"elevation_deg": params.elevation_deg,
		"contact_x": params.contact_x,
		"contact_y": params.contact_y,
		"called_pocket": params.called_pocket,
	}


func _params() -> Dictionary:
	return {
		"speed": 8.0,
		"level_aim_deg": 90.0,
		"elevation_deg": 12.0,
		"contact_x": 0.0,
		"contact_y": HOSTILE,
		"called_pocket": -1,
	}


func _match() -> Dictionary:
	return {
		"player": 1,
		"solids_player": 0,
		"remaining": [1, 2, 3, 4, 5, 6, 7, 8],
		"ball_in_hand": false,
		"break_next": true,
	}


func _rack() -> Dictionary:
	return {
		"positions": [0.25, 0.5625, 0.028575,
			0.5 + HOSTILE * 0.01, 0.5, 0.028575],
		"numbers": [0, 1],
		"rotations": [],
	}


func _fixtures() -> Dictionary:
	var aim := {
		"type": "AIM",
		"room": "room-1",
		"level_aim_deg": 90.0,
		"elevation_deg": 3.5,
		"english_x": HOSTILE,
		"english_y": -0.125,
		"pull_m": 0.02,
		"speed_m_s": 6.75,
	}
	var place := {
		"type": "PLACE_PREVIEW",
		"room": "room-1",
		"place": {"x": HOSTILE, "y": 0.5625},
	}
	var commit := {
		"type": "COMMIT",
		"seq": 7,
		"params": _params(),
		"hash": "77cb21802fe44b16",
		"outcome": {
			"phase": "settled",
			"elapsed_time": 3.5,
			"foul": false,
			"miscue": false,
			"pocketed": [],
			"off_table": [],
			"error": "",
		},
		"events": [],
		"judgement": {
			"foul_reason": "",
			"next_player": 2,
			"ball_in_hand": false,
			"re_rack": false,
			"solids_player": 0,
			"game_over": false,
			"winner": 0,
		},
		"match": _match(),
		"rack": _rack(),
		"duration": 3.5,
		"remaining_time": 26.5,
	}
	return {
		"HELLO": {
			"type": "HELLO",
			"protocol": "1",
			"model": "1.9",
			"rules": "1",
			"intent": "1",
			"canary": "0123456789abcdef",
			"name": "Player",
		},
		"ROOM_STATE": {
			"type": "ROOM_STATE",
			"room": "room-1",
			"match": _match(),
			"rack": _rack(),
			"seq": 7,
			"remaining_time": 28.5,
		},
		"SHOT": {
			"type": "SHOT",
			"room": "room-1",
			"seq": 7,
			"params": _params(),
			"place": {"x": HOSTILE, "y": 0.5625},
		},
		"COMMIT": commit,
		"AIM": aim,
		"PLACE_PREVIEW": place,
		"GAME_OVER": {"type": "GAME_OVER", "winner": 2, "reason": "rules"},
		"ERROR_version_mismatch": {
			"type": "ERROR",
			"code": "version_mismatch",
			"seq": -1,
			"message": "protocol 1 is required",
			"expected": {"protocol": "1", "model": "1.9", "rules": "1", "intent": "1"},
		},
		"ERROR_canary_mismatch": {
			"type": "ERROR",
			"code": "canary_mismatch",
			"seq": -1,
			"message": "canary differs",
			"expected": {"canary": "0123456789abcdef"},
		},
	}
