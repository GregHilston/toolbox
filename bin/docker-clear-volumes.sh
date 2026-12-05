#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# Remove all Docker volumes

docker volume ls -q | xargs -r docker volume rm
