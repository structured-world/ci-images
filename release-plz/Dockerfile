# Our fork of release-plz as one binary. LIBC chooses the C library: musl is
# linked in, and the binary runs on any linux/amd64 host; gnu is the host's
# glibc. Everything else is linked in for both. Git and Cargo stay the host's.
ARG LIBC=musl

# OpenSSL is built from source, and its configuration is a Perl program.
FROM clux/muslrust:stable AS toolchain-musl
RUN apt-get update && apt-get install -y --no-install-recommends perl make

FROM fedora:latest AS toolchain-gnu
RUN dnf install -y --setopt=install_weak_deps=False gcc git-core make perl-core rustup \
    && rustup-init -y --profile minimal --default-toolchain stable
ENV PATH=/root/.cargo/bin:$PATH

FROM toolchain-${LIBC} AS build
ARG LIBC
ARG REVISION
WORKDIR /source
RUN git init --quiet . \
    && git fetch --quiet --depth 1 https://github.com/structured-world/release-plz "$REVISION" \
    && git checkout --quiet FETCH_HEAD \
    && test "$(git rev-parse HEAD)" = "$REVISION"
RUN cargo build --release --locked --target "x86_64-unknown-linux-$LIBC" \
        --package release-plz --no-default-features --features all-static \
        --config 'profile.release.strip=true' \
    && mv "target/x86_64-unknown-linux-$LIBC/release/release-plz" /release-plz

# The binary is the only layer: install.sh downloads that layer by its digest.
FROM scratch
COPY --from=build /release-plz /usr/local/bin/release-plz
ENTRYPOINT ["/usr/local/bin/release-plz"]
