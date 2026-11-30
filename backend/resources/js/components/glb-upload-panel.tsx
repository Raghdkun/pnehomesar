import {
    CircleCheck,
    FileBox,
    Pause,
    Play,
    TriangleAlert,
    Upload,
    X,
} from 'lucide-react';
import { useEffect, useId, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { ConfirmDialog } from '@/components/confirm-dialog';
import { Button } from '@/components/ui/button';
import { Spinner } from '@/components/ui/spinner';
import { useGlbUpload } from '@/hooks/use-glb-upload';
import { formatBytes, formatDuration } from '@/lib/format';
import type { UploadState } from '@/lib/glb-uploader';
import { cn } from '@/lib/utils';
import type { UploadConfig } from '@/types';

/**
 * Pick a GLB and upload it in chunks, with progress, pause, resume and
 * cancel. Used for new models and for replacing an existing model's file.
 */
export function GlbUploadPanel({
    config,
    homeModelId,
    modelName,
    onDone,
    onBusyChange,
    doneActions,
}: {
    config: UploadConfig;
    homeModelId?: number;
    /** Name for a new model. Ignored when replacing a file. */
    modelName?: string;
    onDone?: (modelId: number) => void;
    /** True from the moment a file is chosen until it is ready or given up. */
    onBusyChange?: (busy: boolean) => void;
    doneActions?: (modelId: number, reset: () => void) => ReactNode;
}) {
    const { state, uploader } = useGlbUpload(config);
    const [dragging, setDragging] = useState(false);
    const input = useRef<HTMLInputElement>(null);
    const inputId = useId();
    const notified = useRef(false);

    useEffect(() => {
        if (
            state.phase === 'done' &&
            state.modelId !== null &&
            !notified.current
        ) {
            notified.current = true;
            onDone?.(state.modelId);
        }

        if (state.phase !== 'done') {
            notified.current = false;
        }
    }, [state.phase, state.modelId, onDone]);

    const choose = (file: File | undefined) => {
        if (file) {
            void uploader.start(file, { name: modelName, homeModelId });
        }
    };

    const picking = ['idle', 'cancelled', 'failed'].includes(state.phase);
    const busy = !picking && state.phase !== 'done';

    useEffect(() => {
        onBusyChange?.(busy);
    }, [busy, onBusyChange]);

    return (
        <div className="space-y-4">
            {picking && (
                <>
                    {state.phase === 'failed' && state.error && (
                        <Alert variant="destructive">
                            <TriangleAlert aria-hidden />
                            <AlertTitle>Upload failed</AlertTitle>
                            <AlertDescription>{state.error}</AlertDescription>
                        </Alert>
                    )}

                    <label
                        htmlFor={inputId}
                        onDragOver={(event) => {
                            event.preventDefault();
                            setDragging(true);
                        }}
                        onDragLeave={() => setDragging(false)}
                        onDrop={(event) => {
                            event.preventDefault();
                            setDragging(false);
                            choose(event.dataTransfer.files[0]);
                        }}
                        className={cn(
                            'flex cursor-pointer flex-col items-center gap-3 rounded-lg border border-dashed px-6 py-12 text-center transition-colors',
                            'hover:bg-muted/50 has-focus-visible:border-ring has-focus-visible:ring-[3px] has-focus-visible:ring-ring/50',
                            dragging && 'border-primary bg-muted/60',
                        )}
                    >
                        <Upload
                            aria-hidden
                            className="size-8 text-muted-foreground"
                        />
                        <span className="space-y-1">
                            <span className="block font-medium">
                                Drop a .glb file here, or choose one
                            </span>
                            <span className="block text-sm text-muted-foreground">
                                Up to {formatBytes(config.maxSize)}. Sent in{' '}
                                {formatBytes(config.chunkSize)} parts, so a
                                dropped connection only repeats one part.
                            </span>
                        </span>
                        <input
                            ref={input}
                            id={inputId}
                            type="file"
                            accept=".glb,model/gltf-binary"
                            className="sr-only"
                            onChange={(event) => {
                                choose(event.target.files?.[0]);
                                event.target.value = '';
                            }}
                        />
                    </label>

                    <p className="text-sm text-muted-foreground">
                        Interrupted earlier? Choose the same file again and the
                        upload continues from the parts already on the server.
                    </p>
                </>
            )}

            {!picking && (
                <Progress
                    state={state}
                    config={config}
                    onPause={() => uploader.pause()}
                    onResume={() => void uploader.resume()}
                    onCancel={() => void uploader.cancel()}
                >
                    {state.phase === 'done' &&
                        state.modelId !== null &&
                        doneActions?.(state.modelId, () => uploader.reset())}
                </Progress>
            )}
        </div>
    );
}

const PHASE_LABEL: Record<string, string> = {
    optimizing: 'Optimising for phones',
    hashing: 'Checking file',
    uploading: 'Uploading',
    paused: 'Paused',
    processing: 'Processing on the server',
    done: 'Ready',
};

function Progress({
    state,
    config,
    onPause,
    onResume,
    onCancel,
    children,
}: {
    state: UploadState;
    config: UploadConfig;
    onPause: () => void;
    onResume: () => void;
    onCancel: () => void;
    children?: ReactNode;
}) {
    const hashing = state.phase === 'hashing';
    const done = hashing ? state.hashedBytes : state.uploadedBytes;
    const percent =
        state.fileSize > 0 ? Math.min(100, (done / state.fileSize) * 100) : 0;
    const settled = state.phase === 'processing' || state.phase === 'done';
    const large = state.fileSize > config.largeModelWarningSize;

    return (
        <div className="space-y-4 rounded-lg border p-4">
            <div className="flex items-start gap-3">
                <FileBox
                    aria-hidden
                    className="mt-0.5 size-5 shrink-0 text-muted-foreground"
                />
                <div className="min-w-0 flex-1">
                    <p className="truncate font-medium">{state.fileName}</p>
                    <p className="text-sm text-muted-foreground">
                        {formatBytes(state.fileSize)}
                    </p>
                </div>
                <p
                    className="flex shrink-0 items-center gap-2 text-sm font-medium"
                    role="status"
                    aria-live="polite"
                >
                    {(state.phase === 'processing' || hashing) && (
                        <Spinner role="presentation" aria-label={undefined} />
                    )}
                    {state.phase === 'done' && (
                        <CircleCheck
                            aria-hidden
                            className="size-4 text-emerald-600"
                        />
                    )}
                    {
                        PHASE_LABEL[
                            state.phase === 'processing' && state.optimizing
                                ? 'optimizing'
                                : state.phase
                        ]
                    }
                </p>
            </div>

            <div className="space-y-2">
                <div
                    role="progressbar"
                    aria-label={
                        hashing ? 'File check progress' : 'Upload progress'
                    }
                    aria-valuemin={0}
                    aria-valuemax={100}
                    aria-valuenow={Math.round(settled ? 100 : percent)}
                    className="h-2 overflow-hidden rounded-full bg-muted"
                >
                    <div
                        className={cn(
                            'h-full origin-left rounded-full bg-primary transition-transform duration-300 ease-out',
                            state.phase === 'paused' && 'bg-muted-foreground',
                            state.phase === 'processing' &&
                                'motion-safe:animate-pulse',
                        )}
                        style={{
                            transform: `scaleX(${(settled ? 100 : percent) / 100})`,
                        }}
                    />
                </div>

                <dl className="flex flex-wrap gap-x-6 gap-y-1 text-sm text-muted-foreground tabular-nums">
                    {hashing && (
                        <Stat
                            label="Checked"
                            value={`${percent.toFixed(0)}%`}
                        />
                    )}
                    {(state.phase === 'uploading' ||
                        state.phase === 'paused') && (
                        <>
                            <Stat
                                label="Progress"
                                value={`${percent.toFixed(1)}%`}
                            />
                            <Stat
                                label="Sent"
                                value={`${formatBytes(state.uploadedBytes)} of ${formatBytes(state.fileSize)}`}
                            />
                        </>
                    )}
                    {state.phase === 'uploading' && (
                        <>
                            <Stat
                                label="Speed"
                                value={
                                    state.bytesPerSecond === null
                                        ? 'Measuring'
                                        : `${formatBytes(state.bytesPerSecond)}/s`
                                }
                            />
                            <Stat
                                label="Time left"
                                value={formatDuration(state.secondsLeft)}
                            />
                        </>
                    )}
                </dl>
            </div>

            {hashing && (
                <p className="text-sm text-muted-foreground">
                    Reading the file to compute its checksum. Nothing has been
                    sent yet.
                </p>
            )}

            {state.phase === 'uploading' && state.resumedBytes > 0 && (
                <p className="text-sm text-muted-foreground">
                    Resumed: {formatBytes(state.resumedBytes)} were already on
                    the server.
                </p>
            )}

            {state.retrying && (
                <p
                    className="text-sm text-amber-700 dark:text-amber-300"
                    role="status"
                >
                    Connection problem. Retrying automatically.
                </p>
            )}

            {state.phase === 'paused' && (
                <p className="text-sm" role={state.error ? 'alert' : undefined}>
                    {state.error ??
                        'Paused. The parts already sent are kept on the server.'}
                </p>
            )}

            {state.phase === 'processing' && (
                <p className="text-sm text-muted-foreground">
                    {state.optimizing
                        ? 'The file is verified. A lighter copy for phones is now being made: fewer triangles and smaller textures. Your original is kept. For large files this can take a few minutes. You can leave this page; the model list shows the result.'
                        : 'The file is on the server. It is now being joined, verified and checksummed. You can leave this page; the model list shows the result.'}
                </p>
            )}

            {state.phase === 'done' && (
                <p className="text-sm">
                    Processing finished. The model is saved as a draft: check
                    the 3D preview, then publish it.
                </p>
            )}

            {large && state.phase !== 'hashing' && (
                <Alert>
                    <TriangleAlert aria-hidden />
                    <AlertTitle>Large model</AlertTitle>
                    <AlertDescription>
                        {state.fileSize > config.optimizerMinSize
                            ? 'Phones cannot display a file this size as it is. After the upload the server makes a lighter copy for the app automatically. Check its preview before publishing.'
                            : `This file is over ${formatBytes(config.largeModelWarningSize)}. It will upload and can be downloaded, but many phones run out of memory showing models this large in AR.`}
                    </AlertDescription>
                </Alert>
            )}

            <div className="flex flex-wrap gap-2">
                {/* One button for both, so keyboard focus stays on it
                    when Pause turns into Resume. */}
                {(state.phase === 'uploading' || state.phase === 'paused') && (
                    <Button
                        variant={
                            state.phase === 'paused' ? 'default' : 'outline'
                        }
                        onClick={state.phase === 'paused' ? onResume : onPause}
                    >
                        {state.phase === 'paused' ? (
                            <Play aria-hidden />
                        ) : (
                            <Pause aria-hidden />
                        )}
                        {state.phase === 'paused' ? 'Resume' : 'Pause'}
                    </Button>
                )}
                {state.phase === 'hashing' && (
                    <Button variant="ghost" onClick={onCancel}>
                        <X aria-hidden />
                        Cancel upload
                    </Button>
                )}
                {(state.phase === 'uploading' || state.phase === 'paused') && (
                    <ConfirmDialog
                        trigger={
                            <Button variant="ghost">
                                <X aria-hidden />
                                Cancel upload
                            </Button>
                        }
                        title="Cancel this upload?"
                        description={`The ${formatBytes(state.uploadedBytes)} already sent will be deleted from the server. To stop for now and continue later, use Pause instead.`}
                        confirmLabel="Cancel upload"
                        cancelLabel="Keep uploading"
                        destructive
                        onConfirm={onCancel}
                    />
                )}
                {children}
            </div>
        </div>
    );
}

function Stat({ label, value }: { label: string; value: string }) {
    return (
        <div className="flex gap-1.5">
            <dt>{label}</dt>
            <dd className="font-medium text-foreground">{value}</dd>
        </div>
    );
}
