export type HomeModelStatus = 'processing' | 'draft' | 'published' | 'failed';

export type HomeModel = {
    id: number;
    name: string;
    description: string | null;
    status: HomeModelStatus;
    failure_reason: string | null;
    has_file: boolean;
    original_filename: string | null;
    file_size: number | null;
    checksum_sha256: string | null;
    is_large_for_ar: boolean;
    optimization_status: 'pending' | 'done' | 'skipped' | 'failed' | null;
    optimization_error: string | null;
    optimized_size: number | null;
    hd_size: number | null;
    has_walk_map: boolean;
    delivery_size: number | null;
    delivery_checksum_sha256: string | null;
    thumbnail_url: string | null;
    bedrooms: number | null;
    area_sqm: string | null;
    scale_note: string | null;
    users_count?: number;
    uploader?: string | null;
    published_at: string | null;
    created_at: string | null;
    updated_at: string | null;
};

export type ManagedUser = {
    id: number;
    name: string;
    email: string;
    role: 'admin' | 'user';
    is_active: boolean;
    home_models_count?: number;
    created_at: string | null;
};

export type Paginated<T> = {
    data: T[];
    meta: {
        current_page: number;
        last_page: number;
        from: number | null;
        to: number | null;
        total: number;
        links: { url: string | null; label: string; active: boolean }[];
    };
};

export type Collection<T> = { data: T[] };

export type UploadConfig = {
    maxSize: number;
    chunkSize: number;
    parallelChunks: number;
    maxRetries: number;
    largeModelWarningSize: number;
    optimizerMinSize: number;
};

export type UploadSessionStatus =
    | 'uploading'
    | 'assembling'
    | 'completed'
    | 'failed'
    | 'cancelled';

export type UploadSession = {
    id: string;
    home_model_id: number;
    filename: string;
    status: UploadSessionStatus;
    failure_reason: string | null;
    total_size: number;
    chunk_size: number;
    chunk_count: number;
    received_chunks: number[];
    expires_at: string;
    model_status: HomeModelStatus | null;
};
