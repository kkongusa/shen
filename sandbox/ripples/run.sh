#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
make -C "$root"
mkdir -p "$root/build/waves1/ripple_prototype"
rsync -a "$root/sandbox/ripples/" "$root/build/waves1/ripple_prototype/"
sh "$root/build_support/godot.sh" --editor --path "$root/build/waves1" --import
if [ "${1:-}" = "--test" ]; then
    exec sh "$root/build_support/godot.sh" --path "$root/build/waves1" --script res://ripple_prototype/test.gd
fi
exec sh "$root/build_support/godot.sh" --path "$root/build/waves1" res://ripple_prototype/main.tscn
