import path from 'node:path';
import type { APIRequestContext } from '@playwright/test';
import { expect, test } from '@playwright/test';
import { TMP } from './env';

/**
 * The main journey: create an app user, upload a model in chunks, publish
 * it, assign it, and confirm through the mobile API that the user (and only
 * that user) now sees it.
 */
test.describe.configure({ mode: 'serial' });

const user = {
    name: 'E2E Client',
    email: 'e2e.client@example.com',
    password: 'e2e-client-password',
};
const modelName = 'E2E Harbour House';

async function apiToken(
    request: APIRequestContext,
    email: string,
    password: string,
) {
    const response = await request.post('/api/v1/auth/login', {
        data: { email, password, device_name: 'playwright' },
    });

    expect(response.ok()).toBeTruthy();

    return (await response.json()).token as string;
}

async function apiModels(request: APIRequestContext, token: string) {
    const response = await request.get('/api/v1/models', {
        headers: { Authorization: `Bearer ${token}` },
    });

    expect(response.ok()).toBeTruthy();

    return ((await response.json()).data as { name: string }[]).map(
        (m) => m.name,
    );
}

test('an admin creates an app user', async ({ page }) => {
    await page.goto('/users');
    await page.getByRole('link', { name: 'Add user' }).click();

    await page.getByLabel('Name', { exact: true }).fill(user.name);
    await page.getByLabel('Email address').fill(user.email);
    await page.getByLabel('Password', { exact: true }).fill(user.password);
    await page.getByLabel('Confirm password').fill(user.password);
    await page.getByRole('button', { name: 'Create user' }).click();

    await expect(
        page.getByRole('heading', { name: user.name, level: 1 }),
    ).toBeVisible();
    await expect(
        page.getByText('App user', { exact: true }).first(),
    ).toBeVisible();
});

test('creating a user validates its input', async ({ page }) => {
    await page.goto('/users/create');

    await page.getByLabel('Name', { exact: true }).fill('Duplicate');
    await page.getByLabel('Email address').fill(user.email);
    await page.getByLabel('Password', { exact: true }).fill('one-password');
    await page.getByLabel('Confirm password').fill('another-password');
    await page.getByRole('button', { name: 'Create user' }).click();

    await expect(
        page.getByText('The email has already been taken.'),
    ).toBeVisible();
    // What was typed is still there to correct.
    await expect(page.getByLabel('Name', { exact: true })).toHaveValue(
        'Duplicate',
    );
});

test('a file that is not a GLB is rejected before anything is sent', async ({
    page,
}) => {
    await page.goto('/models/upload');
    await page
        .locator('input[type=file]')
        .setInputFiles(path.join(TMP, 'not-a-model.glb'));

    await expect(page.getByRole('alert')).toContainText('not a binary glTF');
});

test('an admin uploads a model in chunks and it is processed', async ({
    page,
}) => {
    const chunks: string[] = [];
    page.on('request', (request) => {
        if (request.method() === 'PUT' && request.url().includes('/chunks/')) {
            chunks.push(request.url());
        }
    });

    await page.goto('/models/upload');
    await page.getByLabel('Model name').fill(modelName);
    await page
        .locator('input[type=file]')
        .setInputFiles(path.join(TMP, 'house.glb'));

    await expect(page.getByText('Processing finished.')).toBeVisible({
        timeout: 45_000,
    });

    // 2.5 MB at 1 MB per chunk: three separate requests, never one big one.
    expect(new Set(chunks).size).toBe(3);

    await page.getByRole('link', { name: 'Open model' }).click();

    await expect(
        page.getByRole('heading', { name: modelName, level: 1 }),
    ).toBeVisible();
    await expect(page.getByText('Draft', { exact: true })).toBeVisible();
    await expect(page.getByText('house.glb')).toBeVisible();
});

test('a draft is invisible to the app until published and assigned', async ({
    page,
    request,
}) => {
    const token = await apiToken(request, user.email, user.password);

    expect(await apiModels(request, token)).toEqual([]);

    await page.goto('/models');
    await page.getByRole('link', { name: modelName }).click();

    // Assign first, while still a draft: still nothing in the app.
    await page.getByRole('checkbox', { name: new RegExp(user.name) }).check();
    await page.getByRole('button', { name: 'Save assignments' }).click();
    await expect(page.getByText('Assigned users updated.')).toBeVisible();
    expect(await apiModels(request, token)).toEqual([]);

    await page.getByRole('button', { name: 'Publish', exact: true }).click();
    await expect(page.getByText('Published', { exact: true })).toBeVisible();

    expect(await apiModels(request, token)).toEqual([modelName]);

    // Another user, with other assignments, does not get it.
    const other = await apiToken(request, 'demo1@pnehomes.test', 'password');
    expect(await apiModels(request, other)).not.toContain(modelName);
});

