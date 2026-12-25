#!/usr/bin/env python3
"""Normalize long MIDI silences without modifying the source file."""

from __future__ import annotations

import argparse
import bisect
import math
import os
import re
import sys
from contextlib import ExitStack
from dataclasses import dataclass
from pathlib import Path

MAX_FILE_SIZE = 64 * 1024 * 1024
MAX_DELTA = 0x0FFFFFFF
DEFAULT_TEMPO = 500000


@dataclass(frozen=True)
class Event:
    tick: int
    track: int
    order: int
    message: bytes
    status: int
    data: bytes
    meta_type: int | None = None


@dataclass(frozen=True)
class Midi:
    header: bytes
    division: int
    seconds_per_tick: float
    tracks: list[list[Event]]


@dataclass
class Voice:
    note: int
    down: bool = True
    sostenuto: bool = False


def _read_variable(data: bytes, position: int) -> tuple[int, int]:
    value = 0
    for _ in range(4):
        if position >= len(data):
            raise ValueError("Unexpected end of MIDI variable-length value.")
        byte = data[position]
        position += 1
        value = value * 128 + (byte & 0x7F)
        if byte < 0x80:
            return value, position
    raise ValueError("Invalid MIDI variable-length value.")


def _variable(value: int) -> bytes:
    if not 0 <= value <= MAX_DELTA:
        raise ValueError("A MIDI event delta exceeds the four-byte limit.")
    result = [value & 0x7F]
    value //= 128
    while value:
        result.insert(0, (value & 0x7F) | 0x80)
        value //= 128
    return bytes(result)


def _read_track(data: bytes, track: int) -> list[Event]:
    events: list[Event] = []
    position = tick = running = 0
    ended = False
    while position < len(data):
        delta, position = _read_variable(data, position)
        tick += delta
        if position >= len(data):
            raise ValueError(f"Truncated event in track {track + 1}.")
        status = data[position]
        position += 1
        if status < 0x80:
            if not running:
                raise ValueError(f"Invalid running status in track {track + 1}.")
            position -= 1
            status = running
        else:
            running = status if status < 0xF0 else 0
        meta_type = None
        if status == 0xFF:
            if position >= len(data):
                raise ValueError("Truncated MIDI meta event.")
            meta_type = data[position]
            position += 1
            length, position = _read_variable(data, position)
            if length > len(data) - position:
                raise ValueError("Truncated MIDI meta event data.")
            payload = data[position:position + length]
            position += length
            if meta_type == 0x2F:
                if length != 0 or position != len(data):
                    raise ValueError("Invalid MIDI end-of-track event.")
                ended = True
                break
            if meta_type == 0x51 and (length != 3 or int.from_bytes(payload, "big") == 0):
                raise ValueError("Invalid MIDI tempo event.")
            message = bytes((status, meta_type)) + _variable(length) + payload
        elif status in (0xF0, 0xF7):
            length, position = _read_variable(data, position)
            if length > len(data) - position:
                raise ValueError("Truncated MIDI system-exclusive event.")
            payload = data[position:position + length]
            position += length
            message = bytes((status,)) + _variable(length) + payload
        elif 0x80 <= status < 0xF0:
            length = 1 if status & 0xF0 in (0xC0, 0xD0) else 2
            if length > len(data) - position:
                raise ValueError("Truncated MIDI channel event.")
            payload = data[position:position + length]
            if any(byte >= 0x80 for byte in payload):
                raise ValueError("Invalid MIDI channel event data.")
            position += length
            message = bytes((status,)) + payload
        else:
            raise ValueError(f"Unsupported MIDI status 0x{status:02x}.")
        events.append(Event(tick, track, len(events), message, status, payload, meta_type))
    if not ended:
        raise ValueError(f"Missing end-of-track event in track {track + 1}.")
    return events


