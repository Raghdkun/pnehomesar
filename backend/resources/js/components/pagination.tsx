import { Link } from '@inertiajs/react';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import { Button } from '@/components/ui/button';
import type { Paginated } from '@/types';

export function Pagination({
    meta,
    noun,
}: {
    meta: Paginated<unknown>['meta'];
    noun: string;
}) {
    if (meta.total === 0) {
        return null;
    }

    const previous = meta.links[0]?.url ?? null;
    const next = meta.links[meta.links.length - 1]?.url ?? null;

    return (
        <nav
            aria-label="Pagination"
            className="flex flex-wrap items-center justify-between gap-3 text-sm text-muted-foreground"
        >
            <p>
                {meta.from}–{meta.to} of {meta.total} {noun}
            </p>
            {meta.last_page > 1 && (
                <div className="flex items-center gap-2">
                    <span>
                        Page {meta.current_page} of {meta.last_page}
                    </span>
                    <PageLink href={previous} label="Previous page">
                        <ChevronLeft aria-hidden />
                    </PageLink>
                    <PageLink href={next} label="Next page">
                        <ChevronRight aria-hidden />
                    </PageLink>
                </div>
            )}
        </nav>
    );
}

function PageLink({
    href,
    label,
    children,
}: {
    href: string | null;
    label: string;
    children: React.ReactNode;
}) {
    if (href === null) {
        return (
            <Button variant="outline" size="icon" disabled aria-label={label}>
                {children}
            </Button>
        );
    }

    return (
        <Button variant="outline" size="icon" asChild>
            <Link href={href} preserveScroll aria-label={label}>
                {children}
            </Link>
        </Button>
    );
}
