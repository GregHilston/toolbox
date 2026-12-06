---
description: Test a host configuration without switching
allowed-tools: Bash(just:*), Bash(git diff:*), Bash(echo:*)
argument-hint: [hostname]
---

## Available Hosts
!`just list-hosts`

## Current Changes
!`git diff --stat HEAD || echo "No changes"`

## Task
Test the configuration for **$1** without deploying:

1. Verify $1 appears in the hosts list above and equals `hostname -s`. `just deploy` only
   handles the machine it runs on: if $1 is another host, stop and say to run it there.
2. Run `just deploy test` (it detects Darwin or NixOS from the flake).
3. Monitor for errors/warnings.
4. Report results and suggest fixes if the build fails.

Do NOT deploy — this is test-only.
