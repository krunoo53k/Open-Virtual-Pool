class_name OnlineE2EDriver
extends Node

## One seat of the cross-repo end-to-end run: a real NetworkSession plus a
## real OnlineMatch composer, driven to a winner by the self-play potting
## policy (the same ghost-ball search tools/self_play.gd uses). The
## orchestrator owns the server process and the assertions; this file owns
## the seat's behaviour on the wire and on the table.
##
## Everything here goes through the production path: HELLO with the loaded
## engine's build info, ROOM_STATE/COMMIT applied by OnlineMatch, shots fired
## through the local shooter's `shot_committed` so the shot sink, prediction,
## playback and ruling-hold seams all run exactly as in a live game.

signal connected
signal room_created(room_id: String)
signal room_joined(seat: int)
signal match_started
signal shot_applied(seq: int)
signal game_over(data: Dictionary)
signal error_seen(code: String, message: String, seq: int)

const CONNECT_RETRY_MS := 300

## Per-turn watchdog: the server's own deadline is 30 s plus the latency
## floor, so a turn that has not progressed in this long means a stall, not
## a slow server.
const TURN_TIMEOUT_MS := 60000

var session: NetworkSession
var online  # OnlineMatch (duck-typed like the production seam)
var seat := 0
var my_player := 1

# Results the orchestrator asserts on.
var errors: Array[Dictionary] = []
var game_over_data: Dictionary = {}
var last_commit: Dictionary = {}
var commits_seen := 0
var shots_fired := 0
var done := false
var failed_note := ""

var _state := "idle"  # idle/connecting/lobby/ready/playing/done
var _url := ""
var _name := ""
var _connect_started_ms := 0
var _retry_ms := 0
var _room_id := ""
var _pending_join := ""
var _join_sent := false
var _ready_sent := false
var _ready_ms := 0
var _last_confirmed := -1
var _last_activity_ms := 0
var _shot_seq_in_flight := -1
var _turn_ms := 0
var _placed_this_turn := false
var _place_attempt := 0
var _placement_rejects := 0
var _retry_after_ms := 0
var _inject_invalid := false
var _invalid_sent := false
var _invalid_awaiting := false
var _invalid_seq := -1
var _invalid_started_ms := 0
## Stagnation escape: consecutive shots that pocketed nothing. Once the
## potting policy loops (a state cycle that never changes the table), the
## chaos policy varies target, contact point and speed until the rules end
## the game.
var _no_progress := 0
var _last_remaining := -1
const SCATTER_AFTER := 48

## The orchestrator asserts on the composer's reconciliation counters; they
## live on OnlineMatch, so the driver proxies them for a uniform seat view.
var snapped_shots: int:
	get:
		return online.snapped_shots if online != null else -1
var reconciled_shots: int:
	get:
		return online.reconciled_shots if online != null else -1


func setup(p_session: NetworkSession, p_online, p_seat: int) -> void:
	session = p_session
	online = p_online
	seat = p_seat
	my_player = seat + 1


func start(url: String, player_name: String) -> void:
	_url = url
	_name = player_name
	_state = "connecting"
	_connect_started_ms = Time.get_ticks_msec()
	session.player_name = _name
	session.connected_to_server.connect(func(): connected.emit())
	session.welcome.connect(_on_welcome)
	session.room_list.connect(_on_room_list)
	session.room_joined.connect(_on_room_joined)
	session.match_start_received.connect(_on_match_start)
	session.commit.connect(_on_commit)
	session.game_over.connect(_on_game_over)
	session.error_received.connect(_on_error)
	session.disconnected.connect(_on_disconnected)
	session.connect_to_server(_url)


## The orchestrator hands the creator's room id to the joiner.
func request_join(room_id: String) -> void:
	_pending_join = room_id
	if _state == "lobby" and not _join_sent:
		# One join per connection: a duplicate would be an "already in a
		# room" rejection.
		_join_sent = true
		session.send_room_join(_pending_join)


## Set only when the server actually answers the injected SHOT with an
## invalid_params ERROR; the orchestrator asserts on it so a server that
## wrongly accepts the illegal speed cannot pass the run.
var invalid_error_seen := false

## One injected rejection mid-match: a raw SHOT with an illegal speed on the
## seq OnlineMatch would use next. The server must answer ERROR
## invalid_params; the driver then shoots legally on the following tick.
func arm_invalid_shot() -> void:
	_inject_invalid = true


func _process(delta: float) -> void:
	match _state:
		"connecting":
			_tick_connecting()
		"lobby":
			_tick_lobby()
		"ready":
			_tick_ready(delta)
		"playing":
			_tick_playing(delta)


