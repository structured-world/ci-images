// Runs inside the browser image, without a network: every engine starts and
// draws a page, and Yarn installs a project. The Playwright package is mounted
// beside this file; the engines and Yarn are the image's.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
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

// A project names the release it was last updated with, which is rarely the
// one of the image, and its scripts call `yarn` again.
const project = mkdtempSync(join(tmpdir(), 'yarn-'));
const manifest = { name: 'project', packageManager: 'yarn@4.0.0', scripts: { release: 'yarn --version' } };
writeFileSync(join(project, 'package.json'), JSON.stringify(manifest));
writeFileSync(join(project, 'yarn.lock'), '');
const yarn = (...args) => execFileSync('yarn', args, { cwd: project, encoding: 'utf8' });
yarn('install', '--no-immutable');
yarn('install', '--immutable');
const release = yarn('run', 'release').trim();
assert.match(release, /^4\.\d+\.\d+$/);
console.log(`yarn ${release}`);
