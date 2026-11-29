import { Head, Link } from '@inertiajs/react';
import { UserPlus, Users } from 'lucide-react';
import { EmptyState } from '@/components/empty-state';
import { ListFilters } from '@/components/list-filters';
import { PageHeader } from '@/components/page-header';
import { Pagination } from '@/components/pagination';
import { ActiveBadge, RoleBadge } from '@/components/status-badge';
import { Button } from '@/components/ui/button';
import { formatDate } from '@/lib/format';
import { create, edit, index } from '@/routes/users';
import type { ManagedUser, Paginated } from '@/types';

export default function UsersIndex({
    users,
    filters,
}: {
    users: Paginated<ManagedUser>;
    filters: { search: string; role: string; status: string };
}) {
    const filtered = Object.values(filters).some((value) => value !== '');

    return (
        <>
            <Head title="Users" />

            <div className="flex flex-1 flex-col gap-6 p-4 md:p-6">
                <PageHeader
                    title="Users"
                    description="App users sign in on the mobile app and see only the models assigned to them. Admins manage this dashboard."
                >
                    <Button asChild>
                        <Link href={create()}>
                            <UserPlus aria-hidden />
                            Add user
                        </Link>
                    </Button>
                </PageHeader>

                <ListFilters
                    url={index.url()}
                    filters={filters}
                    searchLabel="Search by name or email"
                    selects={[
                        {
                            name: 'role',
                            label: 'Role',
                            allLabel: 'All roles',
                            choices: [
                                { value: 'user', label: 'App users' },
                                { value: 'admin', label: 'Admins' },
                            ],
                        },
                        {
                            name: 'status',
                            label: 'Status',
                            allLabel: 'Any status',
                            choices: [
                                { value: 'active', label: 'Active' },
                                { value: 'inactive', label: 'Deactivated' },
                            ],
                        },
                    ]}
                />

                {users.data.length === 0 ? (
                    <EmptyState
                        icon={Users}
                        title={
                            filtered
                                ? 'No users match these filters'
                                : 'No users yet'
                        }
                        description={
                            filtered
                                ? 'Try a different search, or clear the filters.'
                                : 'There is no public sign-up. Add the people who should use the app.'
                        }
                    >
                        {!filtered && (
                            <Button asChild>
                                <Link href={create()}>Add the first user</Link>
                            </Button>
                        )}
                    </EmptyState>
                ) : (
                    <div className="overflow-x-auto rounded-lg border">
                        <table className="w-full min-w-[640px] text-left text-sm">
                            <caption className="sr-only">Users</caption>
                            <thead className="border-b bg-muted/40 text-muted-foreground">
                                <tr>
                                    <th
                                        scope="col"
                                        className="px-4 py-2.5 font-medium"
                                    >
                                        Name
                                    </th>
                                    <th
                                        scope="col"
                                        className="px-4 py-2.5 font-medium"
                                    >
                                        Role
                                    </th>
                                    <th
                                        scope="col"
                                        className="px-4 py-2.5 font-medium"
                                    >
                                        Status
                                    </th>
                                    <th
                                        scope="col"
                                        className="px-4 py-2.5 text-right font-medium"
                                    >
                                        Models
                                    </th>
                                    <th
                                        scope="col"
                                        className="px-4 py-2.5 font-medium"
                                    >
                                        Added
                                    </th>
                                </tr>
                            </thead>
                            <tbody className="divide-y">
                                {users.data.map((user) => (
                                    <tr
                                        key={user.id}
                                        className="relative hover:bg-muted/40"
                                    >
                                        <th
                                            scope="row"
                                            className="px-4 py-3 font-normal"
                                        >
                                            <Link
                                                href={edit(user.id)}
                                                className="font-medium after:absolute after:inset-0"
                                            >
                                                {user.name}
                                            </Link>
                                            <span className="block text-muted-foreground">
                                                {user.email}
                                            </span>
                                        </th>
                                        <td className="px-4 py-3">
                                            <RoleBadge role={user.role} />
                                        </td>
                                        <td className="px-4 py-3">
                                            <ActiveBadge
                                                active={user.is_active}
                                            />
                                        </td>
                                        <td className="px-4 py-3 text-right tabular-nums">
                                            {user.home_models_count ?? 0}
                                        </td>
                                        <td className="px-4 py-3 text-muted-foreground">
                                            {formatDate(user.created_at)}
                                        </td>
                                    </tr>
                                ))}
                            </tbody>
                        </table>
                    </div>
                )}

                <Pagination meta={users.meta} noun="users" />
            </div>
        </>
    );
}

UsersIndex.layout = {
    breadcrumbs: [{ title: 'Users', href: index() }],
};
