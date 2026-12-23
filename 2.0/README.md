# Shen 2.0

Development skeleton only: there is no runnable application or build target yet.
Shen 1.0 remains the production application.

Planned component boundaries:

- `authoring/`: interactive editing, preview, and take capture.
- `scene-runtime/`: shared Godot scenes, scripts, shaders, and replay logic used
  by authoring and rendering.
- `rendering/`: job coordination, worker integration, and output assembly.

Target Godot 4.8.x provisionally, subject to the
[engine assessment and qualification plan](../docs/godot-version-assessment-2026-12-23.md).
Do not upgrade the 1.0 engine or dependencies as part of this work.

Use the root [source asset library](../assets/README.md), but keep asset selections,
engine-specific resources, import settings, and generated caches independent of
1.0. Future generated output belongs in `build/` or the individual Godot projects'
ignored `.godot/` directories. Commit small, testable changes to the common trunk;
do not make 1.0 depend on unfinished 2.0 components.
