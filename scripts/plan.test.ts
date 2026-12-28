import assert from 'node:assert/strict';
import { test } from 'node:test';
import { commonLabels, latestPatches, newestRelease, rustVersion } from './plan.ts';

// A tag that serves one architecture, or two that were built from different
// inputs, must not pass for an image that is up to date.
test('takes only the labels that the images of both architectures share', () => {
  const image = (Labels: Record<string, string>) => ({ config: { Labels } });
  const both = {
    'linux/amd64': image({ inputs: 'a', toolchain: 't', built: '1' }),
    'linux/arm64': image({ inputs: 'a', toolchain: 't', built: '2' }),
  };
  assert.deepEqual(commonLabels(both), { inputs: 'a', toolchain: 't' });
  assert.deepEqual(commonLabels({ 'linux/amd64': both['linux/amd64'] }), {});
  assert.deepEqual(commonLabels(image({ inputs: 'a' })), {});
  assert.deepEqual(commonLabels({ ...both, 'linux/arm64': { config: {} } }), {});
});

// The latest release of a repository with several packages may be of another
// one, and an old line may get a patch after a newer release.
test('finds the newest release of one package among those of others', () => {
  const tags = ['platforms/v4.5.0', 'cargo-audit/v0.9.12', 'cargo-audit/v0.23.0', 'cargo-audit/v0.24.0-rc.1'];
  assert.equal(newestRelease(tags, 'cargo-audit/v'), '0.23.0');
  assert.throws(() => newestRelease(tags, 'cargo-deny/v'), /no release cargo-deny\/v/);
});

// Versions sort as numbers, not as text, and pre-releases are never built.
test('keeps the newest patch of each of the last minor releases', () => {
  const versions = ['1.9.0', '1.10.0', '1.10.2', '1.10.10', '1.11.0-alpha-2026-01-01', '1.11.0', '0.99.1'];
  assert.deepEqual(latestPatches(versions, 3), ['1.11.0', '1.10.10', '1.9.0']);
});

test('a new major release comes before the minors of the old one', () => {
  assert.deepEqual(latestPatches(['1.70.3', '2.0.0'], 2), ['2.0.0', '1.70.3']);
});

// The manifest lists many packages with versions of their own.
test('reads the compiler release and no other package', () => {
  const manifest = [
    '[pkg.cargo]',
    'version = "1.90.1 (aaaaaaaaa 2025-01-01)"',
    '[pkg.rustc]',
    'version = "1.90.0 (bbbbbbbbb 2025-01-02)"',
    '[pkg.rustc.target.x86_64-unknown-linux-gnu]',
  ].join('\n');
  assert.equal(rustVersion(manifest), '1.90.0');
  assert.throws(() => rustVersion('[pkg.cargo]\nversion = "1.90.1 (a 2025-01-01)"'), /names no rustc release/);
});