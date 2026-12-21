#!/bin/sh
set -eu

if [ -n "${GODOT_DISPLAY_DRIVER:-}" ]; then
    set -- --display-driver "$GODOT_DISPLAY_DRIVER" "$@"
fi

if [ -n "${GODOT_BIN:-}" ]; then
    exec "$GODOT_BIN" "$@"
elif command -v godot >/dev/null 2>&1; then
    exec godot "$@"
elif command -v flatpak >/dev/null 2>&1 && flatpak info org.godotengine.GodotSharp >/dev/null 2>&1; then
    exec flatpak run org.godotengine.GodotSharp "$@"
fi

echo "Godot 4.3 is required; install it or set GODOT_BIN to its executable." >&2
exit 1
