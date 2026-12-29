#!/bin/zsh
cd "$(dirname "$0")" || exit 1
engine="$PWD/../../analysis/CaveRuntime/Godot.app/Contents/MacOS/Godot"
if [[ ! -x "$engine" ]]; then engine="/Applications/Godot.app/Contents/MacOS/Godot"; fi
if [[ ! -f .godot/global_script_class_cache.cfg ]]; then
  "$engine" --headless --path "$PWD" --import || exit 1
fi
exec "$engine" --path "$PWD" -- --profile=release --language=zh --resume-cave
