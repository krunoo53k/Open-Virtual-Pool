extends Node
# lint-ignore-file: cli-in-game-script (dev-only capture harness, never in the game)
## Dev-only capture for the green hall: boots the real match scene and grabs
## the viewport at chosen camera angles. Run windowed on X11:
##
##   godot --path . --display-driver x11 --rendering-driver vulkan --windowed \
##     --resolution 1920x1080 res://tools/hall_capture.tscn -- \
##     --out=/abs/hall_table.png --cam=table
##
## cam=table  the match's own overview eye (default)
## cam=low    a low shot across the cloth toward the bar wall
## cam=wall   straight-on at the back bar / banners
## cam=bar    from the bar end looking back over the table
## cam=banner close head-on at one script banner
## cam=cue    the match's own cue-stick eye, right behind the cue ball

const MATCH := "res://scenes/match/match.tscn"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := _arg(args, "out", "user://hall_capture.png")
	var cam := _arg(args, "cam", "table")
	var match_root := (load(MATCH) as PackedScene).instantiate()
	add_child(match_root)
	if _arg(args, "nohud", "") == "1":
		var hud := match_root.get_node_or_null("Hud")
		if hud != null:
			hud.visible = false
	# let the match finish wiring; its CameraRig re-arms TableCamera.current
	for i in range(60):
		await get_tree().process_frame
	var mine := _place_camera(cam)
	if mine != null:
		# force OUR eye: the rig may keep re-taking current, so re-assert it
		# every frame right up to the grab (rendering is slow with the hall,
		# so give it enough frames to actually draw).
		var others: Array[Camera3D] = []
		for c in get_tree().root.find_children("*", "Camera3D", true, false):
			if c is Camera3D and c != mine:
				others.append(c)
		for i in range(8):
			for c in others:
				c.current = false
			mine.current = true
			await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	var err := image.save_png(out)
	if err != OK:
		push_error("hall-capture: save failed (%d)" % err)
		get_tree().quit(1)
		return
	print("hall-capture: %s -> %s" % [cam, out])
	get_tree().quit(0)


func _place_camera(cam: String) -> Camera3D:
	var c := Camera3D.new()
	c.fov = 54.0
	add_child(c)
	match cam:
		"low":
			c.position = Vector3(1.27, 0.52, -2.45)
			c.look_at_from_position(c.position, Vector3(1.27, 0.10, 0.9), Vector3.UP)
		"wall":
			c.position = Vector3(1.27, 1.70, -1.00)
			c.look_at_from_position(c.position, Vector3(1.27, 1.55, 3.30), Vector3.UP)
		"banner":
			c.fov = 40.0
			c.position = Vector3(0.30, 2.05, 1.40)
			c.look_at_from_position(c.position, Vector3(0.30, 2.05, 3.24), Vector3.UP)
		"bar":
			c.fov = 62.0
			c.position = Vector3(1.27, 1.30, 1.60)
			c.look_at_from_position(c.position, Vector3(1.27, 0.10, -0.70), Vector3.UP)
		"cue":
			# same pose as CameraRig.follow_aim for the live aim state
			var aim_view := get_node("Match/AimView") as AimView
			var cue_pos: Vector3 = aim_view.get_cue_position()
			var state: AimViewState = aim_view.get_state()
			var aim := deg_to_rad(state.level_aim_deg if state != null else 0.0)
			var flat := Vector3(cos(aim), 0.0, -sin(aim))
			c.position = cue_pos - flat * 0.9 + Vector3(0.0, 0.38, 0.0)
			c.look_at(cue_pos, Vector3.UP)
		_:
			c.queue_free()  # keep the match's own table eye
			return null
	c.current = true
	return c


func _arg(args: PackedStringArray, key: String, fallback: String) -> String:
	for arg in args:
		if arg.begins_with("--%s=" % key):
			return String(arg.split("=")[1])
	return fallback