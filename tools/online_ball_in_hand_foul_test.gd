extends Node3D

## Repro for the reported bug: when player 2 commits a foul, ball-in-hand
## must go to player 1 only. On player 2's client that means the turn owner
## switches to player 1, the local shooter/BIH are disabled, and a shot
## attempt is not sent. On player 1's client the local player owns BIH.
## Exit code is the number of failed assertions.

var _fails := 0


func _ready() -> void:
	await _run_seat(1, "seat1")
	await _run_seat(0, "seat0")
	print("online ball-in-hand foul: %d fail(s)" % _fails)
	get_tree().quit(_fails)


func _run_seat(seat: int, label: String) -> void:
	var fake := FakeOnlineSession.new()
	add_child(fake)
	var packed: PackedScene = load("res://scenes/online/online_match/online_match.tscn")
	var online = packed.instantiate()
	online.session = fake
	online.seat = seat
	add_child(online)
	await _frames(2)
	var game: Match = online.match_node
	var flow: MatchFlow = game.get_node("MatchFlow")
	var rack_wire := _wire(PoolSimulation.rack_dict(game.rack))
	var match_wire := {
		"player": 1, "solids_player": 0, "remaining": Array(game.state.remaining),
		"ball_in_hand": false, "break_next": false,
	}
	# Initial sync: player 1 to break.
	fake.room_state.emit({"seq": 0, "match": match_wire, "rack": rack_wire,
		"remaining_time": 30.0})
	await _frames(2)
	_check(game.get_phase() == "AwaitingShot", label + ": opens AwaitingShot")
	_check(game.get_current_player() == 1, label + ": player 1 breaks")

	# seq 0: player 1 plays a normal shot, next is player 2.
	var params := ShotParams.new()
	params.speed = 4.0
	params.level_aim_deg = 90.0
	game.get_node("ShotPlayback").time_scale = 1000.0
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
	_check(game.get_current_player() == 2, label + ": after seq0 it is player 2 turn")
	_check(game.get_state().player == 2, label + ": state player is 2")
	_check(game.get_phase() == "AwaitingShot", label + ": player 2 is awaiting shot")

	# seq 1: player 2 commits a foul -> ball in hand to player 1.
	var foul_commit := {
		"seq": 1,
		"params": PoolSimulation.params_dict(params),
		"hash": "h1", "state_hash": "s1",
		"judgement": {"foul_reason": "no_contact", "next_player": 1,
			"ball_in_hand": true, "re_rack": false, "solids_player": 0,
			"game_over": false, "winner": 0},
		"match": {"player": 1, "solids_player": 0, "remaining": Array(game.state.remaining),
			"ball_in_hand": true, "break_next": false},
		"rack": rack_wire, "remaining_time": 25.0,
	}
	fake.commit.emit(foul_commit)
	await _frames(14)

	_check(game.get_state().player == 1, label + ": state gives turn to player 1")
	_check(game.get_state().ball_in_hand == true, label + ": state is ball in hand")
	_check(game.get_current_player() == 1, label + ": active player is player 1 (not stale)")
	_check(game.get_phase() == "BallInHand", label + ": phase is BallInHand")

	var local_num := seat + 1
	var local_shooter = game.get_node("Shooter1" if seat == 0 else "Shooter2")
	var remote_shooter = game.get_node("Shooter2" if seat == 0 else "Shooter1")
	var bih = game.get_node("BallInHandInput")
	if local_num == 1:
		# Player 1's client: local player owns ball in hand.
		_check(local_shooter.is_processing_unhandled_input(), label + ": local shooter enabled for BIH")
		_check(not remote_shooter.is_processing_unhandled_input(), label + ": remote shooter disabled")
		_check(bih.is_active(), label + ": BIH input active for local player")
	else:
		# Player 2's client: it is NOT player 2's turn.
		_check(not local_shooter.is_processing_unhandled_input(), label + ": local shooter disabled when not your turn")
		_check(not remote_shooter.is_processing_unhandled_input(), label + ": remote shooter disabled")
		_check(not bih.is_active(), label + ": BIH not active for non-active local player")
		# Attempting to shoot as player 2 must not send SHOT.
		var before = fake.sent.size()
		game.get_node("Shooter2").shot_committed.emit(params)
		await _frames(2)
		var sent_shot := 0
		for item in fake.sent:
			if String(item.get("type", "")) == "SHOT":
				sent_shot += 1
		_check(sent_shot == 0, label + ": no SHOT sent when not your turn")
		_check(fake.sent.size() == before or sent_shot == 0, label + ": no new shot message")

	# Cleanup this subtest nodes to avoid leaking into next.
	online.queue_free()
	fake.queue_free()
	await _frames(2)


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
