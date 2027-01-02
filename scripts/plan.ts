// Decides which images to build and prints the plan the build jobs follow. A
// release of stable Rust is what puts every image out of date: the build then
// takes the current system, packages, tools and browsers along.
//
//   node scripts/plan.ts                images that are out of date
//   node scripts/plan.ts --playwright   the images with browsers, in any case
//   node scripts/plan.ts --all          every image, in any case

import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const REGISTRY = 'ghcr.io/structured-world';
/** The current long-term release, which is what Playwright builds on too. */
const UBUNTU = 'ubuntu:latest';
const PLAYWRIGHT = 'mcr.microsoft.com/playwright';

/** Label of a published image that identifies its Rust release and recipe. */
export const INPUTS_LABEL = 'world.structured.ci-images.inputs';

/** Label that identifies what the toolchain layer of an image was built from. */
export const TOOLCHAIN_LABEL = 'world.structured.ci-images.toolchain';

/**
 * How many Playwright minor releases have an image. A project needs the image
 * of exactly the release it has locked, and moves to a new one later than it
 * appears. A release that has no image yet gets one without waiting for Rust.
 */
const PLAYWRIGHT_MINORS = 3;

export interface Image {
  name: string;
  tags: string[];
  /** Arguments of the Dockerfile. */
  args: Record<string, string>;
  inputs: string;
  toolchain: string;
  /** Release of Playwright whose browsers the image has, or empty. */
  playwright: string;
}

export interface Plan {
  /** The image with Rust alone, if it is out of date. */
  rust: Image | null;
  /** The images with browsers that are out of date. */
  browsers: Image[];
  /**
   * Published image to take the toolchain layer from, or empty if the layer
   * is to be built. All images share the layer, so while the image with Rust
   * stays, so does its layer.
   */
  toolchain: string;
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

/** The release that the manifest of the stable channel names. */
export function rustVersion(manifest: string): string {
  const version = /^\[pkg\.rustc\]\nversion = "(\d+\.\d+\.\d+) /m.exec(manifest)?.[1];
  if (version === undefined) throw new Error('the channel manifest names no rustc release');
  return version;
}

/** The newest version among tags that are `prefix` and a version. */
export function newestRelease(tags: string[], prefix: string): string {
  const versions = tags
    .filter((tag) => tag.startsWith(prefix))
    .map((tag) => tag.slice(prefix.length))
    .filter((version) => /^\d+\.\d+\.\d+$/.test(version)); // No pre-releases.
  const [newest] = latestPatches(versions, 1);
  if (newest === undefined) throw new Error(`there is no release ${prefix}`);
  return newest;
}

function identify(inputs: unknown): string {
  return createHash('sha256').update(JSON.stringify(inputs)).digest('hex');
}

async function get(url: string, headers: Record<string, string> = {}): Promise<Response> {
  const response = await fetch(url, { headers, signal: AbortSignal.timeout(60_000) });
  if (!response.ok) throw new Error(`${url}: ${response.status}`);
  return response;
}

async function github(path: string): Promise<unknown> {
  const token = process.env.GITHUB_TOKEN;
  const headers: Record<string, string> = token ? { authorization: `Bearer ${token}` } : {};
  return (await get(`https://api.github.com/repos/${path}`, headers)).json();
}

/** Version of a package whose repository releases other packages too. */
async function releaseAmongOthers(repository: string, prefix: string): Promise<string> {
  const releases = (await github(`${repository}/releases?per_page=100`)) as { tag_name: string }[];
  return newestRelease(releases.map((entry) => entry.tag_name), prefix);
}

/** Version of the latest release, whose tag is `prefix` and the version. */
async function release(repository: string, prefix: string): Promise<string> {
  const { tag_name: tag } = (await github(`${repository}/releases/latest`)) as { tag_name: string };
  const version = tag.slice(prefix.length);
  if (!tag.startsWith(prefix) || !/^\d+(\.\d+)+$/.test(version)) {
    throw new Error(`${repository}: unexpected tag ${tag}`);
  }
  return version;
}

/** Every version of a package that the npm registry has. */
async function npmVersions(name: string): Promise<string[]> {
  const response = await get(`https://registry.npmjs.org/${name}`);
  return Object.keys(((await response.json()) as { versions: object }).versions);
}

function inspect(reference: string, format: string): string {
  return execFileSync('docker', ['buildx', 'imagetools', 'inspect', reference, '--format', format], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    maxBuffer: 64 * 1024 * 1024,
  }).trim();
}

const PLATFORMS = ['linux/amd64', 'linux/arm64'];

/**
 * Labels that the images of every platform under one tag have in common; none
 * if a platform is missing. A tag with one platform is described without its
 * name, and so has none either.
 */
