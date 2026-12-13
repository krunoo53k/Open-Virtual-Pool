class_name HudWiring
extends Node

## One job: route data and intents between the match composer and the Hud.
## The Hud stays a pure view; this node owns pause actions and forwards the
## pocket call. The engine judge decides rulings inside the match flow;
## phase transitions live there too.

signal pocket_called(index: int)
signal pause_changed(open: bool)

const MENU_SCENE := "res://scenes/main_menu/main_menu.tscn"

## Online seam: leaving an online match is a forfeit, so the composer sends
## LEAVE before the menu transition. Hotseat leaves this empty.
var online_leave_sink: Callable = Callable()

var _hud: Hud
var _state: MatchState

func wire(hud_view: Hud, state: MatchState) -> void:
	_hud = hud_view
	_state = state
	_hud.pocket_called.connect(_on_pocket)
	_hud.resume_requested.connect(_on_pause_intent.bind("resume"))
	_hud.restart_requested.connect(_on_pause_intent.bind("restart"))
	_hud.menu_requested.connect(_on_pause_intent.bind("menu"))
	$CancelInput.cancel_requested.connect(_on_pause_intent.bind("toggle"))
	_hud.show_state(_state)


func on_judgement(ruling: Judgement) -> void:
	# The engine judge has no announcement signals; drive the foul banner from
	# the Judgement itself. This also makes online COMMIT rulings show fouls.
	_hud.on_foul_committed(ruling.foul_reason)
	_hud.show_judgement(ruling)
	_hud.show_state(_state)


func _on_pocket(index: int) -> void:
	pocket_called.emit(index)


func _on_pause_intent(intent: String) -> void:
	if intent == "toggle":
		_hud.toggle_pause()
		get_tree().paused = _hud.is_pause_open()
		pause_changed.emit(_hud.is_pause_open())
		return
	get_tree().paused = false
	pause_changed.emit(false)
	if intent == "resume":
		_hud.toggle_pause()
	elif intent == "restart":
		get_tree().reload_current_scene()
	elif intent == "menu":
		if online_leave_sink.is_valid():
			# The online composer sends LEAVE (a forfeit) and routes the menu.
			online_leave_sink.call()
			return
		if ResourceLoader.exists(MENU_SCENE):
			get_tree().change_scene_to_file(MENU_SCENE)
