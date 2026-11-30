import { formatBytes } from '@/lib/format';
import { destroy, finish, show, store } from '@/routes/uploads';
import { store as storeChunk } from '@/routes/uploads/chunks';
import type { UploadConfig, UploadSession } from '@/types';
import type { HashMessage } from '@/workers/sha256.worker';

export type UploadPhase =
    | 'idle'
    | 'hashing'
    | 'uploading'
    | 'paused'
    | 'processing'
    | 'done'
    | 'failed'
    | 'cancelled';

export type UploadState = {
    phase: UploadPhase;
    fileName: string | null;
    fileSize: number;
    hashedBytes: number;
    uploadedBytes: number;
    /** Bytes the server already had when this run started (a resumed upload). */
    resumedBytes: number;
    bytesPerSecond: number | null;
    secondsLeft: number | null;
    retrying: boolean;
    /** Assembled and verified; the phone-sized copy is being made. */
    optimizing: boolean;
    error: string | null;
    modelId: number | null;
};

export const initialUploadState: UploadState = {
    phase: 'idle',
    fileName: null,
    fileSize: 0,
    hashedBytes: 0,
    uploadedBytes: 0,
    resumedBytes: 0,
    bytesPerSecond: null,
    secondsLeft: null,
    retrying: false,
    optimizing: false,
    error: null,
    modelId: null,
};

type StartOptions = { name?: string; homeModelId?: number };

/** A request the server refused for good: retrying will not help. */
class FatalUploadError extends Error {}

/** The network gave up for now. Every received chunk is kept, so this is a pause. */
class ConnectionLostError extends Error {}

/** Thrown inside workers when the user pauses or cancels. */
class Interrupted extends Error {}

const GLB_MAGIC = 'glTF';
const SPEED_WINDOW_MS = 5000;
const POLL_MS = 2000;
/** A chunk request that sends nothing for this long is treated as dropped. */
const STALL_MS = 60_000;
/** Consecutive failed status checks (about a minute) before giving up on watching. */
const MAX_POLL_ERRORS = 30;

function xsrfToken(): string {
    const match = /(?:^|; )XSRF-TOKEN=([^;]+)/.exec(document.cookie);

    return match ? decodeURIComponent(match[1]) : '';
}

function jsonHeaders(): Record<string, string> {
    return {
        Accept: 'application/json',
        'Content-Type': 'application/json',
        'X-Requested-With': 'XMLHttpRequest',
        'X-XSRF-TOKEN': xsrfToken(),
    };
}

function sleep(ms: number): Promise<void> {
    return new Promise((resolve) => setTimeout(resolve, ms));
}

function backOnline(): Promise<void> {
    if (navigator.onLine) {
        return Promise.resolve();
    }

    return new Promise((resolve) =>
        window.addEventListener('online', () => resolve(), { once: true }),
    );
}

async function messageFrom(response: Response): Promise<string> {
    try {
        const body = (await response.json()) as {
            message?: string;
            errors?: Record<string, string[]>;
        };
        const first = body.errors ? Object.values(body.errors)[0]?.[0] : null;

        return (
            first ?? body.message ?? `The server answered ${response.status}.`
        );
    } catch {
        return `The server answered ${response.status}.`;
    }
}

function describeStatus(status: number, fallback: string): string {
    if (status === 401 || status === 419) {
        return 'Your session has expired. Sign in again, then select the same file to continue where you left off.';
    }

    if (status === 403) {
        return 'You are not allowed to upload to this session.';
    }

    return fallback;
}

/**
 * Uploads one GLB in chunks: hash, open a session, send the chunks the
 * server does not have yet (a few in parallel, with retries), then wait for
 * the queue to process the file. React-free so it can be reasoned about and
 * tested on its own; `useGlbUpload` binds it to component state.
 */
