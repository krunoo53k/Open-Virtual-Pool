class_name InputActions
extends RefCounted

# lint-ignore-file: use-input-map (the one place keys are bound to actions)

## Binds the game's actions once at startup, so headless runs and scenes built
## without the editor all have them. A binding that already exists is left
## alone, which makes calling this from more than one place safe.

const DEFAULTS := {
	"cue_draw": KEY_S,
	"cue_raise": KEY_B,
	"english_hold": KEY_E,
	"ball_in_hand": KEY_M,
	"fine_trim": KEY_F,
	"debug_toggle": KEY_D,
	"camera_toggle": KEY_C,
	"dump_shot_log": KEY_L,
	"cancel": KEY_ESCAPE,
}

static func register_defaults() -> void:
	for action in DEFAULTS:
		if InputMap.has_action(action):
			continue
		# the cheat-sheet shape: physical keys, so the action means the same
		# on any layout.
		InputMap.add_action(action)
		var key := InputEventKey.new()
		key.physical_keycode = DEFAULTS[action]
		# lint-ignore: use-input-map (this is the one binding table)
		InputMap.action_add_event(action, key)
	# Test aid: let xdotool drive a stroke with a held mouse button when
	# cursor capture is disabled (xdotool key events are unreliable under
	# XWayland/KWin for Godot windows). Only active when OVP_NO_CAPTURE=1.
	if OS.get_environment("OVP_NO_CAPTURE") == "1" and InputMap.has_action("cue_draw"):
		for button in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]:
			var exists := false
			for e in InputMap.action_get_events("cue_draw"):
				if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == button:
					exists = true
					break
			if not exists:
				var mb := InputEventMouseButton.new()
				mb.button_index = button
				InputMap.action_add_event("cue_draw", mb)
