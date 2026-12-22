# Open Virtual Pool

A deterministic 8-ball pool game on the virtual pool physics core. The Rust
core in [`Virtual-Pool-Physics-Engine`](https://github.com/krunoo53k/Virtual-Pool-Physics-Engine)
is the only physics: one call resolves a shot into a path; Godot samples the
path and draws it. GDScript never simulates.

## Dev run

The game consumes the engine repo's `pool-godot` build. Nothing in this repo
holds a compiled library; `bin/*.so` is gitignored.

```sh
# from the sibling engine repo
cd ../Virtual-Pool-Physics-Engine
./godot-project/build-extension.sh release
cp godot-project/bin/libpool_godot.so ../Open-Virtual-Pool/bin/

# from this repo: boots the menu (the configured main scene)
godot --path . # (editor, 4.7)
```

Headless smoke of the bridge — loads the extension, fires the pinned shot and
checks the golden hash (`c399229b25faae5a`) — exits 0 when it agrees:

```sh
godot --headless --path . scenes/smoke.tscn
```

The `VersionStamp` scene prints and shows `PoolCore.get_model_version` (1.10)
on any running screen, so the loaded extension can be identified while playing.

## Self-play smoke

Drive one full eight-ball game with both seats controlled by the same scripted
policy through the public `take_shot` entry — real physics, rules, rack and turn
flow; only shot selection is scripted:

```sh
godot --headless --path . res://tools/self_play.tscn
```

It prints a shot-by-shot transcript and saves it to
`user://self_play_transcript.txt`. Exit 0 means the match reached a winner with
no harness failure.

## Run the menu

`scenes/main_menu/main_menu.tscn` is the configured main scene: plain
`godot --path .` shows a boot splash and then the title screen. It also stands
alone if you want to launch it explicitly:

```sh
godot --path . res://scenes/main_menu/main_menu.tscn
```

- **Play (hotseat 2P)** navigates to `res://scenes/match/match.tscn`. That
  scene arrives with the match-flow work; until it is present the menu prints
  a clear message and stays where it is instead of erroring.
- **Options** opens the display/input panel. *Display mode* picks windowed or
  fullscreen (a no-op in headless runs). The action → key rows rebind the
  InputMap actions declared in `scripts/helpers/input_actions.gd`; **Back**
  returns to the title.
- **Quit** exits with code 0.

Display mode and the key bindings are saved to `user://open_virtual_pool.cfg`
(`[display] fullscreen`, and `[input]` with one label per action). The file is
written on the first change and read again whenever the menu starts.

The two headless acceptance commands both exit 0 when the splash, buttons,
Play target, config round-trip and Quit path hold:

```sh
godot --headless --path . res://tools/main_menu_test.tscn
godot --headless --path . res://tools/menu_quit_test.tscn
```

## Controls

After a foul, hold **M** and move the mouse to place the cue ball. The scheme
depends on the eye: from the table camera the pointer ray lands on the cloth;
from the cue camera a fixed-rate, camera-relative drag replaces the ray (the
grazing angle made it far too sensitive). Releasing M stops the drag but does
not lock the spot: in the cue view the mouse then turns the aim and the camera
orbits around the ball. Press M again and rotation is locked while the ball is
moved. Pressing **S** locks the spot and starts the stroke, even if the stroke
is later cancelled. A scripted `place_at` still commits immediately, so AI and
netcode callers keep the old contract.

The mouse turns the shot line, **F** fine-trims the turn, **E** holds English,
**S** draws the cue and shoots when it comes home, **B** raises the butt,
**C** switches camera, **L** dumps the last shot and **Escape** pauses.

During a match the game grabs the cursor, so turning the aim keeps working
past the window edge instead of stopping at the border. The pointer is handed
back for the pause menu and the result screen. With the cursor grabbed, the
ball-in-hand drag follows a virtual pointer from the screen centre.

## Debug: last-shot log

During a match, press **L** to write the last resolved shot to
`user://last_shot.json`. Godot prints the full path to stdout (on Linux:
`~/.local/share/godot/app_userdata/Open Virtual Pool/last_shot.json`). Each
press overwrites the file with the most recent shot.

The snapshot is taken the moment the core resolves the stroke, before the rack
is folded forward to its final frame, so it holds the layout that actually
produced the bug. It is pretty-printed JSON with:

- `model_version` and `player` — which bridge and shooter were live;
- `params` — the exact stroke: speed, aim, elevation, tip offset, called pocket;
- `rack_before` — every ball's number, position and rotation before the shot;
- `shot` — the core's `hash` (the determinism pin) and path duration;
- `outcome` — phase, elapsed time, foul/miscue, pocketed and off-table balls, error;
- `events` — the core's events in order, in ball-number terms.

Paste that file when reporting a bugged shot: the params plus `rack_before`
replay the same core call, and the hash says whether it reproduced. Floats are
written at full precision so the hash is byte-exact. The bind is checked
headlessly with:

```sh
godot --headless --path . res://tools/shot_log_test.tscn
```

## UI theme and resolution checks

All `Control` nodes inherit `resources/ui_theme.theme` (set in `project.godot`):
a vendored Barlow Condensed OFL font (regular + semibold, licence in
`assets/fonts/OFL.txt`), a walnut/brass/felt palette, and `Title`, `Heading`,
`Status`, `Caption` and `GroupTag` label variations. Regenerate the theme with
`godot --headless --path . --script tools/build_ui_theme.gd`. The UI is authored
at a 1920×1080 reference viewport; `window/stretch/mode = "canvas_items"` with
`aspect = "keep"` scales it to any 16:9 window. The HUD's ball tracker shows all
fifteen object balls by group and dims the potted ones from `MatchState.remaining`.

`tools/ui_layout_test.tscn` checks the real menu and HUD for clipping,
off-screen controls, applied font and potted-ball state. Run it headless at the
reference size, or on X11 at each target resolution:

```sh
godot --headless --path . res://tools/ui_layout_test.tscn -- --width=1920 --height=1080
godot --path . --display-driver x11 --rendering-driver vulkan --windowed --resolution 1920x1080 \
  res://tools/ui_layout_test.tscn -- --width=1920 --height=1080
godot --path . --display-driver x11 --rendering-driver vulkan --windowed --resolution 1366x768 \
  res://tools/ui_layout_test.tscn -- --width=1366 --height=768
# 1440p is the native fullscreen size here:
godot --path . --display-driver x11 --rendering-driver vulkan --fullscreen \
  res://tools/ui_layout_test.tscn -- --width=2560 --height=1440
```

## Screenshots

`tools/ui_capture.tscn` renders four screens (title, options, match HUD, pause)
at three resolutions into `docs/screenshots/`. Use the Vulkan renderer — the
project is Forward+ and OpenGL frames come out blank. Run with an isolated
`XDG_DATA_HOME` so a saved `fullscreen=true` cannot override the requested
window size:

```sh
godot --path . --display-driver x11 --rendering-driver vulkan --windowed --resolution 1920x1080 \
  res://tools/ui_capture.tscn -- --screen=title --out=/abs/path/docs/screenshots/title_1080p.png
godot --path . --display-driver x11 --rendering-driver vulkan --fullscreen \
  res://tools/ui_capture.tscn -- --screen=match --fullscreen --out=/abs/path/docs/screenshots/match_1440p.png
```

<p align="center"><img src="docs/screenshots/title_1080p.png" alt="Title screen" width="640"></p>
<p align="center"><em>Title screen — Play, Options, Quit.</em></p>

<p align="center"><img src="docs/screenshots/options_1080p.png" alt="Options panel" width="640"></p>
<p align="center"><em>Options — display mode and the four rebindable actions.</em></p>

<p align="center"><img src="docs/screenshots/match_1080p.png" alt="Match HUD" width="640"></p>
<p align="center"><em>Match HUD — turn status and the ball tracker, with four balls potted.</em></p>

<p align="center"><img src="docs/screenshots/result_1080p.png" alt="Result banner" width="640"></p>
<p align="center"><em>Game over — centred result panel with a Back to main menu button.</em></p>

The result panel's button emits the same menu intent as the pause menu;
`tools/result_banner_test.tscn` pins its text, backdrop and intent headlessly.

## Art assets

The table cloth and slate (with the six pocket openings cut through), black
pocket throats with chamfered leather facings and swept chrome irons, a walnut
rail/frame with the long rails split at the side pockets, a machined chrome rail
wrap with mother-of-pearl sight diamonds, a recessed walnut cabinet with angled
tapered legs and chrome disc feet, a ball-return drawer with six balls, the ball
sphere and all 24 textures are generated in Blender from the same geometry
numbers `TableLayout` carries. The pocket openings are also cut through the
decorative apron so nothing shows through the throat.

The hole sizes come from the core's pocket state machine, not from a photograph:
the core marks a ball pocketed when its **centre** crosses the drop line, one
`shelf_depth` behind the mouth line (jaw tip to jaw tip), with the crossing
between the jaw tips. Corner holes are therefore centred on the drop point
(`mouth_centre + centreline * 44.45 mm`) with radius equal to the shelf depth:
their near edge is exactly the mouth line and their centre exactly the drop
line, so the whole ball is over the hole the moment the core drops it. Side
pockets have a 6.35 mm shelf, so a hole of the jaw-tip half-width at the mouth
centre (64.262 mm radius) contains the side drop line and the whole ball at
the moment of capture. The pocketed region is expressed by the hole itself —
there is no overlay on the cloth.

The wooden rails are offset outward from the cushion noses:
originally both boxes shared a top and an inner face, which z-fought along every
rail. The cushions themselves keep the core's exact positions and spans. The source scene
and generator live in `tools/blender/`:

```sh
blender -b --python tools/blender/build_pool_assets.py
godot --headless --path . --import
```

`.blend` source lives under `tools/blender/`, whose `.gdignore` keeps Godot
from trying to import it.
The generated `.obj` meshes, `.png` textures and their `.import` sidecars are
committed, so headless runs need no Blender install. The spec-pinned rail,
cushion, pocket and jaw node names and transforms in `scenes/table/` are
unchanged — only their meshes and materials were replaced.

## Layout

- `project.godot` — Godot 4.7, Forward+; the extension targets api-4.6
  (`compatibility_minimum = 4.6`).
- `bin/pool_godot.gdextension` — the manifest; the built `.so` beside it stays
  gitignored.
- `scenes/main.tscn` — the boot scene: a bare table stand-in plus `VersionStamp`.
- `scenes/smoke.tscn` — the bridge smoke test with the pinned golden hash.
- `.hermes/skills/godot-composition/` — the repo-local composition skill;
  `scripts/lint_composition.py` must stay at zero errors.

## Contributing

Direct pushes to `main` are not allowed. Work on a branch, open a pull request,
and use [Conventional Commits](https://www.conventionalcommits.org/) for every
commit subject, e.g. `feat(net): add resync`, `fix: restore the confirmed rack`,
`docs: update the platform matrix`. CI rejects subjects that do not match.

Enable the local hooks once per clone so the same rules apply before a commit
or push reaches GitHub:

```sh
git config core.hooksPath .githooks
```

The hooks are a convenience; branch protection on `main` and the
`conventional-commits` CI job are the authoritative checks.

## Online multiplayer — status

See [`docs/online-multiplayer.md`](docs/online-multiplayer.md) for the pinned
revisions and the client timeline, and [`docs/threat-model.md`](docs/threat-model.md)
for the protocol §13 trust boundary. In short: the server owns all truth; the
client sends intent and treats every snapshot from an arbitrary lobby URL as
untrusted (reject invalid values, never clamp). Client-side local solving and
opponent aim spoofing are accepted v1 limitations; a hash mismatch snaps and an
`ERROR` rolls back.

C1 stage 2 is live: `RackState` carries flat core-frame f64 triples and online
shots go through the engine's `simulate_from_intent_f64`, so no number loses
precision at the GDExtension boundary. Hotseat still uses the legacy f32
bridge with a provisional sunset of **2027-06-30**. The GDScript judge is
retired from gameplay: hotseat and online both use the engine's local Rust
judge, and `tools/judge_parity_test.tscn` pins agreement over 54 shots
across 19 fixtures.

The ruling preview calls the engine's shared Rust judge. HELLO sends the
engine-published canary and protocol `1.0` / rules `1.0` versions.

Online play has a dedicated pre-match room at `scenes/online/room/room.tscn`.
The connect/room-list lobby hands the live session to it once the second seat
binds; the room shows both seats (name, ready badge, ping), toggles readiness
and hands off to the match on `MATCH_START`. Auto-start is server-driven — the
client only renders that state. Names and readiness come from the server's
`ROOM_ROSTER` broadcast, never from client-side inference; those frames pass
through `SnapshotValidator.validate_room`, which ignores unknown fields so
future room options (clock, ranked, ruleset) stay additive. Chat is not in
scope. Run
`godot --headless --path . res://tools/room_test.tscn` to pin the roster,
ready, handoff and teardown paths.

## Platform matrix

| Target | Status |
|---|---|
| Desktop Linux / Windows / macOS | **supported** — full extension, both hotseat f32 and online f64 paths; the 81-shot corpus runs on x86_64. |
| Mobile Android / iOS | **corpus verified on aarch64, native playback pending** — no on-device gdext build shipped. |
| Web browser | **out of scope for v1** — gdext-web needs an experimental Emscripten build. The v2 direction is a standalone wasm module of the shared pipeline. |

The engine's E0 spike also ran `pool-core` / `pool-intent` / `pool-rules` and
the 81-shot corpus under wasm32-wasip1 as a determinism lane; that does not
imply browser playback.

## Compatibility manifest and CI

[`compat/compat.json`](compat/compat.json) pins the revisions this build is
checked against: `core` `145dd3f2f2e33894afedcbcac05a3ca78e6ae2c0`,
`protocol` `1.0`, `model` `1.10`, `rules` / `intent`
`860b664886536e742ccb0a07a2823d9bc13a78ab`, canary `c8ee370c4195017f`.
**CI verifies this manifest**, builds the engine at the pinned commit, copies
`libpool_godot.so` into `bin/`, imports the project and runs all headless
harnesses under Godot 4.7. One input harness
(`tools/input_scene_test.tscn`) is known-failing at baseline pending
input-harness triage; CI runs it in a `continue-on-error` step so the rest of
the matrix still hard-fails.
