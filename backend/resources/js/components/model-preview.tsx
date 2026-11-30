import { Box, TriangleAlert } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Spinner } from '@/components/ui/spinner';
import { formatBytes } from '@/lib/format';

type Stage = 'idle' | 'loading' | 'ready' | 'error';

// Above this, loading the file into a browser tab is slow enough to ask first.
const AUTOLOAD_LIMIT = 60 * 1024 * 1024;

/**
 * Interactive 3D preview so an admin can confirm the right file was uploaded
 * before publishing. The viewer library is only downloaded when it is needed.
 */
export function ModelPreview({
    src,
    name,
    fileSize,
}: {
    src: string;
    name: string;
    fileSize: number | null;
}) {
    const heavy = (fileSize ?? 0) > AUTOLOAD_LIMIT;
    const [stage, setStage] = useState<Stage>(heavy ? 'idle' : 'loading');
    const [progress, setProgress] = useState(0);
    const [libraryReady, setLibraryReady] = useState(false);
    // Bumped by "Try again": a new element is the only way to make the
    // viewer fetch the same URL again.
    const [attempt, setAttempt] = useState(0);
    const viewer = useRef<HTMLElement>(null);

    useEffect(() => {
        if (stage === 'idle' || libraryReady) {
            return;
        }

        let cancelled = false;

        import('@google/model-viewer')
            .then(() => !cancelled && setLibraryReady(true))
            .catch(() => !cancelled && setStage('error'));

        return () => {
            cancelled = true;
        };
    }, [stage, libraryReady]);

    useEffect(() => {
        const element = viewer.current;

        if (!element || !libraryReady) {
            return;
        }

        const onLoad = () => {
            muteEmbeddedLights(element);
            setStage('ready');
        };
        const onError = () => setStage('error');
        const onProgress = (event: Event) =>
            setProgress(
                (event as CustomEvent<{ totalProgress: number }>).detail
                    .totalProgress,
            );

        element.addEventListener('load', onLoad);
        element.addEventListener('error', onError);
        element.addEventListener('progress', onProgress);

        return () => {
            element.removeEventListener('load', onLoad);
            element.removeEventListener('error', onError);
            element.removeEventListener('progress', onProgress);
        };
    }, [libraryReady, attempt]);

    return (
        <div className="relative aspect-[4/3] w-full overflow-hidden rounded-lg border bg-muted/40 sm:aspect-video">
            {libraryReady && stage !== 'idle' && (
                <model-viewer
                    key={attempt}
                    ref={viewer}
                    src={src}
                    alt={`3D preview of ${name}`}
                    camera-controls
                    touch-action="pan-y"
                    shadow-intensity="0.6"
                    interaction-prompt="none"
                    exposure="1"
                    className="size-full"
                />
            )}

            {stage === 'idle' && (
                <Overlay>
                    <Box aria-hidden className="size-8 text-muted-foreground" />
                    <p className="max-w-[40ch] text-sm text-muted-foreground">
                        This file is {formatBytes(fileSize)}. Loading the
                        preview downloads all of it into this browser tab and
                        may take a while.
                    </p>
                    <Button
                        variant="outline"
                        onClick={() => setStage('loading')}
                    >
                        Load 3D preview
                    </Button>
                </Overlay>
            )}

            {stage === 'loading' && (
                <Overlay>
                    <Spinner
                        className="size-6"
                        role="presentation"
                        aria-label={undefined}
                    />
                    <p className="text-sm text-muted-foreground" role="status">
                        Loading preview
                        {progress > 0
                            ? ` (${Math.round(progress * 100)}%)`
                            : ''}
                    </p>
                </Overlay>
            )}

            {stage === 'error' && (
                <Overlay>
                    <TriangleAlert
                        aria-hidden
                        className="size-8 text-destructive"
                    />
                    <p className="max-w-[44ch] text-sm" role="alert">
                        The preview could not be displayed. The file may be too
                        large for this browser, or it may use features the
                        viewer does not support. The stored file is unchanged.
                    </p>
                    <Button
                        variant="outline"
                        onClick={() => {
                            setProgress(0);
                            setAttempt((current) => current + 1);
                            setStage('loading');
                        }}
                    >
                        Try again
                    </Button>
                </Overlay>
            )}

            {stage === 'ready' && (
                <p className="pointer-events-none absolute bottom-2 left-3 text-xs text-muted-foreground">
                    Drag to orbit, scroll or pinch to zoom
                </p>
            )}
        </div>
    );
}

type SceneObject = { isLight?: boolean; visible: boolean };
type ViewerScene = {
    traverse: (visit: (object: SceneObject) => void) => void;
    queueRender?: () => void;
};

/**
 * Unreal exports include the level's lamps, with brightness in physical
 * units. The viewer adds them to its own lighting and the model turns
 * almost white. The viewer has no setting for this, so its scene is reached
 * directly; if a future version changes its internals this quietly does
 * nothing and the preview is merely too bright again.
 */
function muteEmbeddedLights(element: HTMLElement): void {
    try {
        const key = Object.getOwnPropertySymbols(element).find(
            (symbol) => symbol.description === 'scene',
        );
        const scene = key
            ? (element as unknown as Record<symbol, ViewerScene | undefined>)[
                  key
              ]
            : undefined;

        scene?.traverse((object) => {
            if (object.isLight) {
                object.visible = false;
            }
        });
        scene?.queueRender?.();
    } catch {
        // Preview only: never let this break the page.
    }
}

function Overlay({ children }: { children: React.ReactNode }) {
    return (
        <div className="absolute inset-0 flex flex-col items-center justify-center gap-3 bg-background/70 p-6 text-center">
            {children}
        </div>
    );
}
