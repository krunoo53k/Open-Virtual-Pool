@tool
extends SceneTree

## Dev tool: regenerates resources/ui_theme.theme from the palette below.
## The Night Hall world: a dark billiard room at night. Darkness is the
## material; lamp ivory is the type; brass hairlines are the structure;
## every panel is a scorecard plate. State inks (brass = active, oxblood =
## foul, chalk blue = call) live in the scenes that stamp them.
## Run: godot --headless --path . --script tools/build_ui_theme.gd

const OUT := "res://resources/ui_theme.theme"
const PALETTE := {
	"night": "#0A0908", "lacquer": "#141110", "raised": "#1C1510", "walnut": "#2A1B10",
	"walnut_light": "#4A331D", "brass": "#C9A24B", "brass_dim": "#7A5A34", "lamp": "#E8D9B0",
	"muted": "#9A917F",
}


func _initialize() -> void:
	var c := {}
	for key in PALETTE.keys():
		c[key] = Color(String(PALETTE[key]))
	var theme := Theme.new()
	var regular: Font = load("res://assets/fonts/BarlowCondensed-Regular.ttf")
	var semibold: Font = load("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
	theme.default_font = regular
	theme.default_font_size = 20
	_standard(theme, c, regular, semibold)
	_variation(theme, "Title", semibold, 96, c["lamp"])
	_variation(theme, "Heading", semibold, 34, c["brass"])
	_variation(theme, "Caption", regular, 17, c["muted"])
	_variation(theme, "Status", semibold, 26, c["lamp"])
	_variation(theme, "GroupTag", semibold, 20, c["lamp"])
	theme.set_stylebox("panel", "PanelContainer", _panel(c))
	theme.set_stylebox("panel", "ItemList", _panel(c))
	theme.set_stylebox("normal", "LineEdit", _field(c))
	theme.set_stylebox("focus", "LineEdit", _field(c, c["brass"]))
	theme.set_color("font_color", "LineEdit", c["lamp"])
	theme.set_color("font_placeholder_color", "LineEdit", c["muted"])
	theme.set_color("caret_color", "LineEdit", c["brass"])
	theme.set_color("selection_color", "LineEdit", Color(c["brass"].r, c["brass"].g, c["brass"].b, 0.35))
	theme.set_color("font_color", "ItemList", c["lamp"])
	theme.set_color("font_hover_color", "ItemList", c["brass"])
	theme.set_color("font_selected_color", "ItemList", c["brass"])
	theme.set_stylebox("panel", "PopupMenu", _panel(c))
	theme.set_color("font_color", "PopupMenu", c["lamp"])
	theme.set_color("font_hover_color", "PopupMenu", c["brass"])
	var err := ResourceSaver.save(theme, OUT)
	if err != OK:
		push_error("build_ui_theme: save failed (%d)" % err)
		quit(1)
		return
	print("build_ui_theme: wrote %s" % OUT)
	quit(0)


func _standard(theme: Theme, c: Dictionary, regular: Font, semibold: Font) -> void:
	theme.set_font("font", "Button", semibold)
	theme.set_font_size("font_size", "Button", 26)
	theme.set_color("font_color", "Button", c["lamp"])
	theme.set_color("font_hover_color", "Button", c["brass"])
	theme.set_color("font_pressed_color", "Button", c["night"])
	theme.set_color("font_disabled_color", "Button", c["muted"])
	_chips(theme, "Button", c)
	theme.set_stylebox("disabled", "Button", _chip(c["lacquer"], c["walnut_light"]))
	theme.set_font("font", "Label", regular)
	theme.set_font_size("font_size", "Label", 20)
	theme.set_color("font_color", "Label", c["lamp"])
	theme.set_font("font", "OptionButton", semibold)
	theme.set_font_size("font_size", "OptionButton", 22)
	theme.set_color("font_color", "OptionButton", c["lamp"])
	theme.set_color("font_hover_color", "OptionButton", c["brass"])
	theme.set_color("font_pressed_color", "OptionButton", c["night"])
	_chips(theme, "OptionButton", c)


func _chips(theme: Theme, kind: String, c: Dictionary) -> void:
	theme.set_stylebox("normal", kind, _chip(c["raised"], c["brass_dim"]))
	theme.set_stylebox("hover", kind, _chip(c["walnut"], c["brass"]))
	theme.set_stylebox("pressed", kind, _chip(c["brass"], c["brass"]))
	theme.set_stylebox("focus", kind, _chip(c["walnut"], c["brass"], 2))


func _variation(theme: Theme, name: String, font: Font, size: int, color: Color) -> void:
	theme.set_type_variation(name, "Label")
	theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)


## A rail-wood chip: dark lacquer fill, one brass hairline, small radius.
func _chip(bg: Color, border: Color, width: int = 1) -> StyleBoxFlat:
	var sb := _box(bg, border, width, 3, 10)
	sb.content_margin_left = 20.0
	sb.content_margin_right = 20.0
	return sb


## A text field: the night ground itself, ringed by one brass hairline.
func _field(c: Dictionary, border: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := _box(c["night"], border if border.a > 0 else c["brass_dim"], 1, 3, 8)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	return sb


## A scorecard plate: lacquer, brass hairline, soft offset shadow for depth.
func _panel(c: Dictionary) -> StyleBoxFlat:
	var sb := _box(Color(c["lacquer"].r, c["lacquer"].g, c["lacquer"].b, 0.96), c["brass_dim"], 1, 6, 18)
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 5)
	return sb


func _box(bg: Color, border: Color, width: int, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_border_width_all(width)
	sb.border_color = border
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb