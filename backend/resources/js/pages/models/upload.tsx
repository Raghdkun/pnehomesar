import { Head, Link } from '@inertiajs/react';
import { useState } from 'react';
import { GlbUploadPanel } from '@/components/glb-upload-panel';
import { PageHeader } from '@/components/page-header';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { create, index, show } from '@/routes/models';
import type { UploadConfig } from '@/types';

export default function ModelsUpload({
    uploadConfig,
}: {
    uploadConfig: UploadConfig;
}) {
    const [name, setName] = useState('');
    const [uploading, setUploading] = useState(false);

    return (
        <>
            <Head title="Upload model" />

            <div className="flex flex-1 flex-col gap-6 p-4 md:p-6">
                <PageHeader
                    title="Upload model"
                    description="The file is saved as a draft. Nobody sees it in the app until you publish and assign it."
                />

                <div className="max-w-2xl space-y-6">
                    <div className="grid gap-2">
                        <Label htmlFor="model-name">Model name</Label>
                        <Input
                            id="model-name"
                            value={name}
                            onChange={(event) => setName(event.target.value)}
                            maxLength={255}
                            readOnly={uploading}
                            placeholder="Cedar Villa"
                            aria-describedby="model-name-hint"
                        />
                        <p
                            id="model-name-hint"
                            className="text-sm text-muted-foreground"
                        >
                            {uploading
                                ? 'The name was sent with the file. You can change it on the model page afterwards.'
                                : 'Optional. Left empty, the file name is used. You can change it later.'}
                        </p>
                    </div>

                    <GlbUploadPanel
                        config={uploadConfig}
                        modelName={name.trim() === '' ? undefined : name.trim()}
                        onBusyChange={setUploading}
                        doneActions={(modelId, reset) => (
                            <>
                                <Button asChild>
                                    <Link href={show(modelId)}>Open model</Link>
                                </Button>
                                <Button
                                    variant="outline"
                                    onClick={() => {
                                        setName('');
                                        reset();
                                    }}
                                >
                                    Upload another
                                </Button>
                            </>
                        )}
                    />
                </div>
            </div>
        </>
    );
}

ModelsUpload.layout = {
    breadcrumbs: [
        { title: 'Models', href: index() },
        { title: 'Upload', href: create() },
    ],
};
