extends Node3D

## Regression test for the human ball-in-hand stroke-to-wire path. A human
## drag only ever moves the live ghost; _pending_place stays empty because
## the scripted place_at() is the only feeder. The draw key's stroke_started
## runs MatchFlow's lock strictly BEFORE shot_committed reaches the online
## sink, and the lock deactivates the ghost input either way - so the sink
## must read the _last_spot/_last_legal that survive the deactivate. This
## test drives exactly that order: drag with the real pointer gesture, then
## stroke_started, then shot_committed, and asserts the SHOT on the wire
## carries the locked ghost spot - not the stale confirmed cue spot an
## is_active() guard falls through to. It also covers the drag's live
## PLACE_PREVIEW stream. Exit code is the number of failed assertions.

var _fails := 0
## Headless Godot applies its stretch transform to parsed input events (the
## window reports 0x0 here), so probe the affine map once and inject in its
## inverse space: the game then sees the viewport coordinates we computed.
var _calibrating := false
var _seen := false
var _seen_pos := Vector2.ZERO
var _input_offset := Vector2.ZERO
var _input_scale := Vector2.ONE


func _ready() -> void:
	await _run()
	print("online BIH ghost shot: %d fail(s)" % _fails)
	get_tree().quit(_fails)


func _unhandled_input(event: InputEvent) -> void:
	if not _calibrating or not event is InputEventMouseMotion:
		return
	_seen_pos = (event as InputEventMouseMotion).position
	_seen = true


func _run() -> void:
	await _calibrate_input()
	var fake := FakeOnlineSession.new()
	add_child(fake)
	var packed: PackedScene = load("res://scenes/online/online_match/online_match.tscn")
	var online = packed.instantiate()
	online.session = fake
	online.seat = 0
	add_child(online)
	await _frames(2)
	var game: Match = online.match_node
	var rack_wire := _wire(PoolSimulation.rack_dict(game.rack))
	var match_wire := {
		"player": 1, "solids_player": 0, "remaining": Array(game.state.remaining),
		"ball_in_hand": false, "break_next": false,
	}
	# Initial sync: player 1 to break.
	fake.room_state.emit({"seq": 0, "match": match_wire, "rack": rack_wire,
		"remaining_time": 30.0})
	await _frames(2)
	var params := ShotParams.new()
	params.speed = 4.0
	params.level_aim_deg = 90.0
	game.get_node("ShotPlayback").time_scale = 1000.0
	# seq 0: a normal shot hands the turn to player 2.
	fake.commit.emit({
		"seq": 0,
		"params": PoolSimulation.params_dict(params),
		"hash": "h0", "state_hash": "s0",
		"judgement": {"foul_reason": "", "next_player": 2,
			"ball_in_hand": false, "re_rack": false, "solids_player": 0,
			"game_over": false, "winner": 0},
		"match": {"player": 2, "solids_player": 0, "remaining": Array(game.state.remaining),
			"ball_in_hand": false, "break_next": false},
		"rack": rack_wire, "remaining_time": 28.0,
	})
	await _frames(14)
	# seq 1: player 2 fouls; ball-in-hand lands on player 1, this client.
	fake.commit.emit({
		"seq": 1,
		"params": PoolSimulation.params_dict(params),
		"hash": "h1", "state_hash": "s1",
		"judgement": {"foul_reason": "no_contact", "next_player": 1,
			"ball_in_hand": true, "re_rack": false, "solids_player": 0,
			"game_over": false, "winner": 0},
		"match": {"player": 1, "solids_player": 0, "remaining": Array(game.state.remaining),
			"ball_in_hand": true, "break_next": false},
		"rack": rack_wire, "remaining_time": 25.0,
	})
	await _frames(14)

	var bih: BallInHandInput = game.get_node("BallInHandInput")
	var shooter = game.get_node("Shooter1")
	_check(game.get_phase() == "BallInHand", "the foul leaves the phase BallInHand")
	_check(game.get_current_player() == 1, "player 1 owns ball in hand")
	_check(bih.is_active(), "the local ghost input is armed")

	# The stale wire spot the pre-fix code fell through to: the confirmed
	# rack's cue. The live rack has already moved past it once the drag
	# previews the ghost, so read the snapshot, not the live rack.
	var confirmed: RackState = online.get("_confirmed_rack")
	var stale := _place_to_wire(confirmed.get_position(confirmed.numbers.find(0)))

	# Drag the ghost like a human: hold M, feed pointer motion, release.
	var drag_ok := await _drag_ghost(bih)
	_check(drag_ok, "the pointer drag moved the ghost to a legal cloth spot")
	var ghost := bih.get_pending_spot()
	_check(bih.is_last_legal(), "the drag leaves a legal ghost spot")
	var head := RackModel.head_spot(bih.layout)
	_check(ghost.distance_to(head) > 0.05, "the ghost moved off the head spot")

	# The drag streamed to the opponent while it moved.
	var preview_ok := false
	for item in fake.sent:
		if String(item.get("type", "")) != "PLACE_PREVIEW":
			continue
		var place: Dictionary = (item.get("message", {}) as Dictionary).get("place", {})
		if not place.is_empty() and _wire_close(place, _place_to_wire(ghost)):
			preview_ok = true
	_check(preview_ok, "the drag streamed a PLACE_PREVIEW at the ghost spot")

	# The human stroke order: stroke_started locks the spot and deactivates
	# the ghost input, shot_committed follows. The SHOT must carry the
	# locked spot, exactly as the hotseat lock would play it.
	shooter.stroke_started.emit()
	_check(not bih.is_active(), "stroke_started locked the ghost input out")
	shooter.shot_committed.emit(params)
	await _frames(2)

	var shots: Array[Dictionary] = []
	for item in fake.sent:
		if String(item.get("type", "")) == "SHOT":
			shots.append(item)
	_check(shots.size() == 1, "exactly one SHOT reached the wire")
	if shots.size() == 1:
		var place: Variant = shots[0].get("place")
		_check(place is Dictionary and not (place as Dictionary).is_empty(),
			"the ball-in-hand shot carries a placement")
		if place is Dictionary and not (place as Dictionary).is_empty():
			var placed := place as Dictionary
			_check(_wire_close(placed, _place_to_wire(ghost)),
				"the SHOT carries the locked ghost spot")
			_check(not _wire_close(placed, stale),
				"the SHOT does not carry the stale confirmed spot")

	online.queue_free()
	fake.queue_free()
	await _frames(2)


