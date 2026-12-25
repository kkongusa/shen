# Shen

One repository and integration trunk, with independently built application generations:

- [1.0](1.0/README.md): working music-reactive ocean application, pinned to Godot 4.3.
- [2.0](2.0/README.md): development skeleton for authoring, a shared scene runtime,
  and rendering services. No runnable 2.0 application exists yet.
- [assets](assets/README.md): shared source models, textures, samples, and provenance.
- [docs](docs/): research and cross-version architecture documentation.

## Run Shen 1.0

On Linux x86_64, install Godot 4.3, Node.js, `make`, CMake, and rsync, then run
from the repository root:

```sh
make
make run
make test
```

These commands default to 1.0. Explicit equivalents are `make build-1.0`,
`make run-1.0`, and `make test-1.0`; `make -C 1.0 run` also works.
The first build compiles the vendored ImGui extension and imports Godot resources
into `1.0/build/waves1`. It requires a graphical Vulkan session. See the
[application guide](1.0/src/README.md) for native compiler dependencies, Flatpak
usage, and recording requirements.

The historical [ripple sandbox](1.0/sandbox/ripples/README.md) retains a
pre-existing incompatibility with the current tiled simulation; it is not part
of the production regression suite.

## Utilities

Shared command-line tools, including the MIDI silence canonicalizer, are in
[tools](tools/README.md).

## Isolation and shared assets

Each generation owns its source, engine-specific dependencies, asset selection
and import settings, and generated build files. Builds copy selected source assets
from the root library; they never share a Godot import cache.

Keep published asset paths and contents stable. Add revised models or textures
under new paths and opt into them through each generation's catalog. New library
files must not silently change existing scenes. Keep licenses, provenance, glTF
buffers, and referenced images with their source packs.

## Existing local files after relocation

Production source, vendor code, tooling, sandbox files, and the existing generated
runtime moved under `1.0`. Recordings and settings were preserved; the previous
compiler/import caches are retained under `1.0/build/previous-layout`, while the
normal build creates fresh caches at the new location.

Absolute paths in personal preferences or saved scene/take files are not rewritten.
If they refer to the former root-level `build` or `sandbox`, reselect the files
under `1.0/build` or `1.0/sandbox`. Root-level `assets` paths are unchanged.
