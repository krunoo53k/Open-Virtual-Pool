class_name TurnStatus
extends PanelContainer

## Display-only match status on a scorecard plate: whose turn it is, each
## player's group tag and how many object balls are still on the table. It
## reads the MatchState it is handed and never decides what any of those
## values should be. Brass is the active ink: the shooter burns brightest.

const ACTIVE_INK := Color("#C9A24B")
const IDLE_INK := Color("#9A917F")

func show_state(state: MatchState) -> void:
	$VBox/TurnLabel.text = "player %d to shoot" % state.player
	$VBox/Groups/P1Group.text = _tag(state, 1)
	$VBox/Groups/P2Group.text = _tag(state, 2)
	$VBox/RemainingLabel.text = "remaining: %d" % state.remaining.size()
	_ink_active(state)


func turn_text() -> String:
	return $VBox/TurnLabel.text


func group_text(player: int) -> String:
	return ($VBox/Groups/P1Group as Label).text if player == 1 else ($VBox/Groups/P2Group as Label).text


func remaining_text() -> String:
	return $VBox/RemainingLabel.text


func _tag(state: MatchState, player: int) -> String:
	if state.solids_player == 0:
		return "open"
	return "solids" if state.solids_player == player else "stripes"


func _ink_active(state: MatchState) -> void:
	for player in [1, 2]:
		var ink := ACTIVE_INK if state.player == player else IDLE_INK
		for suffix in ["Name", "Group"]:
			var label := $VBox/Groups.get_node("P%d%s" % [player, suffix]) as Label
			label.add_theme_color_override("font_color", ink)