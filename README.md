# Scott's Dotfiles

Config files for macOS and Linux (Debian-based). Works on GUI systems or headless servers.

## Quick Start

There are two bootstrap scripts, one per role:

| Script | For | Installs |
|---|---|---|
| `bootstrap-host.sh` | Laptops and desktops (macOS, Linux) | Terminal base, GUI apps, window manager, system preferences, SSH/GitHub access, `smolvm` and `devvm` |
| `bootstrap-dev.sh` | Dev VMs | Terminal base, dev tooling (mise and the tools it installs, direnv), Codex and Claude Code |

Development happens in VMs, so a host gets no dev tooling or LLM agents. The
two scripts share their steps (`lib/bootstrap-lib.sh`), are idempotent and
keep no state, so a machine that needs both roles (say a Raspberry Pi) can
run both, in either order.

On a fresh laptop or desktop:

```bash
curl -fsSL https://raw.githubusercontent.com/smweber/dotfiles/master/bootstrap-host.sh | bash
```

It guides you through:
- Updating system packages (Linux) and setting the hostname
- Setting up SSH keys and GitHub access
- Installing Homebrew and packages (via `brew bundle`)
- Cloning this repo to `~/.dotfiles` and symlinking configs with GNU Stow
- Setting up tmux (TPM) and Neovim (lazy.nvim) plugins
- Installing `smolvm` and `devvm`
- Installing GUI apps and applying macOS defaults (if applicable)

Each step is interactive, so you can skip anything you don't need. Pass
`--yes` (or `ASSUME_YES=1`) to accept every step.

On a dev machine:

```bash
curl -fsSL https://raw.githubusercontent.com/smweber/dotfiles/master/bootstrap-dev.sh | bash
```

This one never prompts. It is the default `devvm` template hook (see
`devvm/dot-config/devvm/devvm.toml`), so new dev VMs run it automatically.

Both scripts take `--dry-run`, which prints every command without changing
anything.

After pulling dotfiles changes, refresh the symlinks with `./restow-host.sh`
or `./restow-dev.sh` (both on a machine with both roles). `bin/check` lints
the scripts.

## Dev machines (`devvm`)

`devvm` is one frontend for persistent dev boxes across backends:

