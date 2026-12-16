# Online multiplayer — v1 status

This is the game-side record of the online work. It describes what exists at the
pinned revisions in [`compat/compat.json`](../compat/compat.json), not a shipped
online mode. v1 is server-authoritative with a thin, untrusted client.

## Pinned revisions and what is actually present

| Manifest key | Value | Meaning |
|---|---|---|
| `core` | `145dd3f2f2e33894afedcbcac05a3ca78e6ae2c0` | Engine merge commit of PR #7 (`feat/online-multiplayer-engine`). |
| `rules` | `860b664886536e742ccb0a07a2823d9bc13a78ab` | Shared `pool-rules` revision. |
| `intent` | `860b664886536e742ccb0a07a2823d9bc13a78ab` | Shared `pool-intent` revision. |
| `protocol` | `1.1` | Online protocol doc revision; §13 is the threat model. 1.1 adds the base64 exact transport for prediction-critical f64s. |
| `model` | `1.10` | Model version reported by the loaded engine. |
| `canary` | `c8ee370c4195017f` | Engine-published three-shot canary sent in HELLO. |

At this revision the engine ships `simulate_from_intent_f64`,
`preview_shot_json` / `judge_json`, `pool-intent`, `pool-rules` and an 81-shot
corpus. The client uses all of them; the f32 hotseat bridge remains for the
hotseat sunset window.

## Authority and data flow

The server owns all truth: rack, turn, outcome, events, hashes, and judgement.
The client sends **intent** only. In the lobby the player may enter an arbitrary
server URL, so every server snapshot is treated as untrusted input before it is
handed to the core:

- validate that all numbers are **finite** (reject NaN/Inf);
- accept **at most 16 balls**;
- require every position to be **on the bed** (inside the playable table
  extent), never off-table or below it;
- require every enum to be a **closed, known value**.

Invalid snapshots are **rejected, never clamped** — clamping would silently
change the authoritative picture. No client-derived outcome, event, hash,
judgement or rack is trusted. A hash mismatch **snaps** to the authoritative
state; an `ERROR` **rolls back** any speculative local state. See
[`threat-model.md`](threat-model.md) for the accepted limitations (local solving
and aim spoofing).

## Pre-match room roster

`scenes/online/room/room.tscn` sits between the lobby and the match. The
server broadcasts `ROOM_ROSTER {room, phase, players:[{seat, name, ready,
connected, rtt_ms}]}` whenever the roster changes (join, ready, leave,
disconnect). `ROOM_LIST` is only a catalogue count and `MATCH_START` is only
`{room, breaker}`, so neither carries player identity: the client displays the
peer's name and readiness from the roster frame and never infers them. The
frame is additive to protocol 1.1 — an older client logs and ignores the
unknown type — and the client's room validator tolerates unknown fields so
future room options (clock, ranked, ruleset) stay additive.

## C1 client work: both stages landed

- **Stage 1.** `RackState` holds positions and rotations as flat **core-frame
  f64 triples** (`x` along the table, `y` across, `z` up), with one-way display
  accessors. This is the wire layout too, so a rack crosses the socket without
  a Vector3 pack or an f32 round trip.
- **Stage 2.** `PoolSimulation.USE_F64_INTENT` is `true`. Online shots call the
  engine's `simulate_from_intent_f64` with flat core-frame arrays, so no number
  loses precision at the GDExtension boundary; hotseat still calls the legacy
  f32 bridge through `resolve()`.
- **Hotseat sunset.** The f32 path has a provisional date of **2027-06-30**.
  The GDScript judge has been retired from gameplay: both hotseat and online
  now call the engine's local Rust judge. `tools/judge_parity_test.tscn`
  keeps the GDScript implementation as the oracle over 54 shots.
- **Ruling preview.** The composer calls the same engine judge through
  `preview_shot_json`; the result is display-only and COMMIT always wins.

## Platform matrix