# ---------------------------------------------------------------- connecting

func _tick_connecting() -> void:
	if _state != "connecting":
		return
	if session.is_socket_connected():
		return  # _on_welcome will move us on.
	var now := Time.get_ticks_msec()
	if now - _connect_started_ms > 30000:
		print("[e2e] seat %d: connect errors so far: %s" % [seat, str(errors)])
		_fail("never connected to the server")
		return
	if now < _retry_ms:
		return
	_retry_ms = now + CONNECT_RETRY_MS
	print("[e2e] seat %d: connect attempt to %s" % [seat, _url])
	session.connect_to_server(_url)


func _on_welcome(_token: String) -> void:
	_state = "lobby"
	if seat == 0:
		session.send_room_create("E2E Table")
	elif not _pending_join.is_empty():
		# The join flag must be set here too: request_join may have run
		# before WELCOME arrived (state still "connecting"), and without
		# it _tick_lobby would send a second join - an "already in a
		# room" rejection.
		_join_sent = true
		session.send_room_join(_pending_join)


# -------------------------------------------------------------------- lobby

func _tick_lobby() -> void:
	if seat == 1 and not _pending_join.is_empty() and not _join_sent \
			and session.is_socket_connected():
		# One join per connection: a duplicate would be an "already in a
		# room" rejection, and the first attempt cannot miss - the room id
		# only arrives after the room exists.
		_join_sent = true
		session.send_room_join(_pending_join)


func _on_room_list(rooms: Array) -> void:
	# Seat 0 is in "ready" by the time the joiner's ROOM_LIST arrives (its
	# own ROOM_JOINED moved it there), so both lobby states must be watched.
	if _state != "lobby" and _state != "ready":
		return
	if seat == 0 and _room_id.is_empty():
		for room in rooms:
			if typeof(room) == TYPE_DICTIONARY:
				var id := str(room.get("id", ""))
				if not id.is_empty():
					_room_id = id
					room_created.emit(_room_id)
					return
	# The creator readies only once the room shows two players: the server
	# rejects PLAYER_READY outside the ready phase, and readying before the
	# joiner has bound a seat would forfeit the start.
	if not _ready_sent:
		for room in rooms:
			if typeof(room) != TYPE_DICTIONARY:
				continue
			if str(room.get("id", "")) != _room_id or _room_id.is_empty():
				continue
			if int(room.get("players", 0)) >= 2:
				session.send_ready(true)
				_ready_sent = true
				# _tick_ready accumulates delta, so this must be a relative
				# zero - an absolute uptime here would trip the 45 s watchdog
				# immediately on a slow start.
				_ready_ms = 0
				return


## The ready phase: seat 1 readies on ROOM_JOINED (the room is full by then);
## seat 0 readies from the ROOM_LIST broadcast of seat 1's join. This watchdog
## turns a missing MATCH_START into a clear failure instead of a silent hang.
func _tick_ready(delta: float) -> void:
	_ready_ms += int(delta * 1000.0)
	if _ready_ms > 45000:
		_fail("lobby stalled: no MATCH_START 45 s after both seats bound")


func _on_room_joined(data: Dictionary) -> void:
	# The creator learns its room the moment the seat binds; hand it to the
	# joiner right away instead of waiting for the next ROOM_LIST.
	var first_binding := _room_id.is_empty()
	_room_id = str(data.get("room", _room_id))
	seat = int(session.seat)
	my_player = seat + 1
	_state = "ready"
	_ready_ms = 0
	room_joined.emit(seat)
	if seat == 0 and first_binding:
		room_created.emit(_room_id)
	if seat == 1:
		# Binding the second seat is what flips the room to the ready phase,
		# so this PLAYER_READY is guaranteed to land after that.
		session.send_ready(true)
		_ready_sent = true


func _on_match_start(_data: Dictionary) -> void:
	_state = "playing"
	_turn_ms = 0.0
	_last_activity_ms = Time.get_ticks_msec()
	match_started.emit()


# ------------------------------------------------------------------- playing

