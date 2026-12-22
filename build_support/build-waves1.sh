#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
app="$root/src"
ocean="$root/vendor/GodotOceanWaves"
imgui="$root/vendor/imgui-godot"
runtime="$root/build/waves1"

for tool in cmake node rsync; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "$tool is required to build the prototype." >&2
        exit 1
    fi
done

version=$(sh "$root/build_support/godot.sh" --version)
case "$version" in
    4.3.*) ;;
    *) echo "Godot 4.3 is required; found: $version" >&2; exit 1 ;;
esac

use_flatpak=false
build_kind=native
if [ -z "${GODOT_BIN:-}" ] && ! command -v godot >/dev/null 2>&1; then
    use_flatpak=true
    build_kind=flatpak
fi
imgui_build="$root/build/imgui-$build_kind"

sdk() {
    executable=$1
    shift
    if [ "$use_flatpak" = true ]; then
        flatpak run --env="PYTHONPATH=$root/vendor/ply" --command="$executable" org.godotengine.GodotSharp "$@"
    else
        PYTHONPATH="$root/vendor/ply" "$executable" "$@"
    fi
}

if [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != x86_64 ]; then
    echo "The native extension build currently supports Linux x86_64 only." >&2
    exit 1
fi

mkdir -p "$runtime/addons/imgui-godot/bin" "$runtime/tests"
rsync -a "$ocean/assets" "$runtime/"
rsync -a "$imgui/addons/imgui-godot/" "$runtime/addons/imgui-godot/"
rsync -a "$app/"*.gd "$app/"*.gdshader "$app/"*.glsl "$app/"*.tscn "$app/project.godot" "$runtime/"
rsync -a "$app/tests/" "$runtime/tests/"
mkdir -p "$runtime/island_assets/pirate" "$runtime/island_assets/village"
for model in Environment_PalmTree_1 Environment_PalmTree_2 Environment_PalmTree_3 \
    Environment_House1 Environment_House2 Environment_House3 \
    Environment_Rock_1 Environment_Rock_2 Environment_Rock_3; do
    rsync -a "$root/assets/quaternius/pirate-kit/models/$model.gltf" "$runtime/island_assets/pirate/"
done
for model in Prop_Vine1 Prop_Vine2 Prop_Vine4; do
    rsync -a "$root/assets/quaternius/medieval-village-megakit/glTF/$model.gltf" \
        "$root/assets/quaternius/medieval-village-megakit/glTF/$model.bin" "$runtime/island_assets/village/"
done
rsync -a "$root/assets/quaternius/medieval-village-megakit/glTF/T_VineLeaf_png.png" "$runtime/island_assets/village/"
mkdir -p "$runtime/island_materials/sand"
for map in Color NormalGL Roughness AmbientOcclusion; do
    rsync -a "$root/assets/ambientcg/ground054/Ground054_1K-JPG_$map.jpg" "$runtime/island_materials/sand/"
done
cp "$ocean/main.gd" "$runtime/main.gd"
cp "$ocean/main.tscn" "$runtime/ocean_demo.tscn"
cp "$ocean/LICENSE" "$runtime/OCEAN-LICENSE.txt"
cp "$ocean/README.md" "$runtime/OCEAN-README.md"
cp "$imgui/gdext/imgui-godot-native.gdextension" "$runtime/addons/imgui-godot/"
mkdir -p "$runtime/.godot"
extension="res://addons/imgui-godot/imgui-godot-native.gdextension"
if [ ! -f "$runtime/.godot/extension_list.cfg" ] || ! grep -Fxq "$extension" "$runtime/.godot/extension_list.cfg"; then
    printf '%s\n' "$extension" >> "$runtime/.godot/extension_list.cfg"
fi

(
    cd "$imgui/gdext"
    sdk python3 scripts/gds_bindings.py
)
sdk cmake -S "$root/build_support/imgui" -B "$imgui_build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DIMGUI_SOURCE_DIR="$imgui/gdext" \
    -DIMGUI_OUTPUT_DIR="$imgui_build/bin"
sdk cmake --build "$imgui_build" --parallel "${JOBS:-4}"
cp "$imgui_build/bin/libimgui-godot-native.linux.debug.x86_64.so" \
    "$runtime/addons/imgui-godot/bin/libimgui-godot-native.linux.debug.x86_64.so"
cp "$imgui_build/bin/libimgui-godot-native.linux.debug.x86_64.so" \
    "$runtime/addons/imgui-godot/bin/libimgui-godot-native.linux.release.x86_64.so"

if [ ! -e "$runtime/demo.mid" ] && [ ! -e "$runtime/demo.wav" ]; then
    (cd "$runtime" && node "$app/generate_demo.mjs")
elif [ ! -f "$runtime/demo.mid" ] || [ ! -f "$runtime/demo.wav" ]; then
    echo "The generated demo is incomplete in $runtime; remove its demo files and rebuild." >&2
    exit 1
fi
sh "$root/build_support/godot.sh" --editor --path "$runtime" --import
echo "Built $runtime. Run it with: make run"
