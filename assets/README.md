# Asset library

Assets are organized by creator and pack. The build copies the models registered
in the [population catalog](../src/island_assets.json) into the generated Godot
project, including referenced glTF buffers and textures. In Island Details,
**Choose population assets...** provides clickable, rendered thumbnails grouped
by Huts, Palms, Plants and Rocks. Choices apply with **Generate island**.

## Adding a placeable model

1. Keep the model and its license/provenance under the appropriate creator/pack
   directory. Use a self-contained GLB or glTF with relative buffer/image paths.
2. Register the source directory and display label in `sources` in the
   [catalog](../src/island_assets.json), then add an `assets` entry with a unique
   stable ID, `kind` (`house`, `palm`, `foliage` or `rock`), source, filename and
   display name. IDs are stored in settings/takes; do not rename existing IDs.
3. Use the existing scale range for palms, plants or rocks. Huts use the first
   scale value as a fixed scale. Optional `pitch_degrees` and `offset_y` correct
   orientation/pivot differences. A hut's `footprint` gives X/Z half-extents in
   metres **after scaling**, including roof overhang, for spacing.
   Optional `ground_footprint` gives deck/steps half-extents; these use a 3x3
   terrain check and ground the pivot at the lowest sampled height. `fit_span`
   limits terrain height variation and `embed` controls slight ground embedding.
   Without a ground footprint, huts retain the original corner-fit behavior.
4. Run `make all`; registered models appear automatically in the gallery.
   Test orientation, footprint, ground fit and density in the application.
   New files are not discovered by scanning arbitrary folders at runtime.

The default **Original mix** intentionally retains the previous three variants
per category. New registrations become explicit choices without changing older
islands. Modular walls/roofs are not complete huts and are not listed as such.

## Quaternius

- `quaternius/pirate-kit`: [Pirate Kit](https://quaternius.com/packs/piratekit.html)
  models, distributed by the third-party
  [quaternius-pirate-kit](https://github.com/SGTpepperoni94/quaternius-pirate-kit)
  repository at commit `4c95d8d5767a65e857fa1d7a9297f5718af63238`.
  The creator lists the models as CC0. The repository also contains an audio
  file whose origin and license have not been verified; do not use or
  redistribute it without confirming those details. It is ignored by Git.
- `quaternius/medieval-village-megakit`: the glTF-only free subset of the
  [Medieval Village MegaKit](https://quaternius.com/packs/medievalvillagemegakit.html),
  distributed by the third-party
  [gltf-medieval-village-megakit](https://github.com/J-Ponzo/gltf-medieval-village-megakit)
  repository at commit `21104b4045261c28fc312360841ed1a7b0ac8782`.
  The models are CC0; see the included license.

The pack directories contain snapshots, not nested Git repositories. Keep
source and license information with any additional packs.

## ambientCG

[`ambientcg/`](./ambientcg/) contains CC0 1K beach-sand and rock material maps
with source URLs, archive checksums and licensing. Shen optionally uses the
sand material on sandy island terrain; the rock material is stored for future
use. See the [material inventory](./ambientcg/README.md).

## Shen

[`shen/`](./shen/) holds original, authored assets. The
[tropical huts](./shen/huts/README.md) include portable PBR GLBs, rendered
previews and deterministic regeneration source. Both huts are integrated into
island generation through the Huts thumbnail gallery; choose them explicitly
instead of Original mix. These detailed models need level ground and cost more
to render than the low-poly Quaternius huts.
