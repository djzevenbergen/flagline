#!/bin/sh
# Import any new or changed art/audio, then start the game.
# Extra arguments go to the game, e.g. ./run.sh --seed=42
cd "$(dirname "$0")"
godot --headless --import >/dev/null 2>&1
exec godot --path . -- "$@"
