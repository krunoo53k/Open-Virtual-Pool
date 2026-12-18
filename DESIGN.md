---
name: Open Virtual Pool
description: Desktop 8-ball pool on the Virtual Pool core — "The Night Hall" UI, a dark billiard room whose edge-anchored scorecard interface never covers the lit table.
world: "the-night-hall"
colors:
  night: "#0A0908"
  lacquer: "#141110"
  raised: "#1C1510"
  walnut: "#2A1B10"
  walnut-light: "#4A331D"
  brass: "#C9A24B"
  brass-dim: "#7A5A34"
  lamp: "#E8D9B0"
  muted: "#9A917F"
  felt: "#2E5C43"
  oxblood: "#8C2F22"
  oxblood-deep: "#5C1F16"
  chalk-blue: "#8FB4D4"
  wait-red: "#CE6047"
typography:
  title:
    fontFamily: "Barlow Condensed"
    fontWeight: 600
    fontSize: "96px"
  heading:
    fontFamily: "Barlow Condensed"
    fontWeight: 600
    fontSize: "34px"
  status:
    fontFamily: "Barlow Condensed"
    fontWeight: 600
    fontSize: "26px"
  group-tag:
    fontFamily: "Barlow Condensed"
    fontWeight: 600
    fontSize: "20px"
  body:
    fontFamily: "Barlow Condensed"
    fontWeight: 400
    fontSize: "20px"
  caption:
    fontFamily: "Barlow Condensed"
    fontWeight: 400
    fontSize: "17px"
rounded:
  chip: "3px"
  plate: "6px"
  avatar: "23px"
spacing:
  xs: "4px"
  sm: "6px"
  md: "10px"
  lg: "12px"
  xl: "18px"
  hud-inset: "28px"
components:
  button-chip:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.lamp}"
    typography: "{typography.status}"
    rounded: "{rounded.chip}"
    padding: "10px 20px"
  button-chip-hover:
    backgroundColor: "{colors.walnut}"
    textColor: "{colors.brass}"
  button-chip-pressed:
    backgroundColor: "{colors.brass}"
    textColor: "{colors.night}"
  button-chip-disabled:
    backgroundColor: "{colors.lacquer}"
    textColor: "{colors.muted}"
  text-field:
    backgroundColor: "{colors.night}"
    textColor: "{colors.lamp}"
    rounded: "{rounded.chip}"
    padding: "8px 12px"
  scorecard-plate:
    backgroundColor: "{colors.lacquer}"
    rounded: "{rounded.plate}"
    padding: "18px"
  foul-stamp:
    backgroundColor: "{colors.oxblood}"
    textColor: "{colors.lamp}"
    rounded: "{rounded.chip}"
    padding: "10px 14px"
---

# Design System: Open Virtual Pool

## Overview

**Creative North Star: "The Night Hall"**

The game is the lit table in a dark room; the UI is the room's shadow, not a layer on top of the table. Darkness is the material: a near-black lacquer ground (#0A0908), lamp-ivory type (#E8D9B0) as if lit by the hanging lamps, walnut chips ringed by brass hairlines. Every panel is a scorecard kept at the room's edge — the HUD is a printed match sheet, a foul stamps oxblood across the top, the winner's plate is brass on lacquer. The player believes the table is the truth, and the UI never argues with it.

The world refuses the category default — felt-green plus gold panels floating on black — and refuses the generic dark game menu. It stays recognizable with the content removed: dark room, brass hairline, lamp glow.

One binding constraint shapes every screen: the play field stays clean. UI is edge-anchored and never covers the table; menus float in the lamp light on the night backdrop with no panel behind them. Motion: the build ships none — state changes are instant ink swaps, and the boot splash hard-hides after 1.2s.

**Key Characteristics:**
- Darkness is the material; light is spent only where the game is.
- Edge-anchored scorecard UI; the table is never covered.
- Structure by brass hairlines and scale contrast alone — zero ornament.
- Sparse semantic state inks: brass = active, oxblood = foul, chalk blue = call, wait red = waiting.
- One typeface (Barlow Condensed, OFL), hierarchy by size alone.

## Colors

A nine-color night palette, authored once in `tools/build_ui_theme.gd` (the single source of the hexes; running it regenerates `resources/ui_theme.theme`), plus semantic state inks stamped by the scenes that use them.

