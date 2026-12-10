#!/usr/bin/env bash
# What dungeon's Hermes bots watch for Greg: Craigslist terms, web searches and
# event preferences. List, add, remove.
#
# The store lives in the hermes container's digest state, so this runs
# `digest watch` there: directly on dungeon, over ssh anywhere else.
# The market bot's Telegram tool calls the same command.
set -euo pipefail
IFS=$'\n\t'

usage() {
  echo "usage: interests.sh list [--kind K] [--json]" >&2
  echo "       interests.sh add [--kind K] [--title T --query Q --sources a,b --sites a,b --cadence daily|weekly ...] <term>" >&2
  echo "       interests.sh remove [--kind K] <id|term>" >&2
  exit 2
}
action=${1:-}
case "$action" in list|add|remove) shift ;; *) usage ;; esac

opts=(); words=(); kind=craigslist; by=${INTERESTS_BY:-cli}; has_by=0
while [ $# -gt 0 ]; do
  case "$1" in
    --json|--comments) opts+=("$1"); shift ;;
    --*)
      [ $# -ge 2 ] || usage
      case "$1" in --kind) kind=$2 ;; --by) has_by=1 ;; esac
      opts+=("$1" "$2"); shift 2 ;;
    *) words+=("$1"); shift ;;
  esac
done
# Only a Craigslist term has no other fields to stand on.
if [ "$action" != list ] && [ ${#words[@]} -eq 0 ] && { [ "$action" = remove ] || [ "$kind" = craigslist ]; }; then
  usage
fi
args=("$action" ${opts[@]+"${opts[@]}"})
[ "$has_by" = 1 ] || args+=(--by "$by")
# IFS is newline and tab here; a term's words are joined with spaces.
[ ${#words[@]} -eq 0 ] || args+=(-- "$(IFS=' '; echo "${words[*]}")")

cmd=(docker exec hermes bash -c 'source /opt/data/scripts/digest-env.sh && digest watch "$@"' - "${args[@]}")
if docker inspect hermes >/dev/null 2>&1; then
  exec "${cmd[@]}"
fi
# A non-interactive ssh shell has no OrbStack on PATH.
exec ssh dungeon "PATH=\$HOME/.orbstack/bin:/usr/local/bin:\$PATH $(printf '%q ' "${cmd[@]}")"
