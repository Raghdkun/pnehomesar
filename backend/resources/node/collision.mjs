// Builds the "walk map" for a model: its surfaces as plain triangles, coarse
// enough for a phone to test movement against (walls, floors, stairs).
//
//   node collision.mjs <gltf-transform binary> <input.glb> <output.pnec> [cell metres] [skip regex]
//
// Detail is reduced by snapping every corner to a grid of <cell> metres and
// dropping the triangles that collapse. A wall made of two triangles stays
// two triangles; a sofa made of ten thousand becomes a few dozen. Nothing
// moves by more than one cell.
//
// Objects whose name matches <skip regex> are left out, so that doors
// modelled shut do not block the way.
//
// Output, little-endian:
//   "PNEC"  uint32 version (1)  uint32 vertices  uint32 triangles
//   float32 min x,y,z  float32 max x,y,z
//   float32[vertices * 3]  positions in metres, glTF axes (Y up)
//   uint32[triangles * 3]  corner indices

import { existsSync, realpathSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { delimiter, join } from 'node:path';

const [binary, input, output, cellArg, skipArg] = process.argv.slice(2);

if (!binary || !input || !output) {
    console.error(
        'usage: collision.mjs <gltf-transform binary> <input.glb> <output> [cell] [skip]',
    );
    process.exit(2);
}

// glTF Transform is installed for the optimiser; use the same copy rather
// than a second set of dependencies.
function locate(command) {
    if (command.includes('/') || command.includes('\\'))
        return realpathSync(command);

    for (const directory of (process.env.PATH ?? '').split(delimiter)) {
        const candidate = join(directory, command);
        if (directory && existsSync(candidate)) return realpathSync(candidate);
    }

    throw new Error(`"${command}" was not found on PATH.`);
}

const { NodeIO } = createRequire(locate(binary))('@gltf-transform/core');

const cell = Math.min(Math.max(Number(cellArg) || 0.1, 0.02), 1);
const skip = skipArg ? new RegExp(skipArg, 'i') : null;

const document = await new NodeIO().read(input);
const root = document.getRoot();
const scene = root.getDefaultScene() ?? root.listScenes()[0];

if (!scene) {
    console.error('The file has no scene.');
    process.exit(1);
}

// Grid cells are numbered from -HALF to +HALF on each axis: 6.5 km at 10 cm.
const SPAN = 1 << 17;
const HALF = SPAN / 2;

const corners = new Map(); // cell key -> vertex index
const positions = [];
const triangles = [];
const seen = new Set(); // sorted triangle keys, to drop duplicates
const min = [Infinity, Infinity, Infinity];
const max = [-Infinity, -Infinity, -Infinity];
let source = 0;
let skipped = 0;

function corner(x, y, z) {
    const ix = Math.round(x / cell);
    const iy = Math.round(y / cell);
    const iz = Math.round(z / cell);

    if (Math.abs(ix) >= HALF || Math.abs(iy) >= HALF || Math.abs(iz) >= HALF) {
        return -1; // absurdly far away: not something to walk into
    }

    const key = ix + HALF + (iy + HALF) * SPAN + (iz + HALF) * SPAN * SPAN;
    let index = corners.get(key);

    if (index === undefined) {
        index = positions.length / 3;
        corners.set(key, index);

        const px = ix * cell;
        const py = iy * cell;
        const pz = iz * cell;

        positions.push(px, py, pz);
        min[0] = Math.min(min[0], px);
        max[0] = Math.max(max[0], px);
        min[1] = Math.min(min[1], py);
        max[1] = Math.max(max[1], py);
        min[2] = Math.min(min[2], pz);
        max[2] = Math.max(max[2], pz);
    }

    return index;
}

function addTriangle(a, b, c) {
    if (a < 0 || b < 0 || c < 0 || a === b || b === c || a === c) return;

    const sorted = [a, b, c].sort((p, q) => p - q);
    const key = `${sorted[0]},${sorted[1]},${sorted[2]}`;

    if (seen.has(key)) return;

    seen.add(key);
    triangles.push(a, b, c);
}

function visit(node, hidden) {
    hidden = hidden || (skip !== null && skip.test(node.getName()));

    const mesh = node.getMesh();

    if (mesh && (hidden || (skip !== null && skip.test(mesh.getName())))) {
        skipped++;
    } else if (mesh) {
        const m = node.getWorldMatrix();

        for (const primitive of mesh.listPrimitives()) {
            // 4 = TRIANGLES. Lines, points, strips and fans are not surfaces
            // an export of a building uses.
            if (primitive.getMode() !== 4) continue;

            const position = primitive.getAttribute('POSITION');
            if (!position) continue;

            const count = position.getCount();
            const local = new Int32Array(count);
            const p = [0, 0, 0];

            for (let i = 0; i < count; i++) {
                position.getElement(i, p);
                local[i] = corner(
                    m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12],
                    m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13],
                    m[2] * p[0] + m[6] * p[1] + m[10] * p[2] + m[14],
                );
            }

            const indices = primitive.getIndices();
            const total = indices ? indices.getCount() : count;

            for (let i = 0; i + 2 < total; i += 3) {
                source++;
                addTriangle(
                    local[indices ? indices.getScalar(i) : i],
                    local[indices ? indices.getScalar(i + 1) : i + 1],
                    local[indices ? indices.getScalar(i + 2) : i + 2],
                );
            }
        }
    }

    for (const child of node.listChildren()) visit(child, hidden);
}

for (const node of scene.listChildren()) visit(node, false);

const vertexCount = positions.length / 3;
const triangleCount = triangles.length / 3;

if (triangleCount === 0) {
    console.error('The file has no surfaces to walk on.');
    process.exit(1);
}

const header = Buffer.alloc(16 + 24);
header.write('PNEC', 0, 'ascii');
header.writeUInt32LE(1, 4);
header.writeUInt32LE(vertexCount, 8);
header.writeUInt32LE(triangleCount, 12);
[...min, ...max].forEach((value, i) => header.writeFloatLE(value, 16 + i * 4));

writeFileSync(
    output,
    Buffer.concat([
        header,
        Buffer.from(new Float32Array(positions).buffer),
        Buffer.from(new Uint32Array(triangles).buffer),
    ]),
);

console.log(
    JSON.stringify({
        source_triangles: source,
        triangles: triangleCount,
        vertices: vertexCount,
        skipped_objects: skipped,
        cell,
    }),
);