def parse_midi(data: bytes) -> Midi:
    if len(data) > MAX_FILE_SIZE:
        raise ValueError("MIDI files larger than 64 MiB are not supported.")
    if len(data) < 14 or data[:4] != b"MThd":
        raise ValueError("Not a Standard MIDI file.")
    header_length = int.from_bytes(data[4:8], "big")
    if header_length < 6 or header_length > len(data) - 8:
        raise ValueError("Invalid MIDI header.")
    format_type = int.from_bytes(data[8:10], "big")
    count = int.from_bytes(data[10:12], "big")
    division = int.from_bytes(data[12:14], "big")
    if format_type not in (0, 1) or count == 0 or (format_type == 0 and count != 1):
        raise ValueError("Only synchronous MIDI format 0 and 1 files are supported.")
    seconds_per_tick = 0.0
    if division & 0x8000:
        rate, ticks_per_frame = 256 - (division >> 8), division & 0xFF
        if rate not in (24, 25, 29, 30) or not ticks_per_frame:
            raise ValueError("Invalid SMPTE time division.")
        frames_per_second = 30000 / 1001 if rate == 29 else rate
        seconds_per_tick = 1 / (frames_per_second * ticks_per_frame)
    elif not division:
        raise ValueError("Invalid zero MIDI ticks per quarter note.")
    position = 8 + header_length
    tracks = []
    for index in range(count):
        if position + 8 > len(data) or data[position:position + 4] != b"MTrk":
            raise ValueError(f"Missing MIDI track {index + 1}.")
        length = int.from_bytes(data[position + 4:position + 8], "big")
        position += 8
        if length > len(data) - position:
            raise ValueError(f"Truncated MIDI track {index + 1}.")
        tracks.append(_read_track(data[position:position + length], index))
        position += length
    if position != len(data):
        raise ValueError("Unexpected data after the MIDI tracks.")
    return Midi(data[:8 + header_length], division, seconds_per_tick, tracks)


def _event_key(event: Event) -> tuple[int, int, int]:
    return event.tick, event.track, event.order


class TempoMap:
    def __init__(self, midi: Midi, events: list[Event]) -> None:
        self.division = midi.division
        self.seconds_per_tick = midi.seconds_per_tick
        self.ticks = [0]
        self.times = [0.0]
        self.tempos = [DEFAULT_TEMPO]
        if self.seconds_per_tick:
            return
        for event in sorted((e for e in events if e.meta_type == 0x51), key=_event_key):
            seconds = self.seconds(event.tick)
            tempo = int.from_bytes(event.data, "big")
            if event.tick == self.ticks[-1]:
                self.times[-1], self.tempos[-1] = seconds, tempo
            else:
                self.ticks.append(event.tick)
                self.times.append(seconds)
                self.tempos.append(tempo)

    def seconds(self, tick: int) -> float:
        if self.seconds_per_tick:
            return tick * self.seconds_per_tick
        index = bisect.bisect_right(self.ticks, tick) - 1
        return self.times[index] + (tick - self.ticks[index]) * self.tempos[index] / (self.division * 1_000_000)

    def tick(self, seconds: float) -> int:
        if self.seconds_per_tick:
            return round(seconds / self.seconds_per_tick)
        index = bisect.bisect_right(self.times, seconds) - 1
        return round(self.ticks[index] + (seconds - self.times[index]) * self.division * 1_000_000 / self.tempos[index])

    def tick_length_before(self, tick: int) -> float:
        if self.seconds_per_tick:
            return self.seconds_per_tick
        index = max(0, bisect.bisect_left(self.ticks, tick) - 1)
        return self.tempos[index] / (self.division * 1_000_000)


def _sounding_intervals(events: list[Event]) -> list[tuple[int, int]]:
    voices: list[list[Voice]] = [[] for _ in range(16)]
    sustain = [False] * 16
    sostenuto = [False] * 16
    sounding = 0
    start = None
    intervals: list[tuple[int, int]] = []

    def release(channel: int) -> None:
        nonlocal sounding
        previous = len(voices[channel])
        voices[channel] = [
            voice for voice in voices[channel]
            if voice.down or sustain[channel] or (sostenuto[channel] and voice.sostenuto)
        ]
        sounding -= previous - len(voices[channel])

    for event in events:
        if not 0x80 <= event.status < 0xF0:
            continue
        channel = event.status & 0x0F
        kind = event.status & 0xF0
        note = event.data[0]
        value = event.data[1] if len(event.data) > 1 else 0
        if kind == 0x90 and value:
            if not sounding:
                start = event.tick
            voices[channel].append(Voice(note))
            sounding += 1
        elif kind == 0x80 or (kind == 0x90 and not value):
            voice = next((voice for voice in voices[channel] if voice.note == note and voice.down), None)
            if voice is None:
                continue
            voice.down = False
            release(channel)
        elif kind == 0xB0:
            if note == 64:
                sustain[channel] = value >= 64
                release(channel)
            elif note == 66:
                down = value >= 64
                if down and not sostenuto[channel]:
                    for voice in voices[channel]:
                        voice.sostenuto = voice.down
                elif not down:
                    for voice in voices[channel]:
                        voice.sostenuto = False
                sostenuto[channel] = down
                release(channel)
            elif note == 69 and value >= 64:
                raise ValueError("MIDI Hold 2 pedal is not supported; sounding duration cannot be determined safely.")
            elif note == 120:
                sounding -= len(voices[channel])
                voices[channel].clear()
            elif note == 123:
                for voice in voices[channel]:
                    voice.down = False
                release(channel)
            elif note == 121:
                sustain[channel] = sostenuto[channel] = False
                release(channel)
        if not sounding and start is not None:
            if intervals and start < intervals[-1][1]:
                intervals[-1] = intervals[-1][0], event.tick
            else:
                intervals.append((start, event.tick))
            start = None
    if sounding:
        raise ValueError("MIDI ends with sounding notes or sustained notes; boundaries cannot be determined safely.")
    if not intervals:
        raise ValueError("MIDI contains no complete sounding notes.")
    return intervals


