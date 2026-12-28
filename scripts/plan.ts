// Decides which images to build: those whose inputs differ from what the
// published image was built from. Prints the matrix of the build job.
//
//   node scripts/plan.ts         images that are out of date
//   node scripts/plan.ts --all   every image

import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const REGISTRY = 'ghcr.io/structured-world';
const UBUNTU = 'ubuntu:26.04';
const PLAYWRIGHT = 'mcr.microsoft.com/playwright';

/** Label of a published image that identifies what it was built from. */
export const INPUTS_LABEL = 'world.structured.ci-images.inputs';

/**
 * How many Playwright minor releases are kept up to date. A project needs the
 * image of exactly the release it has locked, and moves to a new one later
 * than it appears.
 */
const PLAYWRIGHT_MINORS = 3;

export interface Image {
  name: string;
  tags: string[];
  /** Arguments of the Dockerfile. */
  args: Record<string, string>;
  inputs: string;
  /** Release of Playwright whose browsers the image has, or empty. */
  playwright: string;
}

/** The newest patch of each of the last `count` minor releases, newest first. */
export function latestPatches(versions: string[], count: number): string[] {
  const newest = new Map<string, [number, number, number]>();
  for (const version of versions) {
    const match = /^(\d+)\.(\d+)\.(\d+)$/.exec(version);
    if (match === null) continue; // A pre-release.
    const [major, minor, patch] = match.slice(1).map(Number);
    const known = newest.get(`${major}.${minor}`);
    if (known === undefined || known[2] < patch) newest.set(`${major}.${minor}`, [major, minor, patch]);
  }
  return [...newest.values()]
    .sort((a, b) => b[0] - a[0] || b[1] - a[1])
    .slice(0, count)
    .map((version) => version.join('.'));
}

/** Number of whole weeks since the epoch: system packages have no one version. */
export function week(now: Date): number {
  return Math.floor(now.getTime() / (7 * 24 * 3600 * 1000));
}

/** The release that the manifest of the stable channel names. */
export function rustVersion(manifest: string): string {
  const version = /^\[pkg\.rustc\]\nversion = "(\d+\.\d+\.\d+) /m.exec(manifest)?.[1];
  if (version === undefined) throw new Error('the channel manifest names no rustc release');
  return version;
}

function identify(inputs: unknown): string {
  return createHash('sha256').update(JSON.stringify(inputs)).digest('hex');
}

async function get(url: string, headers: Record<string, string> = {}): Promise<Response> {
  const response = await fetch(url, { headers, signal: AbortSignal.timeout(60_000) });
  if (!response.ok) throw new Error(`${url}: ${response.status}`);
  return response;
}

/** Version of the latest release, whose tag is `prefix` and the version. */
async function release(repository: string, prefix: string): Promise<string> {
  const token = process.env.GITHUB_TOKEN;
  const response = await get(
    `https://api.github.com/repos/${repository}/releases/latest`,
    token ? { authorization: `Bearer ${token}` } : {},
  );
  const { tag_name: tag } = (await response.json()) as { tag_name: string };
  const version = tag.slice(prefix.length);
  if (!tag.startsWith(prefix) || !/^\d+(\.\d+)+$/.test(version)) {
    throw new Error(`${repository}: unexpected tag ${tag}`);
  }
  return version;
}

function inspect(reference: string, format: string): string {
  return execFileSync('docker', ['buildx', 'imagetools', 'inspect', reference, '--format', format], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    maxBuffer: 64 * 1024 * 1024,
  }).trim();
}

/** What the published image was built from; undefined if there is none. */
function published(reference: string): string | undefined {
  let image: string;
  try {
    image = inspect(reference, '{{json .Image}}');
  } catch (error) {
    // The registry does not say that a package is missing: it refuses a token
    // for it. Any other failure is not an answer and must not pass for one.
    const reason = String((error as { stderr?: string }).stderr);
    if (/not found|denied|403 Forbidden/i.test(reason)) return undefined;
    throw error;
  }
  return (JSON.parse(image) as { config?: { Labels?: Record<string, string> } }).config?.Labels?.[INPUTS_LABEL];
}

async function plan(all: boolean): Promise<Image[]> {
  const [manifest, nextest, deny, llvmCov, protoc, buf, npm] = await Promise.all([
    get('https://static.rust-lang.org/dist/channel-rust-stable.toml').then((response) => response.text()),
    release('nextest-rs/nextest', 'cargo-nextest-'),
    release('EmbarkStudios/cargo-deny', ''),
    release('taiki-e/cargo-llvm-cov', 'v'),
    release('protocolbuffers/protobuf', 'v'),
    release('bufbuild/buf', 'v'),
    get('https://registry.npmjs.org/playwright').then((response) => response.json()),
  ]);
  const rust = rustVersion(manifest);
  const tools = {
    RUST_VERSION: rust,
    NEXTEST_VERSION: nextest,
    DENY_VERSION: deny,
    LLVM_COV_VERSION: llvmCov,
    PROTOC_VERSION: protoc,
    BUF_VERSION: buf,
  };
  const recipe = readFileSync(new URL('../Dockerfile', import.meta.url), 'utf8');

  const image = (name: string, base: string, tags: string[], playwright: string): Image => {
    const args = { BASE: `${base}@${inspect(base, '{{.Manifest.Digest}}')}`, ...tools };
    return { name, tags, args, playwright, inputs: identify([args, recipe, week(new Date())]) };
  };
  const releases = latestPatches(Object.keys((npm as { versions: object }).versions), PLAYWRIGHT_MINORS);
  const images = [
    image(`${REGISTRY}/rust-ci`, UBUNTU, ['stable', rust], ''),
    ...releases.map((version, place) =>
      image(
        `${REGISTRY}/rust-browsers-ci`,
        `${PLAYWRIGHT}:v${version}`,
        place === 0 ? [`v${version}`, 'latest'] : [`v${version}`],
        version,
      ),
    ),
  ];
  return all ? images : images.filter(({ name, tags, inputs }) => published(`${name}:${tags[0]}`) !== inputs);
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  console.log(JSON.stringify(await plan(process.argv.includes('--all'))));
}
