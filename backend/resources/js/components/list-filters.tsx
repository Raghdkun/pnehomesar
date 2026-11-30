import { router } from '@inertiajs/react';
import { Search, X } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
    Select,
    SelectContent,
    SelectItem,
    SelectTrigger,
    SelectValue,
} from '@/components/ui/select';

type Choice = { value: string; label: string };

type SelectFilter = {
    name: string;
    label: string;
    allLabel: string;
    choices: Choice[];
};

const ALL = '__all__';

/**
 * Search box plus dropdown filters for a list page. The URL is the state, so
 * a filtered list can be bookmarked, shared and survives a reload.
 */
export function ListFilters({
    url,
    filters,
    searchLabel,
    selects,
}: {
    url: string;
    filters: Record<string, string>;
    searchLabel: string;
    selects: SelectFilter[];
}) {
    const [search, setSearch] = useState(filters.search ?? '');
    // What the list currently shows. Kept in a ref so the delayed search
    // always builds on the latest filters, not the ones from when typing began.
    const applied = useRef(filters);

    useEffect(() => {
        applied.current = filters;
    }, [filters]);

    const visit = (next: Record<string, string>) => {
        const query = Object.fromEntries(
            Object.entries(next).filter(([, value]) => value !== ''),
        );

        router.get(url, query, {
            preserveState: true,
            preserveScroll: true,
            replace: true,
        });
    };

    // Search as the admin types, without a request per keystroke.
    useEffect(() => {
        if (search === (applied.current.search ?? '')) {
            return;
        }

        const timer = setTimeout(
            () => visit({ ...applied.current, search }),
            300,
        );

        return () => clearTimeout(timer);
        // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [search]);

    const active = Object.values(filters).some((value) => value !== '');

    return (
        <div role="search" className="flex flex-wrap items-end gap-3">
            <div className="grid min-w-56 flex-1 gap-1.5 sm:max-w-sm">
                <Label htmlFor="list-search" className="sr-only">
                    {searchLabel}
                </Label>
                <div className="relative">
                    <Search
                        aria-hidden
                        className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground"
                    />
                    <Input
                        id="list-search"
                        type="search"
                        value={search}
                        onChange={(event) => setSearch(event.target.value)}
                        placeholder={searchLabel}
                        className="pl-9"
                    />
                </div>
            </div>

            {selects.map((select) => (
                <div key={select.name} className="grid gap-1.5">
                    <Label
                        htmlFor={`filter-${select.name}`}
                        className="sr-only"
                    >
                        {select.label}
                    </Label>
                    <Select
                        value={filters[select.name] || ALL}
                        onValueChange={(value) =>
                            visit({
                                ...applied.current,
                                search,
                                [select.name]: value === ALL ? '' : value,
                            })
                        }
                    >
                        <SelectTrigger
                            id={`filter-${select.name}`}
                            className="w-44"
                            aria-label={select.label}
                        >
                            <SelectValue />
                        </SelectTrigger>
                        <SelectContent>
                            <SelectItem value={ALL}>
                                {select.allLabel}
                            </SelectItem>
                            {select.choices.map((choice) => (
                                <SelectItem
                                    key={choice.value}
                                    value={choice.value}
                                >
                                    {choice.label}
                                </SelectItem>
                            ))}
                        </SelectContent>
                    </Select>
                </div>
            ))}

            {active && (
                <Button
                    variant="ghost"
                    onClick={() => {
                        applied.current = {};
                        setSearch('');
                        visit({});
                    }}
                >
                    <X aria-hidden />
                    Clear filters
                </Button>
            )}
        </div>
    );
}
