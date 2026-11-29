import { useEffect, useMemo, useState } from 'react';
import { GlbUploader, initialUploadState } from '@/lib/glb-uploader';
import type { UploadState } from '@/lib/glb-uploader';
import type { UploadConfig } from '@/types';

const ACTIVE = new Set(['hashing', 'uploading', 'paused']);

export function useGlbUpload(config: UploadConfig) {
    const [state, setState] = useState<UploadState>(initialUploadState);
    const uploader = useMemo(() => new GlbUploader(config, setState), [config]);

    useEffect(() => () => uploader.dispose(), [uploader]);

    // Leaving mid-upload is recoverable, but worth a warning.
    useEffect(() => {
        if (!ACTIVE.has(state.phase)) {
            return;
        }

        const warn = (event: BeforeUnloadEvent) => event.preventDefault();

        window.addEventListener('beforeunload', warn);

        return () => window.removeEventListener('beforeunload', warn);
    }, [state.phase]);

    return { state, uploader };
}