## Measure how parsed input events are transformed before _unhandled_input,
## before any game node exists to be disturbed by the probe events.
func _calibrate_input() -> void:
	_calibrating = true
	_input_offset = await _probe(Vector2.ZERO)
	var px := await _probe(Vector2(1000.0, 0.0))
	var py := await _probe(Vector2(0.0, 1000.0))
	_calibrating = false
	_input_scale = Vector2((px.x - _input_offset.x) / 1000.0,
			(py.y - _input_offset.y) / 1000.0)
	_check(absf(_input_scale.x) > 0.001 and absf(_input_scale.y) > 0.001,
		"input probe measured a usable coordinate transform")


func _probe(position: Vector2) -> Vector2:
	_seen = false
	var motion := InputEventMouseMotion.new()
	motion.position = position
	Input.parse_input_event(motion)
	await get_tree().process_frame
	if not _seen:
		_check(false, "input probe reached _unhandled_input")
	return _seen_pos


## Drag the ghost with the real gesture: hold M, feed pointer motion,
## release. Candidates are screen points whose ray onto the cloth lands on
## a legal spot - computed with the same ray math BallInHandInput uses, so
## the landing is known before the injection - closest to the screen centre
## first: the HUD's corner panels claim their screen areas, and a motion
## event over a GUI control never reaches the unhandled input path. Each
## injection is verified by the ghost actually landing there before the
## next candidate is tried.
func _drag_ghost(bih: BallInHandInput) -> bool:
	var candidates := _legal_candidates(bih)
	if candidates.is_empty():
		print("  (no screen point ray-cast lands on a legal cloth spot)")
		return false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.action_press("ball_in_hand")
	var tried := 0
	for candidate in candidates:
		if tried >= 8:
			break
		tried += 1
		await _move(candidate["screen"])
		if bih.get_pending_spot().distance_to(candidate["spot"]) < 0.002:
			Input.action_release("ball_in_hand")
			return true
	Input.action_release("ball_in_hand")
	print("  (ghost stuck at ", bih.get_pending_spot(),
			" after ", tried, " injections)")
	return false


## Screen points whose cloth ray is legal, nearest the screen centre first.
func _legal_candidates(bih: BallInHandInput) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var camera: Camera3D = bih.camera
	var layout: TableLayout = bih.layout
	var rack: RackState = bih.rack
	if camera == null or layout == null:
		return out
	var size := get_viewport().get_visible_rect().size
	var centre := size * 0.5
	for iy in range(1, 12):
		for ix in range(1, 20):
			var point := Vector2(size.x * float(ix) / 20.0, size.y * float(iy) / 12.0)
			var origin: Vector3 = camera.project_ray_origin(point)
			var direction: Vector3 = camera.project_ray_normal(point)
			if absf(direction.y) < 0.0001:
				continue
			var travel := (layout.ball_radius - origin.y) / direction.y
			if travel <= 0.0:
				continue
			var spot := origin + direction * travel
			if not CuePlacement.is_legal(spot, layout, rack, bih.tolerance,
					bih.break_next):
				continue
			out.append({"screen": point, "spot": spot,
				"rank": point.distance_to(centre)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["rank"]) < float(b["rank"]))
	return out


func _move(screen: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	# Inject in the inverse of the measured headless transform so the game
	# sees exactly `screen` in viewport coordinates.
	motion.position = Vector2((screen.x - _input_offset.x) / _input_scale.x,
			(screen.y - _input_offset.y) / _input_scale.y)
	Input.parse_input_event(motion)
	await get_tree().process_frame
	await get_tree().process_frame


func _place_to_wire(display: Vector3) -> Dictionary:
	# The core-frame conversion OnlineMatch puts on the wire.
	return {"x": display.x + 0.0, "y": -display.z + 0.0}


func _wire_close(a: Dictionary, b: Dictionary) -> bool:
	return absf(float(a.get("x", 0.0)) - float(b.get("x", 0.0))) < 0.000001 \
			and absf(float(a.get("y", 0.0)) - float(b.get("y", 0.0))) < 0.000001


func _wire(rack: Dictionary) -> Dictionary:
	var out := rack.duplicate(true)
	for key in ["positions", "rotations"]:
		var arr: Array = []
		for v in out.get(key, []):
			arr.append(float(v))
		out[key] = arr
	return out


func _check(cond: bool, label: String) -> void:
	if cond:
		return
	_fails += 1
	print("FAIL: " + label)


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().physics_frame