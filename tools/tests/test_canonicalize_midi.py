from collections import Counter
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import canonicalize_midi as tool


def vlq(value):
    result = [value & 127]
    while value >= 128:
        value //= 128
        result.insert(0, (value & 127) | 128)
    return bytes(result)


def meta(kind, content):
    return bytes((0xFF, kind)) + vlq(len(content)) + content


def make_midi(tracks, division=100):
    result = bytearray(b"MThd\x00\x00\x00\x06")
    result.extend((1 if len(tracks) > 1 else 0).to_bytes(2, "big"))
    result.extend(len(tracks).to_bytes(2, "big"))
    result.extend(division.to_bytes(2, "big"))
    for entries in tracks:
        content = bytearray()
        previous = 0
        for tick, message in entries:
            content.extend(vlq(tick - previous))
            content.extend(message)
            previous = tick
        content.extend(b"\x00\xff\x2f\x00")
        result.extend(b"MTrk" + len(content).to_bytes(4, "big") + content)
    return bytes(result)


def timed_events(data):
    midi = tool.parse_midi(data)
    events = sorted((event for track in midi.tracks for event in track), key=tool._event_key)
    tick = 0
    seconds = 0.0
    tempo = 500000
    result = []
    for event in events:
        seconds += (event.tick - tick) * (
            midi.seconds_per_tick or tempo / (midi.division * 1_000_000)
        )
        tick = event.tick
        result.append((seconds, event))
        if event.meta_type == 0x51:
            tempo = int.from_bytes(event.data, "big")
    return result


