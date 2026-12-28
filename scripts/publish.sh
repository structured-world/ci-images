#!/usr/bin/env bash
# Publishes the checked `candidate` under every tag of its image.
#
#   TOKEN=<registry token> publish.sh <image as JSON>
set -euo pipefail

image="${1:?an image of the plan}"

docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin <<<"$TOKEN"
# The first tag goes last: the plan reads it to see that nothing is left to
# publish.
jq -r '.name as $name | .tags | reverse[] | "\($name):\(.)"' <<<"$image" | while read -r reference; do
    docker tag candidate "$reference"
    docker push "$reference"
done
