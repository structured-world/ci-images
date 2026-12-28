import assert from 'node:assert/strict';
import { test } from 'node:test';
import { latestPatches, rustRelease, week } from './plan.ts';

// Versions sort as numbers, not as text, and pre-releases are never built.
test('keeps the newest patch of each of the last minor releases', () => {
  const versions = ['1.9.0', '1.10.0', '1.10.2', '1.10.10', '1.11.0-alpha-2026-01-01', '1.11.0', '0.99.1'];
  assert.deepEqual(latestPatches(versions, 3), ['1.11.0', '1.10.10', '1.9.0']);
});

test('a new major release comes before the minors of the old one', () => {
  assert.deepEqual(latestPatches(['1.70.3', '2.0.0'], 2), ['2.0.0', '1.70.3']);
});

// The manifest lists many packages with versions and dates of their own.
test('reads the compiler release and its day, and no other package', () => {
  const manifest = [
    'manifest-version = "2"',
    'date = "2025-01-03"',
    '[pkg.cargo]',
    'version = "1.90.1 (aaaaaaaaa 2025-01-01)"',
    '[pkg.rustc]',
    'version = "1.90.0 (bbbbbbbbb 2025-01-02)"',
    '[pkg.rustc.target.x86_64-unknown-linux-gnu]',
  ].join('\n');
  assert.deepEqual(rustRelease(manifest), { version: '1.90.0', epoch: Date.UTC(2025, 0, 3) / 1000 });
});

test('a manifest without the release or the day is refused', () => {
  assert.throws(() => rustRelease('date = "2025-01-03"\n[pkg.cargo]\nversion = "1.90.1 (a 2025-01-01)"'), /no rustc/);
  assert.throws(() => rustRelease('[pkg.rustc]\nversion = "1.90.0 (b 2025-01-02)"'), /no date/);
});

test('the week changes once in seven days', () => {
  const start = new Date('2026-01-01T00:00:00Z');
  const days = Array.from({ length: 15 }, (_, day) => week(new Date(start.getTime() + day * 86_400_000)));
  assert.equal(new Set(days).size, 3);
  assert.equal(week(start), week(new Date('2026-01-01T23:59:59Z')));
});
