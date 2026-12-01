import { Form, Head, router } from '@inertiajs/react';
import { CircleCheck, ImageOff, TriangleAlert } from 'lucide-react';
import { useEffect, useState } from 'react';
import { AssignmentPicker } from '@/components/assignment-picker';
import { ConfirmDialog } from '@/components/confirm-dialog';
import { GlbUploadPanel } from '@/components/glb-upload-panel';
import InputError from '@/components/input-error';
import { ModelPreview } from '@/components/model-preview';
import { PageHeader, Section } from '@/components/page-header';
import {
    ActiveBadge,
    ModelStatusBadge,
    RoleBadge,
} from '@/components/status-badge';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { Button } from '@/components/ui/button';
import {
    Dialog,
    DialogClose,
    DialogContent,
    DialogDescription,
    DialogFooter,
    DialogHeader,
    DialogTitle,
    DialogTrigger,
} from '@/components/ui/dialog';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Spinner } from '@/components/ui/spinner';
import { useBreadcrumbs } from '@/hooks/use-breadcrumbs';
import { formatBytes, formatDate } from '@/lib/format';
import {
    destroy,
    index,
    optimize,
    publish,
    show,
    unpublish,
    update,
    users as usersRoute,
} from '@/routes/models';
import {
    destroy as destroyThumbnail,
    store as storeThumbnail,
} from '@/routes/models/thumbnail';
import type {
    Collection,
    HomeModel,
    ManagedUser,
    UploadConfig,
    UploadSession,
} from '@/types';

type Props = {
    model: HomeModel;
    fileUrl: string | null;
    assignedUserIds: number[];
    users: Collection<ManagedUser>;
    activeUpload: UploadSession | null;
    uploadConfig: UploadConfig;
};

