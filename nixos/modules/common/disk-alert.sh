#!/usr/bin/env bash
# One Pushover when / passes 90% used, one all clear when it drops back.
df=${DF:-df}
curl=${CURL:-curl}
flag=$STATE_DIRECTORY/alerted

used=$($df --output=pcent / | awk 'NR==2 {print $1+0}')

if [ "$used" -ge 90 ]; then
  [ -e "$flag" ] && exit 0
  message="$HOST: / is $used% full. nh clean all --keep 3; docker system prune"
else
  [ -e "$flag" ] || exit 0
  message="$HOST: / is back to $used% (all clear)"
fi

key() { sed -n "s/^$1=//p" "$SECRETS_FILE" 2>/dev/null | tr -d "'\"" | head -n 1; }
user=$(key PUSHOVER_USER_KEY)
token=$(key PUSHOVER_WORK_API_KEY)
if [ -z "$user" ] || [ -z "$token" ]; then
  echo "no Pushover keys in $SECRETS_FILE: run 'just secrets' in nixos/" >&2
  exit 1
fi

# Keys on stdin, never in argv.
printf 'form-string = "user=%s"\nform-string = "token=%s"\nform-string = "message=%s"\n' \
  "$user" "$token" "$message" |
  $curl -fsS --retry 3 -o /dev/null --config - https://api.pushover.net/1/messages.json

if [ -e "$flag" ]; then
  rm -f "$flag"
else
  touch "$flag"
fi
