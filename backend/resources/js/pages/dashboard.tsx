import { Head, Link } from '@inertiajs/react';
import { Box, TriangleAlert, Upload } from 'lucide-react';
import { EmptyState } from '@/components/empty-state';
import { PageHeader } from '@/components/page-header';
import { ModelStatusBadge } from '@/components/status-badge';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { Button } from '@/components/ui/button';
import { formatBytes, formatDate } from '@/lib/format';
import { dashboard } from '@/routes';
import { create, index as modelsIndex, show } from '@/routes/models';
import { index as usersIndex } from '@/routes/users';
import type { Collection, HomeModel } from '@/types';

type Stats = {
    app_users: number;
    admins: number;
    inactive_users: number;
    models: number;
    published_models: number;
    draft_models: number;
    processing_models: number;
    failed_models: number;
    assignments: number;
    storage_used: number;
};

export default function Dashboard({
    stats,
    recentModels,
}: {
    stats: Stats;
    recentModels: Collection<HomeModel>;
}) {
    const figures = [
        {
            label: 'App users',
            value: stats.app_users.toLocaleString(),
            note: `${stats.admins} admin${stats.admins === 1 ? '' : 's'}, ${stats.inactive_users} deactivated`,
            href: usersIndex.url(),
        },
        {
            label: 'Models',
            value: stats.models.toLocaleString(),
            note: `${stats.published_models} published, ${stats.draft_models} draft`,
            href: modelsIndex.url(),
        },
        {
            label: 'Assignments',
            value: stats.assignments.toLocaleString(),
            note: 'Model to user links',
            href: modelsIndex.url(),
        },
        {
            label: 'Storage used',
            value: formatBytes(stats.storage_used),
            note: 'GLB files on the server',
            href: modelsIndex.url(),
        },
    ];

    return (
        <>
            <Head title="Overview" />

            <div className="flex flex-1 flex-col gap-8 p-4 md:p-6">
                <PageHeader
                    title="Overview"
                    description="What is on the platform right now."
                >
                    <Button asChild>
                        <Link href={create()}>
                            <Upload aria-hidden />
                            Upload model
                        </Link>
                    </Button>
                </PageHeader>

                {stats.failed_models > 0 && (
                    <Alert variant="destructive">
                        <TriangleAlert aria-hidden />
                        <AlertTitle>
                            {stats.failed_models} upload
                            {stats.failed_models === 1 ? '' : 's'} failed
                            processing
                        </AlertTitle>
                        <AlertDescription>
                            <Link
                                href={modelsIndex({
                                    query: { status: 'failed' },
                                })}
                                className="underline underline-offset-4"
                            >
                                Review failed models
                            </Link>
                        </AlertDescription>
                    </Alert>
                )}

                <dl className="grid grid-cols-2 divide-x divide-y overflow-hidden rounded-lg border lg:grid-cols-4 lg:divide-y-0">
                    {figures.map((figure) => (
                        <div
                            key={figure.label}
                            className="relative p-4 hover:bg-muted/40"
                        >
                            <dt className="text-sm text-muted-foreground">
                                <Link
                                    href={figure.href}
                                    className="after:absolute after:inset-0 focus-visible:outline-none focus-visible:after:ring-[3px] focus-visible:after:ring-ring/50"
                                >
                                    {figure.label}
                                </Link>
                            </dt>
                            <dd className="mt-1 text-2xl font-semibold tracking-tight tabular-nums">
                                {figure.value}
                            </dd>
                            <dd className="mt-1 text-xs text-muted-foreground">
                                {figure.note}
                            </dd>
                        </div>
                    ))}
                </dl>

                <section aria-labelledby="recent-models" className="space-y-3">
                    <div className="flex items-baseline justify-between gap-4">
                        <h2
                            id="recent-models"
                            className="text-base font-medium"
                        >
                            Recent models
                        </h2>
                        {stats.processing_models > 0 && (
                            <p className="text-sm text-muted-foreground">
                                {stats.processing_models} still processing
                            </p>
                        )}
                    </div>

                    {recentModels.data.length === 0 ? (
                        <EmptyState
                            icon={Box}
                            title="No models yet"
                            description="Upload a .glb exported from Unreal Engine, check its preview, publish it, then assign it to users."
                        >
                            <Button asChild>
                                <Link href={create()}>
                                    Upload the first model
                                </Link>
                            </Button>
                        </EmptyState>
                    ) : (
                        <ul className="divide-y rounded-lg border">
                            {recentModels.data.map((model) => (
                                <li
                                    key={model.id}
                                    className="relative flex flex-wrap items-center gap-x-4 gap-y-1 px-4 py-3 hover:bg-muted/40"
                                >
                                    <Link
                                        href={show(model.id)}
                                        className="min-w-0 basis-full truncate font-medium after:absolute after:inset-0 sm:flex-1 sm:basis-0"
                                    >
                                        {model.name}
                                    </Link>
                                    <span className="text-sm text-muted-foreground tabular-nums">
                                        {model.has_file
                                            ? formatBytes(model.file_size)
                                            : 'No file yet'}
                                    </span>
                                    <span className="text-sm text-muted-foreground">
                                        {model.users_count ?? 0} assigned
                                    </span>
                                    <span className="text-sm text-muted-foreground">
                                        {formatDate(model.created_at)}
                                    </span>
                                    <ModelStatusBadge status={model.status} />
                                </li>
                            ))}
                        </ul>
                    )}
                </section>
            </div>
        </>
    );
}

Dashboard.layout = {
    breadcrumbs: [{ title: 'Overview', href: dashboard() }],
};
