import type { ReactNode } from 'react';

export function PageHeader({
    title,
    description,
    children,
}: {
    title: string;
    description?: ReactNode;
    children?: ReactNode;
}) {
    return (
        <header className="flex flex-wrap items-start justify-between gap-x-6 gap-y-3">
            <div className="min-w-0 space-y-1">
                <h1 className="text-xl font-semibold tracking-tight text-balance">
                    {title}
                </h1>
                {description && (
                    <p className="max-w-[65ch] text-sm text-muted-foreground">
                        {description}
                    </p>
                )}
            </div>
            {children && (
                <div className="flex shrink-0 flex-wrap items-center gap-2">
                    {children}
                </div>
            )}
        </header>
    );
}

export function Section({
    title,
    description,
    children,
    id,
}: {
    title: string;
    description?: ReactNode;
    children: ReactNode;
    id?: string;
}) {
    return (
        <section aria-labelledby={id} className="space-y-4 border-t pt-6">
            <div className="space-y-1">
                <h2 id={id} className="text-base font-medium">
                    {title}
                </h2>
                {description && (
                    <p className="max-w-[65ch] text-sm text-muted-foreground">
                        {description}
                    </p>
                )}
            </div>
            {children}
        </section>
    );
}
