extends Node

## The cross-repo end-to-end acceptance run (server plan §6): one Godot
## headless process spawns the REAL server binary as a child process, drives
## two real NetworkSession + OnlineMatch seats against it with the self-play
## potting policy, and asserts the match plays through to a winner with both
## seats agreeing on every shot hash.
##
## What this proves that the in-process composer harness cannot:
##   - the wire contract on both sides (HELLO/compat, ROOM_JOINED seat
##     binding, SHOT/COMMIT/GAME_OVER shapes, full-precision JSON),
##   - that the server's authoritative hash equals the client's predicted
##     and replayed hash for every shot, from both seats,
##   - the ERROR rollback path against a real rejection,
##   - that a full rules match (break, pots, fouls, ball-in-hand, the 8)
##     completes under the server's shot clock.
##
## Server binary: --server-bin=PATH after `--`, or $OVPS_SERVER_BIN, or the
## sibling repo's target/release build. Exit code is the number of failed
## assertions.
##
## Run: godot --headless --path . res://tools/online_e2e_test.tscn \
##         -- --server-bin=/path/to/open-virtual-pool-server

const ONLINE_MATCH_SCENE := "res://scenes/online/online_match/online_match.tscn"

## Whole-run wall-clock cap. A full match at playback time_scale 1000 takes
## well under a minute; this only ever fires on a deadlock.
const RUN_TIMEOUT_MS := 300000

var _server_bin := ""
var _server_pid := -1
var _server_port := 0
var _start_ms := 0
var _done := false
var _fails := 0

var _sessions: Array = []
var _onlines: Array = []
var _drivers: Array = []


func _ready() -> void:
	_start_ms = Time.get_ticks_msec()
	_server_bin = _resolve_server_bin()
	if _server_bin.is_empty() or not FileAccess.file_exists(_server_bin):
		_fail("no server binary: pass --server-bin=PATH or set OVPS_SERVER_BIN"
			+ " (looked at '" + _server_bin + "')")
		_finish()
		return
	_server_port = _free_port()
	if _server_port < 0:
		_fail("could not find a free loopback port pair")
		_finish()
		return
	_spawn_server()
	if _server_pid < 0:
		_fail("OS.create_process failed for " + _server_bin)
		_finish()
		return
	_build_seats()
	print("online e2e: server pid %d on 127.0.0.1:%d, two seats driving" % [
		_server_pid, _server_port])


# ------------------------------------------------------------------ setup

func _resolve_server_bin() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server-bin="):
			return arg.substr("--server-bin=".length())
	var from_env := OS.get_environment("OVPS_SERVER_BIN")
	if not from_env.is_empty():
		return from_env
	# Local convenience: the sibling checkout's release build.
	return OS.get_environment("HOME") \
		+ "/development/Games/Open-Virtual-Pool-Server/target/release/open-virtual-pool-server"


func _free_port() -> int:
	# Probe a pair: the server takes --bind and --metrics on adjacent ports.
	for _attempt in range(400):
		var port := randi_range(21000, 40000)
		var probe := TCPServer.new()
		if probe.listen(port, "127.0.0.1") != OK:
			continue
		probe.stop()
		var probe2 := TCPServer.new()
		if probe2.listen(port + 1, "127.0.0.1") == OK:
			probe2.stop()
			return port
	return -1


func _spawn_server() -> void:
	var args := [
		"--bind", "127.0.0.1:%d" % _server_port,
		"--metrics", "127.0.0.1:%d" % (_server_port + 1),
	]
	_server_pid = OS.create_process(_server_bin, args)
	if _server_pid <= 0:
		_server_pid = -1


