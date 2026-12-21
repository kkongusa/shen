import {writeFileSync, existsSync} from 'node:fs';

if (existsSync('demo.mid') || existsSync('demo.wav')) {
    throw new Error('Refusing to overwrite demo.mid or demo.wav.');
}

const bpm = 120, ppq = 480, sampleRate = 44100, duration = 16;
const notes = [36, 43, 48, 43, 38, 45, 50, 45, 41, 48, 53, 48, 36, 43, 48, 55];
const velocities = [110, 75, 90, 75, 105, 75, 90, 75, 110, 75, 90, 75, 115, 80, 95, 105];
const vlq = (n) => {
    const result = [n & 127];
    while ((n >>= 7) > 0) result.unshift((n & 127) | 128);
    return result;
};
const be16 = (n) => [(n >> 8) & 255, n & 255];
const be32 = (n) => [(n >>> 24) & 255, (n >>> 16) & 255, (n >>> 8) & 255, n & 255];
const track = [0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20];
for (let i = 0; i < notes.length; i++) {
    track.push(...vlq(i === 0 ? 0 : ppq), 0x90, notes[i], velocities[i], ...vlq(ppq), 0x80, notes[i], 0);
}
track.push(0, 0xff, 0x2f, 0);
const midi = Buffer.from([...Buffer.from('MThd'), ...be32(6), ...be16(0), ...be16(1), ...be16(ppq),
    ...Buffer.from('MTrk'), ...be32(track.length), ...track]);

const sampleCount = duration * sampleRate;
const wav = Buffer.alloc(44 + sampleCount * 2);
wav.write('RIFF', 0); wav.writeUInt32LE(wav.length - 8, 4); wav.write('WAVEfmt ', 8);
wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22);
wav.writeUInt32LE(sampleRate, 24); wav.writeUInt32LE(sampleRate * 2, 28);
wav.writeUInt16LE(2, 32); wav.writeUInt16LE(16, 34); wav.write('data', 36);
wav.writeUInt32LE(sampleCount * 2, 40);
for (let i = 0; i < sampleCount; i++) {
    const t = i / sampleRate;
    const index = Math.floor(t * bpm / 120);
    const age = t - index * 120 / bpm;
    const frequency = 440 * 2 ** ((notes[index] - 69) / 12);
    const envelope = Math.min(age * 80, 1) * Math.exp(-age * 3);
    const tone = (Math.sin(2 * Math.PI * frequency * age) + 0.25 * Math.sin(4 * Math.PI * frequency * age)) / 1.25;
    const sample = tone * envelope * velocities[index] / 127 * 0.5;
    wav.writeInt16LE(Math.round(sample * 32767), 44 + i * 2);
}
writeFileSync('demo.mid', midi, {flag: 'wx'});
writeFileSync('demo.wav', wav, {flag: 'wx'});
