import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export function enableTextureMipmaps(texturePath) {
    // Script-bound textures aren't automatically detected as 3D by the editor.
    const importPath = texturePath + '.import';
    const previous = existsSync(importPath)
        ? readFileSync(importPath, 'utf8')
        : '[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n';
    if (!previous.includes('[params]')) throw new Error(`Invalid texture import config: ${importPath}`);
    const configured = /^mipmaps\/generate=/m.test(previous)
        ? previous.replace(/^mipmaps\/generate=.*$/m, 'mipmaps/generate=true')
        : previous.replace('[params]', '[params]\nmipmaps/generate=true');
    if (configured !== previous) writeFileSync(importPath, configured);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
    if (!process.argv[2]) throw new Error('Provide a texture path to configure mipmap generation.');
    enableTextureMipmaps(process.argv[2]);
}