func _build_seats() -> void:
	var packed: PackedScene = load(ONLINE_MATCH_SCENE)
	for seat in range(2):
		var session := NetworkSession.new()
		add_child(session)
		var online = packed.instantiate()
		# Assign before add_child: _ready reads them, and the static
		# OnlineHandoff stays empty so two matches share one process safely.
		online.session = session
		online.seat = seat
		add_child(online)
		# Fast-forward every replay; the server's shot clock, not the
		# animation, paces the match.
		online.match_node.get_node("ShotPlayback").time_scale = 1000.0
		var driver := OnlineE2EDriver.new()
		add_child(driver)
		driver.setup(session, online, seat)
		driver.start("ws://127.0.0.1:%d" % _server_port,
			"E2E Seat %d" % (seat + 1))
		_sessions.append(session)
		_onlines.append(online)
		_drivers.append(driver)
	_driver(1).game_over.connect(func(_data): _maybe_finish())
	_driver(0).game_over.connect(func(_data): _maybe_finish())
	_driver(0).room_created.connect(func(room_id: String):
		_driver(1).request_join(room_id))
	# One injected rejection against the real server: seat 1 fires a SHOT
	# with an illegal speed once, the server must answer invalid_params and
	# the composer must roll back cleanly.
	_driver(1).arm_invalid_shot()


func _driver(index: int):
	return _drivers[index]


# ------------------------------------------------------------------ runtime

func _process(_delta: float) -> void:
	if _done:
		return
	if _server_pid > 0 and not OS.is_process_running(_server_pid):
		# Without this, a server that failed at startup surfaces only as two
		# 30 s connect timeouts with no indication of the real cause.
		_fail("server process exited during the run")
		_finish()
		return
	if _settle > 0:
		_settle -= 1
		if _settle == 0:
			_finish()
		return
	if Time.get_ticks_msec() - _start_ms > RUN_TIMEOUT_MS:
		_fail("run timed out after %d s" % int(RUN_TIMEOUT_MS / 1000))
		_finish()
		return
	var a = _driver(0)
	var b = _driver(1)
	if (a.done or b.done or a.failed_note != "" or b.failed_note != "") \
			and (a.game_over_data.is_empty() and b.game_over_data.is_empty()):
		# A driver gave up without a GAME_OVER: report and stop at once.
		_fail(a.failed_note if a.failed_note != "" else b.failed_note)
		_finish()
		return
	if not a.done or not b.done:
		return
	_maybe_finish()


## Backstop: also poll the both-done condition from the frame loop, so a
## GAME_OVER that arrives between signal deliveries still ends the run.


## Both seats may reach GAME_OVER at slightly different times; the checks run
## once both are in, and the result is latched so the quit happens exactly
## once (the second game_over would otherwise re-enter).
var _checked := false


func _maybe_finish() -> void:
	if _checked:
		return
	# Wait for BOTH seats: a verdict on one socket does not prove the other
	# seat saw the same GAME_OVER frame.
	if _driver(0) == null or _driver(1) == null:
		return
	if not _driver(0).done or not _driver(1).done:
		return
	_checked = true
	# Settle window: the final COMMITs land just before GAME_OVER, and the
	# replays that audit them (plus the composer's game-over flush) finish
	# over the next few frames. Asserting on the same frame would count a
	# still-draining seat short.
	_settle = SETTLE_FRAMES


## Frames to let the composers drain after both seats saw GAME_OVER.
const SETTLE_FRAMES := 40
var _settle := 0


func _finish() -> void:
	if _done:
		return
	_done = true
	_kill_server()
	_assert_match()
	var elapsed := (Time.get_ticks_msec() - _start_ms) / 1000.0
	if _fails == 0:
		print("online e2e: PASS in %d s" % elapsed)
	else:
		printerr("online e2e: ", _fails, " failed assertions in %d s" % elapsed)
	get_tree().quit(_fails)


func _kill_server() -> void:
	if _server_pid > 0:
		OS.kill(_server_pid)
		_server_pid = -1


func _exit_tree() -> void:
	# A crash, an external kill or a cancelled CI job must not leave the
	# spawned server listening on loopback after the harness is gone.
	_kill_server()


# --------------------------------------------------------------- assertions

## The pre-match room depends on real roster data. Assert both sockets saw
## both names and the authoritative both-ready broadcast before the match.
func _assert_roster() -> void:
	for i in range(2):
		var session = _sessions[i]
		var roster: Dictionary = session.last_room_roster
		var players: Array = roster.get("players", [])
		if players.size() != 2:
			_fail("seat %d never received a two-seat ROOM_ROSTER" % i)
			continue
		var names: Array[String] = []
		for player in players:
			names.append(String(player.get("name", "")))
		_check(names.has("E2E Seat 1") and names.has("E2E Seat 2"),
			"seat %d roster carries both real names: %s" % [i, str(names)])
		_check(not session.last_ready_roster.is_empty(),
			"seat %d received a ROOM_ROSTER with both seats ready" % i)