export class GlbUploader {
    private state: UploadState = initialUploadState;
    private file: File | null = null;
    private session: UploadSession | null = null;
    private pending: number[] = [];
    private inFlight = new Map<
        number,
        { xhr: XMLHttpRequest; loaded: number }
    >();
    private confirmedBytes = 0;
    private samples: { at: number; bytes: number }[] = [];
    private worker: Worker | null = null;
    private runId = 0;

    constructor(
        private readonly config: UploadConfig,
        private readonly onChange: (state: UploadState) => void,
    ) {}

    async start(file: File, options: StartOptions = {}): Promise<void> {
        this.reset();
        const run = ++this.runId;

        this.file = file;
        this.set({ fileName: file.name, fileSize: file.size });

        try {
            await this.validate(file);

            if (run !== this.runId) {
                return;
            }

            this.set({ phase: 'hashing' });

            const checksum = await this.hash(file);

            if (run !== this.runId) {
                return;
            }

            const chunkSize = this.config.chunkSize;
            const response = await fetch(store.url(), {
                method: 'POST',
                headers: jsonHeaders(),
                credentials: 'same-origin',
                body: JSON.stringify({
                    filename: file.name,
                    name: options.name,
                    total_size: file.size,
                    chunk_size: chunkSize,
                    chunk_count: Math.ceil(file.size / chunkSize),
                    checksum_sha256: checksum,
                    home_model_id: options.homeModelId,
                }),
            });

            if (run !== this.runId) {
                return;
            }

            if (!response.ok) {
                throw new FatalUploadError(
                    describeStatus(
                        response.status,
                        await messageFrom(response),
                    ),
                );
            }

            const session = (await response.json()) as UploadSession;

            // Cancelled or restarted while the server was answering: this
            // run must not touch the state of the one that replaced it.
            if (run !== this.runId) {
                return;
            }

            this.adopt(session);
            this.set({ resumedBytes: this.confirmedBytes });

            await this.transfer(run);
        } catch (error) {
            this.fail(run, error);
        }
    }

    pause(): void {
        if (this.state.phase !== 'uploading') {
            return;
        }

        this.runId++;
        this.abortInFlight();
        this.set({
            phase: 'paused',
            bytesPerSecond: null,
            secondsLeft: null,
            retrying: false,
        });
    }

    async resume(): Promise<void> {
        if (this.state.phase !== 'paused' || !this.session) {
            return;
        }

        const run = ++this.runId;

        try {
            // Ask the server what it really has; some chunks may have landed
            // after the pause was pressed.
            const response = await fetch(show.url(this.session.id), {
                headers: jsonHeaders(),
                credentials: 'same-origin',
            });

            if (run !== this.runId) {
                return;
            }

            if (!response.ok) {
                throw new FatalUploadError(
                    describeStatus(
                        response.status,
                        response.status === 404
                            ? 'This upload no longer exists on the server. Start it again.'
                            : await messageFrom(response),
                    ),
                );
            }

            const session = (await response.json()) as UploadSession;

            if (run !== this.runId) {
                return;
            }

            this.adopt(session);
            await this.transfer(run);
        } catch (error) {
            this.fail(run, error);
        }
    }

    async cancel(): Promise<void> {
        const session = this.session;
        const cancellable = [
            'hashing',
            'uploading',
            'paused',
            'failed',
        ].includes(this.state.phase);

        if (!cancellable) {
            return;
        }

        this.runId++;
        this.abortInFlight();
        this.worker?.terminate();
        this.worker = null;

        if (session && session.status === 'uploading') {
            await fetch(destroy.url(session.id), {
                method: 'DELETE',
                headers: jsonHeaders(),
                credentials: 'same-origin',
            }).catch(() => undefined);
        }

        this.reset();
        this.set({ phase: 'cancelled' });
    }

    reset(): void {
        this.runId++;
        this.abortInFlight();
        this.worker?.terminate();
        this.worker = null;
        this.file = null;
        this.session = null;
        this.pending = [];
        this.confirmedBytes = 0;
        this.samples = [];
        this.state = initialUploadState;
        this.onChange(this.state);
    }

