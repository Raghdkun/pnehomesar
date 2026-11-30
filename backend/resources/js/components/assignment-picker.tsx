import { router } from '@inertiajs/react';
import { Search } from 'lucide-react';
import { useMemo, useState } from 'react';
import type { ReactNode } from 'react';
import { Button } from '@/components/ui/button';
import { Checkbox } from '@/components/ui/checkbox';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Spinner } from '@/components/ui/spinner';

export type AssignmentOption = {
    id: number;
    title: string;
    subtitle: string;
    searchText: string;
    aside?: ReactNode;
};

/**
 * A searchable checklist used from both sides of an assignment: users on a
 * model's page and models on a user's page. Nothing is saved until the admin
 * presses Save, so a stray click cannot change who sees a model.
 */
export function AssignmentPicker({
    options,
    selectedIds,
    saveUrl,
    field,
    noun,
    emptyMessage,
}: {
    options: AssignmentOption[];
    selectedIds: number[];
    saveUrl: string;
    field: string;
    noun: { one: string; many: string };
    emptyMessage: string;
}) {
    const [selected, setSelected] = useState(() => new Set(selectedIds));
    const [query, setQuery] = useState('');
    const [saving, setSaving] = useState(false);
    const [error, setError] = useState<string | null>(null);

    // After a save the server sends the new list. Adopt it here instead of
    // remounting the whole picker, which would throw keyboard focus away.
    const savedKey = selectedIds.join(',');
    const [adoptedKey, setAdoptedKey] = useState(savedKey);

    if (savedKey !== adoptedKey) {
        setAdoptedKey(savedKey);
        setSelected(new Set(selectedIds));
    }

    const saved = useMemo(() => new Set(selectedIds), [selectedIds]);
    const dirty =
        selected.size !== saved.size ||
        [...selected].some((id) => !saved.has(id));

    const visible = useMemo(() => {
        const term = query.trim().toLowerCase();

        return term === ''
            ? options
            : options.filter((option) => option.searchText.includes(term));
    }, [options, query]);

    const toggle = (id: number, checked: boolean) => {
        setSelected((current) => {
            const next = new Set(current);

            if (checked) {
                next.add(id);
            } else {
                next.delete(id);
            }

            return next;
        });
    };

    const save = () => {
        router.put(
            saveUrl,
            { [field]: [...selected] },
            {
                preserveScroll: true,
                onStart: () => {
                    setSaving(true);
                    setError(null);
                },
                onError: (errors) =>
                    setError(
                        Object.values(errors)[0] ??
                            'The assignments could not be saved. Try again.',
                    ),
                onFinish: () => setSaving(false),
            },
        );
    };

    if (options.length === 0) {
        return <p className="text-sm text-muted-foreground">{emptyMessage}</p>;
    }

    return (
        <div className="space-y-3">
            {options.length > 8 && (
                <div className="relative max-w-sm">
                    <Label
                        htmlFor={`assign-search-${field}`}
                        className="sr-only"
                    >
                        Filter {noun.many}
                    </Label>
                    <Search
                        aria-hidden
                        className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground"
                    />
                    <Input
                        id={`assign-search-${field}`}
                        type="search"
                        value={query}
                        onChange={(event) => setQuery(event.target.value)}
                        placeholder={`Filter ${noun.many}`}
                        className="pl-9"
                    />
                </div>
            )}

            <ul className="max-h-96 divide-y overflow-y-auto rounded-lg border">
                {visible.map((option) => {
                    const inputId = `assign-${field}-${option.id}`;

                    return (
                        <li key={option.id}>
                            <label
                                htmlFor={inputId}
                                className="flex cursor-pointer items-center gap-3 px-3 py-2.5 hover:bg-muted/50 has-focus-visible:bg-muted/50"
                            >
                                <Checkbox
                                    id={inputId}
                                    checked={selected.has(option.id)}
                                    onCheckedChange={(checked) =>
                                        toggle(option.id, checked === true)
                                    }
                                />
                                <span className="min-w-0 flex-1">
                                    <span className="block truncate text-sm font-medium">
                                        {option.title}
                                    </span>
                                    <span className="block truncate text-sm text-muted-foreground">
                                        {option.subtitle}
                                    </span>
                                </span>
                                {option.aside}
                            </label>
                        </li>
                    );
                })}
                {visible.length === 0 && (
                    <li className="px-3 py-6 text-center text-sm text-muted-foreground">
                        No {noun.many} match “{query}”.
                    </li>
                )}
            </ul>

            {error && (
                <p className="text-sm text-destructive" role="alert">
                    {error}
                </p>
            )}

            <div className="flex flex-wrap items-center gap-3">
                <Button onClick={save} disabled={!dirty || saving}>
                    {saving && <Spinner />}
                    Save assignments
                </Button>
                <p className="text-sm text-muted-foreground" aria-live="polite">
                    {selected.size} {selected.size === 1 ? noun.one : noun.many}{' '}
                    selected{dirty ? ', not saved yet' : ''}
                </p>
            </div>
        </div>
    );
}