export function commonLabels(described: object): Record<string, string> {
  const images = described as Record<string, { config?: { Labels?: Record<string, string> } } | undefined>;
  const [first, ...others] = PLATFORMS.map((platform) => images[platform]?.config?.Labels ?? {});
  return Object.fromEntries(
    Object.entries(first).filter(([name, value]) => others.every((labels) => labels[name] === value)),
  );
}

/** Labels of the published image; none if it does not exist. */
function published(reference: string): Record<string, string> {
  let image: string;
  try {
    image = inspect(reference, '{{json .Image}}');
  } catch (error) {
    // The registry does not say that a package is missing: it refuses a token
    // for it. Any other failure is not an answer and must not pass for one.
    const reason = String((error as { stderr?: string }).stderr);
    if (/not found|denied|403 Forbidden/i.test(reason)) return {};
    throw error;
  }
  return commonLabels(JSON.parse(image) as object);
}

async function plan(force: 'nothing' | 'browsers' | 'everything'): Promise<Plan> {
  const [manifest, nextest, deny, llvmCov, chef, hack, hakari, audit, cyclonedx, about, wasmTools, sccache, protoc, buf, yarn, playwright] = await Promise.all([
    get('https://static.rust-lang.org/dist/channel-rust-stable.toml').then((response) => response.text()),
    release('nextest-rs/nextest', 'cargo-nextest-'),
    release('EmbarkStudios/cargo-deny', ''),
    release('taiki-e/cargo-llvm-cov', 'v'),
    release('LukeMathWalker/cargo-chef', 'v'),
    release('taiki-e/cargo-hack', 'v'),
    releaseAmongOthers('guppy-rs/guppy', 'cargo-hakari-'),
    releaseAmongOthers('rustsec/rustsec', 'cargo-audit/v'),
    releaseAmongOthers('CycloneDX/cyclonedx-rust-cargo', 'cargo-cyclonedx-'),
    release('EmbarkStudios/cargo-about', ''),
    release('bytecodealliance/wasm-tools', 'v'),
    release('mozilla/sccache', 'v'),
    release('protocolbuffers/protobuf', 'v'),
    release('bufbuild/buf', 'v'),
    npmVersions('@yarnpkg/cli-dist'),
    npmVersions('playwright'),
  ]);
  const rust = rustVersion(manifest);
  const tools = {
    RUST_VERSION: rust,
    NEXTEST_VERSION: nextest,
    DENY_VERSION: deny,
    LLVM_COV_VERSION: llvmCov,
    CHEF_VERSION: chef,
    HACK_VERSION: hack,
    HAKARI_VERSION: hakari,
    AUDIT_VERSION: audit,
    CYCLONEDX_VERSION: cyclonedx,
    ABOUT_VERSION: about,
    WASM_TOOLS_VERSION: wasmTools,
    SCCACHE_VERSION: sccache,
    PROTOC_VERSION: protoc,
    BUF_VERSION: buf,
  };
  const recipe = readFileSync(new URL('../Dockerfile', import.meta.url), 'utf8');
  const toolchain = identify([tools, recipe]);
  // The image with Miri is built and published with the one it stands on.
  const miri = readFileSync(new URL('../miri/Dockerfile', import.meta.url), 'utf8');
  const inputs = identify([rust, recipe, miri]);

  const shared = { toolchain, inputs };
  const plain: Image = {
    name: `${REGISTRY}/rust-ci`,
    tags: ['stable', rust],
    args: { BASE: UBUNTU, ...tools },
    playwright: '',
    ...shared,
  };
  // Another major release may not read the lockfiles of this one.
  const yarn4 = newestRelease(yarn.filter((version) => version.startsWith('4.')), '');
  const browsers = latestPatches(playwright, PLAYWRIGHT_MINORS).map((version, place): Image => ({
    name: `${REGISTRY}/rust-browsers-ci`,
    tags: place === 0 ? [`v${version}`, 'latest'] : [`v${version}`],
    args: { BASE: `${PLAYWRIGHT}:v${version}`, YARN_VERSION: yarn4, ...tools },
    playwright: version,
    ...shared,
  }));
  const labels = published(`${plain.name}:${plain.tags[0]}`);
  const rebuildRust = force === 'everything' || labels[INPUTS_LABEL] !== inputs;
  return {
    rust: rebuildRust ? plain : null,
    browsers: browsers.filter(
      ({ name, tags }) => force !== 'nothing' || published(`${name}:${tags[0]}`)[INPUTS_LABEL] !== inputs,
    ),
    toolchain: !rebuildRust || labels[TOOLCHAIN_LABEL] === toolchain ? `${plain.name}:${plain.tags[0]}` : '',
  };
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const force = process.argv.includes('--all')
    ? 'everything'
    : process.argv.includes('--playwright')
      ? 'browsers'
      : 'nothing';
  console.log(JSON.stringify(await plan(force)));
}
