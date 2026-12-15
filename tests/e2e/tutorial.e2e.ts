import { expect, introDone, tapTab, test } from './helpers';

test.describe('tutorial', () => {
  test('shows once, Skip closes it, Settings plays it again', async ({ page }) => {
    await page.goto('./');
    await introDone(page);
    const tutorial = page.locator('.tutorial');
    await expect(tutorial).toBeVisible();
    await expect(tutorial.locator('[data-action=skip-tutorial]')).toBeVisible();
    await expect(tutorial.locator('h1')).toHaveText('Just type it');

    await page.locator('[data-action=tutorial-next]').click();
    await expect(tutorial.locator('h1')).toHaveText('Return accepts');
    await expect(tutorial.locator('.tutorial-ghost')).toHaveText('205-8/');

    await page.locator('[data-action=tutorial-next]').click();
    await expect(tutorial.locator('h1')).toHaveText('The bar');
    await expect(tutorial.locator('.tutorial-tab.is-marked')).toHaveText(['Dashboard', 'Lint', 'Settings']);

    await page.locator('[data-action=tutorial-next]').click();
    await expect(tutorial).toHaveCount(0);

    await page.reload();
    await introDone(page);
    await expect(page.locator('.tutorial')).toHaveCount(0);

    await tapTab(page, 'settings');
    await page.locator('[data-action=tutorial]').tap();
    await expect(page.locator('.tutorial h1')).toHaveText('Just type it');
    await page.locator('[data-action=skip-tutorial]').click();
    await expect(page.locator('.tutorial')).toHaveCount(0);
  });

  test('reduced motion still has Skip and does not animate the ghost in', async ({ page }) => {
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto('./');
    await introDone(page);
    await page.locator('[data-action=tutorial-next]').click();
    const ghost = page.locator('.tutorial-ghost');
    await expect(ghost).toBeVisible();
    await expect(ghost).not.toHaveClass(/is-in/);
    await expect(page.locator('[data-action=skip-tutorial]')).toBeVisible();
    await page.locator('[data-action=skip-tutorial]').click();
    await expect(page.locator('.tutorial')).toHaveCount(0);
  });
});