import { createHash } from 'node:crypto';
import { copyFileSync, mkdirSync, readFileSync } from 'node:fs';
import { dirname, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const source = resolve(root, '../assets/versilian/vcsl');
const destination = resolve(root, 'build/waves1/mallet_samples');
const provenance = JSON.parse(readFileSync(resolve(source, 'sources.json'), 'utf8'));
const catalog = JSON.parse(readFileSync(resolve(source, 'catalog.json'), 'utf8'));
const files = new Set(provenance.files.map(entry => entry.file));
for (const bank of catalog.banks) {
    for (const region of bank.regions) {
        for (const file of region.files) {
            if (!files.has(file)) throw new Error(`Mallet recording has no provenance: ${file}`);
        }
    }
}
for (const entry of [...provenance.files, { file: 'catalog.json' }, { file: 'README.md' }, { file: 'sources.json' }]) {
    const from = resolve(source, entry.file);
    const to = resolve(destination, entry.file);
    if (!from.startsWith(source + sep) || !to.startsWith(destination + sep)) {
        throw new Error(`Mallet dependency leaves its pack: ${entry.file}`);
    }
    if (entry.sha256) {
        const bytes = readFileSync(from);
        const actual = createHash('sha256').update(bytes).digest('hex');
        if (actual !== entry.sha256 || bytes.length !== entry.bytes) {
            throw new Error(`Mallet recording differs from its pinned source: ${entry.file}`);
        }
    }
    mkdirSync(dirname(to), { recursive: true });
    copyFileSync(from, to);
}
