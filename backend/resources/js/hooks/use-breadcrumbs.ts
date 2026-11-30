import { resetLayoutProps, setLayoutProps } from '@inertiajs/react';
import { useEffect } from 'react';
import type { BreadcrumbItem } from '@/types';

/**
 * Breadcrumbs that depend on page data (a user's or a model's name).
 * Static trails use `Page.layout = { breadcrumbs }` instead.
 */
export function useBreadcrumbs(breadcrumbs: BreadcrumbItem[]): void {
    const key = breadcrumbs.map((item) => item.title).join('/');

    useEffect(() => {
        setLayoutProps({ breadcrumbs });

        // Without this the next page keeps showing this page's trail.
        return () => resetLayoutProps();
        // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [key]);
}
