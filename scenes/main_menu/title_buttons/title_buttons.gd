class_name TitleButtons
extends Control

## The title screen's buttons. It emits what the player asked for without
## knowing which scene will answer it. The title itself floats in the lamp
## light of the night backdrop; there is no panel halo to fit anymore.

signal play_requested
signal online_requested
signal options_requested
signal quit_requested


func _ready() -> void:
	$Frame/Menu/PlayButton.pressed.connect(_on_play_pressed)
	$Frame/Menu/OnlineButton.pressed.connect(_on_online_pressed)
	$Frame/Menu/OptionsButton.pressed.connect(_on_options_pressed)
	$Frame/Menu/QuitButton.pressed.connect(_on_quit_pressed)


func _on_play_pressed() -> void:
	play_requested.emit()


func _on_online_pressed() -> void:
	online_requested.emit()


func _on_options_pressed() -> void:
	options_requested.emit()


func _on_quit_pressed() -> void:
	quit_requested.emit()