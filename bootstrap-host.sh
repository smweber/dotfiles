#!/bin/bash
#
# Bootstrap a laptop or desktop (macOS or Debian-based Linux).
# https://github.com/smweber/dotfiles
#
#   curl -fsSL https://raw.githubusercontent.com/smweber/dotfiles/master/bootstrap-host.sh | bash
#
# Sets up the machine itself: terminal tools, GUI apps, window manager,
# system preferences, SSH/GitHub access and devvm. Development tooling is
# deliberately absent - that lives in dev VMs (see bootstrap-dev.sh). Both
# scripts can be run on the same machine.
#
# Package lists live in packages/: Brewfile / Brewfile.macos (brew) and
# packages.sh (stow / apt / flatpak). This script just orchestrates.
#

set -uo pipefail

usage() {
    cat <<'EOF'
Usage: bootstrap-host.sh [--yes] [--dry-run]

  --yes      Accept every question non-interactively (or ASSUME_YES=1).
  --dry-run  Print the commands that would run without changing anything.
EOF
}

# Source lib/bootstrap-lib.sh from beside this script, or fetch it when the
# script was piped from curl (so it always matches this script's version).
load_lib() {
    local self="${BASH_SOURCE[0]:-}" lib
    local url="${BOOTSTRAP_LIB_URL:-https://raw.githubusercontent.com/smweber/dotfiles/master/lib/bootstrap-lib.sh}"
    if [[ -f "$self" && -f "$(dirname "$self")/lib/bootstrap-lib.sh" ]]; then
        # shellcheck source=lib/bootstrap-lib.sh
        source "$(dirname "$self")/lib/bootstrap-lib.sh"
        return
    fi
    lib="$(mktemp)"
    if ! curl -fsSL "$url" -o "$lib"; then
        echo "Could not fetch $url" >&2
        exit 1
    fi
    # shellcheck source=lib/bootstrap-lib.sh
    source "$lib"
    rm -f "$lib"
}

step_apt_upgrade() {
    if [[ "$OS" == "linux" ]] && has apt; then
        step "Update system packages"
        if ask "Update and upgrade system packages (apt)?"; then
            run sudo apt update
            run sudo apt upgrade -y
        fi
    fi
}

# Interactive only - there's nothing sensible to auto-answer.
step_hostname() {
    local new_hostname
    [[ "${ASSUME_YES:-0}" == "1" ]] && return 0
    step "Set hostname"
    info "Current hostname: $(hostname)"
    if ask "Set a new hostname?"; then
        read -r -p "New hostname: " new_hostname < /dev/tty
        if [[ -z "$new_hostname" ]]; then
            info "No name entered, skipping"
        elif [[ "$OS" == "macos" ]]; then
            run sudo scutil --set ComputerName "$new_hostname"
            run sudo scutil --set HostName "$new_hostname"
            run sudo scutil --set LocalHostName "$new_hostname"
        else
            run sudo hostnamectl set-hostname "$new_hostname"
        fi
    fi
}

step_ssh_key() {
    local email="<email>"
    step "SSH Key Setup"
    if [[ -f ~/.ssh/id_ed25519 ]]; then
        info "SSH key already exists at ~/.ssh/id_ed25519"
        return 0
    fi
    info "No SSH key found at ~/.ssh/id_ed25519"
    if ask "Generate a new SSH key?"; then
        dry || read -r -p "Enter your email for the SSH key: " email < /dev/tty
        run mkdir -p -m 700 "$HOME/.ssh"
        run ssh-keygen -t ed25519 -C "$email" -f "$HOME/.ssh/id_ed25519"
    fi
}

# Add the SSH key to GitHub, then use SSH for the dotfiles remote.
step_github_ssh_key() {
    local ready=false local_key github_keys upload
    step "Add SSH key to GitHub"
    if [[ ! -f ~/.ssh/id_ed25519.pub ]]; then
        info "No SSH public key found, skipping"
        return 0
    fi
    if ! has gh; then
        info "GitHub CLI not available; add this public key manually:"
        echo ""
        cat ~/.ssh/id_ed25519.pub
        echo ""
        info "https://github.com/settings/keys"
        return 0
    fi
    if dry; then
        info "Would register ~/.ssh/id_ed25519.pub with GitHub via gh (if not already there)"
        info "and switch the dotfiles remote to SSH"
        return 0
    fi

    if ask "Upload SSH key to GitHub via gh?"; then
        if gh auth status &>/dev/null || run gh auth login; then
            local_key="$(awk '{print $1 " " $2}' ~/.ssh/id_ed25519.pub)"
            # Capture first: grep -q can SIGPIPE gh, and pipefail would
            # report a registered key as missing.
            github_keys="$(gh api user/keys --paginate --jq '.[].key' 2>/dev/null |
                awk '{print $1 " " $2}')"
            if grep -Fqx "$local_key" <<< "$github_keys"; then
                info "SSH key is already registered with GitHub"
                ready=true
            else
                # Keep both GitHub's title and the public key's embedded
                # comment descriptive. Do not rewrite the local .pub file.
                upload="$(mktemp)"
                awk -v host="$(hostname)" '{ print $1 " " $2 " " host }' \
                    ~/.ssh/id_ed25519.pub > "$upload"
                if run gh ssh-key add "$upload" --title "$(hostname)"; then
                    ready=true
                fi
                rm -f "$upload"
            fi
        fi
    fi

    if [[ "$ready" == "true" ]] &&
        [[ -d "$DOTFILES/.git" ]] &&
        git -C "$DOTFILES" remote get-url origin &>/dev/null; then
        run git -C "$DOTFILES" remote set-url origin "git@github.com:$DOTFILES_REPO.git"
    fi
}