export default function ModelsShow({
    model,
    fileUrl,
    assignedUserIds,
    users,
    activeUpload,
    uploadConfig,
}: Props) {
    useBreadcrumbs([
        { title: 'Models', href: index() },
        { title: model.name, href: show(model.id) },
    ]);

    const [busy, setBusy] = useState(false);
    const [replacing, setReplacing] = useState(
        activeUpload?.status === 'uploading',
    );
    // "Processing" with an upload still open means this browser (or nobody)
    // is sending the file: there is nothing on the server to wait for yet.
    const processing =
        (model.status === 'processing' &&
            activeUpload?.status !== 'uploading') ||
        model.optimization_status === 'pending' ||
        activeUpload?.status === 'assembling';

    // While the queue works on the file, refresh until it is done.
    useEffect(() => {
        if (!processing) {
            return;
        }

        const timer = setInterval(
            () => router.reload({ only: ['model', 'fileUrl', 'activeUpload'] }),
            3000,
        );

        return () => clearInterval(timer);
    }, [processing]);

    const act = (method: 'post' | 'delete', url: string) =>
        router.visit(url, {
            method,
            preserveScroll: true,
            onStart: () => setBusy(true),
            onFinish: () => setBusy(false),
        });

    return (
        <>
            <Head title={model.name} />

            <div className="flex flex-1 flex-col gap-8 p-4 md:p-6">
                <PageHeader
                    title={model.name}
                    description={
                        model.has_file
                            ? `${model.original_filename ?? 'model.glb'} · ${formatBytes(model.file_size)} · uploaded ${formatDate(model.created_at)}${model.uploader ? ` by ${model.uploader}` : ''}`
                            : 'No file stored yet.'
                    }
                >
                    <ModelStatusBadge status={model.status} />
                    {model.status === 'draft' && model.has_file && (
                        <Button
                            disabled={busy}
                            onClick={() => act('post', publish.url(model.id))}
                        >
                            {busy && <Spinner />}
                            Publish
                        </Button>
                    )}
                    {model.status === 'published' && (
                        <ConfirmDialog
                            trigger={
                                <Button variant="outline" disabled={busy}>
                                    {busy && <Spinner />}
                                    Unpublish
                                </Button>
                            }
                            title={`Unpublish “${model.name}”?`}
                            description={
                                assignedUserIds.length > 0
                                    ? `It disappears from the app for ${assignedUserIds.length} assigned user${assignedUserIds.length === 1 ? '' : 's'}, and copies already downloaded are removed from their phones the next time the app refreshes. Assignments are kept, so publishing again restores access.`
                                    : 'Nobody is assigned yet, so no one loses access. You can publish it again at any time.'
                            }
                            confirmLabel="Unpublish"
                            cancelLabel="Keep published"
                            onConfirm={() =>
                                act('delete', unpublish.url(model.id))
                            }
                        />
                    )}
                </PageHeader>

                {model.status === 'processing' && (
                    <Alert>
                        <Spinner />
                        <AlertTitle>Processing</AlertTitle>
                        <AlertDescription>
                            {activeUpload?.status === 'uploading'
                                ? 'The upload has not finished. Choose the same file below to continue it.'
                                : model.optimization_status === 'pending'
                                  ? 'The file is verified. A lighter copy for phones is being made. This page updates by itself.'
                                  : 'The file is being joined, verified and checksummed on the server. This page updates by itself.'}
                        </AlertDescription>
                    </Alert>
                )}

                {model.has_file && model.status !== 'processing' && (
                    <OptimizationNotice
                        model={model}
                        busy={busy}
                        onRerun={() => act('post', optimize.url(model.id))}
                    />
                )}

                {model.status === 'failed' && (
                    <Alert variant="destructive">
                        <TriangleAlert aria-hidden />
                        <AlertTitle>Processing failed</AlertTitle>
                        <AlertDescription>
                            {model.failure_reason} Upload the file again below,
                            or delete this model.
                        </AlertDescription>
                    </Alert>
                )}

                {model.has_file && model.status !== 'processing' && (
                    <p className="text-sm text-muted-foreground">
                        {model.hd_size
                            ? `HD copy for the app's 3D view: ${formatBytes(model.hd_size)}. `
                            : "No HD copy for the app's 3D view (it is made a few minutes after processing, for large models only). "}
                        {model.has_walk_map
                            ? 'Walls and stairs for the walk-through are ready.'
                            : 'Walls and stairs for the walk-through are not ready yet.'}
                    </p>
                )}

                {model.has_file && activeUpload?.status === 'failed' && (
                    <Alert variant="destructive">
                        <TriangleAlert aria-hidden />
                        <AlertTitle>
                            The replacement file was rejected
                        </AlertTitle>
                        <AlertDescription>
                            {activeUpload.failure_reason} The previous file is
                            still in place and unchanged.
                        </AlertDescription>
                    </Alert>
                )}

                {model.is_large_for_ar && (
                    <Alert>
                        <TriangleAlert aria-hidden />
                        <AlertTitle>Large model</AlertTitle>
                        <AlertDescription>
                            At {formatBytes(model.delivery_size)} the file
                            phones download is over the{' '}
                            {formatBytes(uploadConfig.largeModelWarningSize)}{' '}
                            guideline. The upload succeeded and the file can be
                            downloaded, but many phones run out of memory
                            displaying models this large in AR. Test it on a
                            real device before assigning it widely.
                        </AlertDescription>
                    </Alert>
                )}

                {fileUrl && model.has_file && (
                    <section aria-labelledby="preview" className="space-y-3">
                        <h2 id="preview" className="text-base font-medium">
                            3D preview
                        </h2>
                        <ModelPreview
                            key={model.delivery_checksum_sha256}
                            src={fileUrl}
                            name={model.name}
                            fileSize={model.delivery_size}
                        />
                        <p className="text-sm text-muted-foreground">
                            {model.optimized_size
                                ? 'This is the phone-sized copy, exactly what the app shows.'
                                : 'This is the uploaded file, which is also what the app downloads.'}
                        </p>
                        <p className="text-xs break-all text-muted-foreground">
                            SHA-256 of the original {model.checksum_sha256}
                        </p>
                    </section>
                )}

                <Section id="details" title="Details">
                    <Form
                        {...update.form(model.id)}
                        options={{ preserveScroll: true }}
                        className="max-w-2xl space-y-6"
                    >
                        {({ processing: saving, errors }) => (
                            <>
                                <div className="grid gap-2">
                                    <Label htmlFor="name">Name</Label>
                                    <Input
                                        id="name"
                                        name="name"
                                        defaultValue={model.name}
                                        required
                                        maxLength={255}
                                        aria-invalid={!!errors.name}
                                    />
                                    <InputError message={errors.name} />
                                </div>

                                <div className="grid gap-2">
                                    <Label htmlFor="description">
                                        Description
                                    </Label>
                                    <textarea
                                        id="description"
                                        name="description"
                                        defaultValue={model.description ?? ''}
                                        rows={4}
                                        maxLength={5000}
                                        aria-invalid={!!errors.description}
                                        className="w-full rounded-md border border-input bg-transparent px-3 py-2 text-base shadow-xs outline-none placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-[3px] focus-visible:ring-ring/50 aria-invalid:border-destructive md:text-sm"
                                    />
                                    <InputError message={errors.description} />
                                </div>

                                <div className="grid gap-4 sm:grid-cols-2">
                                    <div className="grid gap-2">
                                        <Label htmlFor="bedrooms">
                                            Bedrooms
                                        </Label>
                                        <Input
                                            id="bedrooms"
                                            name="bedrooms"
                                            type="number"
                                            min={0}
                                            max={100}
                                            inputMode="numeric"
                                            defaultValue={model.bedrooms ?? ''}
                                            aria-invalid={!!errors.bedrooms}
                                        />
                                        <InputError message={errors.bedrooms} />
                                    </div>
                                    <div className="grid gap-2">
                                        <Label htmlFor="area_sqm">
                                            Area (m²)
                                        </Label>
                                        <Input
                                            id="area_sqm"
                                            name="area_sqm"
                                            type="number"
                                            min={0}
                                            step="0.01"
                                            inputMode="decimal"
                                            defaultValue={model.area_sqm ?? ''}
                                            aria-invalid={!!errors.area_sqm}
                                        />
                                        <InputError message={errors.area_sqm} />
                                    </div>
                                </div>

                                <div className="grid gap-2">
                                    <Label htmlFor="scale_note">
                                        Real-world scale note
                                    </Label>
                                    <Input
                                        id="scale_note"
                                        name="scale_note"
                                        defaultValue={model.scale_note ?? ''}
                                        maxLength={255}
                                        placeholder="1 unit = 1 metre"
                                        aria-describedby="scale-hint"
                                    />
                                    <p
                                        id="scale-hint"
                                        className="text-sm text-muted-foreground"
                                    >
                                        Life-size AR assumes one model unit is
                                        one metre. Note here if this export
                                        differs.
                                    </p>
                                    <InputError message={errors.scale_note} />
                                </div>

                                <Button disabled={saving}>
                                    {saving && <Spinner />}
                                    Save details
                                </Button>
                            </>
                        )}
                    </Form>
                </Section>

                <Section
                    id="thumbnail"
                    title="Thumbnail"
                    description="Shown in the app's model list. JPG, PNG or WebP, up to 5 MB."
                >
                    <div className="flex flex-wrap items-start gap-4">
                        <div className="aspect-video w-56 overflow-hidden rounded-lg border bg-muted">
                            {model.thumbnail_url ? (
                                <img
                                    src={model.thumbnail_url}
                                    alt={`Thumbnail of ${model.name}`}
                                    className="size-full object-cover"
                                />
                            ) : (
                                <div className="flex size-full items-center justify-center text-muted-foreground">
                                    <ImageOff aria-hidden className="size-6" />
                                    <span className="sr-only">
                                        No thumbnail
                                    </span>
                                </div>
                            )}
                        </div>

                        <Form
                            {...storeThumbnail.form(model.id)}
                            options={{ preserveScroll: true }}
                            resetOnSuccess
                            className="space-y-3"
                        >
                            {({ processing: saving, errors, progress }) => (
                                <>
                                    <div className="grid gap-2">
                                        <Label htmlFor="thumbnail-file">
                                            {model.thumbnail_url
                                                ? 'Replace thumbnail'
                                                : 'Choose an image'}
                                        </Label>
                                        <Input
                                            id="thumbnail-file"
                                            name="thumbnail"
                                            type="file"
                                            accept="image/jpeg,image/png,image/webp"
                                            required
                                            aria-invalid={!!errors.thumbnail}
                                        />
                                        <InputError
                                            message={errors.thumbnail}
                                        />
                                    </div>
                                    <div className="flex flex-wrap gap-2">
                                        <Button
                                            variant="outline"
                                            disabled={saving}
                                        >
                                            {saving && <Spinner />}
                                            {saving && progress?.percentage
                                                ? `Uploading ${progress.percentage}%`
                                                : 'Save thumbnail'}
                                        </Button>
                                        {model.thumbnail_url && (
                                            <ConfirmDialog
                                                trigger={
                                                    <Button
                                                        type="button"
                                                        variant="ghost"
                                                        disabled={busy}
                                                    >
                                                        Remove
                                                    </Button>
                                                }
                                                title="Remove the thumbnail?"
                                                description="The app will show a placeholder for this model until you add another image."
                                                confirmLabel="Remove thumbnail"
                                                cancelLabel="Keep it"
                                                destructive
                                                onConfirm={() =>
                                                    act(
                                                        'delete',
                                                        destroyThumbnail.url(
                                                            model.id,
                                                        ),
                                                    )
                                                }
                                            />
                                        )}
                                    </div>
                                </>
                            )}
                        </Form>
                    </div>
                </Section>

                <Section
                    id="assigned-users"
                    title="Assigned users"
                    description={
                        model.status === 'published'
                            ? 'These users see this model in the app.'
                            : 'These users will see this model in the app once it is published.'
                    }
                >
                    <AssignmentPicker
                        options={users.data.map((user) => ({
                            id: user.id,
                            title: user.name,
                            subtitle: user.email,
                            searchText:
                                `${user.name} ${user.email}`.toLowerCase(),
                            aside: user.is_active ? (
                                user.role === 'admin' ? (
                                    <RoleBadge role="admin" />
                                ) : undefined
                            ) : (
                                <ActiveBadge active={false} />
                            ),
                        }))}
                        selectedIds={assignedUserIds}
                        saveUrl={usersRoute.url(model.id)}
                        field="user_ids"
                        noun={{ one: 'user', many: 'users' }}
                        emptyMessage="There are no users yet. Add one first."
                    />
                </Section>

                <Section
                    id="file"
                    title={model.has_file ? 'Replace file' : 'Upload file'}
                    description={
                        model.has_file
                            ? 'The current file stays in use until the new one has been verified. The model then returns to draft so you can check the preview before publishing again.'
                            : 'Upload the .glb for this model.'
                    }
                >
                    {replacing || !model.has_file ? (
                        activeUpload?.status === 'assembling' ? (
                            <p
                                className="flex items-center gap-2 text-sm text-muted-foreground"
                                role="status"
                            >
                                <Spinner />
                                The new file is being processed.
                            </p>
                        ) : (
                            <div className="max-w-2xl">
                                <GlbUploadPanel
                                    config={uploadConfig}
                                    homeModelId={model.id}
                                    onDone={() => {
                                        setReplacing(false);
                                        router.reload();
                                    }}
                                />
                            </div>
                        )
                    ) : (
                        <Button
                            variant="outline"
                            onClick={() => setReplacing(true)}
                        >
                            Replace the GLB file
                        </Button>
                    )}
                </Section>

                <Section
                    id="delete"
                    title="Delete model"
                    description="Removes the model from the dashboard and from every assigned user's app, and deletes the stored files. This cannot be undone."
                >
                    <Dialog>
                        <DialogTrigger asChild>
                            <Button variant="destructive">Delete model</Button>
                        </DialogTrigger>
                        <DialogContent>
                            <DialogHeader>
                                <DialogTitle>
                                    Delete “{model.name}”?
                                </DialogTitle>
                                <DialogDescription>
                                    {assignedUserIds.length > 0
                                        ? `${assignedUserIds.length} assigned user${assignedUserIds.length === 1 ? '' : 's'} will lose access. `
                                        : ''}
                                    The GLB file and thumbnail are deleted
                                    permanently.
                                </DialogDescription>
                            </DialogHeader>
                            <Form {...destroy.form(model.id)}>
                                {({ processing: deleting, errors }) => (
                                    <>
                                        <InputError
                                            message={errors.model}
                                            className="mb-3"
                                        />
                                        <DialogFooter className="gap-2">
                                            <DialogClose asChild>
                                                <Button
                                                    type="button"
                                                    variant="secondary"
                                                >
                                                    Keep model
                                                </Button>
                                            </DialogClose>
                                            <Button
                                                variant="destructive"
                                                disabled={deleting}
                                            >
                                                {deleting && <Spinner />}
                                                Delete permanently
                                            </Button>
                                        </DialogFooter>
                                    </>
                                )}
                            </Form>
                        </DialogContent>
                    </Dialog>
                </Section>
            </div>
        </>
    );
}

