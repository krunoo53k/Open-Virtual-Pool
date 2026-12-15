extends Node3D

## Regression test for messages that arrive after the server has forfeited a
## clock-expired player. A stroke sent after GAME_OVER is rejected with
## wrong_phase; if the client rolls that late ERROR back it restores the
## pre-forfeit rack, re-enters BallInHand, re-arms the loser's input and
## replaces the result status with a rejection the player keeps retrying.
## Late ROOM_STATE/COMMIT stragglers must not move the finished match either.
## Exit code is the number of failed assertions.

var _fails := 0


func _ready() -> void:
	await _run()
	print("online game-over late error: %d fail(s)" % _fails)
	get_tree().quit(_fails)


func _run() -> void:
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
	# The snapshot that gave the local player ball-in-hand just before the
	# shot clock ran out.
	fake.room_state.emit({
		"seq": 0,
		"match": {"player": 1, "solids_player": 0, "remaining": Array(game.state.remaining),
			"ball_in_hand": true, "break_next": false},
		"rack": rack_wire, "remaining_time": 0.0,
	})
	await _frames(2)
	var bih: BallInHandInput = game.get_node("BallInHandInput")
	var shooter = game.get_node("Shooter1")
	var banner = game.get_node("Hud/ResultBanner")
	var label := online.get_node("OnlineStatus/Panel/List/Status") as Label
	_check(game.get_phase() == "BallInHand", "the snapshot grants ball-in-hand")
	_check(bih.is_active(), "the local player can place the cue before game over")

	# A live ERROR is still handled: it rolls back and shows the rejection.
	fake.error_received.emit("test", "live error", 1)
	await _frames(2)
	_check(label.text.begins_with("rejected"),
			"an ERROR during the live match still rolls back")

	# The server forfeits the clock-expired player; the opponent wins.
	fake.game_over.emit({"winner": 2, "reason": "forfeit"})
	await _frames(2)
	_check(game.get_phase() == "GameOver", "GAME_OVER ends the match")
	_check(label.text.begins_with("game over") and label.text.contains("player 2"),
			"the winner is shown")
	_check(banner.visible and banner.result_text() == "player 2 wins!",
			"the forfeit shows the result banner with the winner")
	_check(not bih.is_active(), "ball-in-hand closes at game over")
	_check(not shooter.is_processing_unhandled_input(),
			"the local shooter is disabled at game over")

	# The player had moved the cue before time ran out; that placed rack is
	# the state the finished match must keep.
	var k := game.rack.numbers.find(0) * 3
	game.rack.positions[k] = float(game.rack.positions[k]) + 0.01
	var placed := game.rack.positions.duplicate()

	# The post-deadline stroke arrives as a late ERROR. It must be ignored.
	fake.error_received.emit("wrong_phase", "bad phase", 6)
	await _frames(2)
	_check(label.text.begins_with("game over") and label.text.contains("player 2"),
			"the late ERROR does not replace the result")
	_check(game.get_phase() == "GameOver",
			"the late ERROR does not re-enter ball-in-hand")
	_check(not bih.is_active(), "the late ERROR does not re-arm the ghost")
	_check(not shooter.is_processing_unhandled_input(),
			"the late ERROR does not re-arm the shooter")
	_check(game.rack.positions == placed,
			"the late ERROR does not roll the rack back")

	# A straggler snapshot and commit are ignored too.
	var other := rack_wire.duplicate(true)
	other["positions"][0] = float(other["positions"][0]) + 0.1
	var live_wire := {
		"player": 2, "solids_player": 0, "remaining": Array(game.state.remaining),
		"ball_in_hand": false, "break_next": false,
	}
	fake.room_state.emit({"seq": 9, "match": live_wire, "rack": other,
		"remaining_time": 99.0})
	var params := ShotParams.new()
	params.speed = 4.0
	fake.commit.emit({
		"seq": 9, "params": PoolSimulation.params_dict(params),
		"hash": "h9", "state_hash": "s9",
		"judgement": {"foul_reason": "", "next_player": 2,
			"ball_in_hand": false, "re_rack": false, "solids_player": 0,
			"game_over": false, "winner": 0},
		"match": live_wire, "rack": other, "remaining_time": 10.0,
	})
	await _frames(2)
	_check(game.rack.positions == placed, "late snapshots do not move the rack")
	_check(game.get_phase() == "GameOver", "late commits do not start a replay")
	_check(not (bool(online.get("_playing"))), "late commits do not set the match playing")
	_check(label.text.begins_with("game over"), "late messages keep the result")
	_check(banner.visible and banner.result_text() == "player 2 wins!",
			"late messages keep the result banner")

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