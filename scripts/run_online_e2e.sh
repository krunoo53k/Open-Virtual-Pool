#!/usr/bin/env bash
# Cross-repo end-to-end acceptance run: builds the server binary if needed,
# then drives the client's headless orchestrator (tools/online_e2e_test.tscn)
# against it with two real seats. The orchestrator picks a free loopback port
# pair, spawns the server, runs a full rules match and exits with the number
# of failed assertions (0 = green).
#
# Usage:
#   scripts/run_online_e2e.sh                 # sibling repo build, godot on PATH
#   GODOT=/path/to/godot scripts/run_online_e2e.sh
#   SERVER_REPO=/path/to/server scripts/run_online_e2e.sh
#   OVPS_SERVER_BIN=/path/to/bin scripts/run_online_e2e.sh
#
# Any extra arguments are passed through to the harness after `--`.
set -euo pipefail

CLIENT_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVER_REPO="${SERVER_REPO:-$CLIENT_REPO/../Open-Virtual-Pool-Server}"
GODOT="${GODOT:-godot}"

if ! command -v "$GODOT" >/dev/null 2>&1 && [ ! -x "$GODOT" ]; then
	echo "godot not found: set GODOT=/path/to/godot" >&2
	exit 1
fi

if [ -z "${OVPS_SERVER_BIN:-}" ]; then
	BIN="$SERVER_REPO/target/release/open-virtual-pool-server"
	if [ ! -x "$BIN" ]; then
		echo "building server release in $SERVER_REPO ..."
		(cd "$SERVER_REPO" && cargo build --release --locked)
	elif [ -n "$(find "$SERVER_REPO/src" "$SERVER_REPO/Cargo.toml" \
			"$SERVER_REPO/Cargo.lock" "$SERVER_REPO/build.rs" \
			"$SERVER_REPO/.cargo" -newer "$BIN" 2>/dev/null | head -1)" ]; then
		echo "server sources are newer than $BIN; rebuilding ..."
		(cd "$SERVER_REPO" && cargo build --release --locked)
	fi
	OVPS_SERVER_BIN="$BIN"
fi

if [ ! -x "$OVPS_SERVER_BIN" ]; then
	echo "server binary not executable: $OVPS_SERVER_BIN" >&2
	exit 1
fi

exec env OVPS_SERVER_BIN="$OVPS_SERVER_BIN" \
	"$GODOT" --headless --path "$CLIENT_REPO" \
	res://tools/online_e2e_test.tscn -- "$@"