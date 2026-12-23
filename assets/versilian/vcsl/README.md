# VCSL sampled mallets

Original, unmodified recordings from **Versilian Studios / Sam Gossner's
Versilian Community Sample Library (VCSL)**, pinned to commit
`c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e`:

- [Project and licensing statement](https://github.com/sgossner/VCSL/tree/c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e).
- [Marimba recordings](https://github.com/sgossner/VCSL/tree/c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e/Idiophones/Struck%20Idiophones/Marimba).
- [Medium-mallet xylophone recordings](https://github.com/sgossner/VCSL/tree/c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e/Idiophones/Struck%20Idiophones/Xylophone/Medium%20Mallets).

## License and redistribution

The sounds are **CC0 1.0**, including use in commercial software. The full
upstream license is preserved in [LICENSE-CC0.txt](./LICENSE-CC0.txt), and the
upstream project notice is preserved in [UPSTREAM-README.md](./UPSTREAM-README.md).
Attribution is not required by CC0, but Shen credits the creators here and in
its instrument UI. These recordings are not represented as original Shen work.
No samples with noncommercial or share-alike conditions are included.

## Included recordings and playback

- **Xylophone:** 16 WAV files, 8 sounding root pitches G4-C8 (MIDI 67-108),
  with recorded **pp/ff** layers.
- **Marimba:** 30 WAV files, 10 sounding root pitches F2-C7 (MIDI 41-96),
  with recorded **soft/medium/loud** layers.
- Total WAV size: **40,288,086 bytes** (approximately 38.4 MiB).
- These subsets have **one take per pitch/dynamic**, not round robins.
- Original recordings are unmodified stereo 24-bit / 44.1 kHz PCM, including
  their attacks and decay. Godot 4.3 imports them as 16-bit PCM resources;
  no MP3/Vorbis compression is used. The original 24-bit files are retained here.

[catalog.json](./catalog.json) maps **sounding MIDI pitch**, not the octave
printed in the filename. For example, `F1` marimba sounds at F2/MIDI 41 and
`G3` xylophone at G4/MIDI 67. Using filename octaves directly would play an
octave too high. The upstream VSCO xylophone SFZ also uses a transposing mapping;
Shen deliberately uses concert pitch instead.

Shen selects the closest sampled root within the impact's velocity layer and
resamples by `2^((target_midi - root_midi)/12)`. Velocity splits are integration
choices: xylophone 1-63 / 64-127, marimba 1-42 / 43-84 / 85-127. Impact speed
also controls gain. There is no randomized pitch detuning.

Marimba playback adds gain compensation calibrated against xylophone's attack
and early-decay energy over C4-C7 at matching MIDI velocities: **+18 dB** for
1-42, **+8 dB** for 43-63, **+22 dB** for 64-84, and **+12 dB** for 85-127.
The extra boundary at 64 follows xylophone's pp/ff split; marimba still selects
its original three recorded timbres. Velocity gain remains active, and no
source WAV is rewritten or individually peak-normalized. Spatial gain ceilings
include this compensation, while the shared instrument limiter remains in
place. The integration test compares mixed collision audio across a seven-note
C4-C7 phrase at four velocities, requiring bank levels within 3 dB; individual
notes can still differ because these are distinct acoustic instruments.

All 88 keys A0-C8 are playable, but this is **not an 88-key acoustic instrument
recorded note-by-note**. Sparse roots require pitch shifting even between
recorded pitches; extreme notes outside the source range are creative
extensions, especially the lowest xylophone notes. Marimba offers a more natural
bass choice. Bar geometry is a nominal uniform wooden-beam model, not an
acoustic simulation or manufacturing specification.

## Research and selection

VCSL was selected for its real recorded attacks/tails, stereo samples, multiple
recorded dynamics, modest download size, and explicit CC0 sample-redistribution
permission. Alternatives considered:

- [VSCO 2 Community Edition](https://github.com/sgossner/VSCO-2-CE): also CC0,
  but its corresponding mallets contain only one recorded dynamic. VCSL
  includes those loud recordings plus quieter layers and is preferable here.
- [University of Iowa MIS marimba](https://theremin.music.uiowa.edu/Mismarimba.html):
  extensive three-dynamic recordings, but its broad
  [usage permission](https://theremin.music.uiowa.edu/MIS.html) does not expressly
  address redistributing the underlying samples. Not bundled without clarification.
- [Virtual Playing Orchestra](https://virtualplaying.com/virtual-playing-orchestra/):
  xylophone has alternate takes, but the inspected NoBudgetOrch sample subset
  uses CC BY-SA 4.0, and the project's derived-library terms are less suitable
  for straightforward, permissive redistribution. Not bundled.

This is a quality/licensing tradeoff, not a claim that VCSL is the best commercial
mallet library. These samples do not offer numerous microphone choices, many
velocity layers, or alternate takes.

## Reproducing and verifying the download

From the repository root:

```sh
node 1.0/build_support/fetch-mallet-samples.mjs
make all
```

The fetcher downloads only these 46 WAVs and the upstream license/notices at
the pinned commit, not the full VCSL archive. [sources.json](./sources.json)
records each direct source URL, byte count and SHA-256. Normal builds are
offline: the staging script verifies those checksums and copies the WAVs,
mapping, license and notices into the generated Godot project. Missing or
changed assets fail the build; the live instrument reports missing/unreadable
resources explicitly rather than silently reverting to synthetic tones.
