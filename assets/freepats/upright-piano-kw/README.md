# Upright Piano KW

These are the unmodified WAV recordings and SFZ mapping from FreePats'
**Upright Piano KW**, version 2022-02-21, recorded from a Kawai upright piano.
They are dedicated to the public domain under CC0 1.0; the original license
and upstream notice are included here. The recordings are not a Yamaha YUS5.

Source: <https://freepats.zenvoid.org/Piano/acoustic-grand-piano.html>

The source archive `UprightPianoKW-SFZ-20220221.7z` has SHA-256
`40d68616b4628c96eb1cdc79c07526311d387894b263de274693483864651b11`.
`SHA256SUMS` pins the extracted WAV files. The archive's photograph is not used.
The low and high velocity layers cover A0 through C8. The build rewrites the
WAVE extensible headers to standard PCM headers for Godot 4.3 without changing
the audio samples. The runtime does not implement the SFZ's loops or filters;
it plays the original recorded tails.
