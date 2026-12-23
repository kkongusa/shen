import { createHash } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const destination = resolve(root, 'assets/versilian/vcsl');
const commit = 'c1ea7bcc3c7309650ab0da9d15c9cd1fbc4a4c7e';
const base = `https://raw.githubusercontent.com/sgossner/VCSL/${commit}/`;
const sources = [];
const catalog = {
    source: `https://github.com/sgossner/VCSL/tree/${commit}`,
    license: 'CC0-1.0',
    banks: [],
};

async function download(remote, local) {
    const url = base + remote.split('/').map(encodeURIComponent).join('/');
    const response = await fetch(url);
    if (!response.ok) throw new Error(`${response.status} downloading ${url}`);
    const bytes = Buffer.from(await response.arrayBuffer());
    const path = resolve(destination, local);
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, bytes);
    sources.push({ file: local, url, bytes: bytes.length, sha256: createHash('sha256').update(bytes).digest('hex') });
    console.log(`Downloaded ${local} (${bytes.length} bytes)`);
}

for (const bank of [
    {
        id: 'xylophone',
        name: 'Xylophone',
        directory: 'Xylophone/Medium Mallets',
        notes: [['G3', 67], ['C4', 72], ['G4', 79], ['C5', 84], ['G5', 91], ['C6', 96], ['G6', 103], ['C7', 108]],
        layers: [['pp', 1, 63], ['ff', 64, 127]],
        filename: (note, layer) => `Xylo_Medium_${note}_${layer}_01_far.wav`,
    },
    {
        id: 'marimba',
        name: 'Marimba',
        directory: 'Marimba',
        notes: [['F1', 41], ['C2', 48], ['G2', 55], ['B2', 59], ['F3', 65], ['C4', 72], ['G4', 79], ['B4', 83], ['F5', 89], ['C6', 96]],
        layers: [['soft', 1, 42], ['med', 43, 84], ['loud', 85, 127]],
        filename: (note, layer) => `Marimba_hit_Outrigger_${note}_${layer}_01.wav`,
    },
]) {
    const regions = [];
    for (const [note, rootNote] of bank.notes) {
        for (const [layer, lovel, hivel] of bank.layers) {
            const filename = bank.filename(note, layer);
            const local = `${bank.id}/${filename}`;
            await download(`Idiophones/Struck Idiophones/${bank.directory}/${filename}`, local);
            regions.push({ root: rootNote, lovel, hivel, files: [local] });
        }
    }
    catalog.banks.push({ id: bank.id, name: bank.name, regions });
}
await download('LICENSE', 'LICENSE-CC0.txt');
await download('README.md', 'UPSTREAM-README.md');
writeFileSync(resolve(destination, 'catalog.json'), JSON.stringify(catalog, null, 2) + '\n');
writeFileSync(resolve(destination, 'sources.json'), JSON.stringify({ commit, files: sources }, null, 2) + '\n');
