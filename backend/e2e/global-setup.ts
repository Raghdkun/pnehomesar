import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { ADMIN_STATE, appEnv, BACKEND, TMP } from './env';

/**
 * Fresh database, fresh storage, and the files the tests upload.
 */
export default function globalSetup(): void {
    const cwd = BACKEND;
    const env = { ...process.env, ...appEnv };
    const artisan = (...args: string[]) =>
        execFileSync('php', ['artisan', ...args], { cwd, env, stdio: 'pipe' });

    fs.rmSync(TMP, { recursive: true, force: true });
    fs.mkdirSync(TMP, { recursive: true });
    fs.mkdirSync(path.dirname(ADMIN_STATE), { recursive: true });

    artisan('migrate:fresh', '--seed', '--force');
    // Login throttling counters from an earlier run would fail the tests.
    artisan('cache:clear');

    // A valid 2.5 MB GLB (three 1 MB chunks) and a file that only claims to be one.
    execFileSync(
        'php',
        [
            '-r',
            `require 'vendor/autoload.php';
             file_put_contents($argv[1], Database\\Seeders\\Support\\MinimalGlb::ofSize(2621440));
             file_put_contents($argv[2], str_repeat('PK', 5000));`,
            path.join(TMP, 'house.glb'),
            path.join(TMP, 'not-a-model.glb'),
        ],
        { cwd, stdio: 'pipe' },
    );
}