def _format_time(seconds: float) -> str:
    milliseconds = round(seconds * 1000)
    hours, milliseconds = divmod(milliseconds, 3_600_000)
    minutes, milliseconds = divmod(milliseconds, 60_000)
    seconds, milliseconds = divmod(milliseconds, 1000)
    return f"{hours:02}:{minutes:02}:{seconds:02}.{milliseconds:03}"


def _marker_sections(events: list[Event], intervals: list[tuple[int, int]]) -> list[tuple[int, int, str]] | None:
    markers = []
    for event in events:
        if event.meta_type != 0x06:
            continue
        try:
            text = event.data.decode("utf-8").strip()
        except UnicodeDecodeError:
            continue
        match = re.fullmatch(r"(END\s+)?(\d+)\s*-\s*(\S(?:.*\S)?)", text, re.IGNORECASE)
        if match:
            markers.append((event.tick, bool(match.group(1)), match.group(2), match.group(3)))
    if not markers or len(markers) % 2:
        return None
    sections = []
    index = 0
    ids = set()
    previous_end = -1
    for first, last in zip(markers[::2], markers[1::2]):
        begin, is_end, identifier, title = first
        end, last_is_end, last_identifier, last_title = last
        if (is_end or not last_is_end or identifier != last_identifier or title != last_title
                or identifier in ids or begin < previous_end or end < begin):
            return None
        ids.add(identifier)
        previous_end = end
        if index >= len(intervals) or intervals[index][0] < begin:
            return None
        section_start = index
        while index < len(intervals) and intervals[index][0] <= end and intervals[index][1] <= end:
            index += 1
        if index == section_start:
            return None
        sections.append((intervals[section_start][0], intervals[index - 1][1], title))
    return sections if index == len(intervals) else None


def canonicalize(data: bytes, gap: float = 3.0, min_silence: float = 2.0,
                 boundary_mode: str = "auto") -> tuple[bytes, str, list[float]]:
    if not math.isfinite(gap) or gap <= 0 or not math.isfinite(min_silence) or min_silence <= 0:
        raise ValueError("Gap and minimum silence must be positive finite numbers of seconds.")
    if boundary_mode not in ("auto", "silence"):
        raise ValueError("Boundary mode must be auto or silence.")
    midi = parse_midi(data)
    events = sorted((event for track in midi.tracks for event in track), key=_event_key)
    timeline = TempoMap(midi, events)
    intervals = _sounding_intervals(events)
    marked = _marker_sections(events, intervals) if boundary_mode == "auto" else None
    sections = marked if marked else [(start, end, "") for start, end in intervals]
    cuts = [(0, sections[0][0])]
    inserts: list[tuple[int, int]] = []
    starts = [sections[0][0]]
    titles = [sections[0][2]]
    for previous, following in zip(sections, sections[1:]):
        end, next_start = previous[1], following[0]
        duration = timeline.seconds(next_start) - timeline.seconds(end)
        if marked and end == next_start:
            raise ValueError("Adjacent marked songs share a MIDI tick; their events cannot be separated safely.")
        if not marked and duration + 1e-9 < min_silence:
            continue
        starts.append(next_start)
        titles.append(following[2])
        if duration > gap:
            cut_end = max(end, min(next_start, timeline.tick(timeline.seconds(next_start) - gap)))
            cuts.append((end, cut_end))
        elif duration < gap:
            inserts.append((next_start, round((gap - duration) / timeline.tick_length_before(next_start))))
    last = intervals[-1][1]
    cut_ends = [end for _, end in cuts]
    cut_totals = [0]
    for begin, end in cuts:
        cut_totals.append(cut_totals[-1] + end - begin)
    insert_ticks = [tick for tick, _ in inserts]
    insert_totals = [0]
    for _, length in inserts:
        insert_totals.append(insert_totals[-1] + length)

    def mapped_tick(tick: int) -> int:
        tick = min(tick, last)
        index = bisect.bisect_right(cut_ends, tick)
        removed = cut_totals[index]
        if index < len(cuts) and tick > cuts[index][0]:
            removed += tick - cuts[index][0]
        added = insert_totals[bisect.bisect_right(insert_ticks, tick)]
        return tick - removed + added

    tracks: list[list[tuple[int, Event]]] = [[] for _ in midi.tracks]
    tempos: dict[int, Event] = {}
    for event in events:
        tick = mapped_tick(event.tick)
        if event.meta_type == 0x51:
            tempos[tick] = event
        else:
            tracks[event.track].append((tick, event))
    tracks[0].extend(tempos.items())
    end_tick = mapped_tick(last)
    chunks = []
    for track in tracks:
        track.sort(key=lambda item: (item[0], *_event_key(item[1])))
        content = bytearray()
        previous = 0
        for tick, event in track:
            content.extend(_variable(tick - previous))
            content.extend(event.message)
            previous = tick
        content.extend(_variable(end_tick - previous))
        content.extend(b"\xff\x2f\x00")
        chunks.append(b"MTrk" + len(content).to_bytes(4, "big") + content)
    output = midi.header + b"".join(chunks)
    result = parse_midi(output)
    result_events = sorted((event for track in result.tracks for event in track), key=_event_key)
    result_timeline = TempoMap(result, result_events)
    times = [result_timeline.seconds(mapped_tick(tick)) for tick in starts]
    listing = "\n".join([
        "Song start times in the canonicalized MIDI",
        "Boundary detection: " + ("paired song markers" if marked else "silence"),
        ("Detection threshold: not used for markers" if marked
         else f"Detection threshold: {min_silence:g} seconds") + f"; requested gap: {gap:g} seconds",
        "Times reflect MIDI tick resolution.",
        "",
        *(f"Song {index:02}  {_format_time(time)}" + (f"  {title}" if title else "")
          for index, (time, title) in enumerate(zip(times, titles), 1)),
        "",
    ])
    return output, listing, times


