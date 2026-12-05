# NixOS

## Dev Container for Config Validation

A Docker-based dev container is available for testing NixOS configurations without affecting your host system. This is useful for:
- Validating config changes before deploying to real machines
- Developing on macOS/Windows without a NixOS host
- CI/CD pipelines that need to validate configs
- Allowing Claude Code to run validation checks autonomously

### What It Can Do
- `nix flake check` - Validate flake syntax and evaluate all outputs
- `nix build .#nixosConfigurations.<host>.config.system.build.toplevel --dry-run` - Build full system closure
- `nix eval` - Evaluate specific configuration values
- Catch module import errors, type mismatches, missing dependencies

### What It Cannot Do
- `nixos-rebuild switch` (needs real NixOS system)
- Test actual service startup (systemd)
- Test hardware-specific behavior

### Usage

**VS Code:**
1. Open the `nixos/` folder in VS Code
2. Click "Reopen in Container" when prompted (or Cmd+Shift+P → "Dev Containers: Reopen in Container")
3. Run `just validate` to check all configs

**CLI (Docker directly):**
```bash
# Build the image (one-time)
cd nixos/.devcontainer && docker build -t nixos-devcontainer .

# Run validation
docker run --rm -v /path/to/nixos:/workspaces/nixos nixos-devcontainer just validate

# Or run specific commands
docker run --rm -v /path/to/nixos:/workspaces/nixos nixos-devcontainer nix flake check
```

See [.devcontainer/README.md](.devcontainer/README.md) for more details.

### Git Hooks

