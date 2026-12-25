import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

if (process.argv.length !== 3) {
    throw new Error('Usage: node extract-drum-kit.mjs "MuldjordKit 20201018.sf2"');
}
const bank = readFileSync(process.argv[2]);
const sampleChunk = bank.indexOf(Buffer.from('smpl'));
const headerChunk = bank.indexOf(Buffer.from('shdr'));
if (sampleChunk < 0 || headerChunk < 0) throw new Error('Invalid SoundFont');
const names = {
    kick: '19-KdrumL', snare: '42-Snare', tom_high: '8-Tom1',
    tom_mid: '9-Tom2', tom_floor: '14-Tom4', hihat: '20-HihatClosed',
    crash: '7-CrashL', ride: '8-RideL',
};
const samples = new Map();
for (let offset = headerChunk + 8; offset < headerChunk + 8 + bank.readUInt32LE(headerChunk + 4); offset += 46) {
    const name = bank.toString('ascii', offset, offset + 20).replace(/\0.*/, '');
    if (!samples.has(name)) samples.set(name, {
        start: bank.readUInt32LE(offset + 20), end: bank.readUInt32LE(offset + 24),
        rate: bank.readUInt32LE(offset + 36),
    });
}
const directory = resolve(dirname(fileURLToPath(import.meta.url)), '../../assets/muldjord-kit');
mkdirSync(directory, { recursive: true });
for (const [file, name] of Object.entries(names)) {
    const left = samples.get(name + '_L');
    const right = samples.get(name + '_R');
    if (!left || !right || left.rate !== right.rate || left.end - left.start !== right.end - right.start) {
        throw new Error('Missing or inconsistent stereo sample: ' + name);
    }
    const count = left.end - left.start;
    const wav = Buffer.alloc(44 + count * 4);
    wav.write('RIFF', 0); wav.writeUInt32LE(wav.length - 8, 4); wav.write('WAVEfmt ', 8);
    wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(2, 22);
    wav.writeUInt32LE(left.rate, 24); wav.writeUInt32LE(left.rate * 4, 28);
    wav.writeUInt16LE(4, 32); wav.writeUInt16LE(16, 34); wav.write('data', 36);
    wav.writeUInt32LE(count * 4, 40);
    for (let i = 0; i < count; i++) {
        wav.writeInt16LE(bank.readInt16LE(sampleChunk + 8 + (left.start + i) * 2), 44 + i * 4);
        wav.writeInt16LE(bank.readInt16LE(sampleChunk + 8 + (right.start + i) * 2), 46 + i * 4);
    }
    writeFileSync(resolve(directory, file + '.wav'), wav);
}