| Target | Status | Basis |
|---|---|---|
| Desktop Linux / Windows / macOS | **supported** | Full extension, both hotseat f32 and online f64 paths; the 81-shot corpus runs on x86_64. |
| Mobile Android / iOS | **corpus verified on aarch64, native playback pending** | The corpus replayed under `qemu-aarch64-static`; no on-device gdext build has been shipped. |
| Web browser | **out of scope for v1** | gdext-web requires an experimental Emscripten build; the v2 direction is a standalone wasm module of `pool-core`/`pool-intent`/`pool-rules`. |

The engine's E0 spike also ran the pure-Rust crates and the corpus under
wasm32-wasip1 as a determinism lane. That is not browser playback.

## Serialization caveat and the exact transport (protocol 1.1)

Godot 4.7's `JSON.parse_string` moves about one decimal in seven of the
server's 17-significant-digit f64 literals by one ULP, value-dependently -
even though `JSON.stringify(..., full_precision=true)` prints them correctly.
The server side reads the same text with a correctly-rounding JSON reader
(serde `float_roundtrip`), so plain decimals over server → client produce a
*different* rack on the client and every prediction hash desyncs. The
client → server direction is verified lossless: full-precision stringify
emits shortest round-trip decimals and serde parses them exactly.

Protocol 1.1 therefore carries every prediction-critical f64 - rack
positions/rotations (`positions_b64` / `rotations_b64`), shot params
(`params_b64`: the five stroke scalars plus `called_pocket`, six f64 in
closed order) and cue placement (`place_b64`: x, y) - as RFC 4648 standard
base64 of their little-endian f64 bytes, server → client. Bytes, not
decimals: no parser is involved on either side. Both peers hand-roll the
codec (the server has no base64 crate and CI builds `--locked` against the
committed `Cargo.lock`); an empty array is spelled `""` because Godot's
`raw_to_base64` rejects empty buffers. Non-hash-critical floats (timers,
preview aim) stay plain decimals. `ProtocolCodec` implements the client side
(`rack_to_wire` / `wire_to_rack`, `params_to_b64` / `params_from_b64`,
`place_to_b64` / `place_from_b64`), the server emits the same shape, and
`tools/f64_bit_pattern_test.tscn` pins 601 arbitrary bit patterns through a
full frame. The plain decimal forms remain accepted on input for the legacy
fixtures and older peers.

Prediction always runs on the values that crossed the wire: local shots on
the exact pre-stringify f64s (the verified-lossless pair above), opponent
shots on the base64-decoded COMMIT fields, normalized at the session
boundary so no consumer can touch a lossy parse of a prediction-critical
number.

`COMMIT.events` is capped at 256 by the server (`COMMIT_MAX_EVENTS`). Godot's
`WebSocketPeer` closes a socket with code 1009 for frames above 64 KiB, and a
busy shot's event trace can exceed 100 KB; the cap keeps every COMMIT near
20 KB. Events are wire diagnostics - prediction and hash reconciliation use
the b64 rack/params and the two hash fields - so truncating the trace never
changes a verdict. The client's `_place_to_wire` and local shot params fold
`-0.0` to `+0.0` for the same reason: the decimal wire prints signed zero as
`0.0`, the server parses that as `+0.0`, and the engine's final-state hash
distinguishes the two.

## E0 fact check — resolved

The `VersionStamp` paragraph in the README said `1.8`; the engine source and
loaded extension now report **`1.10`**, and the README has been corrected.
The pinned manifest records that value together with the engine's published
canary.

## CI and further reading

`.github/workflows/ci.yml` checks `compat/compat.json`, builds the engine at the
pinned commit, imports the project (a fresh checkout has no `.godot/` caches),
copies the binary into `bin/`, and runs every headless harness. One input
harness (`tools/input_scene_test.tscn`) is known-failing at baseline and is
isolated with `continue-on-error` (see the README). Trust details live in
[`threat-model.md`](threat-model.md).
