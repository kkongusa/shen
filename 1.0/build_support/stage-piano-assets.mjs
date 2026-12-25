import { createHash } from 'node:crypto';
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const source = resolve(root, '../assets/freepats/upright-piano-kw');
const destination = resolve(root, 'build/waves1/piano_samples');
function canonicalWave(data, file) {
    if (data.toString('ascii', 0, 4) !== 'RIFF' || data.toString('ascii', 8, 12) !== 'WAVE' || data.readUInt32LE(4) !== data.length - 8) {
        throw new Error(`Invalid piano WAV header: ${file}`);
    }
    const chunks = [];
    let converted = false;
    for (let offset = 12; offset < data.length;) {
        if (offset + 8 > data.length) throw new Error(`Truncated piano WAV chunk: ${file}`);
        const size = data.readUInt32LE(offset + 4);
        const end = offset + 8 + size + size % 2;
        if (end > data.length) throw new Error(`Truncated piano WAV data: ${file}`);
        if (data.toString('ascii', offset, offset + 4) === 'fmt ') {
            if (size !== 40 || data.readUInt16LE(offset + 8) !== 0xfffe ||
                data.subarray(offset + 32, offset + 48).toString('hex') !== '0100000000001000800000aa00389b71') {
                throw new Error(`Unsupported piano WAV format: ${file}`);
            }
            const chunk = Buffer.alloc(24);
            chunk.write('fmt ', 0, 'ascii');
            chunk.writeUInt32LE(16, 4);
            data.copy(chunk, 8, offset + 8, offset + 24);
            chunk.writeUInt16LE(1, 8);
            chunks.push(chunk);
            converted = true;
        } else {
            chunks.push(data.subarray(offset, end));
        }
        offset = end;
    }
    if (!converted) throw new Error(`Piano WAV is missing its format chunk: ${file}`);
    const header = Buffer.alloc(12);
    header.write('RIFF', 0, 'ascii');
    header.writeUInt32LE(4 + chunks.reduce((total, chunk) => total + chunk.length, 0), 4);
    header.write('WAVE', 8, 'ascii');
    return Buffer.concat([header, ...chunks]);
}
const checksums = new Map(readFileSync(resolve(source, 'SHA256SUMS'), 'utf8').trim().split('\n').map(line => {
    const match = /^([a-f0-9]{64})  (samples\/.+\.wav)$/.exec(line);
    if (!match) throw new Error(`Invalid piano sample checksum: ${line}`);
    return [match[2], match[1]];
}));
const sfz = readFileSync(resolve(source, 'UprightPianoKW-20220221.sfz'), 'utf8').replace(/\/\/[^\n]*/g, '');
const blocks = sfz.split(/(?=<)/);
let group = {};
const regions = [];
for (const block of blocks) {
    const tag = /^<(\w+)>/.exec(block)?.[1];
    const values = Object.fromEntries([...block.matchAll(/(\w+)=([^\s]+)/g)].map(match => [match[1], match[2]]));
    if (tag === 'group') group = values;
    if (tag !== 'region') continue;
    const key = Number(values.key);
    const region = {
        low: Number(values.lokey ?? key),
        high: Number(values.hikey ?? key),
        root: Number(values.pitch_keycenter ?? key),
        lovel: Number(group.lovel ?? 1),
        hivel: Number(group.hivel ?? 127),
        file: values.sample,
    };
    if (![region.low, region.high, region.root, region.lovel, region.hivel].every(Number.isInteger) ||
        region.low < 21 || region.high > 108 || region.low > region.high || !checksums.has(region.file)) {
        throw new Error(`Invalid piano region: ${JSON.stringify(region)}`);
    }
    regions.push(region);
}
for (let note = 21; note <= 108; note++) {
    for (let velocity = 1; velocity <= 127; velocity++) {
        if (regions.filter(region => note >= region.low && note <= region.high && velocity >= region.lovel && velocity <= region.hivel).length !== 1) {
            throw new Error(`Piano catalog must cover note ${note}, velocity ${velocity} exactly once.`);
        }
    }
}
for (const [file, hash] of checksums) {
    const from = resolve(source, file);
    const to = resolve(destination, file);
    if (!from.startsWith(source + sep) || !to.startsWith(destination + sep)) throw new Error(`Invalid piano path: ${file}`);
    const bytes = readFileSync(from);
    if (createHash('sha256').update(bytes).digest('hex') !== hash) throw new Error(`Piano recording checksum mismatch: ${file}`);
    mkdirSync(dirname(to), { recursive: true });
    writeFileSync(to, canonicalWave(bytes, file));
}
for (const file of ['README.md', 'readme.txt', 'cc0.txt', 'SHA256SUMS']) {
    copyFileSync(resolve(source, file), resolve(destination, file));
}
writeFileSync(resolve(destination, 'catalog.json'), JSON.stringify({ regions }, null, 2) + '\n');
