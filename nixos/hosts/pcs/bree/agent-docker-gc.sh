#!/usr/bin/env bash
# Removes agent-* compose stacks whose containers all stopped over 3 days ago.
docker=${DOCKER:-docker}
cutoff=$(date -u -d '3 days ago' +%Y-%m-%dT%H:%M:%S)
label=com.docker.compose.project

$docker ps -a --filter status=exited --filter status=dead --filter "label=$label" \
  --format "{{.ID}} {{.Label \"$label\"}}" | while read -r id project; do
  case $project in agent-*) ;; *) continue ;; esac
  finished=$($docker inspect -f '{{.State.FinishedAt}}' "$id")
  [[ $finished < $cutoff ]] && echo "$id $project"
done | while read -r id project; do
  $docker rm "$id" >/dev/null
  echo "$project"
done | sort -u | while read -r project; do
  # A stack with a container left keeps its volumes and networks.
  [ -n "$($docker ps -aq --filter "label=$label=$project")" ] && continue
  $docker volume ls -q --filter "label=$label=$project" | xargs -r "$docker" volume rm
  $docker network ls -q --filter "label=$label=$project" | xargs -r "$docker" network rm
  echo "removed stack $project"
done
