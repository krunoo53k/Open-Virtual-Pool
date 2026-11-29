class_name RulingPreview
extends RefCounted

## Display-only ruling preview while the local prediction plays. It never
## mutates the live MatchState and never decides the match: COMMIT always wins.
## The engine's shared Rust judge runs in-process, so this works offline.

static func preview_from_shot(simulation: PoolSimulation, shot: PoolShot,
		params_wire: Dictionary, rack: RackState, state: MatchState) -> Judgement:
	var params := ProtocolCodec.dict_to_params(params_wire)
	var outcome := simulation.outcome_of(shot)
	# `judge` is pure with respect to the state handed to it; the caller passes
	# duplicates so the live match is untouched.
	return simulation.judge(shot, outcome, params, rack, state)
