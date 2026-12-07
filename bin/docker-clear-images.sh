#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# Force-remove all Docker images

docker images -a -q | xargs -r docker rmi -f