def _write_outputs(midi_path: Path, text_path: Path, midi: bytes, listing: str) -> None:
    created: list[tuple[Path, os.stat_result]] = []
    try:
        with ExitStack() as stack:
            files = []
            for path in (midi_path, text_path):
                file = stack.enter_context(path.open("xb"))
                created.append((path, os.fstat(file.fileno())))
                files.append(file)
            files[0].write(midi)
            files[1].write(listing.encode("utf-8"))
    except BaseException as error:
        failures = []
        for path, original in created:
            try:
                current = path.lstat()
                if (current.st_dev, current.st_ino) == (original.st_dev, original.st_ino):
                    path.unlink()
            except FileNotFoundError:
                pass
            except OSError as cleanup_error:
                failures.append(f"{path}: {cleanup_error}")
        if failures:
            raise OSError(f"{error}; cleanup failed: {'; '.join(failures)}") from error
        raise


def _positive_number(value: str) -> float:
    try:
        number = float(value)
    except ValueError as error:
        raise argparse.ArgumentTypeError("must be a positive number") from error
    if not math.isfinite(number) or number <= 0:
        raise argparse.ArgumentTypeError("must be a positive finite number")
    return number


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path, help="input .mid or .midi file (never modified)")
    parser.add_argument("--gap", type=_positive_number, default=3.0, metavar="SECONDS",
                        help="output interval between detected songs (default: 3)")
    parser.add_argument("--min-silence", type=_positive_number, default=2.0, metavar="SECONDS",
                        help="minimum note-free interval treated as a song boundary (default: 2)")
    parser.add_argument("--boundary-mode", choices=("auto", "silence"), default="auto",
                        help="use paired song markers when available, or always use silence (default: auto)")
    args = parser.parse_args(argv)
    try:
        if args.input.suffix.lower() not in (".mid", ".midi"):
            raise ValueError("Input must have a .mid or .midi extension.")
        with args.input.open("rb") as source:
            data = source.read(MAX_FILE_SIZE + 1)
        output, listing, times = canonicalize(data, args.gap, args.min_silence, args.boundary_mode)
        base = args.input.with_name(args.input.stem + "_canonicalized")
        midi_path = base.with_name(base.name + args.input.suffix)
        text_path = base.with_name(base.name + "_songs.txt")
        _write_outputs(midi_path, text_path, output, listing)
    except (OSError, ValueError, OverflowError) as error:
        print(f"Cannot canonicalize MIDI: {error}", file=sys.stderr)
        return 1
    print(f"Created {midi_path}\nCreated {text_path}\nDetected {len(times)} song(s); {listing.splitlines()[1].lower()}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
