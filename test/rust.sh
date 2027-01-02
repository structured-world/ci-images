#!/usr/bin/env bash
# Runs inside an image, without a network and as its ordinary account: a Rust
# project is formatted, linted, built for every target and tested with what the
# image has.
set -euo pipefail

export RUSTUP_TOOLCHAIN=stable
gnu="$(uname -m)-unknown-linux-gnu"
musl="$(uname -m)-unknown-linux-musl"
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
cargo nextest run --target "$musl"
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

# Cargo links with mold without being told to; a linker leaves its name in the
# binary.
cargo new --bin --vcs none linked
for target in "$gnu" "$musl"; do
    cargo build --manifest-path linked/Cargo.toml --target "$target" --target-dir linked/target
    "linked/target/$target/debug/linked"
    readelf --string-dump=.comment "linked/target/$target/debug/linked" | grep -i mold
done

# A static Rust binary with C code in it, compiled as the build scripts of
# crates do it.
echo 'int answer(void) { return 42; }' >answer.c
musl-gcc -c answer.c -o answer.o
ar rcs libanswer.a answer.o
cat >static.rs <<'RUST'
#[link(name = "answer", kind = "static")]
unsafe extern "C" {
    safe fn answer() -> i32;
}

fn main() {
    assert_eq!(answer(), 42);
}
RUST
rustc --edition 2024 --target "$musl" -L . static.rs
./static
[[ "$(file static)" == *static* && "$(file static)" != *"dynamically linked"* ]]

clang main.c -o main-clang
./main-clang
cat >main.go <<'GO'
package main

func main() {}
GO
go run main.go

# The first tools read a project or its lock file, the others a WebAssembly
# module.
cargo hack check --each-feature
cargo hakari --version
cargo cyclonedx --format json
[[ -s sample.cdx.json ]]
cargo about init
[[ -s about.toml ]]
cargo audit --version
echo '(module (func (export "answer") (result i32) i32.const 42))' >module.wat
wasm-tools parse module.wat -o module.wasm
wasm-opt -O module.wasm -o optimised.wasm
wasm-tools validate optimised.wasm

# The compiler cache is off until a project turns it on; then a repeated build
# comes from it. It does not cache incremental builds.
[[ -z "${RUSTC_WRAPPER:-}" ]]
export SCCACHE_DIR="$work/sccache"
for _ in first repeated; do
    cargo clean
    RUSTC_WRAPPER=sccache CARGO_INCREMENTAL=0 cargo build
done
sccache --show-stats --stats-format json | jq -e '.stats.cache_hits.counts.Rust >= 1'
sccache --stop-server

for tool in cmake g++ git jq make pkgconf rsync unzip xz zstd; do
    command -v "$tool" >/dev/null || { echo "missing: $tool" >&2; exit 1; }
done
echo "rust checks passed: $(rustc --version)"
