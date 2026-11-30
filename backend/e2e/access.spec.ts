import { expect, test } from '@playwright/test';

// These run signed out.
test.use({ storageState: { cookies: [], origins: [] } });

test('guests are sent to the login page', async ({ page }) => {
    for (const path of ['/dashboard', '/users', '/models', '/models/upload']) {
        await page.goto(path);
        await expect(page).toHaveURL(/\/login$/);
    }
});

test('an app user cannot sign in to the dashboard', async ({ page }) => {
    await page.goto('/login');
    await page.getByLabel('Email address').fill('demo1@pnehomes.test');
    await page.getByLabel('Password', { exact: true }).fill('password');
    await page.getByRole('button', { name: 'Log in' }).click();

    // The same message as a wrong password: the form reveals nothing.
    await expect(
        page.getByText('These credentials do not match our records.'),
    ).toBeVisible();
    await expect(page).toHaveURL(/\/login$/);
});

test('there is no public registration', async ({ page }) => {
    const response = await page.goto('/register');

    expect(response?.status()).toBe(404);
});

test('model files are not publicly reachable', async ({ request }) => {
    const file = await request.get('/models/1/file', { maxRedirects: 0 });

    expect(file.status()).toBe(302);
    expect(file.headers().location).toContain('/login');

    const api = await request.get('/api/v1/models');

    expect(api.status()).toBe(401);
});
