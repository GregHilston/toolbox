#!/usr/bin/env bash
df=${DF:-df}
curl=${CURL:-curl}
state=$STATE_DIRECTORY/alerted

raw=$($df --output=pcent / | awk 'NR==2 {print $1}')
used=${raw%\%}
case $used in
  '' | *[!0-9]*)
    echo "df gave no percentage for /: '$raw'" >&2
    exit 1
    ;;
esac

# Made while healthy; a full disk can't.
[ -s "$state" ] || printf 0 >"$state"
alerted=$(cat "$state")

if [ "$used" -ge 85 ]; then
  [ "$alerted" = 1 ] && exit 0
  next=1
  message="$HOST: / is $used% full. /tmp/agent (sudo systemctl start scratch-sweep), agent worktrees, ~/.local/share/Steam, nh clean all --keep 3"
else
  [ "$alerted" = 1 ] || exit 0
  next=0
  message="$HOST: / is back to $used% (all clear)"
fi

no_keys() {
  echo "no Pushover keys in $SECRETS_FILE: run 'just secrets' in ~/Git/toolbox/nixos" >&2
  exit 1
}
[ -r "$SECRETS_FILE" ] || no_keys
key() { sed -n "s/^$1=//p" "$SECRETS_FILE" | tr -d "'\"" | head -n 1; }
user=$(key PUSHOVER_USER_KEY)
token=$(key PUSHOVER_WORK_API_KEY)
if [ -z "$user" ] || [ -z "$token" ]; then no_keys; fi

# Keys on stdin, never in argv.
printf 'form-string = "user=%s"\nform-string = "token=%s"\nform-string = "message=%s"\n' \
  "$user" "$token" "$message" |
  $curl -q -fsS --max-time 20 --retry 3 -o /dev/null --config - https://api.pushover.net/1/messages.json

# In place: no new block or inode.
printf %s "$next" 1<>"$state"
