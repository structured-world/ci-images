#!/usr/bin/env bash
# Checks a built image before it is published. The containers have no network:
# whatever the image lacks fails here instead of being downloaded.
#
#   check.sh <image> [<Playwright release>]
set -euo pipefail

image="${1:?the image to check}"
playwright="${2:-}"
root=$(cd "$(dirname "$0")/.." && pwd)

docker run --rm --network none --user ci -v "$root/test:/test:ro" "$image" bash /test/rust.sh
docker run --rm --network none --user ci -v "$root/release-plz/test.sh:/test.sh:ro" "$image" bash /test.sh

[[ -n "$playwright" ]] || exit 0
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
chmod 755 "$work"
cp "$root/test/browsers.mjs" "$work/"
PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm install --prefix "$work" --no-audit --no-fund \
    "playwright@$playwright"
docker run --rm --network none --user ci --shm-size=1g -v "$work:/browsers:ro" "$image" \
    node /browsers/browsers.mjs