function OptimizationNotice({
    model,
    busy,
    onRerun,
}: {
    model: HomeModel;
    busy: boolean;
    onRerun: () => void;
}) {
    const rerun = (
        <Button
            variant="outline"
            size="sm"
            className="mt-2"
            disabled={busy}
            onClick={onRerun}
        >
            Optimise again
        </Button>
    );

    if (model.optimization_status === 'pending') {
        return (
            <Alert>
                <Spinner />
                <AlertTitle>Making a lighter copy for phones</AlertTitle>
                <AlertDescription>
                    Until it is ready, the app keeps receiving the current file.
                    This page updates by itself.
                </AlertDescription>
            </Alert>
        );
    }

    if (model.optimization_status === 'done' && model.optimized_size) {
        const saved = model.file_size
            ? Math.round((1 - model.optimized_size / model.file_size) * 100)
            : 0;

        return (
            <Alert>
                <CircleCheck aria-hidden />
                <AlertTitle>Optimised for phones</AlertTitle>
                <AlertDescription>
                    The app downloads a {formatBytes(model.optimized_size)}{' '}
                    copy, {saved}% smaller than the{' '}
                    {formatBytes(model.file_size)} original, with simplified
                    geometry and smaller textures. The original is kept. Check
                    the preview below: fine detail may be lost.
                    <div>{rerun}</div>
                </AlertDescription>
            </Alert>
        );
    }

    if (model.optimization_status === 'failed') {
        return (
            <Alert variant="destructive">
                <TriangleAlert aria-hidden />
                <AlertTitle>Optimisation failed</AlertTitle>
                <AlertDescription>
                    {model.optimization_error} The app will receive the original{' '}
                    {formatBytes(model.file_size)} file, which may be too large
                    for phones.
                    <div>{rerun}</div>
                </AlertDescription>
            </Alert>
        );
    }

    return null;
}

ModelsShow.layout = {
    breadcrumbs: [{ title: 'Models', href: index() }],
};
