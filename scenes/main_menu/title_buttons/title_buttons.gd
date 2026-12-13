class_name TitleButtons
extends Control

## The title screen's buttons. It emits what the player asked for without
## knowing which scene will answer it.

signal play_requested
signal online_requested
signal options_requested
signal quit_requested

## Extra halo pixels kept around the frame at every size.
const GLOW_PAD := 16.0


func _ready() -> void:
	$Frame/Menu/PlayButton.pressed.connect(_on_play_pressed)
	$Frame/Menu/OnlineButton.pressed.connect(_on_online_pressed)
	$Frame/Menu/OptionsButton.pressed.connect(_on_options_pressed)
	$Frame/Menu/QuitButton.pressed.connect(_on_quit_pressed)
	$Frame.resized.connect(_fit_glow)
	_fit_glow()


## The frame sizes itself to the menu, so the halo behind it follows along.
func _fit_glow() -> void:
	var frame_size: Vector2 = ($Frame as Control).size
	var half := (frame_size + Vector2(GLOW_PAD, GLOW_PAD)) / 2.0
	$Glow.offset_left = -half.x
	$Glow.offset_top = -half.y
	$Glow.offset_right = half.x
	$Glow.offset_bottom = half.y


func _on_play_pressed() -> void:
	play_requested.emit()


func _on_online_pressed() -> void:
	online_requested.emit()


func _on_options_pressed() -> void:
	options_requested.emit()


func _on_quit_pressed() -> void:
	quit_requested.emit()
