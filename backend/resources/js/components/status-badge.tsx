import {
    AlertTriangle,
    CircleCheck,
    CircleDashed,
    LoaderCircle,
} from 'lucide-react';
import { Badge } from '@/components/ui/badge';
import { cn } from '@/lib/utils';
import type { HomeModelStatus } from '@/types';

const STATUS: Record<
    HomeModelStatus,
    { label: string; icon: typeof CircleCheck; className: string }
> = {
    published: {
        label: 'Published',
        icon: CircleCheck,
        className:
            'border-emerald-600/25 bg-emerald-500/10 text-emerald-800 dark:text-emerald-300',
    },
    draft: {
        label: 'Draft',
        icon: CircleDashed,
        className: 'border-border bg-muted text-muted-foreground',
    },
    processing: {
        label: 'Processing',
        icon: LoaderCircle,
        className:
            'border-sky-600/25 bg-sky-500/10 text-sky-800 dark:text-sky-300',
    },
    failed: {
        label: 'Failed',
        icon: AlertTriangle,
        className:
            'border-destructive/30 bg-destructive/10 text-destructive dark:text-red-300',
    },
};

// Status is always carried by an icon and a word, never by colour alone.
export function ModelStatusBadge({ status }: { status: HomeModelStatus }) {
    const { label, icon: Icon, className } = STATUS[status];

    return (
        <Badge variant="outline" className={className}>
            <Icon
                aria-hidden
                className={cn(
                    status === 'processing' && 'motion-safe:animate-spin',
                )}
            />
            {label}
        </Badge>
    );
}

export function ActiveBadge({ active }: { active: boolean }) {
    return (
        <Badge
            variant="outline"
            className={
                active
                    ? 'border-emerald-600/25 bg-emerald-500/10 text-emerald-800 dark:text-emerald-300'
                    : 'border-border bg-muted text-muted-foreground'
            }
        >
            {active ? 'Active' : 'Deactivated'}
        </Badge>
    );
}

export function RoleBadge({ role }: { role: 'admin' | 'user' }) {
    return (
        <Badge variant={role === 'admin' ? 'default' : 'outline'}>
            {role === 'admin' ? 'Admin' : 'App user'}
        </Badge>
    );
}
