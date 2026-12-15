extends Node
class_name MatchFlow

## Sequences one match through TurnFlow's six phases. It owns the phase work:
## a stroke resolves through the adapter, the replay's end triggers the ruling,
## and the ruling chooses the next phase. The Match composer only wires it.

signal turn_changed(player: int)
signal match_finished(winner: int)
signal judgement_made(ruling: Judgement)
signal shot_resolved(log: ShotLog)
## Online only: the local judging step is paused so the authoritative COMMIT
## can decide the ruling and the state transition. Hotseat never emits it.
signal judgement_pending()

@export var flow: TurnFlow
@export var playback: ShotPlayback
@export var rack_view: BallRack
@export var simulation: PoolSimulation
@export var ball_in_hand_input: BallInHandInput

var state: MatchState
var rack: RackState
var _shooters: Array[Node] = []

var _winner := 0
var _shot  # PoolShot, the path under replay.
var _outcome: ShotOutcome
var _params: ShotParams

## Online seams. Both default off, so hotseat is untouched:
## - `use_serialized_resolve` makes the strike run on the numbers that were
##   actually put on the wire (post-serialization prediction);
## - `suppress_judging` holds the Judging phase for the composer, which then
##   applies the server's authoritative ruling instead of a local one.
var use_serialized_resolve := false
var suppress_judging := false


func bind(match_state: MatchState, rack_state: RackState, shooters: Array[Node]) -> void:
	state = match_state
	rack = rack_state
	_shooters = shooters
	flow.phase_entered.connect(_on_phase)
	playback.path_finished.connect(_on_path_finished)
	for shooter in _shooters: shooter.stroke_started.connect(lock_ball_in_hand)


func begin() -> void:
	flow.activate(1)


func take_shot(params: ShotParams) -> void:
	if flow.get_phase() not in ["AwaitingShot", "BallInHand"]:
		return
	# A scripted caller may not have pressed the draw key; the guard is
	# idempotent, so the human's already-locked spot is left alone.
	lock_ball_in_hand()
	_params = params
	state.ball_in_hand = false
	flow.go_to("Striking")


## The draw key locks the cue where it stands: no more moving it, even if the
## stroke is cancelled later. The turn itself resumes only after the shot.
func lock_ball_in_hand() -> void:
	if flow.get_phase() != "BallInHand" or ball_in_hand_input == null \
			or not ball_in_hand_input.is_active():
		return
	if ball_in_hand_input.is_last_legal():
		apply_cue_placement(ball_in_hand_input.get_pending_spot(), false)
	else:
		ball_in_hand_input.deactivate()


func get_phase() -> String:
	return flow.get_phase()


func get_current_player() -> int:
	return state.player


func get_winner() -> int:
	return _winner


