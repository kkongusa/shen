# NASA Deep Star Maps 2020

The celestial-coordinate 4K OpenEXR maps are NASA Scientific Visualization
Studio's Deep Star Maps 2020, downloaded without modification:

- [Source, catalog provenance and credits](https://science.nasa.gov/svs/deep-star-maps-2020/)
- [Full celestial map](https://assets.science.nasa.gov/content/dam/science/cds/svs/a000000/a004800/a004851/starmap_2020_4k.exr)
- [Bright-star celestial map](https://assets.science.nasa.gov/content/dam/science/cds/svs/a000000/a004800/a004851/hiptyc_2020_4k.exr)
- `starmap_2020_4k.exr` SHA-256: `69b841cd048c2ef35543eb1c5819b322530e78aa4b0cab97ec1de3ef56a4ddcd`
- `hiptyc_2020_4k.exr` SHA-256: `3de43bdd83e26662ee29d82bdc97a19cd343879f1bd1b36cae7351ad75e2cd5d`
- `star_phases_4k.png` SHA-256: `76a520f4ed850d834b83efb3ab43f69347cc0b08d39d4caae96f007f393b6fbb`

`star_phases_4k.png` is Shen's derived, per-component twinkle map. It can be
regenerated from the bright-star map with Node.js and ImageMagick:

```sh
node 1.0/build_support/generate-star-phases.mjs assets/stars/hiptyc_2020_4k.exr assets/stars/star_phases_4k.png
```

At this resolution close or overlapping stars can form one component, and
very faint stars remain static. The map is a visual approximation, not a
catalog of individually identified stars.

Credit: NASA Scientific Visualization Studio, visualization by Ernie Wright
(USRA). The source describes its use of Hipparcos, Tycho, Gaia, Yale and
other catalog data. This is NASA imagery, not a CC0 asset; follow the
[NASA media usage guidelines](https://www.nasa.gov/nasa-brand-center/images-and-media/),
acknowledge NASA, and do not imply endorsement. NASA's guidelines exclude
separately identified third-party copyrighted material. The
[ESA archive terms](https://www.cosmos.esa.int/web/esdc/terms-and-conditions)
also restrict commercial use of data obtained from its archives; check all
applicable rights and permissions before commercial redistribution.