- **`smol`** — local, isolated [smolvm](https://smolmachines.com) microVMs.
- **`ssh`** — an existing SSH host (this subsumes the old `devtunnel`, which is
  now a thin shim over `devvm … scottdev3`).
- a cloud (`hetzner`) backend is stubbed for later; the ssh backend already
  carries the provisioning, auth, key-management, and hardening it will reuse.

```bash
devvm create client-a              # local smol VM
devvm create client-b --memory 4096
devvm auth client-a                # log in to github, codex, and claude
devvm shell client-a
devvm status                       # list every machine + state

# ssh machines
devvm exec scottdev3 hostname
devvm tunnel scottdev3             # port forwards (up/down/status)
devvm mosh scottdev3              # roaming shell, attached to the dev tmux session
devvm vnc scottdev3
devvm authorize-key scottdev3       # prompt for a GitHub user and key labels
devvm keys scottdev3
devvm revoke-key scottdev3 laptop   # unique fingerprint/comment substring
devvm cleanup-keys scottdev3        # remove duplicates and the machine's own keys
devvm lockdown scottdev3           # firewall + sshd hardening (opt-in)
```

`devvm` is a Go application in its own repo,
[`github.com/smweber/devvm`](https://github.com/smweber/devvm); `bootstrap-host.sh`
installs the prebuilt release binary for your OS/arch into `~/.local/bin` (no Go
toolchain needed; it falls back to `go install …@latest`). Only the machine
config under `devvm/` is part of this dotfiles repo. The guest side is one
embedded `devvm-agent` binary the host installs on demand, so forwards, auth
events, and key management ride a single per-machine exec (yamux for smol, a
native ControlMaster for ssh) instead of the old per-connection processes.

Per-machine config lives in `~/.config/devvm/machines/<name>.toml` (hand-editable
TOML). `create` writes one automatically; ssh hosts are added by dropping in a
file with `backend = "ssh"` and `ssh_host = "…"`. Repositories live only on the
machine's disk; no host directories or SSH agent are mounted.

For ssh/cloud machines, `authorized_keys` is seeded at bootstrap from
`AUTHORIZED_KEYS_GITHUB` (GitHub `.keys`) / `AUTHORIZED_KEYS`, and managed later
with `authorize-key` / `keys` / `revoke-key` / `cleanup-keys` — the model for reaching one box
from many client hosts. Managed hosts use an isolated `known_hosts`
(`accept-new` TOFU). `lockdown` (opt-in via `HARDEN=1` or the verb) sets a
default-deny firewall (SSH-only; dev ports stay tunnel-reachable), disables
password/root SSH login, and enables unattended security upgrades — fail-safe
(`sshd -t` + reload, and it refuses to run without a working key in place).

Authentication happens inside each machine. Because it has no browser,
`devvm auth` points `$BROWSER` at a shim that hands login URLs to the running
agent, which pushes them to the host over its channel; the host opens them in
the default browser (tools that ignore `$BROWSER` still print the URL). `devvm
auth NAME` with no tool logs in to all of github, codex, and claude in turn.
Because the URL crosses the guest→host boundary, only plain `http(s)` URLs are
opened (no `file://`, custom schemes, or option injection). codex uses device
auth when the installed CLI supports it; otherwise its `127.0.0.1:1455` callback
is bridged as an ordinary forward — no VM restart. Tools that spin up a random
callback port (e.g. Claude Code) get that port bridged the same way: the host
binds it and pipes each connection to the guest over the agent channel.

Creation prompts for memory with a host-aware default capped at 2 GiB; pass
`--memory MiB` to skip the prompt. `devvm shell` attaches to a persistent tmux
session. Subcommands, machine names, and auth tools tab-complete in fish and zsh.

Provisioning is pluggable per machine via the `provision` key: `url:<URL> [args]`
(the default fetches and runs `bootstrap-dev.sh` from this repo),
`cmd:<path> [args]`, or `none`. This decouples `devvm` from
`bootstrap-dev.sh`, which is just one provisioner. Repositories are cloned on the
machine with `devvm repos` (from the conf's `repos` list) using the machine's own
GitHub login.

### How it's organized

- **`Brewfile`** — base Homebrew packages, installed on every machine.
- **`Brewfile.macos`** — macOS casks, fonts and App Store apps (hosts only).
- **`Brewfile.dev`** — dev tooling plus the Codex and Claude Code casks (dev
  machines only).
- **`packages.sh`** — single source of truth for stow packages per role, plus
  the system packages Homebrew doesn't handle (Linux apt/flatpak). Sourced by
  the bootstrap and restow scripts.
- **`lib/bootstrap-lib.sh`** — helpers and the steps both bootstraps share
  (Homebrew, clone, `brew bundle`, stow, tmux, Neovim).
- **`bootstrap-host.sh`** / **`bootstrap-dev.sh`** — short orchestrators: the
  shared steps plus each role's own.

## Manual Setup

If you prefer to set things up manually:

```bash
# Clone the repo
git clone git@github.com:smweber/dotfiles.git ~/.dotfiles
cd ~/.dotfiles

# Install packages (includes GNU Stow 2.4+)
brew bundle --file Brewfile
brew bundle --file Brewfile.macos   # macOS hosts only
brew bundle --file Brewfile.dev     # dev machines only

# Stow the configs you want (use --no-folding to create individual symlinks)
stow --dotfiles --no-folding sh
stow --dotfiles --no-folding fish
stow --dotfiles --no-folding tmux
stow --dotfiles --no-folding nvim
stow --dotfiles --no-folding git
stow --dotfiles --no-folding jj
stow --dotfiles --no-folding alacritty  # GUI only
# Linux GUI: stow --dotfiles --no-folding i3 rofi polybar niri waybar
# macOS: stow --dotfiles --no-folding aerospace
```

## What's Included

| Package    | Description              | Platform        |
|------------|--------------------------|-----------------|
| sh         | Shell profile, aliases   | All             |
| fish       | Fish shell config        | All             |
| tmux       | Tmux config with TPM     | All             |
| nvim       | Neovim config            | All             |
| git        | Git config               | All             |
| jj         | Jujutsu config           | All             |
| alacritty  | Terminal emulator        | GUI             |
| i3         | Window manager           | Linux GUI       |
| niri       | Scrolling window manager | Linux GUI       |
| rofi       | App launcher             | Linux GUI       |
| polybar    | Status bar               | Linux GUI       |
| waybar     | Wayland status bar       | Linux GUI       |
| aerospace  | Window manager           | macOS           |

## Dependencies

Homebrew packages are declared in `Brewfile` (every machine),
`Brewfile.macos` (macOS casks/fonts) and `Brewfile.dev` (dev tooling). System packages Homebrew doesn't
cover live in `packages.sh`:

- Linux GUI (apt): i3-wm, rofi, feh, polybar, brightnessctl, waybar, fuzzel, swaybg, swaylock, swayidle, wl-clipboard, playerctl
- Linux GUI apps (flatpak): Obsidian, Discord, Slack, Cryptomator

To change what gets installed, edit the `Brewfile`s or `packages.sh`—no
need to touch the bootstrap scripts.

## Agent Workspace Artifacts

`bin/agent.sh` can seed build artifacts between JJ workspaces.

- Manifest path: `~/src/agent-workspaces/<repo>/agent-artifacts`
- Format: one repo-relative path per line (for example `build` or `target`)
- Behavior:
  - On first workspace create/switch in a repo, the manifest is auto-created with detected defaults.
  - When creating or switching to a workspace, missing listed paths are copied from the current workspace.
- Controls:
  - `agent artifacts disable` / `agent artifacts enable` (persistent per-repo opt-out/opt-in)
  - `agent artifacts clean [workspace]` (remove configured artifact paths from current or named workspace)
  - `AGENT_DISABLE_ARTIFACT_HYDRATION=1` (one-shot opt-out for a single command)