### Ground
- **Night** (#0A0908): the room's base ground — backdrop shader base, text-field fill, pressed-button text.
- **Lacquer** (#141110): scorecard-plate fill (at 96% alpha), disabled-chip fill.
- **Raised** (#1C1510): resting chip fill — buttons at rest sit one tonal step above the room.
- **Walnut** (#2A1B10): rail wood — hover chip fill, title-screen bottom rail, player-card avatar box.
- **Walnut Light** (#4A331D): disabled-chip border; the only border color that is not brass.

### Light & Structure
- **Lamp** (#E8D9B0): all primary type, the bulb glow, and the backdrop shader's lamp pools.
- **Muted** (#9A917F): secondary type (Caption), placeholders, idle ink, unselected pocket ink, empty-seat ink.
- **Brass** (#C9A24B): active ink, hover borders, pressed fill, caret, selection, focus ring, ready badge, local-player card border.
- **Brass Dim** (#7A5A34): resting hairline borders, the title divider, the lamp cord.

### The Table's Own
- **Felt** (#2E5C43): the table's color, used only where the table's world touches the UI — the lamp shade and the 3px rail felt strip. Never a panel, chip, or plate fill.

### State Inks
- **Oxblood** (#8C2F22) / **Oxblood Deep** (#5C1F16): foul-stamp fill and hairline (`scenes/hud/foul_banner/foul_banner.tscn`).
- **Chalk Blue** (#8FB4D4): selected pocket in the called-pocket picker (`scenes/hud/called_pocket_picker/called_pocket_picker.gd`). The direction contract's #5B84A8 never shipped; the build's ink wins.
- **Wait Red** (#CE6047): waiting badge in the room roster (`scenes/online/room/player_card.gd`).

### Named Rules

**The Felt Rule.** Felt green (#2E5C43) belongs to the table; it appears only on the lamp shade and the rail strip, never on a panel, chip, or plate.

**The One Ink Rule.** One ink per state on one ground, and the active one burns brightest: brass for active, muted for idle. Never two competing inks on one row.

**The Hairline Rule.** Structure is drawn with 1px brass hairlines and tonal steps, never with ornament, extra fills, or heavy borders.

## Typography

**Family:** Barlow Condensed (vendored OFL: `assets/fonts/BarlowCondensed-Regular.ttf`, `assets/fonts/BarlowCondensed-SemiBold.ttf`) — the only family. Regular carries body and captions; SemiBold carries titles, buttons, and state type. Hierarchy is scale-only: size contrast does all the work.

### Hierarchy

Type variations are authored in `tools/build_ui_theme.gd` and applied through `theme_type_variation`:
- **Title** (SemiBold, 96px, lamp): the game title and the boot splash only.
- **Heading** (SemiBold, 34px, brass): screen headings; the result banner overrides it to 46px for the winner line — the only size override in the build.
- **Status** (SemiBold, 26px, lamp): live match state — turn line, room status, foul reason; also the Button font size.
- **GroupTag** (SemiBold, 20px, lamp): group tags (solids/stripes/open) and seat initials.
- **Body** (Regular, 20px, lamp): the default Label size.
- **Caption** (Regular, 17px, muted): secondary lines — mode line, hints, version stamp, tracker legends.

The direction contract asked for "one display size, one label size, nothing between"; the shipped build carries five steps (96/34/26/20/17). The build wins — the scale is fixed; do not add steps between them. OptionButton is the one widget-level exception: it ships at 22px SemiBold in `tools/build_ui_theme.gd`, outside the variation scale.

## Layout

Reference viewport 1920x1080, `canvas_items` stretch, `keep` aspect; every screen must work at 1366x768, 1920x1080, and 2560x1440 without clipping (pinned headlessly by `ui_layout_test`).

- **Match HUD** (`scenes/hud/hud.tscn`): edge-anchored only — turn status top-left (28, 24), ball tracker bottom-left, foul banner top-center, called-pocket picker bottom-center, version stamp bottom-right. Nothing in the HUD may grow toward the table center.
- **Menus** (title, options, lobby, room): a centered column on the night backdrop. The title column has no panel behind it: Title, Caption mode line, a 480x1 brass hairline (brass dim at 85% alpha), then four 420px-wide chips at 18px separation. The lobby is a fixed 680px-wide centered scorecard plate; the room plate centers and wraps its roster.
- **Bottom rail** (title screen): a 26px walnut strip with a 3px felt top line, flush to the bottom edge.
- **Spacing rhythm** (observed): 4px within ball rows, 6px between turn-status rows, 10px between lobby rows, 12px between card rows, 18px menu separation and plate margins, 28px HUD edge insets.

## Elevation & Depth

A flat world with tonal layering: night < lacquer < raised < walnut read as depth by lightness alone. The one shadow vocabulary is a soft downward offset shadow, authored per component:

- **Plate shadow:** `0 5px 14px rgba(0,0,0,0.55)` — scorecard plates (`_panel` in `tools/build_ui_theme.gd`).
- **Stamp shadow:** `0 4px 10px rgba(0,0,0,0.5)` — foul stamp and player cards.

The only light in the world comes from the backdrop shader (`scenes/ui/night_backdrop/night_backdrop.gdshader`): three lamp pools at 13% lamp color, a wider title pool at 8.5%, and a 38% vignette toward the corners. Pools stay round at 16:9 via aspect-corrected UVs. No glows on UI elements, no ambient shadows.

## Shapes

- **Corner radii are small and fixed:** 3px for chips, text fields, and stamps; 6px for scorecard plates and lamp shades; a 23px radius makes the 46px player-card avatar circular.
- **Borders are 1px hairlines** in brass or brass dim; focus is the only 2px ring (walnut ground, brass ring).
- **Zero ornament:** no icons, no glyphs, no decorative shapes. The hanging lamp and the rail strip are the only representational forms, and both are literal billiard-hall furniture.

## Components

- **Button chip** (theme; all Buttons and OptionButtons): a rail-wood chip — raised fill with a brass dim hairline at rest; walnut fill with a brass hairline on hover; brass fill with night text when pressed; 2px brass focus ring on walnut; lacquer fill, walnut-light border, muted text when disabled. States are printed marks, not effects.
- **Text field** (theme LineEdit): the night ground itself ringed by one brass dim hairline (brass when focused); lamp text, muted placeholder, brass caret, brass-at-35% selection.
- **Scorecard plate** (theme PanelContainer / ItemList / PopupMenu): lacquer at 96%, brass dim hairline, 6px radius, 18px content margin, plate shadow. ItemList rows take lamp text with brass on hover and selection.
- **Foul stamp** (`scenes/hud/foul_banner/`): oxblood at 97% with an oxblood-deep hairline, 3px radius; lamp "FOUL" in Heading plus a Status reason. It stamps across the top edge, never over the table.
- **Turn status plate** (`scenes/hud/turn_status/`): a Status turn line plus Caption player names and GroupTag group labels; the shooting player's name and group burn brass, the other goes muted.
- **Called-pocket picker** (`scenes/hud/called_pocket_picker/`): six pocket labels in fixed cells; the selected pocket is chalk blue (#8FB4D4), unselected are muted (#9A917F) — one ink per pocket.
- **Ball tracker** (`scenes/hud/ball_tracker/`): the real 16 ball textures in SOLIDS/STRIPES rows; a potted ball dims via modulate (0.32, 0.29, 0.25, 0.55). State is a mark on the ball itself, never a badge.
- **Player card** (`scenes/online/room/player_card.tscn`): lacquer at 96% with a brass dim hairline for a normal seat; raised at 98% with a brass border for the local player; circular walnut avatar with a brass dim ring; badge ink brass (ready), wait red (waiting), muted (empty seat).
- **Hanging lamp** (`scenes/ui/lamp/lamp.tscn`): brass dim cord at 55%, felt shade, lamp bulb at 75%; three lamps hang in a row above the title at 208px separation.
- **Night backdrop** (`scenes/ui/night_backdrop/`): the shared dark-room shader behind title, lobby, room, and boot splash.
- **Result backdrop** (`scenes/hud/hud.tscn`): a full-screen dim rgba(0.02, 0.02, 0.018, 0.66) behind the winner plate — the room's lights drop; nothing else changes.
- **Version stamp** (`scenes/version_stamp/`): Caption, bottom-right corner, always present.

## Do's and Don'ts

### Do:
- **Do** anchor every HUD element to a screen edge and keep the table clear — the user's binding constraint.
- **Do** author palette changes in `tools/build_ui_theme.gd` and regenerate `resources/ui_theme.theme`; scene inks live in the scene that stamps them.
- **Do** draw structure with 1px brass hairlines and tonal steps.
- **Do** build hierarchy with the established type scale (96/34/26/20/17) and scale contrast alone.
- **Do** keep one ink per state on one ground, active burning brightest (brass over muted).
- **Do** express state as a mark in a fixed cell — a dimmed ball, a colored badge, an inked name.
- **Do** vendor OFL-licensed fonts only (current: Barlow Condensed).

### Don't:
- **Don't** put any UI over the felt — no panel, banner, or chip may cover the table during play.
- **Don't** use gradient text or gradient fills on type; lamp light comes from the backdrop shader's pools, never from text.
- **Don't** use kicker eyebrows or over-labels above headings; hierarchy is scale-only.
- **Don't** add ornament, icons, or decorative shapes; the lamp and the rail strip are the only representational forms.
- **Don't** use felt green (#2E5C43) on panels, chips, or plates.
- **Don't** invent type steps between the established sizes, and don't introduce colors outside the palette and the state inks.
- **Don't** add shadows beyond the plate/stamp vocabulary.