class_name RackModel
extends RefCounted

## The composer's rack bookkeeping. A RackState stays index-aligned with the
## core's final frame: positions, numbers and rotations move together, and a
## potted or off-table ball leaves all three. The cue (number 0) is the one
## exception: a scratch respots it, so it stays in the rack. No scene here
## simulates anything.
##
## RackState stores flat CORE-frame triples; everything that comes from a view
## or from the core's Godot-frame read-back is converted at the write end with
## `RackState.core_triple`, never by copying Vector3s into the flat arrays.

static func after_shot(shot: PoolShot, removed: Array[int], rack: RackState,
		layout: TableLayout) -> void:
	var final: Dictionary = shot.get_final_state()
	var balls: Array = final["balls"]
	var spun = shot.sample_rotation(shot.get_duration())
	var numbers := PackedInt32Array()
	var positions: Array[float] = []
	var rotations: Array[float] = []
	for i in balls.size():
		var ball: Dictionary = balls[i]
		var number := int(ball["number"])
		if number != 0 and removed.has(number):
			continue
		numbers.append(number)
		if number == 0 and removed.has(0):
			# A scratched cue is respotted, never left where the core froze it:
			# a ball taken out of play off the table can stop in mid-air.
			positions.append_array(RackState.core_triple(head_spot(layout)))
			rotations.append_array(RackState.core_triple(Vector3.ZERO))
			continue
		var position: Vector3 = ball["position"]
		# A ball still resting on the cloth rests at exactly one radius.
		# The core's read-back is in Godot's frame, so convert into the rack's
		# core frame before storing.
		var resting := Vector3(position.x, layout.ball_radius, position.z)
		positions.append_array(RackState.core_triple(resting))
		rotations.append_array(RackState.core_triple(
			spun[i] if i < spun.size() else Vector3.ZERO))
	rack.numbers = numbers
	rack.positions = positions
	rack.rotations = rotations


static func rerack(view: BallRack, rack: RackState) -> void:
	# A re-rack ruling starts from the rack's own seeded layout, not from the
	# shot's final frame: handing that frame on leaves potted balls missing.
	view.rebuild()
	rack.numbers = view.get_numbers()
	rack.positions = RackState.flat_from_display(view.get_positions())
	rack.rotations = RackState.flat_from_display(view.get_orientations())


## The head spot in Godot's display frame (x along, y up, z across).
static func head_spot(layout: TableLayout) -> Vector3:
	return Vector3(layout.length * 0.25, layout.ball_radius, -layout.width * 0.5)


## Exact core-frame respot: the three f64 components go straight into the
## rack, with no Vector3 round trip. Online hash reconciliation needs the
## cue at exactly (place.x, place.y, radius) - the values the server respots
## at (server `shot.rs`), with the rotation untouched, exactly as the server
## leaves it. The display-frame path (`set_position` through `core_triple`)
## quantizes the cue height to f32 and zeroes the rotation, which diverges
## from the server by an ULP and breaks every ball-in-hand shot.
static func respot_cue_core(rack: RackState, x: float, y: float, z: float) -> void:
	var index := rack.numbers.find(0)
	if index < 0:
		return
	var k: int = index * 3
	if k < 0 or k + 2 >= rack.positions.size():
		return
	rack.positions[k] = x
	rack.positions[k + 1] = y
	rack.positions[k + 2] = z