    /** Stop everything without telling the server. Chunks stay for a later resume. */
    dispose(): void {
        this.runId++;
        this.abortInFlight();
        this.worker?.terminate();
        this.worker = null;
    }

    private async validate(file: File): Promise<void> {
        if (!file.name.toLowerCase().endsWith('.glb')) {
            throw new FatalUploadError('Only .glb files can be uploaded.');
        }

        if (file.size > this.config.maxSize) {
            throw new FatalUploadError(
                `This file is ${formatBytes(file.size)}. The limit is ${formatBytes(this.config.maxSize)}.`,
            );
        }

        const magic = new TextDecoder().decode(
            await file.slice(0, 4).arrayBuffer(),
        );

        if (magic !== GLB_MAGIC) {
            throw new FatalUploadError(
                'This file is not a binary glTF: its header is missing. Export it again as .glb.',
            );
        }
    }

    private hash(file: File): Promise<string> {
        return new Promise((resolve, reject) => {
            const worker = new Worker(
                new URL('../workers/sha256.worker.ts', import.meta.url),
                { type: 'module' },
            );

            this.worker = worker;

            worker.onmessage = (event: MessageEvent<HashMessage>) => {
                const message = event.data;

                if (message.type === 'progress') {
                    this.set({ hashedBytes: message.hashed });
                } else if (message.type === 'done') {
                    worker.terminate();
                    this.worker = null;
                    resolve(message.checksum);
                } else {
                    worker.terminate();
                    this.worker = null;
                    reject(new FatalUploadError(message.message));
                }
            };

            worker.onerror = () => {
                worker.terminate();
                this.worker = null;
                reject(
                    new FatalUploadError(
                        'The file could not be read for checking.',
                    ),
                );
            };

            worker.postMessage({ file });
        });
    }

    private adopt(session: UploadSession): void {
        this.session = session;

        const received = new Set(session.received_chunks);

        this.pending = [];
        this.confirmedBytes = 0;

        for (let index = 0; index < session.chunk_count; index++) {
            if (received.has(index)) {
                this.confirmedBytes += this.chunkLength(index);
            } else {
                this.pending.push(index);
            }
        }

        this.set({
            modelId: session.home_model_id,
            uploadedBytes: this.confirmedBytes,
        });
    }

    private chunkLength(index: number): number {
        const session = this.session!;
        const start = index * session.chunk_size;

        return Math.min(session.chunk_size, session.total_size - start);
    }

    private async transfer(run: number): Promise<void> {
        const session = this.session!;

        if (run !== this.runId) {
            return;
        }

        if (session.status === 'uploading') {
            this.samples = [];
            this.set({ phase: 'uploading', error: null });

            const lanes = Math.max(
                1,
                Math.min(this.config.parallelChunks, this.pending.length),
            );

            await Promise.all(
                Array.from({ length: lanes }, () => this.lane(run)),
            );

            if (run !== this.runId) {
                return;
            }

            const response = await fetch(finish.url(session.id), {
                method: 'POST',
                headers: jsonHeaders(),
                credentials: 'same-origin',
            });

            if (run !== this.runId) {
                return;
            }

            if (!response.ok) {
                throw new FatalUploadError(
                    describeStatus(
                        response.status,
                        await messageFrom(response),
                    ),
                );
            }
        }

        this.set({
            phase: 'processing',
            uploadedBytes: session.total_size,
            bytesPerSecond: null,
            secondsLeft: null,
            retrying: false,
        });

        await this.awaitProcessing(run);
    }

    /** One of a few parallel workers pulling chunk indices off the shared list. */
    private async lane(run: number): Promise<void> {
        for (;;) {
            if (run !== this.runId) {
                return;
            }

            const index = this.pending.shift();

            if (index === undefined) {
                return;
            }

            try {
                await this.sendWithRetry(index, run);
            } catch (error) {
                // Put the chunk back so a resume sends it again, unless a
                // newer run already owns the list.
                if (run === this.runId) {
                    this.pending.unshift(index);
                }

                if (error instanceof Interrupted) {
                    return;
                }

                throw error;
            }
        }
    }

