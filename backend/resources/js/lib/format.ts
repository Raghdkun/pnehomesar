const UNITS = ['B', 'KB', 'MB', 'GB', 'TB'];

export function formatBytes(bytes: number | null | undefined): string {
    if (bytes === null || bytes === undefined) {
        return 'Unknown size';
    }

    let value = Math.max(bytes, 0);
    let unit = 0;

    while (value >= 1024 && unit < UNITS.length - 1) {
        value /= 1024;
        unit++;
    }

    return `${unit === 0 ? value : value.toFixed(value >= 100 ? 0 : 1)} ${UNITS[unit]}`;
}

export function formatDuration(seconds: number | null): string {
    if (seconds === null || !Number.isFinite(seconds)) {
        return 'Calculating';
    }

    const total = Math.max(Math.round(seconds), 0);

    if (total < 60) {
        return `${total}s`;
    }

    const minutes = Math.floor(total / 60);

    if (minutes < 60) {
        return `${minutes}m ${total % 60}s`;
    }

    return `${Math.floor(minutes / 60)}h ${minutes % 60}m`;
}

const dateFormat = new Intl.DateTimeFormat(undefined, {
    dateStyle: 'medium',
});

export function formatDate(iso: string | null | undefined): string {
    return iso ? dateFormat.format(new Date(iso)) : 'Never';
}
