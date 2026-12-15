# Online E2E Soak (overnight)

Goal: prove 1v1 online play works end-to-end in the real Godot GUI (two windows) against the local server, and surface edge-case bugs. Prefer evidence over assumptions: every claim must cite a metric/log line or screenshot path.

## Setup
- Server (release preferred): `cd /home/kruno/development/Games/Open-Virtual-Pool-Server && cargo build --release --locked && target/release/open-virtual-pool-server --bind 127.0.0.1:8765 --metrics 127.0.0.1:8766 > /tmp/opencode/ovp_server.log 2>&1 &`
- Two clients (real GUI, XWayland-safe): `OVP_NO_CAPTURE=1 godot --path . --rendering-driver vulkan --windowed --resolution 1280x720 --position 0,0` and `--position 1300,0`. `OVP_NO_CAPTURE=1` disables pointer capture (needed for xdotool) and maps LMB/RMB to `cue_draw` as a test aid.
- Lobby UI coords (2560x1440 window, origin top-left): Online (1280,767), name field (1300,411), Connect (1280,472), room row 1 (950,655), Create Room (963,1010), Join Selected (1185,1010), Ready (1357,1010).
- Drive GUI with xdotool on `DISPLAY=:1`. Click to focus. Stroke: `mousemove 1280 720; click 1; mousedown 3; mousemove 1280 920; sleep 0.3; mousemove 1280 650; sleep 0.2; mouseup 3` (hold RMB = draw, drag down = pull, drag up past home = fire). Release/cancel: `mouseup 3` without the forward cross.
- Commit evidence: server metrics `curl -s http://127.0.0.1:8766/ | grep -E 'shots_total|commits_total|rejected_total|deadline_expiries_total'` (source of truth; server does not log commits at INFO except the commit line). Also tail `/tmp/opencode/ovp_server.log`.

## Core happy path (must pass first)
1. A connects+creates room; B sees room in list in real time, joins. (prove via log: both `seat joined` same room + screenshot of B list)
2. Both Ready -> match starts (`match started` log). Both show `hash: agreed` / in-match status.
3. Legal break by A commits (shots/commits +1, hashes agree). Screenshot both windows.
4. Alternate shots until a ball is pocketed and turn/ball ownership behaves correctly.
5. Play to game over (rules) if feasible; otherwise confirm multiple legal shots + correct turn handoff.

## Edge cases to exercise (record pass/fail + evidence)
- Illegal break (soft nudge, no 4-rail/no pocket): incoming player gets correct option/ball-in-hand; only that player can place+shoot; other client cannot act.
- Foul by player 2 (e.g. miss/no contact after open table): ball-in-hand goes to player 1 ONLY (regression of fixed bug). Verify on both clients: wrong player cannot move/shoot; right player can.
- Ball-in-hand placement: move cue (hold M / or use in-game drag) to legal spot then shoot; illegal spot rejected. Confirm place preview + final place accepted.
- Scratch / cue ball pocketed: ball-in-hand to opponent.
- Shot while not your turn: must be rejected server-side (rejected_total +1) and UI shows rejection; state restored.
- Rapid double input / duplicate shot: no double-commit (seq idempotency).
- Disconnect/reconnect mid-match: client reconnects with token, receives snapshot, can continue.
- Window focus/foreground changes: no stuck input, no phantom shots.
- Forfeit/timeout: let shot clock expire on one side; game_over reason forfeit, winner correct.
- Rematch/room lifecycle: after game over, rematch or new room works; old finished room doesn't block.

## How to confirm a shot fired
- `commits_total`/`shots_total` increases by 1 and `rejected_total` unchanged (success), or `rejected_total` increases (rejected) — check before/after.
- Screenshot the table before/after; for BIH confirm ghost/placement.

## If stuck
- Check `/tmp/opencode/ovp_server.log` and metrics. No commits but no rejects => input didn't reach engine (focus/capture). Ensure `OVP_NO_CAPTURE=1`, click inside window, use RMB drag.
- If a GUI run wedges, restart server+clients cleanly; never reuse a finished room (finished rooms linger in list).
- Kill server with `kill -9` (it traps SIGTERM as drain).

## Report
Write `/tmp/opencode/overnight-e2e-report.md`: environment, steps run, per-case PASS/FAIL with evidence (metric deltas, log lines, screenshot paths), bugs found (repro + suspected cause/file), and final verdict (can two humans play a full 1v1 game online?).