    private async sendWithRetry(index: number, run: number): Promise<void> {
        for (let attempt = 0; ; attempt++) {
            if (run !== this.runId) {
                throw new Interrupted();
            }

            try {
                await this.send(index);
                this.set({ retrying: false });

                return;
            } catch (error) {
                if (
                    error instanceof FatalUploadError ||
                    error instanceof Interrupted
                ) {
                    throw error;
                }

                if (run !== this.runId) {
                    throw new Interrupted();
                }

                if (attempt >= this.config.maxRetries) {
                    throw new ConnectionLostError();
                }

                this.set({ retrying: true });

                // Exponential backoff with jitter; waiting for the network to
                // come back does not use up an attempt's delay budget twice.
                await sleep(
                    Math.min(1000 * 2 ** attempt, 30_000) + Math.random() * 500,
                );
                await backOnline();
            }
        }
    }

    private send(index: number): Promise<void> {
        const session = this.session!;
        const start = index * session.chunk_size;
        const body = this.file!.slice(start, start + this.chunkLength(index));

        return new Promise((resolve, reject) => {
            const xhr = new XMLHttpRequest();
            const entry = { xhr, loaded: 0 };

            this.inFlight.set(index, entry);

            xhr.open('PUT', storeChunk.url({ upload: session.id, index }));
            xhr.setRequestHeader('Accept', 'application/json');
            xhr.setRequestHeader('Content-Type', 'application/octet-stream');
            xhr.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
            xhr.setRequestHeader('X-XSRF-TOKEN', xsrfToken());

            // No fixed time limit: a large chunk on a slow line may need
            // many minutes. Only a request that stops moving is given up on.
            let stalled = false;
            let stallTimer: ReturnType<typeof setTimeout>;
            const watchForStall = () => {
                clearTimeout(stallTimer);
                stallTimer = setTimeout(() => {
                    stalled = true;
                    xhr.abort();
                }, STALL_MS);
            };

            xhr.upload.onprogress = (event) => {
                entry.loaded = event.loaded;
                watchForStall();
                this.reportProgress();
            };

            const settle = (outcome: () => void) => {
                clearTimeout(stallTimer);

                if (this.inFlight.get(index) === entry) {
                    this.inFlight.delete(index);
                }

                outcome();
            };

            xhr.onload = () =>
                settle(() => {
                    if (xhr.status >= 200 && xhr.status < 300) {
                        this.confirmedBytes += body.size;
                        this.reportProgress();
                        resolve();

                        return;
                    }

                    // Server trouble and rate limits are worth another try.
                    if (
                        xhr.status >= 500 ||
                        xhr.status === 429 ||
                        xhr.status === 408
                    ) {
                        reject(new Error(`HTTP ${xhr.status}`));

                        return;
                    }

                    let message = `The server refused part of the file (${xhr.status}).`;

                    try {
                        const parsed = JSON.parse(xhr.responseText) as {
                            message?: string;
                        };

                        message = parsed.message ?? message;
                    } catch {
                        // Keep the generic message.
                    }

                    reject(
                        new FatalUploadError(
                            describeStatus(xhr.status, message),
                        ),
                    );
                });

            xhr.onerror = () => settle(() => reject(new Error('network')));
            xhr.onabort = () =>
                settle(() =>
                    reject(stalled ? new Error('stalled') : new Interrupted()),
                );

            watchForStall();
            xhr.send(body);
        });
    }

