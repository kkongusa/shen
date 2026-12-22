# Asset library

Assets are organized by creator and pack. The build copies the
selected palms, huts, rocks and vines used by island generation into the
generated Godot project. When using another model, include its referenced
buffers and textures as well.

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
previews and deterministic regeneration source. They are standalone assets and
are not yet used by island population.