test('the assignment shows from the user side and in the lists', async ({
    page,
}) => {
    await page.goto('/users?search=e2e.client');

    const row = page.getByRole('row', { name: new RegExp(user.name) });
    await expect(row).toContainText('1');

    await row.getByRole('link', { name: user.name }).click();
    await expect(
        page.getByRole('checkbox', { name: new RegExp(modelName) }),
    ).toBeChecked();

    await page.goto('/models?status=published&search=E2E');
    await expect(page.getByRole('link', { name: modelName })).toBeVisible();
    await expect(page.getByText('1 assigned')).toBeVisible();

    await page.goto('/dashboard');
    await expect(page.getByRole('link', { name: modelName })).toBeVisible();
});

test('the user downloads the file through a signed link with Range support', async ({
    request,
}) => {
    const token = await apiToken(request, user.email, user.password);
    const list = await request.get('/api/v1/models', {
        headers: { Authorization: `Bearer ${token}` },
    });
    const model = (await list.json()).data[0] as {
        id: number;
        file_size: number;
    };

    const link = await (
        await request.get(`/api/v1/models/${model.id}/download`, {
            headers: { Authorization: `Bearer ${token}` },
        })
    ).json();

    expect(link.data.size).toBe(2621440);

    // No token on the file request: the signature is the authorisation.
    const part = await request.get(link.data.url, {
        headers: { Range: 'bytes=0-3' },
    });

    expect(part.status()).toBe(206);
    expect((await part.body()).toString()).toBe('glTF');
    expect(part.headers()['content-range']).toBe('bytes 0-3/2621440');
});

test('unassigning from the user side removes access at once', async ({
    page,
    request,
}) => {
    const token = await apiToken(request, user.email, user.password);

    await page.goto('/users?search=e2e.client');
    await page.getByRole('link', { name: user.name }).click();
    await page.getByRole('checkbox', { name: new RegExp(modelName) }).uncheck();
    await page.getByRole('button', { name: 'Save assignments' }).click();
    await expect(page.getByText('Assigned models updated.')).toBeVisible();

    expect(await apiModels(request, token)).toEqual([]);
});

test('deactivating a user signs their app out', async ({ page, request }) => {
    const token = await apiToken(request, user.email, user.password);

    await page.goto('/users?search=e2e.client');
    await page.getByRole('link', { name: user.name }).click();
    await page.getByRole('button', { name: 'Deactivate user' }).click();
    await page.getByRole('button', { name: 'Yes, deactivate' }).click();
    await expect(page.getByText('Deactivated', { exact: true })).toBeVisible();

    const response = await request.get('/api/v1/me', {
        headers: { Authorization: `Bearer ${token}` },
    });

    expect(response.status()).toBe(401);

    const login = await request.post('/api/v1/auth/login', {
        data: {
            email: user.email,
            password: user.password,
            device_name: 'playwright',
        },
    });

    expect(login.status()).toBe(403);
    expect((await login.json()).code).toBe('account_inactive');
});

test('the list search filters as you type and clears', async ({ page }) => {
    await page.goto('/models');

    const search = page.getByRole('searchbox');

    await search.fill('E2E Harbour');
    await expect(page).toHaveURL(/search=E2E/);
    await expect(page.getByRole('link', { name: modelName })).toBeVisible();

    await search.fill('no such model anywhere');
    await expect(page.getByRole('link', { name: modelName })).toHaveCount(0);

    await page.getByRole('button', { name: 'Clear filters' }).click();
    await expect(page).toHaveURL(/\/models$/);
    await expect(search).toHaveValue('');

    // Typing again right after clearing must still search.
    await search.fill('E2E Harbour');
    await expect(page).toHaveURL(/search=E2E/);
    await expect(page.getByRole('link', { name: modelName })).toBeVisible();
});

test('unpublishing asks first', async ({ page }) => {
    await page.goto('/models?search=E2E');
    await page.getByRole('link', { name: modelName }).click();

    await page.getByRole('button', { name: 'Unpublish' }).click();
    await expect(page.getByRole('dialog')).toContainText(
        `Unpublish “${modelName}”?`,
    );
    await page.getByRole('button', { name: 'Keep published' }).click();
    await expect(page.getByRole('dialog')).toHaveCount(0);
    await expect(
        page.getByRole('button', { name: 'Publish', exact: true }),
    ).toHaveCount(0);

    await page.getByRole('button', { name: 'Unpublish' }).click();
    await page
        .getByRole('dialog')
        .getByRole('button', { name: 'Unpublish' })
        .click();

    await expect(
        page.getByRole('button', { name: 'Publish', exact: true }),
    ).toBeVisible();
});

test('an admin deletes a model after confirming', async ({ page }) => {
    await page.goto('/models?search=E2E');
    await page.getByRole('link', { name: modelName }).click();

    await page.getByRole('button', { name: 'Delete model' }).click();
    await expect(page.getByRole('dialog')).toContainText(
        `Delete “${modelName}”?`,
    );
    await page.getByRole('button', { name: 'Delete permanently' }).click();

    await expect(page).toHaveURL(/\/models$/);
    await expect(page.getByRole('link', { name: modelName })).toHaveCount(0);
});
