# One recipe for every image: BASE is plain Ubuntu, or the Playwright image,
# which is Ubuntu with Node and the browser engines. scripts/plan.ts chooses
# the base and the versions.
#
# The toolchain is one layer that all images share, so a runner downloads it
# once. TOOLCHAIN is where the layer comes from: the stage below, or an image
# that already has it.
ARG BASE
ARG TOOLCHAIN=toolchain-build

FROM ${BASE} AS toolchain-build
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
RUN export DEBIAN_FRONTEND=noninteractive; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl unzip xz-utils

# The release is an argument, so a new one never meets a stale layer.
ARG RUST_VERSION
ENV RUSTUP_HOME=/opt/rust/rustup \
    CARGO_HOME=/opt/rust/cargo \
    PATH=/opt/rust/cargo/bin:$PATH
RUN curl --proto '=https' -fsSL https://sh.rustup.rs -o /tmp/rustup-init.sh; \
    sh /tmp/rustup-init.sh -y --no-modify-path --profile minimal \
        --default-toolchain stable \
        --component clippy,rustfmt,llvm-tools \
        --target "$(uname -m)-unknown-linux-musl,thumbv7em-none-eabihf,wasm32-unknown-unknown"; \
    [[ "$(rustc --version)" == "rustc ${RUST_VERSION} "* ]]; \
    mkdir -p "$CARGO_HOME/registry"

# protoc finds the well-known types in the include directory beside its own.
ARG NEXTEST_VERSION
ARG DENY_VERSION
ARG LLVM_COV_VERSION
ARG CHEF_VERSION
ARG HACK_VERSION
ARG HAKARI_VERSION
ARG AUDIT_VERSION
ARG CYCLONEDX_VERSION
ARG ABOUT_VERSION
ARG WASM_TOOLS_VERSION
ARG SCCACHE_VERSION
ARG PROTOC_VERSION
ARG BUF_VERSION
RUN mkdir -p /opt/rust/bin; \
    machine=$(uname -m); \
    gnu="$machine-unknown-linux-gnu"; \
    musl="$machine-unknown-linux-musl"; \
    fetch() { curl --proto '=https' -fsSL "https://github.com/$1"; }; \
    fetch "nextest-rs/nextest/releases/download/cargo-nextest-${NEXTEST_VERSION}/cargo-nextest-${NEXTEST_VERSION}-$gnu.tar.gz" \
        | tar -xz -C /opt/rust/bin --no-same-owner cargo-nextest; \
    fetch "EmbarkStudios/cargo-deny/releases/download/${DENY_VERSION}/cargo-deny-${DENY_VERSION}-$musl.tar.gz" \
        | tar -xz -C /opt/rust/bin --no-same-owner --strip-components=1 \
            "cargo-deny-${DENY_VERSION}-$musl/cargo-deny"; \
    fetch "taiki-e/cargo-llvm-cov/releases/download/v${LLVM_COV_VERSION}/cargo-llvm-cov-$gnu.tar.gz" \
        | tar -xz -C /opt/rust/bin --no-same-owner cargo-llvm-cov; \
    fetch "LukeMathWalker/cargo-chef/releases/download/v${CHEF_VERSION}/cargo-chef-$musl.tar.xz" \
        | tar -xJ -C /opt/rust/bin --no-same-owner --strip-components=1 \
            "cargo-chef-$musl/cargo-chef"; \
    fetch "taiki-e/cargo-hack/releases/download/v${HACK_VERSION}/cargo-hack-$musl.tar.gz" \
        | tar -xz -C /opt/rust/bin --no-same-owner cargo-hack; \
    fetch "guppy-rs/guppy/releases/download/cargo-hakari-${HAKARI_VERSION}/cargo-hakari-${HAKARI_VERSION}-$gnu.tar.gz" \
        | tar -xz -C /opt/rust/bin --no-same-owner cargo-hakari; \
    fetch "rustsec/rustsec/releases/download/cargo-audit%2Fv${AUDIT_VERSION}/cargo-audit-$gnu-v${AUDIT_VERSION}.tgz" \
        | tar -xz -C /opt/rust/bin --no-same-owner --strip-components=1 \
            "cargo-audit-$gnu-v${AUDIT_VERSION}/cargo-audit"; \
    fetch "CycloneDX/cyclonedx-rust-cargo/releases/download/cargo-cyclonedx-${CYCLONEDX_VERSION}/cargo-cyclonedx-$gnu.tar.xz" \
        | tar -xJ -C /opt/rust/bin --no-same-owner --strip-components=1 \
            "cargo-cyclonedx-$gnu/cargo-cyclonedx"; \
    fetch "EmbarkStudios/cargo-about/releases/download/${ABOUT_VERSION}/cargo-about-${ABOUT_VERSION}-$musl.tar.gz" \
        | tar -xz -C /opt/rust/bin --no-same-owner --strip-components=1 \
            "cargo-about-${ABOUT_VERSION}-$musl/cargo-about"; \
    fetch "bytecodealliance/wasm-tools/releases/download/v${WASM_TOOLS_VERSION}/wasm-tools-${WASM_TOOLS_VERSION}-$machine-linux.tar.gz" \
        | tar -xz -C /opt/rust/bin --no-same-owner --strip-components=1 \
            "wasm-tools-${WASM_TOOLS_VERSION}-$machine-linux/wasm-tools"; \
    fetch "mozilla/sccache/releases/download/v${SCCACHE_VERSION}/sccache-v${SCCACHE_VERSION}-$musl.tar.gz" \
        | tar -xz -C /opt/rust/bin --no-same-owner --strip-components=1 \
            "sccache-v${SCCACHE_VERSION}-$musl/sccache"; \
    fetch "protocolbuffers/protobuf/releases/download/v${PROTOC_VERSION}/protoc-${PROTOC_VERSION}-linux-${machine/aarch64/aarch_64}.zip" >/tmp/protoc.zip; \
    unzip -q /tmp/protoc.zip 'bin/*' 'include/*' -d /opt/rust; \
    fetch "bufbuild/buf/releases/download/v${BUF_VERSION}/buf-Linux-$machine" >/opt/rust/bin/buf; \
    chmod 755 /opt/rust/bin/buf /opt/rust/bin/protoc; \
    chmod -R a+rwX /opt/rust/rustup /opt/rust/cargo; \
    chmod -R a+rX /opt/rust/bin /opt/rust/include