func _on_phase(phase: String, player: int) -> void:
	# A foul grant leaves the player aiming with the cue still in hand, so
	# AwaitingShot and BallInHand both accept a stroke. A roll or the end of
	# the match must not charge one that the guard would silently drop. The
	# incoming player must also be re-armed: the shot that fouled left their
	# shooter in the "settling" state, which would swallow every look drag.
	for shooter in _shooters:
		shooter.set_process_unhandled_input(phase == "AwaitingShot" or phase == "BallInHand")
		if phase == "BallInHand": shooter.rearm_after_the_settle()
	if ball_in_hand_input != null:
		if phase != "BallInHand":
			ball_in_hand_input.deactivate()
		else:
			# The server enforces this bound on the wire; reject an up-table
			# cue here too so the player never sends a shot it must retry.
			ball_in_hand_input.break_next = bool(state.break_next)
	# The replay only belongs to the roll. Every other phase shows the live
	# rack: ball-in-hand places against the current layout, never against the
	# last shot's frozen positions, and game over keeps the settled table.
	var show_rack := phase == "AwaitingShot" or phase == "BallInHand" or phase == "GameOver"
	rack_view.visible = show_rack
	playback.visible = not show_rack
	match phase:
		"AwaitingShot":
			turn_changed.emit(player)
		"Striking":
			if use_serialized_resolve:
				# The exact f64 values go straight into the simulation. The old
				# stringify->parse round trip meant to guarantee "the values that
				# crossed the wire", but Godot's parser is not correctly rounded
				# and moves about one decimal in seven by an ULP; wire exactness
				# now comes from the ingress itself (base64 f64 from the server,
				# exact f64 physics locally), so the round trip could only
				# corrupt the prediction.
				_shot = simulation.resolve_serialized(simulation.params_dict(_params),
					simulation.rack_dict(rack))
			else:
				_shot = simulation.resolve(_params, rack)
			_outcome = simulation.outcome_of(_shot)
			# Snapshot while the rack is still the one the core was handed:
			# the ruling folds it forward into the final frame moments later.
			shot_resolved.emit(ShotLog.capture(simulation, _params, rack,
				_shot, _outcome, simulation.events_of(_shot, rack), player))
			playback.play(_shot, rack)
			flow.go_to("Rolling")
		"Judging":
			if suppress_judging:
				# The shot is still on the table; the online composer applies the
				# authoritative COMMIT when it arrives and chooses the next phase.
				judgement_pending.emit()
				return
			var ruling := MatchJudge.judge_and_apply(simulation,
				_shot, _outcome, _params, state, rack, rack_view, simulation.layout)
			judgement_made.emit(ruling)
			if ruling.game_over:
				_winner = ruling.winner
				flow.go_to("GameOver")
				match_finished.emit(_winner)
			elif ruling.ball_in_hand:
				# Hand ball-in-hand to the incoming player; the player may have
				# changed on a foul, so the turn owner must be updated too.
				flow.activate_to(state.player, "BallInHand")
			else:
				flow.activate(state.player)
		"BallInHand":
			if ball_in_hand_input != null: ball_in_hand_input.activate()


## A legal spot under the held pointer: show the cue there, but leave the
## phase and the gesture alone so the player can keep moving until the shot.
func preview_cue_placement(position: Vector3) -> void:
	if flow.get_phase() != "BallInHand" or not _cue_spot_is_legal(position):
		return
	_rack_spot_exact(position)
	BallRackView.place_cue(rack_view, position)


## The scripted placement entry: fold the chosen spot into the rack and resume
## the incoming player. A human stroke commits its own spot in take_shot.
func apply_cue_placement(position: Vector3, resume: bool = true) -> void:
	if flow.get_phase() != "BallInHand" or not _cue_spot_is_legal(position):
		return
	_rack_spot_exact(position)
	BallRackView.place_cue(rack_view, position)
	if ball_in_hand_input != null:
		ball_in_hand_input.deactivate()
	if resume: flow.activate(state.player)


## The cue triple the server would have after the same placement: core
## (x, -z, radius) with the radius the layout reports in f64, written
## straight into the core frame. The display-frame respot path quantizes the
## height to f32 and zeroes the rotation; either divergence from the server's
## (place.x, place.y, radius) respot breaks hash reconciliation on every
## ball-in-hand shot. See RackModel.respot_cue_core.
func _rack_spot_exact(position: Vector3) -> void:
	var radius := float(ball_in_hand_input.layout.ball_radius)
	RackModel.respot_cue_core(rack, position.x, -position.z, radius)


# place_at and the preview already check this, but re-check at the writing end
# so any other emitter cannot fold an illegal spot into the rack.
func _cue_spot_is_legal(position: Vector3) -> bool:
	return ball_in_hand_input != null and CuePlacement.is_legal(position,
			ball_in_hand_input.layout, rack, ball_in_hand_input.tolerance,
			bool(state.break_next))


func _on_path_finished(_path) -> void:
	if flow.get_phase() == "Rolling":
		flow.go_to("Judging")
