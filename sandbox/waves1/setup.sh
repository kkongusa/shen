#!/bin/sh
set -eu

cd "$(dirname "$0")"
source_dir=${1:-../../../GodotOceanWaves}
if [ ! -f "$source_dir/main.tscn" ] || [ ! -f "$source_dir/LICENSE" ] || [ ! -f "$source_dir/README.md" ] || [ ! -d "$source_dir/assets" ] || [ ! -d "$source_dir/addons" ]; then
    echo "Ocean project not found: $source_dir (pass its path as the first argument)." >&2
    exit 1
fi
if ! command -v node >/dev/null 2>&1; then
    echo "Node.js is required to generate the demo." >&2
    exit 1
fi
fft_shader="$source_dir/assets/shaders/compute/fft_compute.glsl"
if [ ! -f "$fft_shader" ]; then
    echo "Ocean FFT shader not found: $fft_shader" >&2
    exit 1
fi
if grep -Fq 'if (gl_LocalInvocationID.x >= map_size) return;' "$fft_shader" && ! command -v patch >/dev/null 2>&1; then
    echo "The patch command is required to fix the ocean FFT shader." >&2
    exit 1
fi
for target in assets addons main.gd ocean_demo.tscn OCEAN-LICENSE.txt OCEAN-README.md demo.mid demo.wav; do
    if [ -e "$target" ] || [ -L "$target" ]; then
        echo "Refusing to overwrite $target. Move the existing dependency files aside before reinstalling." >&2
        exit 1
    fi
done
cp -a "$source_dir/assets" ./assets
cp -a "$source_dir/addons" ./addons
cp -a "$source_dir/main.gd" ./main.gd
cp -a "$source_dir/main.tscn" ./ocean_demo.tscn
cp -a "$source_dir/LICENSE" ./OCEAN-LICENSE.txt
cp -a "$source_dir/README.md" ./OCEAN-README.md
if grep -Fq 'if (gl_LocalInvocationID.x >= map_size) return;' assets/shaders/compute/fft_compute.glsl; then
    patch --batch -p1 < fft_barrier.patch
fi
node generate_demo.mjs
echo "Dependency installed and demo generated. Import the project in Godot before running."
