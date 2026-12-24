# Stone-in-water splashes

Two recordings by **Nox_Sound**, described by the author as "Sound of stone
impacting water", recorded with a Zoom H5. A quieter derivative of take 02 is
Shen's active hail-to-water sound, not a ground impact or synthesized effect.

## Active normalized sample

[stone-water-02-soft.wav](./stone-water-02-soft.wav) is the runtime sample:
48 kHz mono 16-bit PCM, 2.014 seconds long, with a **-18 dBFS sample peak**.
It is **16.083 dB quieter** than the unchanged audition copy (whose peak is
-1.917 dBFS). This is conservative peak normalization for a transient effect,
not normalization up to full scale or dynamic loudness compression.

Only the first 20 ms of near-silence are removed, leaving approximately 2 ms
before the audible attack. The complete remaining water/bubble tail is retained;
there is no pitch shifting, denoising, reverb or additional processing.
Velocity scaling, distance attenuation and the existing splash-bus limiter
still apply during playback. Thirty-two splash voices can overlap.

Reproduce the prepared sample from this directory without overwriting it:

```sh
ffmpeg -nostdin -n -i stone-water-02.wav -map_metadata -1 \
  -af 'atrim=start=0.02,asetpts=PTS-STARTPTS,volume=-16.082782dB' \
  -c:a pcm_s16le stone-water-02-soft.wav
```

## Audition these files

| File | Duration | Source recording |
| --- | --- | --- |
| [stone-water-01.wav](./stone-water-01.wav) | 1.682 s | [Foley_Impact_Stone_Water_01.wav, #479071](https://freesound.org/people/Nox_Sound/sounds/479071/) |
| [stone-water-02.wav](./stone-water-02.wav) | 2.034 s | [Foley_Impact_Stone_Water_02.wav, #479070](https://freesound.org/people/Nox_Sound/sounds/479070/) |

Both local WAVs are **48 kHz, mono, 16-bit PCM**. No gain adjustment, trimming,
pitch shifting, filtering or reverb was applied. Take 02 has the shorter
near-silent lead-in (about 22 ms versus 56 ms for take 01, measured at -50 dBFS),
so it is a useful first candidate for collision-triggered playback. This is a
technical starting point, not a listening-based ranking. Audition both.

These are **decoded copies of Freesound's public high-quality MP3 previews**,
not the original lossless 24-bit WAV downloads. Decoding to WAV does not recover
information lost in MP3 compression. The original source pages advertise
48 kHz / 24-bit mono WAVs; Freesound requires login to download those originals.
The exact downloaded previews are preserved under [previews/](./previews/).

## License and provenance

- **CC0 1.0 Universal**: commercial use, modification and redistribution are
  permitted without mandatory attribution. No noncommercial or share-alike
  condition applies. Creator credit is retained voluntarily.
- Creator: [Nox_Sound](https://freesound.org/people/Nox_Sound/).
- Source collection: [Pack - Foley](https://freesound.org/people/Nox_Sound/packs/29890/).
- The [take 02 page](https://freesound.org/people/Nox_Sound/sounds/479070/)
  explicitly displays Creative Commons 0 and commercial-use permission.
  Both takes are listed by Freesound's
  [CC0-filtered stone/water search within this pack](https://freesound.org/search/?q=stone+water&f=license%3A%22Creative+Commons+0%22+pack_grouping%3A%2229890_Pack+-+Foley%22).
- Full legal text: [LICENSE-CC0.txt](./LICENSE-CC0.txt); official
  [CC0 deed](https://creativecommons.org/publicdomain/zero/1.0/).
- Retrieved on 2026-12-24 UTC.

Public preview downloads:

- Take 01: <https://cdn.freesound.org/previews/479/479071_9250976-hq.mp3>
- Take 02: <https://cdn.freesound.org/previews/479/479070_9250976-hq.mp3>

SHA-256:

```text
bda71e23353072352d29d44e0615a37af8791b7c93dbc2205b5e560a1315f0cb  previews/479071-hq.mp3
f502ed1ac3de2d7308b07d249b9bb32a1f4e82e5d6a2dbfc85704007d12204a9  previews/479070-hq.mp3
1723634390be220aa750b14c289014a45d15d598276ada4b21e21f419e2e63f8  stone-water-01.wav
0c9be55753e10fe91bb63fcef3f85648041471493b68f7ebee02d7b3719d54f4  stone-water-02.wav
b80c92374224b2826a9036f14c13f4baff255ed15cd44d9bfd342e886e75255d  stone-water-02-soft.wav
```

Recreate a WAV from its preserved preview, without overwriting an existing file:

```sh
ffmpeg -nostdin -n -i previews/479070-hq.mp3 -map_metadata -1 \
  -c:a pcm_s16le stone-water-02.wav
```

## Research and integration status

Also considered:

- [ezwa's six short water splashes](https://opengameart.org/content/6-short-water-splashes):
  CC0, with small lossless FLAC recordings, but the upstream notes identify
  their source as emptying a syringe into water rather than stone impacts.
- [rubberduck's 40 water/splash/slime effects](https://opengameart.org/content/40-cc0-water-splash-slime-sfx):
  CC0, but a broader mixed-effects pack rather than explicitly recorded
  stone-in-water impacts.

Only the two stone-impact sources and the prepared take 02 derivative are
bundled here; synthetic generation was unnecessary. The user selected take 02
after auditioning it. Original files remain immutable.

The 1.0 build stages only `stone-water-02-soft.wav` and the CC0 license under
`res://water_samples/`. Water contacts use this imported WAV instead of the
previous synthesized splash, including live MIDI and captured performance audio.
