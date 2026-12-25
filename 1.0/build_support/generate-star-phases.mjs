import { execFileSync } from 'node:child_process';

const [input, output] = process.argv.slice(2);
if (!input || !output) throw new Error('Provide the NASA bright-star EXR and output PNG paths.');

const width = 4096;
const height = 2048;
const pixels = width * height;
const dimensions = execFileSync('identify', ['-format', '%w %h', input], { encoding: 'utf8' });
if (dimensions !== `${width} ${height}`) throw new Error('Expected the NASA 4096 x 2048 bright-star image.');
const gray = execFileSync('convert', [input, '-colorspace', 'gray', '-depth', '16', '-endian', 'LSB', 'gray:-'], {
    maxBuffer: pixels * 2 + 1024,
});
if (gray.length !== pixels * 2) throw new Error('Expected the NASA 4096 x 2048 bright-star image.');

const labels = new Uint32Array(pixels);
const parent = new Uint32Array(pixels + 1);
let next = 0;
function root(value) {
    while (parent[value] !== value) {
        parent[value] = parent[parent[value]];
        value = parent[value];
    }
    return value;
}
function merge(a, b) {
    a = root(a);
    b = root(b);
    if (a !== b) parent[Math.max(a, b)] = Math.min(a, b);
}
function light(index) {
    return gray.readUInt16LE(index * 2);
}

for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
        const index = y * width + x;
        if (light(index) < 328) continue;
        let label = 0;
        const neighbors = [
            x > 0 ? labels[index - 1] : 0,
            y > 0 && x > 0 ? labels[index - width - 1] : 0,
            y > 0 ? labels[index - width] : 0,
            y > 0 && x + 1 < width ? labels[index - width + 1] : 0,
        ];
        for (const neighbor of neighbors) {
            if (!neighbor) continue;
            if (label) merge(label, neighbor);
            else label = neighbor;
        }
        if (!label) {
            label = ++next;
            parent[label] = label;
        }
        labels[index] = label;
    }
}
for (let y = 0; y < height; y++) {
    const left = labels[y * width];
    if (!left) continue;
    for (let dy = -1; dy <= 1; dy++) {
        const row = y + dy;
        if (row >= 0 && row < height && labels[row * width + width - 1]) {
            merge(left, labels[row * width + width - 1]);
        }
    }
}

function hash(value) {
    value ^= value >>> 16;
    value = Math.imul(value, 0x7feb352d);
    value ^= value >>> 15;
    value = Math.imul(value, 0x846ca68b);
    value ^= value >>> 16;
    return (value & 0xffffff) || 1;
}
const result = Buffer.alloc(pixels * 3);
for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
        const index = y * width + x;
        let label = labels[index];
        if (!label && light(index) >= 66) {
            let brightest = 0;
            for (let dy = -1; dy <= 1; dy++) {
                const row = y + dy;
                if (row < 0 || row >= height) continue;
                for (let dx = -1; dx <= 1; dx++) {
                    const column = (x + dx + width) % width;
                    const neighbor = row * width + column;
                    if (labels[neighbor] && light(neighbor) > brightest) {
                        label = labels[neighbor];
                        brightest = light(neighbor);
                    }
                }
            }
        }
        if (!label) continue;
        const value = hash(root(label));
        result[index * 3] = value & 255;
        result[index * 3 + 1] = (value >>> 8) & 255;
        result[index * 3 + 2] = value >>> 16;
    }
}
execFileSync('convert', ['-size', `${width}x${height}`, '-depth', '8', 'rgb:-', '-define', 'png:color-type=2', output], {
    input: result,
    maxBuffer: 1024 * 1024,
});
console.log(`Generated phases for ${next} initial bright-star components.`);
