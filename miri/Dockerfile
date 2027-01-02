# The image with Rust and, on top of it, nightly Rust with Miri. It is an image
# of its own because nightly is as large as stable, and few jobs need it.
ARG BASE

FROM ${BASE}
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# Miri interprets a standard library that it builds from the sources. Found
# here, it is not built in every job.
ENV MIRI_SYSROOT=/opt/rust/miri

RUN rustup toolchain install nightly --profile minimal --component miri,rust-src; \
    cargo +nightly miri setup; \
    rm -rf "$CARGO_HOME/registry"; \
    mkdir "$CARGO_HOME/registry"; \
    chmod -R a+rwX "$RUSTUP_HOME" "$CARGO_HOME" "$MIRI_SYSROOT"
