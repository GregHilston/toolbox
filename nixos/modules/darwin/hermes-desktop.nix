# Hermes Desktop as a client of dungeon.
# Schema: Desktop's electron/connection-registry.ts.
#
# The app is installed once from the official notarized DMG into /Applications
# and then updates itself. Not nix-built: upstream's flake `desktop` output does
# not build on aarch64-darwin (its pnpm-deps hash is Linux-only), and a pinned
# DMG would need hand bumps. Delete "Hermes Agent.app" to reinstall at deploy.
{
  lib,
  config,
  pkgs,
  vars,
  ...
}: let
  cfg = config.services.hermesDesktop;
  user = lib.escapeShellArg vars.user.name;
  home = "/Users/${vars.user.name}";

  install = pkgs.writeShellScript "hermes-desktop-install" ''
    set -euo pipefail
    app="/Applications/Hermes Agent.app"
    [ -e "$app" ] && exit 0

    tmp=$(/usr/bin/mktemp -d)
    mnt="$tmp/mnt"
    trap '/usr/bin/hdiutil detach "$mnt" -quiet 2>/dev/null || true; /bin/rm -rf "$tmp"' EXIT
    /usr/bin/curl -fsSL --connect-timeout 10 --max-time 900 -o "$tmp/h.dmg" https://hermesagent.com/download/mac
    /usr/bin/hdiutil attach -readonly -nobrowse -noverify -mountpoint "$mnt" "$tmp/h.dmg" >/dev/null
    src="$mnt/Hermes Agent.app"
    /usr/bin/codesign --verify --deep --strict \
      -R='anchor apple generic and certificate leaf[subject.OU] = "763K57MW7Z"' "$src"
    /usr/sbin/spctl -a -t exec "$src"
    # Copy aside, then rename: a failed run must not leave an app that blocks retries.
    /usr/bin/ditto "$src" "$tmp/Hermes Agent.app"
    /usr/sbin/chown -R ${user}:admin "$tmp/Hermes Agent.app" # the in-app updater needs write access
    /bin/mv "$tmp/Hermes Agent.app" "$app"
    echo "✓ Hermes Desktop installed"
  '';

  # The cask's 0.23 app is superseded; brew refuses to run as root.
  uninstallCask = pkgs.writeShellScript "hermes-desktop-uninstall-cask" ''
    brew=${config.homebrew.prefix}/bin/brew
    [ -x "$brew" ] || exit 0
    "$brew" list --cask hermes-desktop >/dev/null 2>&1 || exit 0
    "$brew" uninstall --cask hermes-desktop
  '';

  url = "https://hermes.grehg2.xyz";
  id = "dungeon";

  # Inserts once; later UI choices win.
  register = pkgs.writeShellScript "hermes-desktop-register" ''
    set -euo pipefail
    umask 077
    export PATH="${pkgs.jq}/bin:/usr/bin:/bin"
    dir="${home}/Library/Application Support/Hermes"
    reg="$dir/connections.json"
    # 1.0's live store; the Application Support file is read once as an import.
    gw="${home}/.hermes/gateway-connections.json"
    add='
      def key: ascii_downcase | sub("/+$"; "");
      (.connections // []) as $c
      | ($c | map(select((.kind == "remote" or .kind == "cloud") and ((.url // "") | key) == ($url | key))) | first) as $hit
      | if $hit then .
        elif ($c | any(.id == $id)) then error("id \($id) belongs to another gateway")
        else .connections = $c + [{id: $id, kind: "remote", label: $id, url: $url, authMode: "oauth"}]
          | .primary = $id
          | .launchMode = "primary"
        end'

    if [ -e "$gw" ]; then
      if jq --arg url ${url} --arg id ${id} "$add" "$gw" > "$gw.tmp" 2>/dev/null; then
        if [ "$(jq -cS . "$gw.tmp")" = "$(jq -cS . "$gw")" ]; then
          rm -f "$gw.tmp"
        else
          # The app rebases on a higher revision.
          jq '.revision = ((.revision // 0) + 1)' "$gw.tmp" > "$gw.tmp2" && mv -f "$gw.tmp2" "$gw" && rm -f "$gw.tmp"
          echo "✓ Hermes Desktop: dungeon added to gateway-connections.json"
        fi
      else
        rm -f "$gw.tmp"
        echo "hermes-desktop: could not merge $gw; left untouched" >&2
      fi
    fi

    # No app data yet: the app's first launch owns it.
    [ -d "$dir" ] || exit 0

    if [ ! -e "$reg" ]; then
      # A v1 file is imported only into a missing registry.
      if [ -e "$dir/connection.json" ]; then
        echo "hermes-desktop: open Hermes once to migrate connection.json, then re-run" >&2
        exit 0
      fi
      printf '%s' '{"version":2,"primary":"local","launchMode":"primary","lastUsed":"local","connections":[{"id":"local","kind":"local","label":"This device"}]}' > "$reg"
    fi

    if ! jq --arg url ${url} --arg id ${id} "$add" "$reg" > "$reg.tmp"; then
      rm -f "$reg.tmp"
      echo "hermes-desktop: could not merge $reg; left untouched" >&2
      exit 0
    fi

    # The app's own formatting differs from jq's.
    if [ "$(jq -cS . "$reg.tmp")" = "$(jq -cS . "$reg")" ]; then
      rm -f "$reg.tmp"
    else
      mv -f "$reg.tmp" "$reg"
      echo "✓ Hermes Desktop: dungeon added as the primary gateway"
    fi

    # Launch reads this; follow the registry's primary.
    if [ ! -e "$dir/connection.json" ] && jq -e --arg id ${id} '.primary == $id' "$reg" >/dev/null; then
      jq -n --arg url "${url}" '{mode: "remote", remote: {url: $url, authMode: "oauth"}, profiles: {}}' \
        > "$dir/connection.json"
      echo "✓ Hermes Desktop: launches against dungeon"
    fi

    # A second poller steals dungeon's Telegram updates.
    if [ -e "${home}/Library/LaunchAgents/ai.hermes.gateway.plist" ] ||
       grep -qsE '^(TELEGRAM_BOT_TOKEN|SLACK_(BOT|APP)_TOKEN|EMAIL_PASSWORD)=.' \
         "${home}/.hermes/.env" "${home}"/.hermes/profiles/*/.env; then
      echo "WARNING: a local Hermes gateway or chat token is still on this Mac." >&2
      echo "  See 'Hermes Desktop' in nixos/docs/darwin-post-deploy.md." >&2
    fi
  '';
in {
  options.services.hermesDesktop.enable =
    lib.mkEnableOption "Hermes Desktop, pointed at dungeon's Hermes";

  config = lib.mkIf cfg.enable {
    # Never fatal to `just deploy`.
    system.activationScripts.postActivation.text = lib.mkAfter ''
      /usr/bin/sudo --user=${user} -- ${uninstallCask} || true
      ${install} || echo "hermes-desktop: install failed; re-run deploy" >&2
      /usr/bin/sudo --user=${user} -- ${register} || true
    '';
  };
}