func _assert_match() -> void:
	var a = _driver(0)
	var b = _driver(1)
	var elapsed := float(Time.get_ticks_msec() - _start_ms) / 1000.0

	# 1. Both seats reached GAME_OVER with a verdict.
	_check(not a.game_over_data.is_empty(), "seat 0 received GAME_OVER"
		+ ("" if not a.game_over_data.is_empty() else " (note: " + a.failed_note + ")"))
	_check(not b.game_over_data.is_empty(), "seat 1 received GAME_OVER"
		+ ("" if not b.game_over_data.is_empty() else " (note: " + b.failed_note + ")"))
	_assert_roster()
	if a.game_over_data.is_empty() or b.game_over_data.is_empty():
		return

	# 2. The verdict is a rules win, identical on both seats.
	var reason_a := String(a.game_over_data.get("reason", ""))
	var reason_b := String(b.game_over_data.get("reason", ""))
	var winner_a := int(a.game_over_data.get("winner", 0))
	var winner_b := int(b.game_over_data.get("winner", 0))
	_check(reason_a == "rules" and reason_b == "rules",
		"the match ended by the rules, not a forfeit (seat 0: %s, seat 1: %s)"
		% [reason_a, reason_b])
	_check(winner_a == winner_b and winner_a >= 1 and winner_a <= 2,
		"both seats agree on the winner (player %d / %d)" % [winner_a, winner_b])

	# 3. Every shot reconciled: no seat ever snapped to a server rack it had
	# not predicted, and each seat saw every COMMIT.
	_check(a.snapped_shots == 0 and b.snapped_shots == 0,
		"no hash mismatch: seat 0 snapped %d, seat 1 snapped %d"
		% [a.snapped_shots, b.snapped_shots])
	_check(a.commits_seen == b.commits_seen and a.commits_seen > 0,
		"both seats saw the same %d commits" % a.commits_seen)
	_check(a.reconciled_shots == a.commits_seen and b.reconciled_shots == b.commits_seen,
		"every shot's hash agreed (seat 0 %d/%d, seat 1 %d/%d)"
		% [a.reconciled_shots, a.commits_seen, b.reconciled_shots, b.commits_seen])

	# 4. The final COMMIT - the one whose judgement ended the match - carries
	# the same hash on both sockets: the two seats converged on one rack.
	var hash_a := String(a.last_commit.get("hash", ""))
	var hash_b := String(b.last_commit.get("hash", ""))
	_check(not hash_a.is_empty() and hash_a == hash_b,
		"final state hashes are equal (%s)" % hash_a)

	# 5. No unexpected errors on either seat - and the deliberate rejection
	# must actually have been answered by the server, not merely sent.
	var unexpected_a := _unexpected_errors(a)
	var unexpected_b := _unexpected_errors(b)
	_check(unexpected_a.is_empty(), "seat 0 saw no unexpected errors: %s"
		% str(unexpected_a))
	_check(unexpected_b.is_empty(), "seat 1 saw no unexpected errors: %s"
		% str(unexpected_b))
	if b._invalid_sent:
		_check(b.invalid_error_seen,
			"seat 1 received the injected invalid_params rejection")
	# Seat 1 must actually play - but an early 8-ball verdict (a loose break
	# or an early scratch on the 8) can end the match after a single seat-1
	# stroke, which is a legitimate rules outcome, not a stall.
	_check(b.shots_fired >= 1, "seat 1 fired shots (%d)" % b.shots_fired)

	print("online e2e summary: winner player %d, reason %s, %d shots, %.1f s"
		% [winner_a, reason_a, a.commits_seen, elapsed])


## The driver filters out the one injected rejection when it arrives, so
## anything left here is unexpected.
func _unexpected_errors(driver) -> Array:
	return driver.errors.duplicate()


func _check(ok: bool, note: String) -> void:
	if ok:
		print("  PASS: ", note)
	else:
		_fails += 1
		printerr("  FAIL: ", note)


func _fail(note: String) -> void:
	_fails += 1
	printerr("  FAIL: ", note)