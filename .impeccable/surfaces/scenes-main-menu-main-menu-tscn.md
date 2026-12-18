---
version: 1
slug: "scenes-main-menu-main-menu-tscn"
primary_target: "scenes/main_menu/main_menu.tscn"
related_targets: ["scenes/hud/hud.tscn","scenes/main_menu/options_panel/options_panel.tscn","scenes/online/lobby/lobby.tscn","scenes/online/room/room.tscn"]
---

# Surface brief — Open Virtual Pool UI (all screens)

Mode: operate. Audience: desktop pool players (hotseat + online). Job: get
into a match and read match truth at a glance. Hard constraint from the user:
the play field stays clean — UI is edge-anchored and never covers the table.

## Direction contract

THESIS: The game is the lit table in a dark room; the UI is the room's shadow,
not a layer on top of the table. It refuses the category default of felt-green
plus gold panels floating on black — here darkness is the material, light is
spent only where the game is, and every panel is a scorecard kept at the
room's edge.

OWN-WORLD: Near-black lacquer ground (#0A0908), lamp-ivory type (#E8D9B0),
walnut chips (#1C1510) with brass hairlines (#7A5A34 / #C9A24B), felt green
(#2E5C43) for the table's own color, oxblood (#8C2F22) for fouls, chalk blue
(#5B84A8) for calls and aim info. Type is vendored Barlow Condensed with a
scale-only hierarchy: one display size, one label size, nothing between.
Recognizable with content removed: dark room, brass hairline, lamp glow.

STORY: The player sits down in a night billiard hall. The menu floats in the
lamp light; the buttons are rail-wood chips; the HUD is a printed scorecard
kept at the room's edge; a foul stamps oxblood across the top; the winner's
plate is brass on lacquer. The player believes the table is the truth and the
UI never argues with it.

FIRST VIEWPORT: Title screen at 1920x1080 — three green lamp shades in a pool
of warm light at the top, "OPEN VIRTUAL POOL" in 96px lamp ivory centered
below them, a small-caps mode line, a brass hairline, four walnut chips with
brass hairlines (Play / Online / Options / Quit), and a walnut-and-felt rail
strip at the bottom edge. No panel behind the title.

FORM: The Night Hall — the IMPECCABLE'S PICK card, which topped my grounded
list of seven billiard-world directions (rank 1 of 7), seed:62b47bacd5f0100a.

FINISH: "unreviewed and undocumented is unfinished; this build ends with the
finish review, the verdict, DESIGN.md, and every shipping raster carrying its
provenance".

## System disciplines carried from the rolled hand (raised lines)

- Changed rows stay lit until noticed (lobby room list, room roster).
- One ink per state on one ground; the active one burns brightest.
- Structure by hairline rules and scale alone — zero ornament.
- State is a mark in a fixed cell — filled holds, hollow does not.
- Button states as printed marks: hairline at rest, filled pressed, dimmed
  when disabled.
- Hierarchy by scale contrast alone.
