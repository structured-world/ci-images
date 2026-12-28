# One recipe for both images: BASE is plain Ubuntu, or the Playwright image,
# which is Ubuntu with Node and the browser engines. scripts/plan.ts chooses
# the base and the versions.
ARG BASE
FROM ${BASE}

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# System packages, with the fixes the base does not have yet. zstd is what
# actions/cache packs with.
RUN export DEBIAN_FRONTEND=noninteractive; \
    apt-get update; \
    apt-get upgrade -y; \
    apt-get install -y --no-install-recommends \
        ca-certificates cmake curl file g++ gcc git jq libc6-dev make mold \
        openssh-client pkgconf procps rsync unzip xz-utils zstd; \
    rm -rf /var/lib/apt/lists/*

# Images of one Rust release differ in the date they were built, so the
# release is an argument: a new one never meets a stale layer.
ARG RUST_VERSION
ENV RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:$PATH
RUN curl --proto '=https' -fsSL https://sh.rustup.rs -o /tmp/rustup-init.sh; \
    sh /tmp/rustup-init.sh -y --no-modify-path --profile minimal \
        --default-toolchain stable \
        --component clippy,rustfmt,llvm-tools \
        --target thumbv7em-none-eabihf,wasm32-unknown-unknown; \
    rm /tmp/rustup-init.sh; \
    [[ "$(rustc --version)" == "rustc ${RUST_VERSION} "* ]]; \
    mkdir -p "$CARGO_HOME/registry"; \
    chmod -R a+rwX "$RUSTUP_HOME" "$CARGO_HOME"

ARG NEXTEST_VERSION
ARG DENY_VERSION
ARG LLVM_COV_VERSION
ARG PROTOC_VERSION
ARG BUF_VERSION
RUN fetch() { curl --proto '=https' -fsSL "https://github.com/$1"; }; \
    fetch "nextest-rs/nextest/releases/download/cargo-nextest-${NEXTEST_VERSION}/cargo-nextest-${NEXTEST_VERSION}-x86_64-unknown-linux-gnu.tar.gz" \
        | tar -xz -C /usr/local/bin --no-same-owner cargo-nextest; \
    fetch "EmbarkStudios/cargo-deny/releases/download/${DENY_VERSION}/cargo-deny-${DENY_VERSION}-x86_64-unknown-linux-musl.tar.gz" \
        | tar -xz -C /usr/local/bin --no-same-owner --strip-components=1 \
            "cargo-deny-${DENY_VERSION}-x86_64-unknown-linux-musl/cargo-deny"; \
    fetch "taiki-e/cargo-llvm-cov/releases/download/v${LLVM_COV_VERSION}/cargo-llvm-cov-x86_64-unknown-linux-gnu.tar.gz" \
        | tar -xz -C /usr/local/bin --no-same-owner cargo-llvm-cov; \
    fetch "protocolbuffers/protobuf/releases/download/v${PROTOC_VERSION}/protoc-${PROTOC_VERSION}-linux-x86_64.zip" >/tmp/protoc.zip; \
    unzip -q /tmp/protoc.zip 'bin/*' 'include/*' -d /usr/local; \
    rm /tmp/protoc.zip; \
    fetch "bufbuild/buf/releases/download/v${BUF_VERSION}/buf-Linux-x86_64" >/usr/local/bin/buf; \
    chmod -R a+rX /usr/local/bin /usr/local/include; \
    chmod 755 /usr/local/bin/buf /usr/local/bin/protoc

# For checks that mean nothing when run as root. Jobs start as root, because
# the actions that check a repository out write where only root may.
RUN useradd --create-home ci
