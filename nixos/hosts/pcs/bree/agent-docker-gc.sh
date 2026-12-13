#!/usr/bin/env bash
# Removes agent-* compose stacks that stopped over 3 days ago.
docker=${DOCKER:-docker}
cutoff=$(date -u -d '3 days ago' +%Y-%m-%dT%H:%M:%S)
label=com.docker.compose.project

projects=$($docker ps -a --filter status=exited --filter status=dead --filter "label=$label" \
  --format "{{.Label \"$label\"}}" | awk '/^agent-/' | sort -u)

for project in $projects; do
  by_project="label=$label=$project"
  # An exited init container belongs to a live stack.
  if [ -n "$($docker ps -q --filter status=running --filter status=paused --filter "$by_project")" ]; then
    continue
  fi
  for id in $($docker ps -aq --filter status=exited --filter status=dead --filter "$by_project"); do
    finished=$($docker inspect -f '{{.State.FinishedAt}}' "$id")
    if [[ $finished < $cutoff ]]; then
      $docker rm "$id" >/dev/null
    fi
  done
  # A stack with a container left keeps its volumes and networks.
  if [ -z "$($docker ps -aq --filter "$by_project")" ]; then
    $docker volume ls -q --filter "$by_project" | xargs -r "$docker" volume rm
    $docker network ls -q --filter "$by_project" | xargs -r "$docker" network rm
    echo "removed stack $project"
  fi
done
