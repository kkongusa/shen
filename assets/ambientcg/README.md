# ambientCG materials

These are unmodified texture maps from [ambientCG](https://ambientcg.com),
licensed under [CC0 1.0 Universal](./LICENSE-CC0.txt). Redistribution, modification
and commercial use are permitted; attribution is not required.
[License information](https://docs.ambientcg.com/license/).

## Materials

| Directory | Source | Download |
| --- | --- | --- |
| `ground054/` | [Ground054 beach sand](https://ambientcg.com/a/Ground054) | [Ground054_1K-JPG.zip](https://ambientcg.com/get?file=Ground054_1K-JPG.zip), 8,674,949 bytes |
| `rock030/` | [Rock030](https://ambientcg.com/a/Rock030) | [Rock030_1K-JPG.zip](https://ambientcg.com/get?file=Rock030_1K-JPG.zip), 9,677,446 bytes |
| `ground037/` | [Ground037 grass, moss and soil](https://ambientcg.com/a/Ground037) | [Ground037_1K-JPG.zip](https://ambientcg.com/get?file=Ground037_1K-JPG.zip), 10,574,958 bytes |

Downloaded 2026-12-22 (UTC). Each directory retains the 1024 x 1024 color,
OpenGL normal, roughness, ambient occlusion and displacement JPG maps. The
archives, DirectX normal duplicates, preview renders and DCC material files
are omitted. The retained files are small enough for ordinary Git storage.

SHA-256 of the downloaded archives:

```text
b325ec2f167dce95a0fabc61a2104641288cf20915419578c3efdb46200c563e  Ground054_1K-JPG.zip
2fd0bc2d214e2487c19062ed0798a85dd135b41cfc12bbaed42d5acae238f989  Rock030_1K-JPG.zip
4e69db2b7251b1736fa70fe6fe4ab80d64bd220117dd5dd4c7caaead51c2574e  Ground037_1K-JPG.zip
```

The build copies four maps per material (color, OpenGL normal, roughness and AO).
Sand is staged under `res://island_materials/sand/`; registered mountain/inland
maps are staged under `res://island_assets/ambientcg/`. Mipmap generation is
explicitly enabled during staging, including on first import, to avoid distant
texture shimmer. Displacement maps are retained for future use and do not alter
terrain. These materials do not replace the materials of placed object models.

In **Island > Details...**, enable **Use ambientCG beach sand**. The material
tiles every 3.5 island-local metres (the source scan's footprint) and blends
into the existing vegetation and rock shading. The Sand color picker applies
when the texture option is disabled. See the application README for settings
and offline take behavior.

In **Island > Details... > Choose assets & materials...**, select:

- **Mountains & cliffs > Cliff rock - Rock030** for exposed rocky terrain.
  Rock030 is a procedural PBR material, not a photogrammetry scan. The default
  tile width is an artistic choice of 4 island-local metres.
- **Inland slopes > Grass / soil - Ground037** for vegetated terrain.
  Ground037 is a photogrammetry material with a source footprint of about
  2.1 x 2.1 metres, used as the tile size.

Click **Done**, then **Generate island**. Both categories use triplanar color,
normal, roughness and AO mapping with broad color variation and slope/height
blending into existing terrain zones. Material spheres in the gallery use the
same shader as the island. Choices are independent, work with population
disabled, and are saved with settings and offline takes after generation.
**Original color** retains the old color-picker shading and is the default for
both categories, including when opening old files.

These are surface treatments, not erosion or mesh displacement. They do not
change the mountain silhouette, terrain heights, shoreline or asset placement.