class CanonicalizeMidiTests(unittest.TestCase):
    def test_tempo_changes_sustain_trim_and_long_gap(self):
        source = make_midi([
            [(0, meta(0x51, (500000).to_bytes(3, "big"))),
             (300, meta(0x51, (1000000).to_bytes(3, "big"))),
             (500, meta(0x51, (250000).to_bytes(3, "big"))),
             (900, meta(0x51, (750000).to_bytes(3, "big"))),
             (1500, meta(0x01, b"trailing metadata"))],
            [(100, b"\xb0\x40\x7f"), (100, b"\x90\x3c\x64"),
             (200, b"\x80\x3c\x00"), (220, b"\xb0\x40\x00"),
             (1000, b"\x90\x3e\x64"), (1100, b"\x80\x3e\x00")],
        ])
        original = bytes(source)
        output, listing, starts = tool.canonicalize(source)
        self.assertEqual(source, original)
        self.assertEqual(len(tool.parse_midi(output).tracks), 2)
        self.assertEqual(len(starts), 2)
        self.assertAlmostEqual(starts[0], 0)
        self.assertAlmostEqual(starts[1], 3.6)
        events = timed_events(output)
        first_release = next(time for time, e in events if e.message == b"\xb0\x40\x00")
        second_note = next(time for time, e in events if e.message == b"\x90\x3e\x64")
        self.assertAlmostEqual(second_note - first_release, 3.0)
        self.assertAlmostEqual(max(time for time, _ in events), 4.35)
        self.assertIn("Song 02  00:00:03.600", listing)
        self.assertTrue(any(event.data == b"trailing metadata" for _, event in events))

    def test_short_detected_gap_is_extended(self):
        source = make_midi([[
            (100, b"\x90\x3c\x64"), (200, b"\x80\x3c\x00"),
            (700, b"\x90\x3e\x64"), (800, b"\x80\x3e\x00"),
        ]])
        output, _, starts = tool.canonicalize(source)
        self.assertEqual(len(starts), 2)
        self.assertAlmostEqual(starts[1], 3.5)
        events = timed_events(output)
        end = next(time for time, event in events if event.message == b"\x80\x3c\x00")
        second = next(time for time, event in events if event.message == b"\x90\x3e\x64")
        self.assertAlmostEqual(second - end, 3.0)

    def test_long_held_note_prevents_false_boundary(self):
        source = make_midi([
            [(0, b"\x90\x30\x64"), (1000, b"\x80\x30\x00")],
            [(100, b"\x91\x3c\x64"), (200, b"\x81\x3c\x00"),
             (800, b"\x91\x3e\x64"), (900, b"\x81\x3e\x00")],
        ])
        _, _, starts = tool.canonicalize(source)
        self.assertEqual(starts, [0.0])

    def test_sostenuto_only_holds_notes_already_down(self):
        source = make_midi([[
            (0, b"\x90\x3c\x64"), (10, b"\xb0\x42\x7f"),
            (20, b"\x80\x3c\x00"), (100, b"\x90\x3e\x64"),
            (150, b"\x80\x3e\x00"), (500, b"\xb0\x42\x00"),
            (950, b"\x90\x40\x64"), (1000, b"\x80\x40\x00"),
        ]])
        output, _, starts = tool.canonicalize(source)
        self.assertAlmostEqual(starts[1], 5.5)
        events = timed_events(output)
        pedal_up = next(time for time, event in events if event.message == b"\xb0\x42\x00")
        next_note = next(time for time, event in events if event.message == b"\x90\x40\x64")
        self.assertAlmostEqual(next_note - pedal_up, 3.0)
        only_new_note = make_midi([[
            (0, b"\xb0\x42\x7f"), (10, b"\x90\x3c\x64"), (20, b"\x80\x3c\x00"),
            (500, b"\xb0\x42\x00"), (500, b"\x90\x3e\x64"), (600, b"\x80\x3e\x00"),
        ]])
        self.assertEqual(len(tool.canonicalize(only_new_note)[2]), 2)

    def test_paired_markers_preserve_rests_and_report_names(self):
        source = make_midi([[
            (0, meta(6, b"01 - First")), (0, b"\x90\x3c\x64"),
            (100, b"\x80\x3c\x00"), (700, b"\x90\x3e\x64"),
            (800, b"\x80\x3e\x00"), (800, meta(6, b"END 01 - First")),
            (1800, meta(6, b"02 - Second")), (1800, b"\x90\x40\x64"),
            (1900, b"\x80\x40\x00"), (1900, meta(6, b"END 02 - Second")),
        ]])
        output, listing, starts = tool.canonicalize(source)
        self.assertEqual(len(starts), 2)
        self.assertAlmostEqual(starts[1], 7.0)
        self.assertIn("paired song markers", listing)
        self.assertIn("Song 02  00:00:07.000  Second", listing)
        self.assertEqual(len(tool.canonicalize(source, boundary_mode="silence")[2]), 3)
        self.assertEqual(len(tool.canonicalize(output)[2]), 2)

    def test_incomplete_markers_fall_back_to_silence(self):
        source = make_midi([[
            (0, meta(6, b"01 - First")), (0, b"\x90\x3c\x64"),
            (100, b"\x80\x3c\x00"), (700, b"\x90\x3e\x64"),
            (800, b"\x80\x3e\x00"),
        ]])
        _, listing, starts = tool.canonicalize(source)
        self.assertIn("Boundary detection: silence", listing)
        self.assertEqual(len(starts), 2)

    def test_markers_detect_short_gap_and_reject_shared_boundary_tick(self):
        def marked_songs(second_start):
            return make_midi([[
                (0, meta(6, b"01 - First")), (0, b"\x90\x3c\x64"),
                (100, b"\x80\x3c\x00"), (100, meta(6, b"END 01 - First")),
                (second_start, meta(6, b"02 - Second")), (second_start, b"\x90\x3e\x64"),
                (second_start + 100, b"\x80\x3e\x00"),
                (second_start + 100, meta(6, b"END 02 - Second")),
            ]])

        _, listing, starts = tool.canonicalize(marked_songs(200))
        self.assertIn("paired song markers", listing)
        self.assertEqual(starts, [0.0, 3.5])
        with self.assertRaisesRegex(ValueError, "share a MIDI tick"):
            tool.canonicalize(marked_songs(100))

    def test_smpte_timing_and_running_status(self):
        content = (b"\x00\x90\x3c\x64" + vlq(500) + b"\x3c\x00"
                   + vlq(2500) + b"\x3e\x64" + vlq(500) + b"\x3e\x00"
                   + b"\x00\xff\x2f\x00")
        source = (b"MThd\x00\x00\x00\x06\x00\x00\x00\x01"
                  + ((256 - 25) * 256 + 40).to_bytes(2, "big")
                  + b"MTrk" + len(content).to_bytes(4, "big") + content)
        output, _, starts = tool.canonicalize(source)
        self.assertAlmostEqual(starts[1], 3.5)
        events = timed_events(output)
        self.assertEqual(sum(event.status == 0x90 and event.data[1] > 0 for _, event in events), 2)

    def test_rejects_malformed_and_unfinished_files(self):
        with self.assertRaisesRegex(ValueError, "no complete sounding"):
            tool.canonicalize(make_midi([[(0, b"\xb0\x40\x00")]]))
        with self.assertRaisesRegex(ValueError, "sounding notes"):
            tool.canonicalize(make_midi([[(0, b"\x90\x3c\x64")]]))
        with self.assertRaisesRegex(ValueError, "sounding notes"):
            tool.canonicalize(make_midi([[
                (0, b"\xb0\x40\x7f"), (0, b"\x90\x3c\x64"), (100, b"\x80\x3c\x00"),
            ]]))
        with self.assertRaisesRegex(ValueError, "Hold 2"):
            tool.canonicalize(make_midi([[
                (0, b"\xb0\x45\x7f"), (0, b"\x90\x3c\x64"), (100, b"\x80\x3c\x00"),
            ]]))
        incomplete = bytearray(make_midi([[(0, b"\x90\x3c\x64")]])[:-4])
        incomplete[18:22] = (len(incomplete) - 22).to_bytes(4, "big")
        with self.assertRaisesRegex(ValueError, "end-of-track"):
            tool.parse_midi(incomplete)
        for value in (0, -1, float("inf"), float("nan")):
            with self.assertRaisesRegex(ValueError, "positive finite"):
                tool.canonicalize(make_midi([[(0, b"\x90\x3c\x64"), (1, b"\x80\x3c\x00")]]), gap=value)

    def test_cli_names_output_and_never_overwrites(self):
        source = make_midi([[(100, b"\x90\x3c\x64"), (200, b"\x80\x3c\x00")]])
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "song.v1.MID"
            path.write_bytes(source)
            command = [sys.executable, str(TOOLS / "canonicalize_midi.py"), str(path)]
            first = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(first.returncode, 0, first.stderr)
            midi = path.with_name("song.v1_canonicalized.MID")
            text = path.with_name("song.v1_canonicalized_songs.txt")
            self.assertTrue(midi.exists())
            self.assertIn("Song 01  00:00:00.000", text.read_text())
            generated = midi.read_bytes()
            second = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertNotEqual(second.returncode, 0)
            self.assertEqual(path.read_bytes(), source)
            self.assertEqual(midi.read_bytes(), generated)
            midi.unlink()
            third = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertNotEqual(third.returncode, 0)
            self.assertFalse(midi.exists())
            self.assertTrue(text.exists())

    def test_supplied_medley_uses_markers_and_exact_three_second_gaps(self):
        path = TOOLS.parent / "assets/midi/20261225_CHRISTMAS_SONGS.mid"
        source = path.read_bytes()
        output, _, starts = tool.canonicalize(source)
        self.assertEqual(len(starts), 16)
        original_midi = tool.parse_midi(source)
        original_events = sorted((e for track in original_midi.tracks for e in track), key=tool._event_key)
        original_sections = tool._marker_sections(original_events, tool._sounding_intervals(original_events))
        midi = tool.parse_midi(output)
        events = sorted((e for track in midi.tracks for e in track), key=tool._event_key)
        self.assertEqual(
            Counter(e.message for e in original_events if e.meta_type != 0x51),
            Counter(e.message for e in events if e.meta_type != 0x51),
        )
        sections = tool._marker_sections(events, tool._sounding_intervals(events))
        self.assertIsNotNone(sections)
        timeline = tool.TempoMap(midi, events)
        for previous, following in zip(sections, sections[1:]):
            self.assertAlmostEqual(timeline.seconds(following[0]) - timeline.seconds(previous[1]), 3.0)
        original_timeline = tool.TempoMap(original_midi, original_events)
        for original, normalized in zip(original_sections, sections):
            before = [(original_timeline.seconds(e.tick) - original_timeline.seconds(original[0]), e.message)
                      for e in original_events if 0x80 <= e.status < 0xF0 and original[0] <= e.tick <= original[1]]
            after = [(timeline.seconds(e.tick) - timeline.seconds(normalized[0]), e.message)
                     for e in events if 0x80 <= e.status < 0xF0 and normalized[0] <= e.tick <= normalized[1]]
            before_counts = Counter((round(time, 6), message) for time, message in before)
            after_counts = Counter((round(time, 6), message) for time, message in after)
            self.assertFalse(before_counts - after_counts)
            before_notes = Counter(item for item in before_counts.elements() if item[1][0] & 0xF0 in (0x80, 0x90))
            after_notes = Counter(item for item in after_counts.elements() if item[1][0] & 0xF0 in (0x80, 0x90))
            self.assertEqual(before_notes, after_notes)

    def test_cli_with_supplied_medley_and_custom_gap(self):
        source = (TOOLS.parent / "assets/midi/20261225_CHRISTMAS_SONGS.mid").read_bytes()
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "medley.mid"
            path.write_bytes(source)
            command = [sys.executable, str(TOOLS / "canonicalize_midi.py"), str(path), "--gap", "4"]
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(path.read_bytes(), source)
            midi_path = path.with_name("medley_canonicalized.mid")
            text_path = path.with_name("medley_canonicalized_songs.txt")
            generated = midi_path.read_bytes()
            listing = text_path.read_text()
            midi = tool.parse_midi(generated)
            events = sorted((e for track in midi.tracks for e in track), key=tool._event_key)
            sections = tool._marker_sections(events, tool._sounding_intervals(events))
            self.assertIsNotNone(sections)
            self.assertEqual(len(sections), 16)
            timeline = tool.TempoMap(midi, events)
            for index, (start, _, title) in enumerate(sections, 1):
                self.assertIn(f"Song {index:02}  {tool._format_time(timeline.seconds(start))}  {title}", listing)
            for previous, following in zip(sections, sections[1:]):
                self.assertAlmostEqual(timeline.seconds(following[0]) - timeline.seconds(previous[1]), 4.0)
            second = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertNotEqual(second.returncode, 0)
            self.assertEqual(midi_path.read_bytes(), generated)
            self.assertEqual(text_path.read_text(), listing)
            self.assertEqual(path.read_bytes(), source)


if __name__ == "__main__":
    unittest.main()
