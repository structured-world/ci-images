#!/usr/bin/env bash
# Installs release-plz from its published image, without Docker. Needs curl,
# tar, gzip and sha256sum.
#
#   install.sh [<revision>] [<directory>] [<libc>]
#
# The revision is `latest`, the default, or a full commit of the fork, or the
# digest of its image (sha256:...). The libc is `musl`, the default, for a
# static binary, or `gnu` for one that uses the glibc of the host.
set -euo pipefail

reference="${1:-latest}"
directory="${2:-/usr/local/bin}"
libc="${3:-musl}"
case "$libc" in
    musl) repository=structured-world/release-plz ;;
    gnu) repository=structured-world/release-plz-gnu ;;
    *) echo "the libc is musl or gnu, not $libc" >&2; exit 1 ;;
esac
if [[ ! "$reference" =~ ^(latest|[0-9a-f]{40}|sha256:[0-9a-f]{64})$ ]]; then
    echo "not latest, a full commit or an image digest: $reference" >&2
    exit 1
fi
if [[ "$(uname -sm)" != "Linux x86_64" ]]; then
    echo "there is a binary for Linux x86_64 only, not for $(uname -sm)" >&2
    exit 1
fi

registry="${RELEASE_PLZ_REGISTRY:-https://ghcr.io}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

headers=(-H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json')
if [[ "$registry" == https://ghcr.io ]]; then
    # The registry wants a token even for what is public; anyone gets one.
    answer=$(curl -fsS --retry 5 "$registry/token?scope=repository:$repository:pull")
    [[ "$answer" =~ \"token\":\ *\"([^\"]+)\" ]]
    headers+=(-H "Authorization: Bearer ${BASH_REMATCH[1]}")
fi
download() {
    curl -fsSL --retry 5 "${headers[@]}" "$registry/v2/$repository/$1" -o "$2"
}
digest_of() {
    local sum
    sum=$(sha256sum "$1")
    echo "sha256:${sum%% *}"
}
verify() {
    local actual
    actual=$(digest_of "$1")
    if [[ "$actual" != "$2" ]]; then
        echo "expected $2, downloaded $actual" >&2
        exit 1
    fi
}

download "manifests/$reference" "$work/manifest"
[[ "$reference" != sha256:* ]] || verify "$work/manifest" "$reference"

if [[ ! "$(<"$work/manifest")" =~ \"layers\".*\"(sha256:[0-9a-f]{64})\" ]]; then
    echo "the image has no layer" >&2
    exit 1
fi
layer="${BASH_REMATCH[1]}"
download "blobs/$layer" "$work/layer"
verify "$work/layer" "$layer"

tar -xzf "$work/layer" -C "$work" usr/local/bin/release-plz
install -D -m 755 "$work/usr/local/bin/release-plz" "$directory/release-plz"
echo "$("$directory/release-plz" --version) in $directory, image $(digest_of "$work/manifest")"
