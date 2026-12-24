# Vendored sources

The sources here are included so builds do not depend on neighboring checkouts
or download code. License and attribution files remain with each component.

- `GodotOceanWaves`: [2Retr0/GodotOceanWaves](https://github.com/2Retr0/GodotOceanWaves)
  commit `a171446f8174348895aaafc426576c26261058b9`, with the local scene
  and project settings from the existing checkout. Its FFT shader includes
  the barrier fix recorded in `src/fft_barrier.patch`. The
  original project README contains asset attributions.
  Shen gates the legacy ImGui controls behind a developer opt-in and uses
  native ocean menus by default. Cascade resources are scene-local so editing
  one instance does not mutate another scene's original wave configuration;
  the water setter explicitly duplicates array-contained resources at runtime
  because Godot 4.3 does not localize those automatically.
  Ocean compute dispatches have explicit producer/consumer barriers between
  spectrum generation, modulation, both FFT passes, transpose and unpack.
  Without those dependencies, successive updates could produce exploding
  geometry, including before the first weather cue in offline exports.
  Spectrum shaders use `rgba32f` to match their allocated texture, and kernels
  without push constants no longer issue an invalid empty Vulkan push.
  The 512m clipmaps retain their detailed inner waves but project their outer
  rim to the perspective horizon. Waves/ripple displacement fade to mean sea
  level before that rim; far-water shading and depth use ray/plane intersections
  so distant land is not incorrectly submerged. Conservative CPU bounds retain
  the shader-expanded surface at elevated viewpoints. This closes the former
  sky band beyond the finite mesh without adding vertices or FFT cascades.
  The bundled clipmap material enables `infinite_horizon`; custom plane meshes
  must leave that mesh-specific option disabled.
  Water specular lighting honors light color and energy and rejects back-facing
  reflection lobes. Bounded Fresnel inputs prevent negative diffuse lighting.
  Directional sunlight fades out at the world horizon, preventing underwater-sun
  glitter and mirrored highlights; local lights remain independent.
- `imgui-godot`: [pkdawson/imgui-godot](https://github.com/pkdawson/imgui-godot)
  v6.2.1, commit `5b5081bc660d0a04325573861bc4e4420a0c29ba`.
  The GDScript binding generator uses the invoking Python interpreter and
  propagates generator errors; optional formatting was removed.
  Its native source dependencies are:
  - [godot-cpp](https://github.com/godotengine/godot-cpp) `d6e5286cc19bbd5b2c626207d3b01a8f145c0f76`
  - [Dear ImGui](https://github.com/ocornut/imgui) `139e99ca37a3e127c87690202faec005cd892d36`
  - [dear_bindings](https://github.com/dearimgui/dear_bindings) `b853e4f2f735e83d7533b40b9031552f5a1d6a95`
- `ply`: [dabeaz/ply](https://github.com/dabeaz/ply) 3.11,
  commit `0f398b72618c1564d71f7dc0558e6722b241875a`; the BSD license
  notice is in the source files.

`build_support/imgui/CMakeLists.txt` builds the Linux x86_64 extension against
the system FreeType library. With the GodotSharp Flatpak, compilation happens
inside its SDK to match the runtime's C library. Godot itself and system build
tools are external prerequisites and are not compiled from this repository.
The same optimized extension binary is installed under both debug and release
names; the editor/runtime workflow is tested, but exported applications are not.
The nested ImGui and godot-cpp ignore files have exceptions for three upstream
example files that would otherwise be omitted when adding these sources to Git.
