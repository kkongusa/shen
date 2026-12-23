# Tropical huts

Two original, detailed timber-and-thatch assets for Shen's islands. These are
procedurally authored meshes with PBR materials, **not photogrammetry scans**.
The previews show their current quality; they do not establish parity with
scanned assets. No third-party hut geometry is used.

| Model | Features | Triangles | Overall size, including roof and steps |
| --- | --- | ---: | --- |
| [`beach_cabin.glb`](./models/beach_cabin.glb) | Raised plank floor, support posts and braces, beveled timber, open doorway and door, real window openings, porch rails, steps, layered thatch, rope lashings, barrel and clay pot | 54,064 | Approximately 6.86 x 5.26 x 7.06 m (X/Y/Z) |
| [`palapa_shelter.glb`](./models/palapa_shelter.glb) | Circular plank deck, eight timber posts, rafters and ring beams, conical layered thatch, lashings, partial rails, benches, steps and clay pots | 47,996 | Approximately 6.76 x 5.19 x 6.76 m (X/Y/Z) |

## Previews

Rendered in Godot 4.3 from the **reimported GLB exports**, not the source scene:

![Raised beach cabin](./previews/beach_cabin.png)

![Open-sided palapa](./previews/palapa_shelter.png)

## Using the models

- Drag a GLB from `models/` into a Godot scene. The materials and textures are
  embedded; the external texture folder is not needed to use an exported GLB.
  Other glTF 2.0 applications can open them as well.
- One unit is one metre. Up is **+Y**; the entrance faces **-Z**. The origin is a
  ground-level placement reference beneath the structure, not the floor height.
  Put it at the terrain height; the cabin floor is approximately 0.75 m above it,
  and the palapa floor approximately 0.44 m above it.
- Meshes are separated into named construction groups so individual parts can
  be inspected or edited. Roofs use opaque, double-sided materials, not alpha
  cards. There are no runtime scripts, custom shaders or external dependencies
  in the GLB files.
- These are relatively detailed assets: no LODs, collisions, navigation,
  lighting bake, animations or furnished cabin interior are supplied. Review
  performance before placing many copies. They need a reasonably level site;
  neither the steps nor the posts conform automatically to uneven terrain.
- In the main app, open **Island Details > Choose assets & materials... > Huts**.
  Select **Beach cabin** or **Palapa shelter**, close with **Done**, then click
  **Generate island**. Both models are staged automatically during `make all`.
  The default Original mix still uses the original Quaternius huts.
  Placement checks level ground beneath the deck/steps, keeps spacing for roof
  overhang and slightly embeds the ground-level pivot. Wider beaches provide
  more potential sites; density is a target, not a guarantee. Keep Huts density
  modest because these models have approximately 50,000 triangles each.

`models/manifest.json` records validated dimensions, triangle counts and
material names. The two GLBs are approximately 13-14 MiB each; the material images
are repeated inside each file to make each asset portable.

## Editable source and regeneration

`generate.gd` is the deterministic, editable source for both models, their
procedural material maps and previews. Dimensions and layout are in `_cabin()`
and `_palapa()`; roof construction is in `_gable_roof()` and `_round_roof()`.
Material treatment is in `_make_materials()` and `_weather_wood()`.
The fixed seeds control per-board variation and irregular thatch.

From the Shen repository root, with the existing Godot 4.3 setup:

```sh
sh 1.0/build_support/godot.sh --path "$PWD/assets/shen/huts" --script res://generate.gd
```

This opens a temporary render window and overwrites the generated GLBs,
procedural PNGs, manifest and previews. A working graphical session is needed
for previews; do not use `--headless` for this command. No Blender installation,
application build, plugin or network access is required once the source wood
maps are present.

The generator checks export and file-write errors, reimports both GLBs, checks
mesh attributes, finite positions, dimensions and embedded PBR maps, then
renders each reimported model. The current exports also passed the Khronos
glTF validator with **zero errors and zero warnings**. Its informational
messages concern the optional `GODOT_single_root` extension and unused UVs and
tangents on untextured materials.

## Materials and provenance

- **Geometry, thatch color/normal/roughness maps, material setup and previews:**
  authored procedurally for Shen by `generate.gd`. The generated PNGs are kept
  under `textures/`.
- **Timber:** based on ambientCG
  [Wood066](https://ambientcg.com/a/Wood066), downloaded 2026-12-22 (UTC) from
  [`Wood066_1K-JPG.zip`](https://ambientcg.com/get?file=Wood066_1K-JPG.zip).
  Archive SHA-256:
  `df2226dfec75777b4e4ad9db0694cfaf9a04588dcb8a4f9b4687d79fd3355c51`.
  The original 1024 x 1024 color, OpenGL normal and roughness JPGs are preserved
  in `textures/wood/`. The generator derives desaturated, faded color and higher
  roughness PNGs for weathered outdoor timber; the normal map is unchanged.
  These source textures and their derivatives are **CC0 1.0 Universal**.
  See [the license](./textures/wood/LICENSE-CC0.txt) and
  [ambientCG's license information](https://docs.ambientcg.com/license/).

The ambientCG license does not set a new license for Shen's original geometry
or source code. No repository-wide licensing terms are changed here.