    private reportProgress(): void {
        let uploaded = this.confirmedBytes;

        for (const entry of this.inFlight.values()) {
            uploaded += entry.loaded;
        }

        uploaded = Math.min(uploaded, this.state.fileSize);

        const now = performance.now();

        this.samples.push({ at: now, bytes: uploaded });
        this.samples = this.samples.filter(
            (sample) => now - sample.at <= SPEED_WINDOW_MS,
        );

        const oldest = this.samples[0];
        const elapsed = (now - oldest.at) / 1000;
        const speed =
            elapsed > 0.5 ? (uploaded - oldest.bytes) / elapsed : null;

        this.set({
            uploadedBytes: uploaded,
            bytesPerSecond:
                speed !== null && speed > 0 ? speed : this.state.bytesPerSecond,
            secondsLeft:
                speed !== null && speed > 0
                    ? (this.state.fileSize - uploaded) / speed
                    : this.state.secondsLeft,
        });
    }

    private async awaitProcessing(run: number): Promise<void> {
        const session = this.session!;
        let errors = 0;

        for (;;) {
            if (run !== this.runId) {
                return;
            }

            try {
                const response = await fetch(show.url(session.id), {
                    headers: jsonHeaders(),
                    credentials: 'same-origin',
                });

                if (run !== this.runId) {
                    return;
                }

                if (response.ok) {
                    const current = (await response.json()) as UploadSession;

                    errors = 0;

                    // The file is assembled and verified; the model stays in
                    // "processing" while its phone-sized copy is made.
                    if (
                        current.status === 'completed' &&
                        current.model_status !== 'processing'
                    ) {
                        this.set({ phase: 'done' });

                        return;
                    }

                    if (
                        current.status === 'completed' &&
                        !this.state.optimizing
                    ) {
                        this.set({ optimizing: true });
                    }

                    if (
                        current.status === 'failed' ||
                        current.status === 'cancelled'
                    ) {
                        throw new FatalUploadError(
                            current.failure_reason ??
                                'The server could not process this file.',
                        );
                    }
                } else if (response.status === 401 || response.status === 419) {
                    throw new FatalUploadError(
                        'Your session has expired. The file is safely on the server and is still being processed. Sign in again to see the result.',
                    );
                } else if (response.status === 404) {
                    throw new FatalUploadError(
                        'This upload no longer exists on the server. It may have been cancelled or deleted elsewhere.',
                    );
                } else {
                    errors++;
                }
            } catch (error) {
                if (error instanceof FatalUploadError) {
                    throw error;
                }

                // A dropped poll is harmless: try again.
                errors++;
            }

            if (errors >= MAX_POLL_ERRORS) {
                throw new FatalUploadError(
                    'Lost contact with the server while the file was being processed. The file itself was uploaded: open the model list to see the result.',
                );
            }

            await sleep(POLL_MS);
        }
    }

    private abortInFlight(): void {
        for (const { xhr } of this.inFlight.values()) {
            xhr.abort();
        }

        this.inFlight.clear();
    }

    private fail(run: number, error: unknown): void {
        if (error instanceof Interrupted || run !== this.runId) {
            return;
        }

        // End this run: other lanes must stop pulling chunks, and nothing
        // still awaiting a response may change the state afterwards.
        this.runId++;
        this.abortInFlight();

        // fetch() rejects with a TypeError when the network is unreachable.
        const offline = error instanceof TypeError;

        if (
            (error instanceof ConnectionLostError || offline) &&
            this.session?.status === 'uploading'
        ) {
            this.set({
                phase: 'paused',
                error: 'The connection kept failing. Nothing is lost: press Resume to continue from where it stopped.',
                bytesPerSecond: null,
                secondsLeft: null,
                retrying: false,
            });

            return;
        }

        this.set({
            phase: 'failed',
            error:
                error instanceof FatalUploadError
                    ? error.message
                    : offline
                      ? 'The server could not be reached. Check your connection, then select the file again: parts already uploaded are kept.'
                      : 'Something went wrong while uploading. Select the file again to continue.',
            bytesPerSecond: null,
            secondsLeft: null,
            retrying: false,
        });
    }

    private set(patch: Partial<UploadState>): void {
        this.state = { ...this.state, ...patch };
        this.onChange(this.state);
    }
}
