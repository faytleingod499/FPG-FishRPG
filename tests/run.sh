#!/bin/bash
# Headless test inside the decompiled game (github.com/Blizzardfur-Maxxx/Webfishing-Decompiled).
# The LOBBY_TYPE_PUBLIC / active_zone script errors come from the missing Steam library and world.
cd "$(dirname "$0")/.."
REPO=$(pwd)
GODOT=${GODOT:-/home/claude/godot/Godot_v3.5.3-stable_linux_headless.64}
GAME=${GAME:-/home/claude/wf-game/decomp}
mkdir -p "$GAME/mods" "$GAME/tests"
ln -sfn "$REPO/source/mods/FishRPG" "$GAME/mods/FishRPG"
for f in "$REPO"/tests/*.gd; do ln -sf "$f" "$GAME/tests/"; done
timeout 180 "$GODOT" --path "$GAME" -s res://tests/e_fr.gd 2>&1 | grep -E "^ok|^FAIL|SUMMARY|FishRPG|Parse Error|res://mods|res://tests"
