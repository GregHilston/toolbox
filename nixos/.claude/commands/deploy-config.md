---
description: Deploy a host configuration after testing
allowed-tools: Bash(just:*), Bash(git status:*)
argument-hint: [hostname]
---

## Pre-Deployment Check
!`git status --short`

## Available Hosts
!`just list-hosts`

## Target Host
$1

## Task
Deploy the configuration to **$1**:

1. Verify $1 appears in the hosts list above and equals `hostname -s`. `just deploy` only
   deploys the machine it runs on: if $1 is another host, stop and say to run it there.
2. Check the git status above — warn if uncommitted changes exist.
3. Deploy with `just deploy` (it detects Darwin or NixOS from the flake).
4. Monitor the deployment and report status.
5. If it fails, suggest the rollback for that platform:
   - **Darwin**: `sudo darwin-rebuild --rollback` — or, since nix-darwin keeps
     generations, `just list-generations` then activate an earlier one.
   - **NixOS**: `sudo nixos-rebuild --rollback switch`

Only deploy the host that was asked for. Never deploy a different host to "check"
something — a deploy has real consequences.
