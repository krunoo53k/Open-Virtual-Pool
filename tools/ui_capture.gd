# lint-ignore-file: cli-in-game-script,add-child-heavy (dev-only screenshot harness, never in the game)
extends Node

## Dev-only screenshot harness. Run on X11 at a fixed window size:
## godot --path . --display-driver x11 --rendering-driver vulkan --windowed \
##   --resolution 1920x1080 res://tools/ui_capture.tscn -- --screen=title --out=/abs/title.png

const MENU := "res://scenes/main_menu/main_menu.tscn"
const HUD := "res://scenes/hud/hud.tscn"
const LOBBY := "res://scenes/online/lobby/lobby.tscn"
const ROOM := "res://scenes/online/room/room.tscn"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var screen := _arg(args, "screen", "title")
	var out := _arg(args, "out", "user://capture.png")
	if not args.has("--fullscreen") and DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	if screen == "lobby" or screen == "room":
		_build_online(screen)
	else:
		_build_offline(screen)
	for i in range(8):
		await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	var target := DisplayServer.window_get_size()
	if image.get_size() != target:
		image.resize(target.x, target.y, Image.INTERPOLATE_LANCZOS)
	var err := image.save_png(out)
	if err != OK:
		push_error("ui-capture: save failed (%d)" % err)
		get_tree().quit(1)
		return
	print("ui-capture: %s %s -> %s" % [screen, target, out])
	get_tree().quit(0)


func _build_online(screen: String) -> void:
	var session := NetworkSession.new()
	add_child(session)
	if screen == "lobby":
		add_child((load(LOBBY) as PackedScene).instantiate())
		return
	OnlineHandoff.set_handoff(session, 0, "RGG-42", "Ana", true)
	add_child((load(ROOM) as PackedScene).instantiate())


func _build_offline(screen: String) -> void:
	var menu := (load(MENU) as PackedScene).instantiate()
	add_child(menu)
	var splash := menu.get_node_or_null("BootSplash") as BootSplash
	if splash != null:
		splash.hide_splash()
	if screen == "options":
		menu.show_options()
		return
	if screen == "title":
		return
	menu.hide()
	var felt := $FeltBackdrop as ColorRect
	felt.show()
	felt.position = Vector2.ZERO
	felt.size = get_viewport().get_visible_rect().size
	var hud := (load(HUD) as PackedScene).instantiate()
	add_child(hud)
	match screen:
		"pause":
			hud.show_state(_state())
			hud.toggle_pause()
		"result":
			hud.show_state(_state())
			var ruling := Judgement.new()
			ruling.game_over = true
			ruling.winner = 1
			hud.show_judgement(ruling)
		"call":
			hud.show_state(_call_state())
		_:
			hud.show_state(_state())


func _state() -> MatchState:
	var state := MatchState.new()
	state.player = 2
	state.solids_player = 1
	state.remaining = PackedInt32Array([1, 4, 6, 8, 9, 13, 15])
	return state


## Shooter on the 8: P1 owns solids, every solid is potted and P2's stripes
## 9 and 12 are still out — the real state the call picker appears in.
func _call_state() -> MatchState:
	var state := MatchState.new()
	state.player = 1
	state.solids_player = 1
	state.remaining = PackedInt32Array([8, 9, 12])
	return state


func _arg(args: PackedStringArray, key: String, fallback: String) -> String:
	for arg in args:
		if arg.begins_with("--%s=" % key):
			return String(arg.split("=")[1])
	return fallback