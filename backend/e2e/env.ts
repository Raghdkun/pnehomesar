import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));

export const PORT = 8010;
export const BASE_URL = `http://127.0.0.1:${PORT}`;
export const ADMIN_EMAIL = 'admin@pnehomes.com';
export const ADMIN_PASSWORD = 'e2e-admin-password';
export const TMP = path.join(here, '.tmp');
export const BACKEND = path.join(here, '..');
export const ADMIN_STATE = path.join(here, '.auth', 'admin.json');

/**
 * Everything the app needs to run against a throwaway database and storage
 * folder. Real environment variables win over .env, so the developer's own
 * data is never touched.
 */
export const appEnv: Record<string, string> = {
    APP_ENV: 'local',
    APP_URL: BASE_URL,
    DB_DATABASE: 'pnehomes_e2e',
    QUEUE_CONNECTION: 'sync',
    SESSION_DRIVER: 'file',
    CACHE_STORE: 'file',
    MAIL_MAILER: 'array',
    ADMIN_PASSWORD,
    MODELS_PATH: path.join(TMP, 'storage', 'models'),
    CHUNKS_PATH: path.join(TMP, 'storage', 'chunks'),
    // Small chunks so a 2.5 MB file exercises a multi-chunk upload.
    UPLOAD_CHUNK_SIZE: String(1024 * 1024),
};
