#!/usr/bin/env bash
# Builds one image of the plan and tags it `candidate`.
#
#   build.sh <image as JSON> [<image to take the toolchain layer from>]
set -euo pipefail

image="${1:?an image of the plan}"
toolchain="${2:-}"
cd "$(dirname "$0")/.."

field() { jq -r "$1" <<<"$image"; }

mapfile -t options < <(field '.args | to_entries[] | "--build-arg", "\(.key)=\(.value)"')
# A machine may keep an older image under the same tag.
docker pull --quiet "$(field .args.BASE)"
if [[ -n "$toolchain" ]]; then
    docker image inspect "$toolchain" >/dev/null 2>&1 || docker pull --quiet "$toolchain"
    options+=(--build-arg "TOOLCHAIN=$toolchain")
fi
repository="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-structured-world/ci-images}"

# A provenance record would become one more entry beside the architectures.
docker build --tag candidate --provenance=false "${options[@]}" \
    --label "world.structured.ci-images.inputs=$(field .inputs)" \
    --label "world.structured.ci-images.toolchain=$(field .toolchain)" \
    --label "org.opencontainers.image.source=$repository" \
    --label "org.opencontainers.image.revision=${GITHUB_SHA:-$(git rev-parse HEAD)}" \
    --label "org.opencontainers.image.version=$(field '.tags[0]')" \
    --label "org.opencontainers.image.description=Stable Rust and its CI tools" \
    --label "org.opencontainers.image.licenses=Apache-2.0" .

[[ -n "$toolchain" ]] || exit 0
last_layer() { docker image inspect --format '{{json .RootFS.Layers}}' "$1" | jq -r 'last'; }
ours=$(last_layer candidate)
theirs=$(last_layer "$toolchain")
if [[ "$ours" != "$theirs" ]]; then
    echo "the toolchain layer is not shared: $ours, and $theirs in $toolchain" >&2
    exit 1
fi
echo "shared toolchain layer: $ours"
