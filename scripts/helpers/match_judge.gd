class_name MatchJudge
extends RefCounted

## The ruling half of one shot: ask the engine's shared Rust judge, fold the
## Judgement into the composer's state and rack, and hand it back. The engine
## decides; nothing here simulates, samples a path or stores a global.
## MatchFlow owns the phase transitions that follow, so the composer can see
## the Judgement.

static func judge_and_apply(simulation: PoolSimulation, shot: PoolShot,
		outcome: ShotOutcome, params: ShotParams, state: MatchState,
		rack: RackState, rack_view: BallRack, layout: TableLayout) -> Judgement:
	var ruling := simulation.judge(shot, outcome, params, rack, state)
	var removed := outcome.pocketed.duplicate()
	removed.append_array(outcome.off_table)
	RulingApply.apply(state, ruling, removed)
	if ruling.re_rack:
		# a re-rack starts from the rack's seeded layout, not the shot's final frame
		RackModel.rerack(rack_view, rack)
	else:
		RackModel.after_shot(shot, removed, rack, layout)
	BallRackView.apply_state(rack_view, rack)
	return ruling