# Cargo links with mold. Of several -fuse-ld options the compiler takes the
# last, and rustc passes one for its own linker. This is a linker and not
# rustflags, because those would switch off the `build.rustflags` of a project;
# a linker that the project names itself still wins.
COPY --chmod=755 <<'SH' /opt/rust/bin/mold-cc
#!/bin/sh
exec cc "$@" -fuse-ld=mold
SH
# Only the targets of the image's own architecture have it: another one needs a
# compiler of its own.
RUN for libc in gnu musl; do \
        printf '[target.%s-unknown-linux-%s]\nlinker = "/opt/rust/bin/mold-cc"\n' "$(uname -m)" "$libc"; \
    done >/opt/rust/cargo/config.toml; \
    chmod 644 /opt/rust/cargo/config.toml

FROM ${TOOLCHAIN} AS toolchain

# COPY makes the directories above its destination anew, with the time of the
# build in them, and the layer would differ every time. Copied as contents of
# a directory, /opt keeps the time it has in the source.
FROM ${BASE} AS layer
RUN --mount=from=toolchain,source=/opt,target=/from mkdir /layer && cp -a /from /layer/opt

FROM ${BASE}
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# System packages, with the fixes the base does not have yet. zstd is what
# actions/cache packs with; musl-tools compiles the C code of crates for musl;
# the FIPS build of AWS-LC needs Go, and Clang where GCC does not compile it.
RUN export DEBIAN_FRONTEND=noninteractive; \
    apt-get update; \
    apt-get upgrade -y; \
    apt-get install -y --no-install-recommends \
        binaryen ca-certificates clang cmake curl file g++ gcc git golang-go jq \
        libc6-dev make mold musl-tools openssh-client pkgconf procps rsync \
        unzip xz-utils zstd; \
    rm -rf /var/lib/apt/lists/*

# For checks that mean nothing when run as root. Jobs start as root, because
# the actions that check a repository out write where only root may.
RUN useradd --create-home ci

# Only for a base with Node, whose own Yarn is the classic one. Both packages
# install the same commands, so the classic one goes first.
ARG YARN_VERSION=
RUN if [[ -n "$YARN_VERSION" ]]; then \
        export npm_config_cache=/tmp/npm; \
        npm uninstall --global yarn; \
        npm install --global "@yarnpkg/cli-dist@${YARN_VERSION}"; \
        rm -rf /tmp/npm; \
    fi

ENV RUSTUP_HOME=/opt/rust/rustup \
    CARGO_HOME=/opt/rust/cargo \
    PATH=/opt/rust/cargo/bin:/opt/rust/bin:$PATH

COPY --from=ghcr.io/structured-world/release-plz /usr/local/bin/release-plz /usr/local/bin/

# Linked, the layer does not depend on those below it. It stays the last one:
# scripts/build.sh compares it with the layer it was copied from.
COPY --link --from=layer /layer/ /