func _tick_playing(delta: float) -> void:
	if done or online == null or online.match_node == null:
		return
	# Progress watchdog: a COMMIT is the heartbeat of a match. A stuck
	# playback or a Judging phase held for a commit that never arrives would
	# otherwise hang until the orchestrator's global timeout.
	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_activity_ms > 90000:
		var input_node = online.match_node.get_node_or_null("BallInHandInput")
		_fail("no shot progress for 90 s (phase "
			+ online.match_node.get_phase() + ", playing "
			+ str(online._playing) + ", in_flight "
			+ str(online._in_flight.keys()) + ", placed "
			+ str(_placed_this_turn) + ", input_active "
			+ str(input_node != null and input_node.is_active())
			+ ", bih " + str(online._confirmed_state.ball_in_hand)
			+ ", break_next " + str(online._confirmed_state.break_next) + ")")
		return
	var game = online.match_node
	var phase: String = game.get_phase()
	var player: int = int(game.get_state().player)
	if phase == "GameOver":
		return
	if player != my_player:
		_turn_ms = 0.0
		_placed_this_turn = false
		return
	if phase != "AwaitingShot" and phase != "BallInHand":
		# The opponent's shot is replaying, or the composer is waiting for a
		# COMMIT: not our clock to run.
		_turn_ms = 0.0
		return
	if game.get_current_player() != my_player:
		# Not this seat's turn (e.g. ball-in-hand belongs to the opponent).
		_turn_ms = 0.0
		return
	_turn_ms += delta * 1000.0
	if _turn_ms > TURN_TIMEOUT_MS:
		_fail("turn stalled in phase " + phase + " for over "
			+ str(int(TURN_TIMEOUT_MS / 1000.0)) + " s")
		return
	if _invalid_awaiting:
		# The injected rejection is in flight: firing the legal retry before
		# the ERROR lands would let the rollback clear its prediction. Give
		# the server five seconds, then carry on without it.
		if Time.get_ticks_msec() - _invalid_started_ms > 5000:
			_invalid_awaiting = false
			_invalid_sent = true
		return
	if Time.get_ticks_msec() < _retry_after_ms:
		return
	if phase == "BallInHand":
		if not _placed_this_turn:
			if _try_place(game):
				_placed_this_turn = true
			else:
				return
		# placed (or already placed): fall through to shoot from BallInHand.
	# AwaitingShot / BallInHand, our turn.
	if online._playing or not online._synced:
		return
	if _shot_seq_in_flight >= 0:
		return
	if _inject_invalid and not _invalid_sent:
		_send_invalid_shot()
		return
	_fire_planned_shot(game)


func _fire_planned_shot(game) -> void:
	var params = _plan(game)
	if params == null:
		_fail("no shot could be planned")
		return
	# The called pocket travels through the HUD seam like a real player's:
	# Match._on_shot_committed overwrites params.called_pocket with whatever
	# the HUD last called, so setting the field alone would be discarded.
	if int(params.called_pocket) >= 0:
		game.get_node("HudWiring").pocket_called.emit(int(params.called_pocket))
	_shot_seq_in_flight = online._confirmed_seq + 1
	shots_fired += 1
	_last_activity_ms = Time.get_ticks_msec()
	var shooter = game.get_node("Shooter1" if seat == 0 else "Shooter2")
	shooter.shot_committed.emit(params)


func _send_invalid_shot() -> void:
	_invalid_sent = true
	_invalid_awaiting = true
	_invalid_started_ms = Time.get_ticks_msec()
	_invalid_seq = online._confirmed_seq + 1
	session.send({
		"type": "SHOT",
		"room": session.room_id,
		"seq": _invalid_seq,
		"params": {
			"speed": 1.0e9,
			"level_aim_deg": 90.0,
			"elevation_deg": 0.0,
			"contact_x": 0.0,
			"contact_y": 0.0,
			"called_pocket": -1,
		},
	})


# ------------------------------------------------------------- server push

func _on_commit(data: Dictionary) -> void:
	commits_seen += 1
	_last_activity_ms = Time.get_ticks_msec()
	last_commit = data
	var seq := int(data.get("seq", -1))
	if seq > _last_confirmed:
		_last_confirmed = seq
		_placement_rejects = 0
		if _shot_seq_in_flight == seq or _shot_seq_in_flight == seq - 1:
			_shot_seq_in_flight = -1
		shot_applied.emit(seq)


func _on_game_over(data: Dictionary) -> void:
	if done:
		return
	done = true
	_state = "done"
	game_over_data = data
	game_over.emit(data)


## A socket lost mid-match is a hard failure for this harness (it does not
## exercise reconnect). Report it at once - and include any client-side error
## that triggered the close - instead of letting the run time out 300 s later.
func _on_disconnected() -> void:
	if done or _state == "done" or _state == "connecting":
		return
	_fail("socket disconnected mid-match (seat %d, errors: %s)"
		% [seat, str(errors)])


