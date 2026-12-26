# Asset library

Source assets are shared by Shen 1.0 and future 2.0 components and organized by
creator and pack. Keep published files immutable: add revisions under new paths
rather than overwriting assets used by existing scenes. Each application owns
its catalog and import settings and stages assets into a separate generated
Godot project; do not share engine-generated import caches.

The 1.0 build copies the models and materials registered
in the [island catalog](../1.0/src/island_assets.json) into the generated Godot
project, including referenced glTF buffers and textures. In Island Details,
**Choose assets & materials...** provides clickable, rendered thumbnails grouped
by Huts, Palms, Plants, Rocks, Mountains & cliffs and Inland slopes.
Choices apply with **Generate island**.

## Adding a placeable model

1. Keep the model and its license/provenance under the appropriate creator/pack
   directory. Use a self-contained GLB or glTF with relative buffer/image paths.
2. Register the source directory and display label in `sources` in the
   [catalog](../1.0/src/island_assets.json), then add an `assets` entry with a unique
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

## Cloud figurines

[`figurines/buddha/meshy-conductor/`](./figurines/buddha/meshy-conductor/) contains
a user-provided Meshy Buddha conductor, its original FBX/textures and a portable,
textured GLB. Shen 1.0 stages this model separately from the island catalog.
Choose it in **Clouds > Appearance > Figurine on cloud**; adjust height, heading
and seat offset there. Existing Buddha master PNGs remain reference images, not
automatically discovered 3D assets. See the pack documentation for model details
and the unverified redistribution-license status.

## Adding a terrain material

Keep its maps and provenance under the creator/pack directory, then add a
catalog entry with a stable `id`, `kind` (`mountain` or `inland`), `source`,
display `name`, `file` prefix and positive `tile_metres` scale.
For example, `file: "rock030/Rock030_1K-JPG"` names maps ending in `_Color.jpg`,
`_NormalGL.jpg`, `_Roughness.jpg` and `_AmbientOcclusion.jpg`. All four are required.
`make all` stages them with mipmaps and makes the material available in its
gallery category. Its sphere preview and the island use the same triplanar PBR
shader. Materials are separate from population models and work without
population enabled. Beach sand retains its existing independent checkbox.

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

[`ambientcg/`](./ambientcg/) contains CC0 1K beach-sand, cliff-rock and grass/soil
material maps with source URLs, archive checksums and licensing. Shen optionally
uses them on the corresponding terrain zones. See the
[material inventory](./ambientcg/README.md).

## Shen

[`shen/`](./shen/) holds original, authored assets. The
[tropical huts](./shen/huts/README.md) include portable PBR GLBs, rendered
previews and deterministic regeneration source. Both huts are integrated into
island generation through the Huts thumbnail gallery; choose them explicitly
instead of Original mix. These detailed models need level ground and cost more
to render than the low-poly Quaternius huts.

## Versilian sampled mallets

[`versilian/vcsl/`](./versilian/vcsl/) contains CC0 xylophone and marimba recordings
from Versilian Studios / Sam Gossner. Shen's 88-note hail instrument uses their
recorded dynamics and pitch-mapped stereo samples. The pack documentation covers
the research/selection tradeoff, actual recorded ranges, pitch extensions,
provenance, license and reproducible download. The build verifies and stages
only this mallet subset; it does not download the full VCSL library.

## FreePats upright piano

[`freepats/upright-piano-kw/`](./freepats/upright-piano-kw/) contains CC0
upright-piano recordings in two velocity layers, with their original mapping,
license and checksums. Shen 1.0 stages them for the upright piano instrument.

## Nox_Sound water impacts

[`nox-sound/stone-water/`](./nox-sound/stone-water/) contains two CC0 recordings
of stones hitting water and a quieter, -18 dBFS peak-normalized derivative of
take 02 used by Shen's water impacts. The source WAVs are decoded from public
high-quality MP3 previews, not the original lossless downloads. Source previews,
license, checksums, processing instructions and research notes are included.

## NASA celestial maps

[`stars/`](./stars/) contains NASA's 4K Deep Star Maps and Shen's derived
twinkle-phase map, with source, checksums and reuse information. Shen 1.0
stages these locally for its optional weather-sky stars.
