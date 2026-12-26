# Meshy Buddha conductor

User-provided Meshy model from
`Meshy_AI_Buddha_Conductor_Game_Model_20261226_texture.zip` (26 December 2026).
Archive SHA-256:
`2674a16b551f3f4506a07ca2f2418bc331a21118c054673077964e0c5f165f79`.

The unchanged FBX 7400 and four 2048x2048 PNG maps are preserved in `source/`.
Do not overwrite the existing Buddha master reference images in the parent folder.

`buddha_conductor.glb` is the Godot-ready, self-contained derivative. Godot 4.3's
FBX importer reads the model at 2 metres tall, with a bottom-centred origin:
approximately 1.324 x 2.000 x 1.324 metres. It has one mesh, 26,330 imported
vertices and 13,095 triangles, with no skeleton or animation.

The derivative was exported through Godot 4.3 `GLTFDocument`. A StandardMaterial3D
explicitly binds the supplied albedo, normal, metallic and roughness maps;
metallic/roughness use the red channel with scalar multipliers of 1. The FBX
importer alone omitted the latter two maps. The GLB embeds all required images,
with glTF's packed metallic/roughness representation, and requires no external files.

The Shen 1.0 build stages only the GLB and this documentation. In **Clouds >
Appearance**, choose **Buddha conductor** for any cloud. The runtime uniformly
scales it to the requested height (10 metres by default), centres the base and
places it at the upper cloud surface. Heading, seat offset, local X/Y/Z offsets
and full X/Y/Z rotation around the base centre are adjustable.
This is a static decorative model, not an animated or MIDI-reactive performer.

## Licensing

The archive contains no license or attribution document. No CC0 or other
redistribution license is inferred. Confirm the Meshy account/plan terms and
rights to the supplied inputs before publicly distributing the source or GLB.
Keep that information with this pack when available.
