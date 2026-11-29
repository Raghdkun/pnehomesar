import { createSHA256 } from 'hash-wasm';

/**
 * Hashes a file in slices, so a 2 GB file never sits in memory at once.
 * WebCrypto cannot do this: crypto.subtle.digest needs the whole buffer.
 */
const SLICE = 16 * 1024 * 1024;

type Request = { file: File };

export type HashMessage =
    | { type: 'progress'; hashed: number }
    | { type: 'done'; checksum: string }
    | { type: 'error'; message: string };

const post = (message: HashMessage) => self.postMessage(message);

self.onmessage = async (event: MessageEvent<Request>) => {
    try {
        const { file } = event.data;
        const hasher = await createSHA256();

        hasher.init();

        for (let offset = 0; offset < file.size; offset += SLICE) {
            const buffer = await file
                .slice(offset, offset + SLICE)
                .arrayBuffer();

            hasher.update(new Uint8Array(buffer));
            post({
                type: 'progress',
                hashed: Math.min(offset + SLICE, file.size),
            });
        }

        post({ type: 'done', checksum: hasher.digest('hex') });
    } catch (error) {
        post({
            type: 'error',
            message:
                error instanceof Error
                    ? error.message
                    : 'The file could not be read.',
        });
    }
};
