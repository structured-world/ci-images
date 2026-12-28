import assert from 'node:assert/strict';
import { test } from 'node:test';
import { latestPatches, rustVersion } from './plan.ts';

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