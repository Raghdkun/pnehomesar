import { Head, Link } from '@inertiajs/react';
import { Box, ImageOff, TriangleAlert, Upload } from 'lucide-react';
import { EmptyState } from '@/components/empty-state';
import { ListFilters } from '@/components/list-filters';
import { PageHeader } from '@/components/page-header';
import { Pagination } from '@/components/pagination';
import { ModelStatusBadge } from '@/components/status-badge';
import { Button } from '@/components/ui/button';
import { formatBytes, formatDate } from '@/lib/format';
import { create, index, show } from '@/routes/models';
import type { HomeModel, Paginated } from '@/types';

export default function ModelsIndex({
    models,
    filters,
}: {
    models: Paginated<HomeModel>;
    filters: { search: string; status: string };
}) {
    const filtered = Object.values(filters).some((value) => value !== '');

    return (
        <>
            <Head title="Models" />

            <div className="flex flex-1 flex-col gap-6 p-4 md:p-6">
                <PageHeader
                    title="Models"
                    description="3D homes as .glb files. A model reaches a phone only once it is published and assigned to that user."
                >
                    <Button asChild>
                        <Link href={create()}>
                            <Upload aria-hidden />
                            Upload model
                        </Link>
                    </Button>
                </PageHeader>

                <ListFilters
                    url={index.url()}
                    filters={filters}
                    searchLabel="Search by name or description"
                    selects={[
                        {
                            name: 'status',
                            label: 'Status',
                            allLabel: 'Any status',
                            choices: [
                                { value: 'published', label: 'Published' },
                                { value: 'draft', label: 'Draft' },
                                { value: 'processing', label: 'Processing' },
                                { value: 'failed', label: 'Failed' },
                            ],
                        },
                    ]}
                />

                {models.data.length === 0 ? (
                    <EmptyState
                        icon={Box}
                        title={
                            filtered
                                ? 'No models match these filters'
                                : 'No models yet'
                        }
                        description={
                            filtered
                                ? 'Try a different search, or clear the filters.'
                                : 'Upload a .glb exported from Unreal Engine to get started.'
                        }
                    >
                        {!filtered && (
                            <Button asChild>
                                <Link href={create()}>
                                    Upload the first model
                                </Link>
                            </Button>
                        )}
                    </EmptyState>
                ) : (
                    <ul className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-4">
                        {models.data.map((model) => (
                            <li
                                key={model.id}
                                className="group relative flex flex-col overflow-hidden rounded-lg border transition-colors hover:bg-muted/40 has-focus-visible:ring-[3px] has-focus-visible:ring-ring/50"
                            >
                                <div className="relative aspect-video bg-muted">
                                    {model.thumbnail_url ? (
                                        <img
                                            src={model.thumbnail_url}
                                            alt=""
                                            loading="lazy"
                                            className="size-full object-cover"
                                        />
                                    ) : (
                                        <div className="flex size-full items-center justify-center text-muted-foreground">
                                            <ImageOff
                                                aria-hidden
                                                className="size-6"
                                            />
                                            <span className="sr-only">
                                                No thumbnail
                                            </span>
                                        </div>
                                    )}
                                    <div className="absolute top-2 left-2">
                                        <ModelStatusBadge
                                            status={model.status}
                                        />
                                    </div>
                                </div>

                                <div className="flex flex-1 flex-col gap-1 p-3">
                                    <h2 className="truncate font-medium">
                                        <Link
                                            href={show(model.id)}
                                            className="after:absolute after:inset-0 focus-visible:outline-none"
                                        >
                                            {model.name}
                                        </Link>
                                    </h2>
                                    {model.status === 'failed' ? (
                                        <p className="line-clamp-2 text-sm text-destructive dark:text-red-300">
                                            {model.failure_reason}
                                        </p>
                                    ) : (
                                        <p className="text-sm text-muted-foreground tabular-nums">
                                            {model.has_file
                                                ? model.optimized_size
                                                    ? `${formatBytes(model.optimized_size)} for phones`
                                                    : formatBytes(
                                                          model.file_size,
                                                      )
                                                : 'Waiting for file'}
                                            {' · '}
                                            {model.users_count ?? 0} assigned
                                            {' · '}
                                            {formatDate(model.created_at)}
                                        </p>
                                    )}
                                    {model.is_large_for_ar && (
                                        <p className="flex items-center gap-1.5 text-sm text-amber-700 dark:text-amber-300">
                                            <TriangleAlert
                                                aria-hidden
                                                className="size-3.5"
                                            />
                                            May be too large for AR on phones
                                        </p>
                                    )}
                                </div>
                            </li>
                        ))}
                    </ul>
                )}

                <Pagination meta={models.meta} noun="models" />
            </div>
        </>
    );
}

ModelsIndex.layout = {
    breadcrumbs: [{ title: 'Models', href: index() }],
};
