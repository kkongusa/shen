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

Downloaded 2026-12-22 (UTC). Each directory retains the 1024 x 1024 color,
OpenGL normal, roughness, ambient occlusion and displacement JPG maps. The
archives, DirectX normal duplicates, preview renders and DCC material files
are omitted. The retained files are small enough for ordinary Git storage.

SHA-256 of the downloaded archives:

```text
b325ec2f167dce95a0fabc61a2104641288cf20915419578c3efdb46200c563e  Ground054_1K-JPG.zip
2fd0bc2d214e2487c19062ed0798a85dd135b41cfc12bbaed42d5acae238f989  Rock030_1K-JPG.zip
```

The build copies only the four sand maps currently used by Shen into
`res://island_materials/sand/`. Displacement is retained for future use and
does not alter terrain. The rock material is stored for future integration;
it does not yet replace island rock colors or the placed rock models.

In **Island > Details...**, enable **Use ambientCG beach sand**. The material
tiles every 3.5 island-local metres (the source scan's footprint) and blends
into the existing vegetation and rock shading. The Sand color picker applies
when the texture option is disabled. See the application README for settings
and offline take behavior.
