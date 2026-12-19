# Setup, isolation and token rotation: nixos/CLAUDE.md, "GitHub Actions runners".
# Upstream module asserts nix.enable; Determinate disables it.
{
  lib,
  pkgs,
  ...
}: let
  repo = "GregHilston/grehg-and-jesse-make-a-game";
  user = "_github-runner";
  root = "/var/lib/github-runner";
  # Root-only, not in git.
  tokenFile = "/etc/github-runner-token";
  runner = pkgs.github-runner;
  jobPath =
    lib.makeBinPath (with pkgs; [
      bash
      coreutils
      curl
      diffutils
      file
      findutils
      gawk
      gh
      git
      gnugrep
      gnused
      gnutar
      gzip
      just
      python3
      unzip
      zip
    ])
    # Determinate's nix, for the template build.
    + ":/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin";
in {
  users.users.${user} = {
    uid = 533;
    gid = 533;
    home = root;
    createHome = false;
    shell = "/usr/bin/false";
    isHidden = true;
    description = "GitHub Actions runner";
  };
  users.groups.${user}.gid = 533;
  users.knownUsers = [user];
  users.knownGroups = [user];

  # Root keeps the token; jobs run as ${user}.
  launchd.daemons.github-runner = {
    path = [pkgs.coreutils pkgs.curl pkgs.findutils pkgs.jq];
    script = ''
      set -euo pipefail
      if [[ ! -s ${tokenFile} ]]; then
        echo "$(date -u +%FT%TZ) no ${tokenFile}"
        exit 1
      fi
      # Ephemeral: one job, then a clean slate.
      /usr/bin/pkill -9 -u ${user} || true
      mkdir -p ${root}
      find ${root} -mindepth 1 -delete
      install -d -o ${user} -g ${user} -m 700 ${root} ${root}/work
      reg=$(curl -fsS -X POST -H @- \
        -H 'Accept: application/vnd.github+json' \
        https://api.github.com/repos/${repo}/actions/runners/registration-token \
        <<<"Authorization: Bearer $(<${tokenFile})" | jq -r .token)
      cd ${root}
      run() { /usr/bin/sudo -u ${user} /usr/bin/env -i HOME=${root} RUNNER_ROOT=${root} PATH=${jobPath} "$@"; }
      run ${runner}/bin/config.sh --unattended --disableupdate --ephemeral --replace \
        --name moria --labels moria --work ${root}/work \
        --url https://github.com/${repo} --token "$reg"
      run ${runner}/bin/Runner.Listener run --startuptype service
    '';
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 60;
      StandardOutPath = "/var/log/github-runner.log";
      StandardErrorPath = "/var/log/github-runner.log";
    };
  };
}
