# Command-line utilities

## Canonicalize a MIDI medley

From the Shen repository root, run:

```sh
python3 tools/canonicalize_midi.py /path/to/medley.mid
```

The script requires Python 3 and no third-party packages. It leaves the original
file untouched and creates `medley_canonicalized.mid` and
`medley_canonicalized_songs.txt` alongside it. The text file lists the first note
of each detected song in `HH:MM:SS.mmm` format. Existing output files are never
overwritten; move or rename them before rerunning.

By default, note-free intervals of at least **2 seconds** are treated as song
boundaries and normalized to **3 seconds**. Leading and trailing silence are
trimmed. Both settings can be changed:

```sh
python3 tools/canonicalize_midi.py /path/to/medley.mid --gap 4 --min-silence 2.5
```

Detected intervals shorter than the requested gap are lengthened; longer ones
are shortened. MIDI tick resolution limits the exact interval, and the text
file reports the actual output times. If the file contains a complete, matching
set of `01 - Title` / `END 01 - Title` MIDI markers enclosing all notes, these
markers define song boundaries regardless of the detection threshold and prevent
long rests within a song from becoming false boundaries. Adjacent marked songs
must not share a MIDI tick. Use `--boundary-mode silence` to ignore markers.
Without matching markers, a long
rest inside a song is indistinguishable from a gap between songs; inspect the
listing and increase `--min-silence` if needed.

The tool supports Standard MIDI format 0 and synchronous format 1, including
tempo changes, SMPTE timing, overlapping notes, sustain and sostenuto pedals.
It preserves tracks and non-note events; tempo events are placed in the first
track, and events inside removed silence are moved to its beginning. Actual
soundfont decay, reverb, and other audio tails cannot be inferred from MIDI.
Files with unfinished sounding notes or the unsupported Hold 2 pedal are
rejected rather than guessing where silence begins.

Run the utility tests with:

```sh
python3 -m unittest discover -s tools/tests -v
```