Git hooks are managed declaratively via [git-hooks.nix](https://github.com/cachix/git-hooks.nix)
(see [flake-modules/dev.nix](flake-modules/dev.nix)). Install them with `just hooks` from
the repo root, which roots them so a `nix store gc` cannot break them:

- **pre-commit**: Runs `treefmt` (alejandra + statix + deadnix) on staged `.nix` files
- **pre-push**: Runs `nix flake check`

To skip (not recommended):
```bash
git commit --no-verify
git push --no-verify
```

## Pre Configured Shell

A reproducible dev shell with all required tooling (treefmt, just, nh, ...) is defined as the
flake's default dev shell in [flake-modules/dev.nix](flake-modules/dev.nix). From `nixos/`, run
`$ nix develop` (or let direnv do it) to get everything set up — useful on a freshly installed
machine. Entering the shell also installs the git hooks above.

## Claude Code Best Practices

This project follows [Boris's recommended patterns](https://www.reddit.com/r/ClaudeAI/comments/1q2c0ne/claude_code_creator_boris_shares_his_setup_with/) for Claude Code usage:

1. **Minimal CLAUDE.md** - Contains only common mistakes and essential info, not encyclopedic documentation
2. **Slash commands for workflows** - Use `/test-config`, `/deploy-config`, `/verify`, `/commit` for repeated tasks
3. **Pre-approved bash commands** - Common NixOS commands (nix, just, git) pre-approved in [.claude/settings.json](.claude/settings.json)
4. **Auto-formatting hook** - Nix files automatically formatted after editing via PostToolUse hook
5. **Verification before deployment** - Always run `/verify <host>` before committing changes

See [CLAUDE.md](CLAUDE.md) for the assistant guide optimized for Claude Code.

## Modern Shell Tools

Our configuration includes modern CLI tools for better productivity:

### Starship Prompt
A fast, customizable shell prompt showing git status, nix-shell context, and directory info.
- Automatically shows git branch and status
- Indicates when in a nix-shell
- Clean, minimal design

### Zoxide
Smart directory jumping that learns your habits. **Use `z` instead of `cd`!**

```bash
z projects        # Jump to any directory matching "projects"
z nix            # Jump to your most-used directory with "nix" in the path
zi               # Interactive fuzzy selection with fzf

# Still works if you really need it
builtin cd /path  # Traditional cd
```

**Why use `z`?**
- **Learns your habits**: Tracks which directories you visit most
- **Frecency algorithm**: Combines frequency + recency
- **Partial matches**: Type less, get there faster
- **No full paths needed**: `z proj` might jump to `~/work/myproject`

### fzf
Interactive fuzzy finder for files, history, and directories.
- **Ctrl+R**: Search command history
- **Ctrl+T**: Search and insert files/directories
- **Alt+C**: cd into directory

### Eza
Modern `ls` replacement with colors, icons, and git integration.
```bash
ls      # List files with icons and colors
ll      # Long listing format
la      # Show all files including hidden
lt      # Tree view
lla     # Long listing with all files
```

### Git Aliases
Useful git shortcuts:
```bash
git st        # status
git co        # checkout
git br        # branch
git lg        # pretty graph log
git cleanup   # remove merged branches
```

### Tmux
Enhanced terminal multiplexer with vim-aware navigation.

**Basic Usage:**
```bash
tmux          # Start new session
tmux ls       # List sessions
tmux attach   # Attach to last session
```

**Key Bindings:** (Prefix is `Ctrl+b` by default)
- **Prefix + |**: Split pane vertically
- **Prefix + -**: Split pane horizontally
- **Prefix + r**: Reload tmux config
- **Ctrl+h/j/k/l**: Navigate between panes (works with vim!)
- **Shift+Arrow**: Resize current pane

**Features:**
- Vi mode in copy mode (Prefix + [ to enter)
- Mouse support (scroll, select panes, resize)
- 10,000 line scrollback history
- True color support (256+ colors)
- Seamless vim/tmux navigation

**Note about VS Code:** VS Code's command suggestions UI (the autocomplete with star/favorite button) **does not work inside tmux**. This is a VS Code GUI feature that requires direct terminal control. When tmux runs, VS Code can't overlay its suggestion UI on tmux panes.

**Recommendation:** Use VS Code's integrated terminal (without tmux) for interactive work to get all autocomplete features. Use tmux only when you need:
- Persistent sessions that survive SSH disconnects
- Shared terminal sessions
- Long-running background processes

## Per-Project Development Environments

We use `direnv` + Nix flakes for automatic, isolated development environments.

### How It Works

When you enter a project directory with a `flake.nix` and `.envrc`, direnv automatically loads the project's tools (Python, Node.js, Go, etc.). When you leave, it unloads them.

### Setup a New Project

> **Prefer to copy a working example?** See [`examples/`](examples/) for complete,
> runnable versions of the snippets below — [`python-devshell/`](examples/python-devshell/)
> and [`typescript-devshell/`](examples/typescript-devshell/). Each is a directory you can
> copy, `direnv allow`, and run immediately.

#### Python Project
```bash
# Create project
mkdir my-python-project && cd my-python-project

# Create flake.nix
cat > flake.nix << 'EOF'
{
  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  outputs = { nixpkgs, ... }: {
    devShells.aarch64-linux.default = nixpkgs.legacyPackages.aarch64-linux.mkShell {
      packages = with nixpkgs.legacyPackages.aarch64-linux; [
        python312
        python312Packages.pip
      ];
    };
  };
}
EOF

# Enable direnv
echo "use flake" > .envrc
direnv allow

# Python is now available!
python --version
```

#### TypeScript/JavaScript Project
```bash
mkdir my-ts-project && cd my-ts-project

# Create flake.nix
cat > flake.nix << 'EOF'
{
  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  outputs = { nixpkgs, ... }: {
    devShells.aarch64-linux.default = nixpkgs.legacyPackages.aarch64-linux.mkShell {
      packages = with nixpkgs.legacyPackages.aarch64-linux; [
        nodejs_22
        yarn
      ];
    };
  };
}
EOF

echo "use flake" > .envrc
direnv allow

# Node.js is now available!
node --version
```

**Note:** Change `aarch64-linux` to `x86_64-linux` if not on ARM.

**Benefits:**
- No global package installation
- Each project has isolated dependencies
- Auto-loads when you `cd` into the project
- Works with VS Code (install `mkhl.direnv` extension)

## Useful Commands

I use [just](https://github.com/casey/just), a tool similar to Make, to help make commands more easily runnable. To install it, see [this documentation](https://github.com/casey/just?tab=readme-ov-file#packages). This is all powered by our `justfile`.

## How To Build/Deploy

Test-build first, then switch (see `nixos/CLAUDE.md` for the full workflow):

- **NixOS hosts:** `just ft <host>` (test) then `just fr <host>` (switch)
- **Darwin hosts:** `just dt <host>` (test) then `just dr <host>` (switch)

Run `just list-hosts` for the machine names. They are defined in
`flake-modules/hosts.nix` and mirror the directory layout under `hosts/<type>/<host>/`.

## NixOS in WSL (Windows Subsystem for Linux)

### Initial Setup (Foundation)

If you need to install NixOS WSL from scratch:

1. **Download NixOS WSL** (in PowerShell):
   ```powershell
   Invoke-WebRequest -Uri https://github.com/nix-community/NixOS-WSL/releases/download/2405.5.4/nixos-wsl.tar.gz -OutFile nixos-wsl.tar.gz
   ```

2. **Import into WSL**:
   ```powershell
   wsl --import NixOS $env:USERPROFILE\NixOS nixos-wsl.tar.gz
   wsl --set-default NixOS
   ```

3. **Start WSL and deploy configuration**:
   ```powershell
   wsl -d NixOS
   ```

   Once inside (you'll be the `nixos` user):
   ```bash
   # Install git temporarily (not in base install)
   nix-shell -p git

   # Clone your config
   git clone https://github.com/GregHilston/toolbox ~/Git/toolbox
   cd ~/Git/toolbox/nixos

   # Deploy the foundation configuration
   # This will create your ghilston user and set everything up
   sudo nixos-rebuild switch --flake .#foundation

   # Exit both nix-shell and WSL
   exit
   exit
   ```

4. **Restart WSL** (in PowerShell):
   ```powershell
   wsl --shutdown
   wsl
   ```

   You should now be logged in as `ghilston` user with your full configuration!

### VS Code Remote-WSL Setup

**Option 1: Remote-WSL Extension (Recommended)**
- Install the [Remote-WSL](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-wsl) extension in VS Code on Windows
- Click the remote indicator in bottom-left corner → "Connect to WSL"
- VS Code automatically connects using native WSL integration
- **No SSH needed** - Microsoft's native approach

**Option 2: Remote-SSH Extension**
- Would require SSH service configuration (not currently enabled on foundation)
- Less common for WSL, but possible if needed

### Troubleshooting

#### Common Issues

**Error: `Catastrophic failure Error code: Wsl/Service/E_UNEXPECTED`**

This indicates WSL service corruption, not a NixOS config issue. Fix:

```powershell
# In PowerShell as Administrator
wsl --update
wsl --shutdown
# Wait 15 seconds, then: wsl
```

**Error: `wpa_supplicant.service failed (Result: exit-code)`**

WSL tried to start WiFi management, which doesn't exist in WSL. Already disabled in foundation config via `networking.wireless.enable = lib.mkForce false;`.

#### Nuclear Option (Complete Reinstall)

If your WSL instance is broken and you need to start completely fresh:

**⚠️ WARNING: This will delete ALL data in your WSL instance!**

1. **Backup important data** (in PowerShell):
   ```powershell
   # Check what's in your home directory first
   ls \\wsl$\NixOS\home\ghilston\

   # Copy anything important to Windows
   Copy-Item -Recurse \\wsl$\NixOS\home\ghilston\important-folder C:\Backup\
   ```

2. **Unregister the broken WSL instance**:
   ```powershell
   # Check current WSL distributions
   wsl --list --verbose

   # Unregister NixOS (this deletes everything!)
   wsl --unregister NixOS
   ```

3. **Follow the Initial Setup steps above** to reinstall from scratch

## NixOS in a VM

### VM Filesystem Sharing

This project uses bidirectional filesystem sharing between macOS host and NixOS VMs for development.

#### macOS Host → NixOS VM (Access Mac files from VM)

**Method:** virtiofs (VMware shared folders)
**Mount Point:** `/host` in NixOS VM
**Source:** macOS home directory

VMware Fusion automatically shares the macOS filesystem with the VM using virtiofs. NixOS mounts it at `/host`.

**Access macOS files from the VM:**
```bash
# View macOS Downloads
ls /host/ghilston/Downloads

# Edit a file on macOS
nvim /host/ghilston/Documents/myfile.txt

# Work on macOS projects from the VM
cd /host/ghilston/Projects/myproject
```

**Features:**
- Full read-write access with `umask=22` (new files readable by group/others, writable by owner)
- High performance (kernel-level filesystem)
- Changes visible immediately on both macOS and VM
- Configured by the `fileSystems."/host"` block in [hosts/vms/mines/default.nix](hosts/vms/mines/default.nix)

#### NixOS VM → macOS Host (Access VM files from Mac)

**Method:** NFS (Network File System)
**Mount Point:** `/System/Volumes/Data/vm/mines` on macOS (symlinked to `~/mines` for convenience)
**Source:** `/home/ghilston` in NixOS VM

**Setup:**

1. Ensure NFS server is configured in NixOS VM (already configured by the `services.nfs.server` block in [hosts/vms/mines/default.nix](hosts/vms/mines/default.nix)):
   ```nix
   services.nfs.server = {
     enable = true;
     exports = ''
       /home/ghilston *(rw,sync,no_subtree_check,all_squash,anonuid=1000,anongid=1000,insecure)
     '';
   };
   ```
   Note: The `insecure` option is required for macOS NFS clients.

2. Deploy the NixOS configuration:
   ```bash
   just fr mines
   ```

3. Run the setup script on macOS (one-time setup):
   ```bash
   ./scripts/setup-nfs-mount.sh
   ```

4. **Reboot your Mac** (required once for `/vm` to be created via synthetic.conf)

5. Run the setup script again after reboot to complete NFS configuration

**Usage:**
- Access VM files at `~/mines` (convenient symlink)
- Or use full path: `/System/Volumes/Data/vm/mines`
- Auto-mounts on first access (e.g., `ls ~/mines`)
- Auto-unmounts when idle
- Survives reboots of both host and guest
- Works in all macOS apps (Finder, VSCode, Bruno, etc.)

**Note:** If VM IP changes, re-run `./scripts/setup-nfs-mount.sh` to update the configuration. For zero-maintenance operation, configure a static IP for your VM.

### Boot Drive Space Management

The boot partition (`/boot`) in our NixOS VM is only 512MB. This can fill up quickly with multiple NixOS generations, preventing system rebuilds and updates.

**To check boot space usage:**
```bash
df -h /boot
```

**To free up space:**

Option 1 - Remove old generations (keeps last 7 days):
```bash
sudo nix-collect-garbage --delete-older-than 7d
sudo nixos-rebuild boot
```

Option 2 - Aggressive cleanup (keeps only current generation):
```bash
sudo nix-collect-garbage -d
sudo nixos-rebuild boot
```

**Alternative:** You can expand the boot partition size using GParted from a NixOS live ISO, but the cleanup commands above are simpler and usually sufficient.

### Copy and Paste in VMware Fusion

#### Within the NixOS VM
- **GUI Applications (VS Code, etc.)**: `Ctrl+C` to copy, `Ctrl+V` to paste
- **Ghostty Terminal**: `Ctrl+Shift+C` to copy, `Ctrl+Shift+V` to paste

#### Between macOS Host and NixOS VM

**Mac → NixOS VM:**
- Copy on Mac: `Cmd+C`
- Paste in VM GUI apps: `Ctrl+V`
- Paste in VM terminal: `Ctrl+Shift+V`

**NixOS VM → Mac:**
- Copy in VM GUI apps: `Ctrl+C`
- Copy in VM terminal: `Ctrl+Shift+C` (requires `wl-clipboard` package)
- Paste on Mac: `Cmd+V`

**Prerequisites:**
- VMware Tools must be installed (included in this configuration)
- `wl-clipboard` package required for Wayland clipboard sync (included in this configuration)
- VMware Fusion clipboard sharing must be enabled in VM settings

**Troubleshooting:**
- If terminal copy doesn't sync to Mac, ensure text is properly selected before copying
- Restart VM if clipboard sync stops working
- Check VMware Fusion VM Settings → Sharing → Enable clipboard sharing

### Resizing VM Disk (Proxmox)

After resizing a disk in the Proxmox UI, you need to expand the partition and filesystem from within NixOS:

```bash
# Resize the partition (adjust /dev/sda and partition number as needed)
nix-shell -p parted --run "sudo parted /dev/sda resizepart 1 100%"

# Resize the filesystem (check type with: lsblk -f)
# For ext4:
sudo resize2fs /dev/sda1
# For btrfs:
sudo btrfs filesystem resize max /

# Verify
df -h
```

No reboot required.

### VS Code Remote-SSH Setup

VS Code runs on macOS as a client and connects to the NixOS VM via SSH. The VS Code GUI runs on the host while VS Code Server runs automatically in the VM.

**Setup:**

1. Add your SSH public key (`~/.ssh/id_rsa.pub`) to the primary user in [modules/common/core.nix](modules/common/core.nix):
   ```nix
   users.users.${vars.user.name} = {
     openssh.authorizedKeys.keys = [
       "ssh-rsa AAAAB3Nza... your-public-key-here"
     ];
   };
   ```

2. Deploy configuration: `just fr mines`

3. Configure `~/.ssh/config` with your VM details:
   ```ssh-config
   Host <vm-name>
       HostName <vm-ip>
       User <username>
       IdentityFile ~/.ssh/id_rsa
       IdentitiesOnly yes
       ForwardAgent yes
   ```

4. Install "Remote - SSH" extension in VS Code on macOS

5. Connect via `Cmd+Shift+P` → "Remote-SSH: Connect to Host"

**Why:** Combines macOS hardware/battery with Linux development environment. VS Code is disabled in the VM config (`custom.programs.vscode.enable = false` in [hosts/vms/mines/default.nix](hosts/vms/mines/default.nix)) since it runs on the macOS host.

## When Running A Nix OS VM: When to Use NixOS vs Native OS Applications

Following Mitchell Hashimoto's approach, we use NixOS VMs for development work while keeping personal productivity apps on the native OS (macOS/Windows).

**Use NixOS (VM/WSL) for:**
- Development tools (editors, compilers, runtimes)
- CLI/TUI applications
- Tools requiring reproducible environments
- Anything needing declarative configuration

**Use Native OS (macOS/Windows) for:**
- Document editors (Obsidian, etc)
- Media consumption and communication apps
- Apps needing deep OS integration
- Apps where performance/battery matters
- Proprietary apps without good Linux alternatives

**Example:** Obsidian runs as a native macOS/Windows app pointing to notes on the host OS. The NixOS VM *could* access these files (via `/host` or `/mnt/c/`), but there's no benefit to running Obsidian in the VM.

**Bare Metal (isengard):** Run everything in NixOS - it's your primary OS.

## NixOS Pattern

1. Our usage of Just will leverage a `--flake` argument, passed by the CLI as an argument, indicating what machine we'll be building and deploying by pointing to a specific section in `flake.nix`.
2. Configuration variables are defined n `config/vars.nix`. These can be overridden by each `./hosts/`'s `default.nix`. This is done here, as we're using `flake.nix` for system level configurations.
3. The machine's `flake.nix` section will point to a `./hosts/[machine-name]`, which will resolve to `./hosts/[machine-name]/default.nix`.
4. That `./hosts/[machine-name]/default.nix` file will define system things, and point to that machine's `./hosts/[machine-name]/hardware-configuration.nix`, and any and all `./modules/` that are relevant for that machine. For example, like `./modules/home/default.nix` which defines user packages. See `CLAUDE.md` → "Home-manager profiles" for how the `common` / `workstation` / platform layers stack.

### Adding Python Packages

To add Python packages globally (available on all hosts), extend the existing
`python3.withPackages` call in `config/base-packages.nix`:

```nix
(python3.withPackages (ps: with ps; [
  youtube-transcript-api
  requests
]))
```

## To View Your NixOs Version

`$ nixos-version`

## How To Update To New Version

This flake tracks `nixos-unstable`, so there are no pinned release branches to
bump in `flake.nix`. Updating just means refreshing the lock and rebuilding:

1. Update the lock file (all inputs, or one):
   - All inputs: `just up` (runs `nix flake update`; can take a while).
   - A single input: `just upp <input>` (e.g. `just upp home-manager`).
2. Test-build the target host: `just ft <host>` (NixOS) or `just dt <host>` (Darwin).
3. Switch: `just fr <host>` (NixOS) or `just dr <host>` (Darwin).

`just fu <host>` combines steps 1 and 3 (update + switch) in one command.

## Writerdeck (rohan)

A [writerdeck](https://veronicaexplains.net/my-first-writerdeck/) is a dedicated distraction-free writing device — no browser, no desktop environment, just a terminal with a text editor. See also [WriterDeck OS](https://writerdeckos.com/) for a full Debian-based implementation.

**rohan** is a ThinkPad X201 Tablet running a console-only NixOS configuration. It boots to a TTY login, gives you neovim + tmux + zsh, and nothing else. File transfer is via SSH/scp/rsync.

### Future: Wacom Pen Input

The X201 Tablet has a built-in Wacom digitizer. To unlock pen input for handwriting/sketching, you'd add a minimal X11 setup without a full desktop environment:

- Enable `services.xserver` and `services.xserver.wacom.enable`
- Add a lightweight window manager (e.g., i3) instead of KDE/GNOME
- Install [xournal++](https://xournalpp.github.io/) for handwritten notes
- Optionally add Obsidian for markdown wiki/linking

This keeps the system minimal (~300-400MB of X11/GTK libs) while unlocking the tablet's hardware. See the [NixOS Drawing Tablet wiki](https://wiki.nixos.org/wiki/Drawing_Tablet) for driver configuration.

### Writing Tools

- **[glow](https://github.com/charmbracelet/glow)** — render and preview markdown in the terminal
- **[wordgrinder](https://github.com/davidgiven/wordgrinder)** — TUI word processor with word count, exports to markdown/HTML/ODT/LaTeX
- **aspell** — terminal spell checker (also integrates with neovim via `:set spell`)
- **pandoc** — convert between markdown, HTML, LaTeX, PDF, and other formats

### Wifi

rohan uses a USB wifi dongle (Realtek RTL8188EUS). Connect via NetworkManager:

```bash
nmcli device wifi list                                  # scan for networks
nmcli device wifi connect "SSID" password "password"    # connect
nmcli device status                                     # check connection
```

### Pi Mono (Remote Inference)

rohan includes [pi mono](https://github.com/earendil-works/pi) for local coding assistance, but the X201 is too weak to run LLMs. Nothing stows `dot/pi` there, so [`hosts/pcs/rohan/default.nix`](hosts/pcs/rohan/default.nix) sets `generateModelsJson` and pi.nix writes `models.json` from the shared template: the LiteLLM gateway at `https://llm.grehg2.xyz/v1`, its key read from `$LITELLM_API_KEY` in `secrets/.env`. That URL is a tailnet address, so rohan needs Tailscale. No models are downloaded or run locally.

## References

### Command For Git Repositories

```bash
$ mkdir -p ~/nixos-references
$ cd ~/Git/nixos-references
$ git clone https://github.com/mitchellh/nixos-config.git mitchellh-nixos-config
  git clone https://github.com/dustinlyons/nixos-config.git dustinlyons-nixos-config
  git clone https://github.com/Fryuni/config-files.git fryuni-config-files
  git clone https://github.com/GaetanLepage/nix-config.git gaetanlepage-nix-config
  git clone https://github.com/hans-chrstn/.dotfiles.git hans-chrstn-dotfiles
  git clone https://github.com/AlexNabokikh/nix-config.git alexnabokikh-nix-config
```

### NixOS VM Development

- https://github.com/mitchellh/nixos-config
- https://www.youtube.com/watch?v=ubDMLoWz76U
- https://www.joshkasuboski.com/posts/nix-dev-environment/
- https://nix.dev/tutorials/nixos/nixos-configuration-on-vm.html

### General NixOS References

- [krisztian fekete write's some NixOS tips and organization of your repo](https://krisztianfekete.org/nine-months-of-nixos/)
- [Hashicorp's Co-Founder Micthell Hashimoto's repo that inspired me to look into development in a VM, using Nix OS](https://github.com/mitchellh/nixos-config?tab=readme-ov-file#how-i-work)
- [Great general purpose Nix Config for macOS with a great README.md](https://github.com/dustinlyons/nixos-config?tab=readme-ov-file#nixos-components). I learned about it from [this Reddit post](https://www.reddit.com/r/Nix/comments/1cv1vq8/why_would_someone_install_nix_on_a_mac_os/l4mus6n/), which how he uses it and why its a benefit.
- [Module, and repository organization reference](https://github.com/Fryuni/config-files)
- home-manager references
  - [tutorial](http://ghedam.at/24353/tutorial-getting-started-with-home-manager-for-nix)
  - [example home.nix](https://github.com/bobvanderlinden/nix-home/blob/master/home.nix)
- [example of separating out per program configuration](https://github.com/hans-chrstn/.dotfiles/tree/main/home/common/programs)
  - [another example, which separates out gui and tui configs](https://github.com/GaetanLepage/nix-config/tree/master/home/modules)
  - [and another](https://github.com/AlexNabokikh/nix-config/tree/master/files/configs/nvim)
- Useful font tools
  - [Nerd Fords visualizer and explorer](https://www.nerdfonts.com/)
  - [compare two fonts](https://www.pairandcompare.net/)
- [Ricing guide with Stylix](https://journix.dev/posts/ricing-linux-has-never-been-easier-nixos-and-stylix/)
- [Great wallpapers](https://github.com/dharmx/walls/tree/main)
