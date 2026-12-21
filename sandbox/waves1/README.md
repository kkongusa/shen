# Music Ocean prototype

An application built around the separate [GodotOceanWaves](https://github.com/2Retr0/GodotOceanWaves) project.
Choose between MIDI-driven animation with matching audio and audio-reactive animation
driven directly by a WAV file. Both change wave displacement and foam while the ocean
simulation continues.

## Setup and run

Requires Godot 4.3 with a Vulkan-capable GPU and Node.js (only for creating the demo).
From this directory:

```sh
sh setup.sh
flatpak run org.godotengine.GodotSharp --editor --path "$PWD"
```

In the editor, wait for the import to complete, then press **F5**. Select
**Audio reactive (WAV only)** and click **Play**, or select MIDI mode to use the
original note-based animation. The generated 16-second demo is included by setup;
it is synthesized locally, with no external music or soundfonts.

`setup.sh` copies the existing `../../../GodotOceanWaves` checkout into ignored local
dependency files so Godot's hard-coded `res://assets` and `res://addons` paths work
without changing the original checkout. It includes local uncommitted changes from
that checkout. Pass another ocean checkout as the first argument if desired. Setup
refuses to overwrite existing dependency files or demo files. To update the library,
move the generated `assets`, `addons`, `main.gd`, `ocean_demo.tscn`,
`OCEAN-LICENSE.txt`, `OCEAN-README.md`, `demo.mid`, and `demo.wav` out of this directory
first, then rerun setup. The copied license and README include the upstream MIT notice
and additional attributions; retain the applicable notices when distributing files.

## Own music

For **audio-reactive mode**, select **Audio reactive (WAV only)**, use **Choose WAV**
and press **Play**. No MIDI file is needed. The prototype measures full-spectrum
loudness (RMS) in short windows of the WAV, then smooths the response; it does not
identify individual notes or beats. It accepts uncompressed 8- or 16-bit PCM WAV,
mono or stereo. MP3, compressed WAV, and microphone input are not supported.

For **MIDI mode**, use **Choose MIDI** and **Choose WAV** to select a Standard MIDI
format 0 or 1 file and a supported WAV rendered from the same arrangement. Both must start
at the same musical instant and use matching tempos; there is no automatic offset or
tempo matching. Press **Play** to restart from the beginning. Playback clock drives
the visuals; output latency and frame rate can still introduce timing differences.
The loader supports tempo changes and simultaneous tracks; SMPTE-timed MIDI and format 2
are not supported. Bass notes up to MIDI 60 pulse the water; velocity sets their
strength, percussion channel 10 is ignored, and sound comes from the WAV.

### Shaping the response

**Smoothing** controls how slowly the waves rise and settle in either mode. Start
around 1.5–3 seconds for a mellow response; increase it for longer musical swells.
Zero follows notes or loudness immediately. This is a time constant: after a constant
change, the response covers about 63% of the difference in the selected time.

**Wave strength** controls the maximum extra wave height: 0 disables the musical
effect, 0.8 allows up to 1.8 times the baseline displacement, and 5 allows up to
6 times. Strong settings are artistic exaggeration, not a physical tsunami model.
Foam is capped at 10. Adjust both controls during playback; long smoothing can make
the waves lag behind fast passages. WAV mode reacts to recorded loudness, so a heavily
compressed recording may show less contrast between mellow and loud sections.
Stop or switching modes immediately restores the baseline.

**Ocean and wind** adjusts the two original ambient loops together; **Music / WAV**
adjusts the selected WAV independently. Set either slider to 0% to mute it completely.
Both loops continue when music is stopped. The original ocean project varies their
relative levels based on wind settings; the music-driven wave height does not itself
change those wind settings. Music still drives the visuals when its audio is muted.
The ambient default is 10% and the WAV default is 100%. Very high ambient settings
may cause clipping because the original ocean sound can be amplified.

Camera: hold right mouse button to look, W/A/S/D to move, Q/E up/down,
Shift to speed up, mouse wheel to change speed. Ctrl+H toggles the underlying
ocean settings; Ctrl+F toggles fullscreen.

The simulation runs on the GPU. Use a graphical session with Vulkan; headless mode
cannot show or validate the ocean. The music controller adjusts the existing
displacement and foam parameters without replacing the wave generator.

To run the MIDI, WAV, and live ocean integration checks after importing:

```sh
flatpak run org.godotengine.GodotSharp --path "$PWD" --script res://tests/prototype_test.gd
```
