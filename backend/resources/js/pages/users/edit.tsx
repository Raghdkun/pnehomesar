import { Form, Head, router } from '@inertiajs/react';
import { useState } from 'react';
import { AssignmentPicker } from '@/components/assignment-picker';
import InputError from '@/components/input-error';
import { PageHeader, Section } from '@/components/page-header';
import PasswordInput from '@/components/password-input';
import {
    ActiveBadge,
    ModelStatusBadge,
    RoleBadge,
} from '@/components/status-badge';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Spinner } from '@/components/ui/spinner';
import { useBreadcrumbs } from '@/hooks/use-breadcrumbs';
import { RoleOption } from '@/pages/users/create';
import {
    activation,
    edit,
    index,
    models as modelsRoute,
    password,
    update,
} from '@/routes/users';
import type { Collection, HomeModel, ManagedUser } from '@/types';

export default function UsersEdit({
    user,
    assignedModelIds,
    models,
    canDeactivate,
    isSelf,
    passwordRules,
}: {
    user: ManagedUser;
    assignedModelIds: number[];
    models: Collection<HomeModel>;
    canDeactivate: boolean;
    isSelf: boolean;
    passwordRules: string;
}) {
    useBreadcrumbs([
        { title: 'Users', href: index() },
        { title: user.name, href: edit(user.id) },
    ]);

    const [confirmingDeactivate, setConfirmingDeactivate] = useState(false);
    const [toggling, setToggling] = useState(false);

    const setActive = (active: boolean) => {
        router.put(
            activation.url(user.id),
            { is_active: active },
            {
                preserveScroll: true,
                onStart: () => setToggling(true),
                onFinish: () => {
                    setToggling(false);
                    setConfirmingDeactivate(false);
                },
            },
        );
    };

    return (
        <>
            <Head title={user.name} />

            <div className="flex flex-1 flex-col gap-8 p-4 md:p-6">
                <PageHeader title={user.name} description={user.email}>
                    <RoleBadge role={user.role} />
                    <ActiveBadge active={user.is_active} />
                </PageHeader>

                <Section id="details" title="Details">
                    <Form
                        {...update.form(user.id)}
                        options={{ preserveScroll: true }}
                        className="max-w-xl space-y-6"
                    >
                        {({ processing, errors }) => (
                            <>
                                <div className="grid gap-2">
                                    <Label htmlFor="name">Name</Label>
                                    <Input
                                        id="name"
                                        name="name"
                                        defaultValue={user.name}
                                        required
                                        aria-invalid={!!errors.name}
                                    />
                                    <InputError message={errors.name} />
                                </div>

                                <div className="grid gap-2">
                                    <Label htmlFor="email">Email address</Label>
                                    <Input
                                        id="email"
                                        name="email"
                                        type="email"
                                        defaultValue={user.email}
                                        required
                                        aria-invalid={!!errors.email}
                                    />
                                    <InputError message={errors.email} />
                                </div>

                                <fieldset className="grid gap-3">
                                    <legend className="mb-2 text-sm font-medium">
                                        Role
                                    </legend>
                                    {isSelf && (
                                        <input
                                            type="hidden"
                                            name="role"
                                            value="admin"
                                        />
                                    )}
                                    <RoleOption
                                        value="user"
                                        title="App user"
                                        description="Mobile app only. Cannot open this dashboard."
                                        defaultChecked={user.role === 'user'}
                                        disabled={isSelf}
                                    />
                                    <RoleOption
                                        value="admin"
                                        title="Admin"
                                        description="Full access to this dashboard."
                                        defaultChecked={user.role === 'admin'}
                                        disabled={isSelf}
                                    />
                                    {isSelf && (
                                        <p className="text-sm text-muted-foreground">
                                            You cannot change your own role.
                                        </p>
                                    )}
                                    <InputError message={errors.role} />
                                </fieldset>

                                <Button disabled={processing}>
                                    {processing && <Spinner />}
                                    Save details
                                </Button>
                            </>
                        )}
                    </Form>
                </Section>

                <Section
                    id="assigned-models"
                    title="Assigned models"
                    description="The app shows this user a model only when it is both assigned here and published."
                >
                    <AssignmentPicker
                        key={assignedModelIds.join(',')}
                        options={models.data.map((model) => ({
                            id: model.id,
                            title: model.name,
                            subtitle: model.original_filename ?? 'No file yet',
                            searchText: model.name.toLowerCase(),
                            aside: <ModelStatusBadge status={model.status} />,
                        }))}
                        selectedIds={assignedModelIds}
                        saveUrl={modelsRoute.url(user.id)}
                        field="home_model_ids"
                        noun={{ one: 'model', many: 'models' }}
                        emptyMessage="There are no models yet. Upload one first."
                    />
                </Section>

                <Section
                    id="reset-password"
                    title="Reset password"
                    description="Sets a new password and signs this user out everywhere. Share the new password with them yourself."
                >
                    <Form
                        {...password.form(user.id)}
                        options={{ preserveScroll: true }}
                        resetOnSuccess
                        className="max-w-xl space-y-6"
                    >
                        {({ processing, errors }) => (
                            <>
                                <div className="grid gap-2">
                                    <Label htmlFor="new-password">
                                        New password
                                    </Label>
                                    <PasswordInput
                                        id="new-password"
                                        name="password"
                                        required
                                        autoComplete="new-password"
                                        passwordrules={passwordRules}
                                        aria-invalid={!!errors.password}
                                    />
                                    <InputError message={errors.password} />
                                </div>
                                <div className="grid gap-2">
                                    <Label htmlFor="new-password-confirmation">
                                        Confirm new password
                                    </Label>
                                    <PasswordInput
                                        id="new-password-confirmation"
                                        name="password_confirmation"
                                        required
                                        autoComplete="new-password"
                                    />
                                </div>
                                <Button variant="outline" disabled={processing}>
                                    {processing && <Spinner />}
                                    Reset password
                                </Button>
                            </>
                        )}
                    </Form>
                </Section>

                <Section
                    id="access"
                    title="Access"
                    description={
                        user.is_active
                            ? 'Deactivating blocks sign-in and cuts off the app immediately. Assignments are kept, so reactivating restores everything.'
                            : 'This account is deactivated. It cannot sign in anywhere.'
                    }
                >
                    {user.is_active ? (
                        canDeactivate ? (
                            confirmingDeactivate ? (
                                <div
                                    className="flex flex-wrap items-center gap-2"
                                    role="group"
                                    aria-label="Confirm deactivation"
                                >
                                    <p className="text-sm font-medium">
                                        Deactivate {user.name}?
                                    </p>
                                    <Button
                                        variant="destructive"
                                        disabled={toggling}
                                        onClick={() => setActive(false)}
                                    >
                                        {toggling && <Spinner />}
                                        Yes, deactivate
                                    </Button>
                                    <Button
                                        variant="ghost"
                                        onClick={() =>
                                            setConfirmingDeactivate(false)
                                        }
                                    >
                                        Keep active
                                    </Button>
                                </div>
                            ) : (
                                <Button
                                    variant="outline"
                                    onClick={() =>
                                        setConfirmingDeactivate(true)
                                    }
                                >
                                    Deactivate user
                                </Button>
                            )
                        ) : (
                            <p className="text-sm text-muted-foreground">
                                You cannot deactivate your own account.
                            </p>
                        )
                    ) : (
                        <Button
                            disabled={toggling}
                            onClick={() => setActive(true)}
                        >
                            {toggling && <Spinner />}
                            Reactivate user
                        </Button>
                    )}
                </Section>
            </div>
        </>
    );
}

UsersEdit.layout = {
    breadcrumbs: [{ title: 'Users', href: index() }],
};
