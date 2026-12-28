#!/usr/bin/env bash
# Pushes the checked `candidate` under a tag of its architecture, from which
# publish.sh takes it.
#
#   TOKEN=<registry token> hand-over.sh <image as JSON> <architecture>
set -euo pipefail

image="${1:?an image of the plan}"
architecture="${2:?amd64 or arm64}"

docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin <<<"$TOKEN"
reference="$(jq -r '"\(.name):\(.tags[0])"' <<<"$image")-$architecture"
docker tag candidate "$reference"
docker push "$reference"