step_smolvm() {
    step "Install smolvm"
    if has smolvm; then
        info "smolvm is already installed"
    elif ask "Install smolvm for isolated development VMs?"; then
        run_sh 'curl -sSL https://smolmachines.com/install.sh | bash'
    fi
}

# devvm is a standalone Go app (github.com/smweber/devvm). Prefer the prebuilt
# release binary (no Go toolchain needed); each embeds the linux guest agents
# and is self-contained. Fall back to `go install` from source if the download
# fails.
step_devvm() {
    local os arch asset url bin="$HOME/.local/bin"
    step "Install devvm"
    os="$(uname -s | tr '[:upper:]' '[:lower:]')"
    arch="$(uname -m)"
    case "$arch" in
        arm64 | aarch64) arch="arm64" ;;
        x86_64 | amd64) arch="amd64" ;;
    esac
    asset="devvm-${os}-${arch}"
    url="https://github.com/smweber/devvm/releases/latest/download/${asset}"

    run mkdir -p "$bin"
    # Download to a temp file and atomically mv into place: a rename swaps the
    # inode, so it succeeds even if the old devvm is currently running
    # (writing over it in place fails with ETXTBSY -> curl error 23), and
    # never leaves a truncated binary if the download aborts midway.
    if run_sh "curl -fsSL -o '$bin/devvm.tmp' '$url' && chmod +x '$bin/devvm.tmp' && mv -f '$bin/devvm.tmp' '$bin/devvm'"; then
        dry || info "Installed devvm ($asset) -> ~/.local/bin/devvm"
    elif has go; then
        warn "release download failed; building from source"
        if run_sh "GOBIN='$bin' go install github.com/smweber/devvm/cmd/devvm@latest"; then
            info "Installed devvm via go install -> ~/.local/bin/devvm"
        fi
    else
        warn "could not download devvm and go is not installed; skipping"
        warn "  install manually from $url"
    fi

    # Appends a marked block to ~/.zshrc once (see packages/packages.sh).
    if dry; then
        info "Would add devvm completion to ~/.zshrc if missing"
    else
        install_devvm_zsh_completion
    fi
}

# Linux desktop packages that Homebrew does not cover.
step_linux_gui() {
    local app
    [[ "$OS" == "linux" && "$HAS_GUI" == "true" ]] || return 0

    if has apt; then
        step "Install Linux GUI packages (apt)"
        info "Packages: $LINUX_GUI_APT"
        info "Nerd font: install manually on Linux (font-meslo-lg-nerd-font is a macOS cask)"
        if ask "Install Linux GUI packages?"; then
            # shellcheck disable=SC2086  # word-splitting the package list is intended
            run sudo apt install -y $LINUX_GUI_APT
        fi
    fi

    step "Install Linux GUI applications (flatpak)"
    info "Apps: $LINUX_FLATPAK"
    if has flatpak; then
        if ask "Install these apps via Flatpak?"; then
            run flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
            for app in $LINUX_FLATPAK; do
                run flatpak install -y flathub "$app"
            done
        fi
    else
        info "Flatpak not found. Install it with: sudo apt install flatpak"
    fi

    echo ""
    warn "Remember to install these manually:"
    info "  - $LINUX_MANUAL"
}

step_macos() {
    [[ "$OS" == "macos" ]] || return 0

    # Appends a marked block to ~/.zshrc once (see packages/packages.sh).
    if dry; then
        info "Would add the Rex fish hook to ~/.zshrc if missing"
    else
        install_rex_fish_zsh_hook
    fi

    # paneru: scrolling window manager, installed by Brewfile.macos.
    if has paneru; then
        step "Start paneru (scrolling window manager)"
        if ask "Register paneru as a login service and start it?"; then
            run paneru install
            run paneru start
            info "If macOS just prompted for Accessibility permission, grant it"
            info "in System Settings, then run: paneru restart"
        fi
    fi

    if [[ -f "$DOTFILES/scripts/macos-defaults.sh" ]]; then
        step "Apply macOS system preferences"
        info "Keyboard, Dock, trackpad and menu-bar tweaks (see scripts/macos-defaults.sh)"
        info "A few settings are marked [VERIFY] - confirm them in System Settings"
        if ask "Apply macOS defaults now?"; then
            run bash "$DOTFILES/scripts/macos-defaults.sh"
        fi
    fi

    if [[ -n "$MACOS_MANUAL" ]]; then
        echo ""
        warn "Remember to install these manually (App Store / direct download):"
        info "  - $MACOS_MANUAL"
    fi
}

main() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --yes) ASSUME_YES=1 ;;
            --dry-run) DRY_RUN=1 ;;
            -h | --help) usage; exit 0 ;;
            *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
        esac
        shift
    done

    load_lib
    detect_os
    detect_gui

    banner "Dotfiles bootstrap: host (laptop/desktop)"
    echo -e "Detected OS: ${BLUE}$OS${NC}"
    echo -e "GUI detected: ${BLUE}$HAS_GUI${NC}"
    apply_run_mode

    step_apt_upgrade
    step_hostname
    step_ssh_key

    step_homebrew
    step_clone_dotfiles

    local brewfiles=("$DOTFILES/packages/Brewfile")
    [[ "$OS" == "macos" ]] && brewfiles+=("$DOTFILES/packages/Brewfile.macos")
    step_brew_bundle "${brewfiles[@]}"

    step_github_ssh_key
    step_jj_colocate

    # shellcheck disable=SC2046  # word-splitting the package list is intended
    step_stow $(stow_packages_host "$OS" "$HAS_GUI")
    step_tmux_plugins
    step_nvim_sync
    step_local_profile

    step_smolvm
    step_devvm

    step_linux_gui
    step_macos

    finish
}

main "$@"
