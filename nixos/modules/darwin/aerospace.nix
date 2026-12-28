# Why: dot/aerospace/README.md, "Stale monitor after a swap".
{vars, ...}: {
  launchd.user.agents.aerospace-fix-stale-monitor = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/bash"
        "${../../../bin/aerospace-fix-stale-monitor.sh}"
      ];
      RunAtLoad = true;
      # macOS rewrites this when screens change.
      WatchPaths = ["/Library/Preferences/com.apple.windowserver.displays.plist"];
      # In case a swap leaves it untouched.
      StartInterval = 60;
      EnvironmentVariables.PATH = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/aerospace-fix-stale-monitor.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/aerospace-fix-stale-monitor.log";
    };
  };
}
