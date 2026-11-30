import { defineConfig, devices } from '@playwright/test';
import { ADMIN_STATE, appEnv, BASE_URL, PORT } from './e2e/env';

/**
 * End-to-end tests for the dashboard. They run the real app (PHP's built-in
 * server, built assets, PostgreSQL) against the `pnehomes_e2e` database.
 *
 *   npm run build && npm run test:e2e
 */
export default defineConfig({
    testDir: './e2e',
    globalSetup: './e2e/global-setup.ts',
    // The specs share one database and build on each other's data.
    fullyParallel: false,
    workers: 1,
    retries: 0,
    timeout: 60_000,
    reporter: [['list']],
    use: {
        baseURL: BASE_URL,
        trace: 'retain-on-failure',
    },
    projects: [
        { name: 'setup', testMatch: /auth\.setup\.ts/ },
        {
            name: 'dashboard',
            dependencies: ['setup'],
            use: { ...devices['Desktop Chrome'], storageState: ADMIN_STATE },
        },
    ],
    webServer: {
        // --no-reload passes the environment below through to the server.
        command: `php artisan serve --no-reload --host=127.0.0.1 --port=${PORT}`,
        url: `${BASE_URL}/up`,
        env: appEnv,
        reuseExistingServer: false,
        timeout: 30_000,
    },
});