func _on_error(code: String, message: String, seq: int) -> void:
	if _inject_invalid and not invalid_error_seen and seq >= 0 \
			and seq == _invalid_seq and code == "invalid_params":
		# The one deliberate rejection. Record that it really arrived and
		# keep it out of the unexpected-error list; every later error of
		# this kind is genuine and must be reported.
		invalid_error_seen = true
		_invalid_awaiting = false
		error_seen.emit(code, message, seq)
		return
	errors.append({"code": code, "message": message, "seq": seq})
	if seq == _invalid_seq:
		# The injected rejection landed: the legal retry may go now.
		_invalid_awaiting = false
	if seq >= 0 and seq == _shot_seq_in_flight:
		# Rejected: OnlineMatch restored the confirmed rack; plan again.
		_shot_seq_in_flight = -1
	if code == "invalid_placement" and seq >= 0:
		_placement_rejects += 1
		if _placement_rejects > 5:
			error_seen.emit(code, message, seq)
			_fail("placement rejected %d times at seq %d" % [_placement_rejects, seq])
			return
		# OnlineMatch dropped the rejected spot with the rollback; re-place
		# on a later tick instead of resending the same spot in a tight loop.
		_placed_this_turn = false
		_place_attempt += 1
		_retry_after_ms = Time.get_ticks_msec() + 150
	error_seen.emit(code, message, seq)


# ---------------------------------------------------------------- ball-in-hand

## A rotating candidate search, gated by the same legality check the server
## runs on the confirmed rack. Normally use the confirmed `break_next` so
## unrestricted ball-in-hand still exercises up-table spots; after a rejection,
## constrain the search behind the head string, which is legal whichever way
## the server has `break_next` set.
func _try_place(game) -> bool:
	var sim = game.get_node("Simulation")
	var layout: TableLayout = sim.layout
	var rack: RackState = online._confirmed_rack
	var input = game.get_node("BallInHandInput")
	if layout == null or input == null or not input.is_active():
		return false
	var strict := _placement_rejects > 0 or bool(online._confirmed_state.break_next)
	_place_attempt += 1
	for i in range(48):
		var idx: int = (i * 7 + _place_attempt * 5) % 48
		var spot := Vector3(
			layout.length * (0.08 + 0.03 * float(idx % 12)),
			layout.ball_radius,
			-layout.width * (0.1 + 0.16 * float(idx / 12)))
		if not CuePlacement.is_legal(spot, layout, rack, CuePlacement.DEFAULT_TOLERANCE, strict):
			continue
		if input.place_at(spot):
			return true
	return false


# ------------------------------------------------------------- shot policy

