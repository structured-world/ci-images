#!/usr/bin/env bash
# Runs inside an image, without a network and as its ordinary account: a Rust
# project is formatted, linted, built for every target and tested with what the
# image has.
set -euo pipefail

export RUSTUP_TOOLCHAIN=stable
work=$(mktemp -d)
cd "$work"

[[ "$(id -u)" != 0 ]]

cargo new --lib --vcs none sample
cd sample
cat >src/lib.rs <<'RUST'
#![no_std]

/// Adds two numbers.
///
/// ```
/// assert_eq!(sample::add(2, 2), 4);
/// ```
pub fn add(left: u64, right: u64) -> u64 {
    left + right
}

#[cfg(test)]
mod tests {
    #[test]
    fn adds() {
        assert_eq!(super::add(2, 2), 4);
    }
}
RUST

cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo nextest run
cargo test --doc
cargo check --target thumbv7em-none-eabihf
cargo check --target wasm32-unknown-unknown
cargo llvm-cov nextest --summary-only
cargo deny --version
cargo chef prepare --recipe-path recipe.json
[[ -s recipe.json ]]

# The well-known types come with protoc and need no path of their own.
cat >sample.proto <<'PROTO'
syntax = "proto3";
package sample.v1;
import "google/protobuf/timestamp.proto";
message Sample {
  google.protobuf.Timestamp at = 1;
}
PROTO
protoc --descriptor_set_out=sample.bin sample.proto
[[ -s sample.bin ]]
buf --version

echo 'int main(void) { return 0; }' >main.c
cc -fuse-ld=mold main.c -o main
./main

for tool in cmake g++ git jq make pkgconf rsync unzip xz zstd; do
    command -v "$tool" >/dev/null || { echo "missing: $tool" >&2; exit 1; }
done
echo "rust checks passed: $(rustc --version)"
