#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# Force-remove all Docker containers

docker ps -a -q | xargs -r docker rm -f
