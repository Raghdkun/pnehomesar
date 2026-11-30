import { router } from '@inertiajs/react';
import { useEffect, useState } from 'react';
import { GlbUploader, initialUploadState } from '@/lib/glb-uploader';
import type { UploadState } from '@/lib/glb-uploader';
import type { UploadConfig } from '@/types';

const ACTIVE = new Set(['hashing', 'uploading', 'paused']);

export function useGlbUpload(config: UploadConfig) {
    const [state, setState] = useState<UploadState>(initialUploadState);
    // One uploader for the life of the component. The config prop is a new
    // object after every Inertia visit; recreating the uploader with it would
    // silently abandon an upload in progress.
    const [uploader] = useState(() => new GlbUploader(config, setState));

    useEffect(() => () => uploader.dispose(), [uploader]);

    // Leaving mid-upload is recoverable, but worth a warning.
    useEffect(() => {
        if (!ACTIVE.has(state.phase)) {
            return;
        }

        const warn = (event: BeforeUnloadEvent) => event.preventDefault();

        window.addEventListener('beforeunload', warn);

        // Links inside the dashboard do not fire beforeunload.
        const stopListening = router.on('before', (event) => {
            const visit = event.detail.visit;

            // Background refreshes of the current page are not navigation.
            if (
                visit.method !== 'get' ||
                visit.url.pathname === window.location.pathname
            ) {
                return;
            }

            if (
                !window.confirm(
                    'An upload is in progress. Leave this page? The upload will stop; you can continue it later by selecting the same file.',
                )
            ) {
                event.preventDefault();
            }
        });

        return () => {
            window.removeEventListener('beforeunload', warn);
            stopListening();
        };
    }, [state.phase]);

    return { state, uploader };
}
