#!/bin/bash
#
# Shared package configuration - sourced by the bootstrap-*.sh and
# restow-*.sh scripts. This is the single source of truth for stow packages
# and OS-specific system packages. Homebrew packages live in the Brewfile(s).
#
# shellcheck disable=SC2034  # the lists are read by the scripts sourcing this

# ----------------------------------------------------------------------------
# Stow packages (subdirectories of ~/.dotfiles/stow)
# ----------------------------------------------------------------------------
# Base: stowed by both the host and the dev bootstrap.
STOW_BASE="sh tmux fish git jj nvim"
# Host (laptop/desktop) only.
STOW_HOST="devvm rex"
STOW_MACOS="alacritty paneru"
STOW_LINUX_GUI="alacritty niri waybar"
# Dev machines only.
STOW_DEV="mise"

# ----------------------------------------------------------------------------
# System packages that Homebrew does NOT handle (Linux GUI / desktop apps)
# ----------------------------------------------------------------------------
# Linux GUI packages (apt) - window managers, bars, wayland tooling
LINUX_GUI_APT="brightnessctl alacritty waybar fuzzel swaybg swaylock swayidle wl-clipboard playerctl"

# Linux GUI apps (flatpak)
LINUX_FLATPAK="md.obsidian.Obsidian com.discordapp.Discord com.slack.Slack org.cryptomator.Cryptomator"

# ----------------------------------------------------------------------------
# Apps that still need a manual install (no reliable package source)
# ----------------------------------------------------------------------------
# macOS apps are now all handled by Brewfile.macos (casks + mas). Nothing manual.
MACOS_MANUAL=""
LINUX_MANUAL="1Password (https://1password.com/downloads/linux/)"

# ----------------------------------------------------------------------------
# Compute the set of stow packages for each role. The two sets overlap on
# STOW_BASE, which is fine: stowing a package twice is a no-op.
# ----------------------------------------------------------------------------

#   $1 = os  ("macos" | "linux")
#   $2 = gui ("true" | "false")
stow_packages_host() {
    local os="$1" gui="$2"
    local pkgs="$STOW_BASE $STOW_HOST"
    if [ "$os" = "macos" ]; then
        pkgs="$pkgs $STOW_MACOS"
    elif [ "$gui" = "true" ]; then
        pkgs="$pkgs $STOW_LINUX_GUI"
    fi
    echo "$pkgs"
}

stow_packages_dev() {
    echo "$STOW_BASE $STOW_DEV"
}

# Append devvm completion to an existing zsh config without taking ownership
# of the whole file.
install_devvm_zsh_completion() {
    local zshrc="$HOME/.zshrc"
    local marker="# >>> devvm zsh completion >>>"

    [[ -e "$zshrc" ]] || touch "$zshrc"
    grep -Fq "$marker" "$zshrc" && return 0

    cat >>"$zshrc" <<'ZSH_COMPLETION'

# >>> devvm zsh completion >>>
# devvm (Go/cobra) generates its own zsh completion.
if command -v devvm >/dev/null 2>&1; then
    if (( ! $+functions[compdef] )); then
        autoload -Uz compinit
        compinit
    fi
    source <(devvm completion zsh)
fi
# <<< devvm zsh completion <<<
ZSH_COMPLETION
}

# Append the Rex fish hook to an existing zsh config. zsh, the login shell on
# macOS, does not read ~/.profile, which carries the same hook for bash and sh.
install_rex_fish_zsh_hook() {
    local zshrc="$HOME/.zshrc"
    local marker="# >>> rex fish >>>"

    [[ -e "$zshrc" ]] || touch "$zshrc"
    grep -Fq "$marker" "$zshrc" && return 0

    cat >>"$zshrc" <<'ZSH_REX_FISH'

# >>> rex fish >>>
# In a Rex terminal, run fish on top of the login shell (see ~/.profile).
# Keep this block last: nothing after it runs in a Rex pane.
if [ -n "$REX_BLOCK" ] && [ -z "$REX_FISH" ]; then
    for rex_fish in "$(command -v fish 2>/dev/null)" /opt/homebrew/bin/fish /usr/local/bin/fish; do
        [ -x "$rex_fish" ] && REX_FISH=1 exec "$rex_fish"
    done
    unset rex_fish
fi
# <<< rex fish <<<
ZSH_REX_FISH
}
