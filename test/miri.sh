#!/usr/bin/env bash
# Runs inside the image with Miri, without a network and as its ordinary
# account: a sound test passes under Miri, undefined behaviour is reported, and
# stable is still the toolchain that a job gets.
set -euo pipefail

work=$(mktemp -d)
cd "$work"

[[ "$(id -u)" != 0 ]]
[[ "$(rustc --version)" != *nightly* ]]

cargo new --lib --vcs none sample
cd sample
cat >src/lib.rs <<'RUST'
#[cfg(test)]
mod tests {
    #[test]
    fn sound() {
        let values = vec![1, 2, 3];
        assert_eq!(unsafe { *values.as_ptr().add(2) }, 3);
    }

    #[test]
    fn unsound() {
        let values = vec![1, 2, 3];
        let end = unsafe { values.as_ptr().add(3) };
        assert!(unsafe { end.read() } != i32::MIN);
    }
}
RUST

cargo +nightly miri test -- --exact tests::sound
if cargo +nightly miri test -- --exact tests::unsound 2>report; then
    echo 'Miri missed a read past the end' >&2
    exit 1
fi
cat report
grep -q 'Undefined Behavior' report
echo "miri checks passed: $(cargo +nightly miri --version)"
