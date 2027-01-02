# ci-images

Container images for CI jobs, so that a job starts with its tools instead of
installing them.

| Image | Tags | What it has |
|---|---|---|
| `ghcr.io/structured-world/rust-ci` | `stable`, and the Rust release, such as `1.101.0` | Ubuntu, stable Rust and the tools below |
| `ghcr.io/structured-world/rust-ci` | `miri` | The same, with nightly Rust and [Miri](#miri) |
| `ghcr.io/structured-world/rust-browsers-ci` | `v` and the Playwright release, such as `v1.66.1`; `latest` | The same, with Node, Yarn 4, Chromium, Firefox and WebKit of that Playwright release |

All have:

- stable Rust with Clippy, rustfmt and the LLVM tools. It builds for glibc, and
  with `--target x86_64-unknown-linux-musl`, or `aarch64-unknown-linux-musl` on
  arm64, static binaries; there are also the targets `thumbv7em-none-eabihf`
  and `wasm32-unknown-unknown`;
- cargo-nextest, cargo-deny, cargo-llvm-cov, cargo-chef, cargo-hack,
  cargo-hakari, cargo-audit, cargo-cyclonedx and cargo-about;
- wasm-tools, and Binaryen with wasm-opt;
- sccache, which is [off until a project turns it on](#compiler-cache);
- the newest [release-plz of our fork](#release-plz);
- protoc with the well-known types, and buf;
- mold, which Cargo links with for glibc and musl; nothing has to be set up;
- gcc, g++, musl-gcc, Clang, Go, cmake, make, pkgconf, git, jq, rsync and zstd.

wasm-bindgen-cli is not there: it has to be of the version of the
`wasm-bindgen` crate that the project has locked. Its
[releases](https://github.com/wasm-bindgen/wasm-bindgen/releases) have ready
binaries.

Rust and these tools are in `/opt/rust`, in one layer that is the same in every
image: a runner that uses several of them downloads it once per Rust
release.

Every tag is for `linux/amd64` and `linux/arm64`: a host gets the image of its own
architecture, a Mac with Apple silicon among them.

## Use

```yaml
jobs:
  test:
    runs-on: ubuntu-latest
    container: ghcr.io/structured-world/rust-ci:stable
    env:
      # Only if the project has a rust-toolchain.toml that names more targets
      # or components than the image has: they would be downloaded.
      RUSTUP_TOOLCHAIN: stable
    steps:
      - uses: actions/checkout@v7
      - run: cargo nextest run --workspace
```

The browser image has to match the Playwright release the project has locked:
each release drives its own builds of the browsers.

Its `yarn` is the newest Yarn 4, also for a project whose `packageManager` names
another 4.x release. Corepack is not there: Node no longer ships it.

A job starts as root. For tests that check permissions, the images have an
ordinary account, `ci`:

```yaml
      - run: |
          chown -R ci . "$CARGO_HOME"
          runuser -u ci -- env HOME=/home/ci cargo nextest run --workspace
```

### Miri

`rust-ci:miri` adds nightly Rust with Miri and the sources of the standard
library, which is already built for Miri. Stable is still the default, so the
job names nightly:

```yaml
    container: ghcr.io/structured-world/rust-ci:miri
    steps:
      - uses: actions/checkout@v7
      - run: cargo +nightly miri test
```

The nightly is the one that was current when the image was built.

### Compiler cache

A project whose runner keeps a directory between jobs can have sccache store
compiled crates there:

```yaml
    env:
      RUSTC_WRAPPER: sccache
      SCCACHE_DIR: /cache/sccache # A directory that outlives the job.
      CARGO_INCREMENTAL: 0 # Incremental builds are not cached.
```

Without `RUSTC_WRAPPER`, Cargo does not use it.

## release-plz

`ghcr.io/structured-world/release-plz` is a ready build of
[our fork of release-plz](https://github.com/structured-world/release-plz): one
static binary, `/usr/local/bin/release-plz`, for any Linux host, amd64 or
arm64. Git and Cargo are the host's.

The tag is the full commit of the fork. New commits of its main branch are
built every three hours, and a published commit is never built again. `latest`
is the newest of them.

In GitHub Actions, on any runner and without Docker:

```yaml
      - uses: structured-world/ci-images/release-plz@main
      - run: release-plz update
```

In any other shell job:

```bash
curl -fsSLO https://raw.githubusercontent.com/structured-world/ci-images/main/release-plz/install.sh
bash install.sh latest "$PWD/bin"
```

In a Dockerfile:

```dockerfile
COPY --from=ghcr.io/structured-world/release-plz /usr/local/bin/release-plz /usr/local/bin/
```

A project that has to stay on one build gives its full commit instead of
`latest`: `revision: <commit>` for the action, the first argument for the
script, the tag in a Dockerfile.

## Updates

Nobody has to start them. Every three hours a workflow looks for a new release
of stable Rust, and when there is one, rebuilds every image with what is
current at that moment: Rust, Ubuntu and its packages, the tools, release-plz,
Yarn and the browsers of Playwright.

The browser image exists for the newest patch of the last three Playwright
minor releases. A new Playwright release gets its image within the same three
hours, without waiting for Rust.

To rebuild by hand, run the
[Images workflow](https://github.com/structured-world/ci-images/actions/workflows/images.yml)
and choose the images with Playwright or every image.

An image is published only after it has formatted, linted, built and tested a
Rust project, and started every browser, with no network.

## Licence

The recipes are under the [Apache License 2.0](LICENSE); the software inside
the images has licences of its own. Contributions are accepted under the
[Structured World Contributor License Agreement](https://sw.foundation/cla);
see [CONTRIBUTING.md](CONTRIBUTING.md).
