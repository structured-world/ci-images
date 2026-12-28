// Runs inside the browser image, without a network: every engine starts and
// draws a page. The Playwright package is mounted beside this file; the
// engines are the image's.
import assert from 'node:assert/strict';
import { chromium, firefox, webkit } from 'playwright';

for (const engine of [chromium, firefox, webkit]) {
  const browser = await engine.launch();
  const page = await browser.newPage();
  await page.setContent('<h1>ready</h1>');
  assert.equal(await page.textContent('h1'), 'ready');
  assert.ok((await page.screenshot()).length > 0);
  console.log(`${engine.name()} ${browser.version()}`);
  await browser.close();
}
