import type { Auth } from '@/types/auth';

declare module 'react' {
    interface InputHTMLAttributes<T> {
        passwordrules?: string;
    }

    // The <model-viewer> web component used for the dashboard's 3D preview.
    namespace JSX {
        interface IntrinsicElements {
            'model-viewer': React.DetailedHTMLProps<
                React.HTMLAttributes<HTMLElement>,
                HTMLElement
            > & {
                src?: string;
                alt?: string;
                'camera-controls'?: boolean;
                'touch-action'?: string;
                'shadow-intensity'?: string;
                'interaction-prompt'?: string;
                exposure?: string;
                loading?: 'auto' | 'lazy' | 'eager';
            };
        }
    }
}

declare module '@inertiajs/core' {
    export interface InertiaConfig {
        sharedPageProps: {
            name: string;
            auth: Auth;
            sidebarOpen: boolean;
            [key: string]: unknown;
        };
    }
}
