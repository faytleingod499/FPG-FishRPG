#!/bin/bash
# Packs the pck, then makes out/FishRPG-<version>.zip
set -e
cd "$(dirname "$0")"
GODOT=${GODOT:-/home/claude/godot/Godot_v3.5.3-stable_linux_headless.64}
E=$(mktemp -d); touch $E/project.godot
REPO=$(pwd) "$GODOT" --path $E -s "$(pwd)/pack.gd"
V=$(python3 -c "import json;print(json.load(open('thunderstore/manifest.json'))['version_number'])")
T=$(mktemp -d)
cp thunderstore/manifest.json thunderstore/README.md thunderstore/CHANGELOG.md thunderstore/icon.png LICENSE $T/
mkdir -p $T/GDWeave/mods/FishRPG out
cp package/FishRPG/manifest.json package/FishRPG/FishRPG.pck $T/GDWeave/mods/FishRPG/
rm -f out/FishRPG-$V.zip
(cd $T && zip -qr - .) > out/FishRPG-$V.zip
echo "out/FishRPG-$V.zip"
