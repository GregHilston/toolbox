#!/usr/bin/env bash
# Kept for old callers: interests.sh with the kind left at craigslist.
exec "$(dirname "$(readlink -f "$0")")/interests.sh" "$@"
