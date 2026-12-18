# lint-ignore-file: cli-in-game-script (dev-only layout harness, never in the game)
extends Node

## Headless layout acceptance: run once per resolution with
## godot --headless --path . res://tools/ui_layout_test.tscn -- --width=1366 --height=768
## It checks the real menu and HUD for clipping and off-screen controls,
## then checks the custom theme and the potted-ball indicator.

const MENU := "res://scenes/main_menu/main_menu.tscn"
const HUD := "res://scenes/hud/hud.tscn"
const ROOM := "res://scenes/online/room/room.tscn"
const VIEW := Vector2(1920, 1080)

var _fails := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var wanted := Vector2i(_arg(args, "width", 1920), _arg(args, "height", 1080))
	DisplayServer.window_set_size(wanted)
	await get_tree().process_frame
	if DisplayServer.get_name() != "headless" and DisplayServer.window_get_size() != wanted:
		_fail("window size %s != %s" % [DisplayServer.window_get_size(), wanted])
	var logical := get_viewport().get_visible_rect().size
	if logical != VIEW:
		_fail("logical viewport %s != %s" % [logical, VIEW])

	var menu := (load(MENU) as PackedScene).instantiate()
	add_child(menu)
	var hud := (load(HUD) as PackedScene).instantiate()
	add_child(hud)
	var state := MatchState.new()
	state.remaining = PackedInt32Array([1, 2, 4, 5, 8, 9, 10, 12, 14])
	hud.show_state(state)
	var win := Judgement.new()
	win.game_over = true
	win.winner = 1
	hud.show_judgement(win)
	await get_tree().process_frame
	await get_tree().process_frame

	for path in ["Backdrop", "TitleButtons/Frame", "TitleButtons/Frame/Menu",
		"TitleButtons/Frame/Menu/Title", "TitleButtons/Frame/Menu/PlayButton",
		"OptionsPanel/Panel", "BootSplash"]:
		_bounds(menu, path)
	_menu_wrapped_in_frame(menu)
	for path in ["TurnStatus", "BallTracker", "FoulBanner", "ResultBanner",
		"ResultBackdrop", "CalledPocketPicker", "PauseMenu"]:
		_bounds(hud, path)
	await _room_bounds()
	if hud.get_node_or_null("VersionStamp") == null:
		_fail("version stamp missing")
	_balls(hud, state)
	_fonts(menu)
	print("ui-layout %dx%d: %d failures" % [wanted.x, wanted.y, _fails])
	get_tree().quit(_fails)


func _arg(args: PackedStringArray, key: String, fallback: int) -> int:
	for arg in args:
		if arg.begins_with("--%s=" % key):
			return int(arg.split("=")[1])
	return fallback


func _bounds(host: Node, path: String) -> void:
	var control := host.get_node_or_null(path) as Control
	if control == null:
		_fail("missing control: " + path)
		return
	if not control.visible:
		return
	var rect := control.get_global_rect()
	if rect.position.x < -1 or rect.position.y < -1 or rect.end.x > VIEW.x + 1 or rect.end.y > VIEW.y + 1:
		_fail("off-screen: %s %s" % [path, rect])
	var minimum := control.get_combined_minimum_size()
	if control.size.x + 1 < minimum.x or control.size.y + 1 < minimum.y:
		_fail("clipped: %s size %s min %s" % [path, control.size, minimum])


## Regression: the menu outgrew its hand-sized frame when the Online button
## arrived, leaving Quit hanging outside the panel. The frame must wrap every
## control the menu holds, whatever the content asks for. Children are checked
## by iteration so a button nobody remembers to list is still covered.
func _menu_wrapped_in_frame(menu: Node) -> void:
	var frame := menu.get_node_or_null("TitleButtons/Frame") as Control
	if frame == null:
		_fail("title frame missing")
		return
	var outer := frame.get_global_rect()
	var box := frame.get_node_or_null("Menu") as Control
	if box == null:
		_fail("menu missing under the frame")
		return
	for path in ["Menu/Title", "Menu/Subtitle", "Menu/PlayButton",
			"Menu/OnlineButton", "Menu/OptionsButton", "Menu/QuitButton"]:
		if frame.get_node_or_null(path) == null:
			_fail("menu control missing: " + path)
	for child in box.get_children():
		var inner := child as Control
		if inner == null or not inner.visible:
			continue
		var r := inner.get_global_rect()
		if r.position.x < outer.position.x - 1 or r.position.y < outer.position.y - 1 \
				or r.end.x > outer.end.x + 1 or r.end.y > outer.end.y + 1:
			_fail("menu escapes the frame: %s %s outside %s" % [child.name, r, outer])


## The pre-match room is a real screen now: pin its panel, cards and buttons
## for clipping at every resolution CI runs this harness at.
func _room_bounds() -> void:
	var session := NetworkSession.new()
	add_child(session)
	OnlineHandoff.set_handoff(session, 0, "RGG-42", "Ana", true)
	var room := (load(ROOM) as PackedScene).instantiate()
	add_child(room)
	await get_tree().process_frame
	await get_tree().process_frame
	for path in ["Panel", "Panel/Margin/VBox/RoomMeta", "Panel/Margin/VBox/Roster",
		"Panel/Margin/VBox/Roster/PlayerCard", "Panel/Margin/VBox/Actions/ReadyButton",
		"Panel/Margin/VBox/Actions/LeaveButton", "Panel/Margin/VBox/Status"]:
		_bounds(room, path)
	if room.get_node("Panel/Margin/VBox/Roster").get_child_count() != 2:
		_fail("room did not instantiate two player cards")


func _balls(hud: Node, state: MatchState) -> void:
	var tracker := hud.get_node_or_null("BallTracker") as BallTracker
	if tracker == null:
		_fail("ball tracker missing")
		return
	for n in range(1, 16):
		var want := not state.remaining.has(n)
		if tracker.is_potted(n) != want:
			_fail("ball %d potted state wrong" % n)
		var token := tracker.get_node_or_null(_row(n)) as BallToken
		if token == null or token.texture == null or token.size.x < 1:
			_fail("ball %d token not rendered" % n)


func _row(n: int) -> String:
	if n <= 7:
		return "Margin/VBox/SolidsRow/Ball%d" % n
	if n == 8:
		return "Margin/VBox/EightRow/Ball8"
	return "Margin/VBox/StripesRow/Ball%d" % n


func _fonts(menu: Node) -> void:
	var button := menu.get_node("TitleButtons/Frame/Menu/PlayButton") as Button
	var font: Font = button.get_theme_font("font")
	if not (font is FontFile) or not String(font.resource_path).ends_with("SemiBold.ttf"):
		_fail("custom button font not applied")
	var title := menu.get_node("TitleButtons/Frame/Menu/Title") as Label
	if title.get_theme_font_size("font_size") != 96:
		_fail("title font size not applied")


func _fail(message: String) -> void:
	_fails += 1
	printerr("ui-layout said no: ", message)
