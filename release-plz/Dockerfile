# Our fork of release-plz as one static binary: it runs on any linux/amd64
# host, whatever C library that has. Git and Cargo stay the host's.
FROM clux/muslrust:stable AS build
# OpenSSL is built from source, and its configuration is a Perl program.
RUN apt-get update && apt-get install -y --no-install-recommends perl make
ARG REVISION
WORKDIR /source
RUN git init --quiet . \
    && git fetch --quiet --depth 1 https://github.com/structured-world/release-plz "$REVISION" \
    && git checkout --quiet FETCH_HEAD \
    && test "$(git rev-parse HEAD)" = "$REVISION"
RUN cargo build --release --locked --target x86_64-unknown-linux-musl \
        --package release-plz --no-default-features --features all-static \
        --config 'profile.release.strip=true' \
    && mv target/x86_64-unknown-linux-musl/release/release-plz /release-plz

# The binary is the only layer: install.sh downloads that layer by its digest.
FROM scratch
COPY --from=build /release-plz /usr/local/bin/release-plz
ENTRYPOINT ["/usr/local/bin/release-plz"]
