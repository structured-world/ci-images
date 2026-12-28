#!/usr/bin/env bash
# Publishes what hand-over.sh pushed for each architecture under every tag of
# the image, so that a host gets the one of its own.
#
#   TOKEN=<registry token> publish.sh <image as JSON>
set -euo pipefail

image="${1:?an image of the plan}"

docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin <<<"$TOKEN"
built=$(jq -r '"\(.name):\(.tags[0])"' <<<"$image")
# The first tag goes last: the plan reads it to see that nothing is left to
# publish.
jq -r '.name as $name | .tags | reverse[] | "\($name):\(.)"' <<<"$image" | while read -r reference; do
    docker buildx imagetools create --tag "$reference" "$built-amd64" "$built-arm64"
done
