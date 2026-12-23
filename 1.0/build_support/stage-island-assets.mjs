import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const repository = resolve(root, '..');
const runtime = resolve(root, 'build/waves1');
const catalogPath = resolve(root, 'src/island_assets.json');
const catalog = JSON.parse(readFileSync(catalogPath, 'utf8'));
const ids = new Set();
const materialMaps = ['Color', 'NormalGL', 'Roughness', 'AmbientOcclusion'];

function copy(source, destination, relative, mipmaps = false) {
    const from = resolve(source, relative);
    const to = resolve(destination, relative);
    if (!from.startsWith(source + sep) || !to.startsWith(destination + sep)) {
        throw new Error(`Asset dependency leaves its pack: ${relative}`);
    }
    mkdirSync(dirname(to), { recursive: true });
    copyFileSync(from, to);
    if (mipmaps) {
        // Script-bound textures aren't automatically detected as 3D by the editor.
        const importPath = to + '.import';
        const previous = existsSync(importPath)
            ? readFileSync(importPath, 'utf8')
            : '[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n';
        if (!previous.includes('[params]')) throw new Error(`Invalid texture import config: ${importPath}`);
        const configured = /^mipmaps\/generate=/m.test(previous)
            ? previous.replace(/^mipmaps\/generate=.*$/m, 'mipmaps/generate=true')
            : previous.replace('[params]', '[params]\nmipmaps/generate=true');
        if (configured !== previous) writeFileSync(importPath, configured);
    }
}

for (const asset of catalog.assets) {
    if (ids.has(asset.id)) throw new Error(`Duplicate island asset ID: ${asset.id}`);
    ids.add(asset.id);
    const source = resolve(repository, catalog.sources[asset.source].directory);
    const destination = resolve(runtime, 'island_assets', asset.source);
    if (asset.tile_metres) {
        for (const map of materialMaps) {
            copy(source, destination, `${asset.file}_${map}.jpg`, true);
        }
        continue;
    }
    copy(source, destination, asset.file);
    if (asset.file.endsWith('.gltf')) {
        const gltf = JSON.parse(readFileSync(resolve(source, asset.file), 'utf8'));
        for (const resource of [...(gltf.buffers ?? []), ...(gltf.images ?? [])]) {
            if (resource.uri && !resource.uri.startsWith('data:')) copy(source, destination, decodeURIComponent(resource.uri));
        }
    }
}
for (const map of materialMaps) {
    copy(resolve(repository, 'assets/ambientcg/ground054'), resolve(runtime, 'island_materials/sand'), `Ground054_1K-JPG_${map}.jpg`, true);
}
copyFileSync(catalogPath, resolve(runtime, 'island_assets.json'));
