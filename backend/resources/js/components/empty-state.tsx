import type { LucideIcon } from 'lucide-react';
import type { ReactNode } from 'react';

export function EmptyState({
    icon: Icon,
    title,
    description,
    children,
}: {
    icon: LucideIcon;
    title: string;
    description: string;
    children?: ReactNode;
}) {
    return (
        <div className="flex flex-col items-center gap-3 rounded-lg border border-dashed px-6 py-14 text-center">
            <Icon aria-hidden className="size-8 text-muted-foreground" />
            <div className="space-y-1">
                <p className="font-medium">{title}</p>
                <p className="mx-auto max-w-[48ch] text-sm text-muted-foreground">
                    {description}
                </p>
            </div>
            {children}
        </div>
    );
}