## The self-play potting policy, ported from tools/self_play.gd: pick the
## cleanest ghost-ball line to any pocket for a legal target; on the break or
## with no clean line, hit the nearest legal ball and let the rail rule roll.
func _plan(game) -> ShotParams:
	var rack: RackState = game.rack
	var state = game.get_state()
	var sim = game.get_node("Simulation")
	var layout: TableLayout = sim.layout
	var rules = game.get_node("Rules")
	var cue_index := rack.numbers.find(0)
	if cue_index < 0:
		return null
	var cue_pos: Vector3 = rack.get_position(cue_index)
	var cue_flat := Vector2(cue_pos.x, cue_pos.z)
	var group := 0
	if int(state.solids_player) != 0:
		group = 1 if int(state.solids_player) == my_player else 2
	var remaining_count: int = state.remaining.size()
	if remaining_count != _last_remaining:
		_last_remaining = remaining_count
		_no_progress = 0
	else:
		_no_progress += 1
	var targets: Array[int] = []
	if bool(state.break_next):
		targets.append(1)
	else:
		var on_eight := group != 0
		for number in state.remaining:
			if int(number) == 8:
				continue
			if group == 0 or rules.group_of(int(number)) == group:
				targets.append(int(number))
				on_eight = false
		if on_eight:
			targets = [8]
	# Stagnation escape. The two drivers are deterministic mirrors of each
	# other, so a shot that pockets nothing can close into a perfect cycle
	# of table states that never ends (observed: a 4-state loop, 2350
	# shots). Once SCATTER_AFTER shots passed without the remaining count
	# moving, stop mirroring: cycle the target, jitter the contact point and
	# sweep the speed. Different inputs every shot make a repeating state
	# cycle practically impossible, and the table keeps changing until the
	# rules end the game.
	if _no_progress >= SCATTER_AFTER:
		var chaos := _chaos_shot(rack, targets, cue_flat, layout.ball_radius)
		if chaos != null:
			return chaos
	var best := 1.0e9
	var chosen = null
	var chosen_pocket := -1
	for target in targets:
		var index := rack.numbers.find(target)
		if index < 0:
			continue
		var ball_pos: Vector3 = rack.get_position(index)
		var ball_flat := Vector2(ball_pos.x, ball_pos.z)
		for pocket in layout.pocket_mouth_centres.size():
			var params: ShotParams = _aim(cue_flat, ball_flat,
				layout.pocket_mouth_centres[pocket], layout.ball_radius)
			var ghost = sim.ghost_of(params, rack)
			if not ghost.has_hit or int(ghost.hit_ball_number) != target:
				continue
			var to_pocket := (layout.pocket_mouth_centres[pocket] - ball_flat).normalized()
			var ghost_flat := Vector2(ghost.ghost_position.x, ghost.ghost_position.z)
			var cut := (ghost_flat - cue_flat).normalized().dot(to_pocket)
			var score := (1.0 - cut) * 6.0 + cue_flat.distance_to(ghost_flat) * 0.4
			if bool(state.break_next):
				score = 0.0
			if score < best:
				best = score
				chosen = params
				chosen_pocket = pocket if target == 8 else -1
				if target == 8:
					chosen.called_pocket = pocket
	if chosen == null:
		# No clean ghost to any pocket: hit the nearest legal ball.
		var nearest := -1
		var near := 1.0e9
		for target in targets:
			var index := rack.numbers.find(target)
			if index < 0:
				continue
			var other: Vector3 = rack.get_position(index)
			var d := cue_flat.distance_to(Vector2(other.x, other.z))
			if d < near:
				near = d
				nearest = target
		if nearest < 0:
			return null
		var index := rack.numbers.find(nearest)
		var nearest_pos: Vector3 = rack.get_position(index)
		var ball_flat := Vector2(nearest_pos.x, nearest_pos.z)
		chosen = _aim(cue_flat, ball_flat, cue_flat, layout.ball_radius)
		# An 8-ball stroke must always carry a call, even a safety: an
		# uncalled 8 shot that happens to drop is a lost game, and the rules
		# engine can rule the stroke incomplete without one.
		chosen.called_pocket = 0 if nearest == 8 else -1
	return chosen


## One stagnation-escape stroke: a different ball, a different contact
## point and a different speed every shot, so the deterministic mirror
## between the two seats cannot close a state cycle. Deterministic by
## construction (no RNG): the same match replays identically.
func _chaos_shot(rack: RackState, targets: Array[int], cue_flat: Vector2,
		radius: float) -> ShotParams:
	if targets.is_empty():
		return null
	var target := targets[_no_progress % targets.size()]
	var index := rack.numbers.find(target)
	if index < 0:
		return null
	var ball_pos: Vector3 = rack.get_position(index)
	var ball_flat := Vector2(ball_pos.x, ball_pos.z)
	var to_ball := ball_flat - cue_flat
	if to_ball.length() < 1.0e-6:
		return null
	var perp := Vector2(-to_ball.y, to_ball.x).normalized()
	# Contact up to ~1.6 cm off centre, stepping through the offsets: the
	# strike changes every shot even when the same ball is cycled.
	var jitter := (float((_no_progress * 37) % 17) - 8.0) * 0.002
	var params := _aim(cue_flat, ball_flat + perp * jitter, cue_flat, radius)
	# Speed sweeps 3.5..7.0 m/s through the same stagnation counter.
	params.speed = 3.5 + fmod(float(_no_progress * 13), 36.0) * 0.1
	params.called_pocket = 0 if target == 8 else -1
	return params


func _aim(cue_flat: Vector2, ball_flat: Vector2, pocket_flat: Vector2,
		radius: float) -> ShotParams:
	var ghost := ball_flat
	if pocket_flat != cue_flat:
		ghost = ball_flat - (pocket_flat - ball_flat).normalized() * 2.0 * radius
	var leave := ghost - cue_flat
	var params = ShotParams.new()
	var distance := cue_flat.distance_to(ghost) + ball_flat.distance_to(pocket_flat)
	params.speed = clampf(2.6 + distance * 1.1, 3.0, 6.5)
	params.level_aim_deg = rad_to_deg(atan2(-leave.y, leave.x))
	return params


# ------------------------------------------------------------------- helpers

func _fail(note: String) -> void:
	if failed_note.is_empty():
		failed_note = note
		done = true
		_state = "done"


func is_reconciled() -> bool:
	return online != null and online.snapped_shots == 0