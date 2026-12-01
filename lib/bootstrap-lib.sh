#!/bin/bash
#
# Shared helpers and steps for bootstrap-host.sh, bootstrap-dev.sh and the
# restow-*.sh scripts. Sourced, never executed.
#
# Every step is idempotent and keeps no state of its own, so the host and dev
# bootstraps can both be run on one machine, in either order.
#

DOTFILES="${DOTFILES:-$HOME/.dotfiles}"
DOTFILES_REPO="smweber/dotfiles"
DRY_RUN="${DRY_RUN:-0}"

# ============================================================================
# Output, prompts, command runners
# ============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Steps that failed are collected here and reported at the end instead of
# aborting the whole run.
FAILED=()

# When a bootstrap is piped from curl, stdin is EOF by the time main() runs,
# so interactive child commands (installers, gh auth login) must read the
# terminal instead. Fall back to /dev/null so nothing hangs on EOF reads.
if { : < /dev/tty; } 2>/dev/null; then
    TTY_IN=/dev/tty
else
    TTY_IN=/dev/null
fi

step() { echo ""; echo -e "${BLUE}==>${NC} ${GREEN}$1${NC}"; }
info() { echo -e "    $1"; }
warn() { echo -e "    ${YELLOW}$1${NC}"; }

banner() {
    echo ""
    echo -e "${GREEN}== $1 ==${NC}"
    echo ""
}

has() { command -v "$1" &> /dev/null; }
dry() { [[ "$DRY_RUN" == "1" ]]; }

# Ask user yes/no, default yes. Honors ASSUME_YES=1 for unattended runs.
# Reads from /dev/tty so it works when piped from curl.
ask() {
    echo ""
    echo -e "${YELLOW}$1${NC}"
    if [[ "${ASSUME_YES:-0}" == "1" ]]; then
        echo "[Y/n] y (auto)"
        return 0
    fi
    if [[ "$TTY_IN" != /dev/tty ]]; then
        echo "No terminal available to answer prompts - re-run with --yes." >&2
        exit 2
    fi
    REPLY=""
    read -p "[Y/n] " -n 1 -r < /dev/tty
    echo
    [[ $REPLY =~ ^[Nn]$ ]] && return 1
    return 0
}

# Run a command, echoing it first. Records (but does not abort on) failures.
# With --dry-run the command is only printed.
run() {
    echo -e "    ${BLUE}\$${NC} $*"
    dry && return 0
    if ! "$@" < "$TTY_IN"; then
        warn "command failed: $*"
        FAILED+=("$*")
        return 1
    fi
}

# Like run, but for commands that need shell features (pipes, substitutions).
# Callers pass a literal string; nothing user-controlled.
run_sh() {
    echo -e "    ${BLUE}\$${NC} $1"
    dry && return 0
    if ! eval "$1" < "$TTY_IN"; then
        warn "command failed: $1"
        FAILED+=("$1")
        return 1
    fi
}

# --dry-run answers yes to everything so the whole plan is printed, and
# NONINTERACTIVE keeps the Homebrew installer from waiting for a keypress.
apply_run_mode() {
    if dry; then
        ASSUME_YES=1
        warn "Dry run: commands are printed, nothing is changed."
    fi
    if [[ "${ASSUME_YES:-0}" == "1" ]]; then
        export ASSUME_YES NONINTERACTIVE=1
    fi
}

# ============================================================================
# Platform detection
# ============================================================================

detect_os() {
    if [[ "$OSTYPE" == "darwin"* ]]; then
        OS="macos"
    elif [[ "$OSTYPE" == "linux-gnu"* ]]; then
        OS="linux"
    else
        echo -e "${RED}Unsupported OS: $OSTYPE${NC}"
        exit 1
    fi
}

# Does this machine have a desktop? (Needs detect_os first.)
has_gui() {
    if [[ "$OS" == "macos" ]]; then
        return 0
    fi
    if [[ -n "${DISPLAY:-}" ]] || [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
        return 0
    fi
    # Fresh installs / SSH sessions have no DISPLAY; an enabled display
    # manager means this machine has a desktop. (Don't trust `systemctl
    # get-default` - cloud images report graphical.target while headless.)
    if [[ -e /etc/systemd/system/display-manager.service ]]; then
        return 0
    fi
    return 1
}

# Sets HAS_GUI to "true" or "false".
detect_gui() {
    # shellcheck disable=SC2034  # read by the scripts sourcing this
    if has_gui; then HAS_GUI=true; else HAS_GUI=false; fi
}

# Make brew available in this shell session (after install or if preinstalled)
load_brew() {
    if has brew; then return 0; fi
    if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
        eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
    elif [[ -x /opt/homebrew/bin/brew ]]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    fi
    has brew
}

# ============================================================================
# Shared bootstrap steps
# ============================================================================

# Homebrew provides stow + the Brewfile packages. Runs before the clone: on a
# fresh macOS install the Homebrew installer also installs the Xcode Command
# Line Tools, which provide git.
step_homebrew() {
    step "Install Homebrew"
    if load_brew; then
        info "Homebrew is already installed"
        return 0
    fi
    info "Homebrew provides GNU Stow (apt's is too old) and the Brewfile packages"
    [[ "$OS" == "macos" ]] && info "Also installs the Xcode Command Line Tools (git) if missing"
    if ask "Install Homebrew?"; then
        # Expanded by the inner bash, not this shell.
        # shellcheck disable=SC2016
        run_sh '/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
        load_brew
    fi
}

# Clone the repo if needed, then load packages/packages.sh from it. Everything after
# this step reads files from the checkout.
step_clone_dotfiles() {
    step "Clone dotfiles repository"
    if [[ -d "$DOTFILES" ]]; then
        info "Dotfiles already exist at $DOTFILES, skipping"
    else
        info "This will clone $DOTFILES_REPO to $DOTFILES"
        if ask "Clone dotfiles repository?"; then
            run git clone "https://github.com/$DOTFILES_REPO.git" "$DOTFILES"
        fi
    fi

    if [[ -f "$DOTFILES/packages/packages.sh" ]]; then
        # shellcheck source=packages/packages.sh
        source "$DOTFILES/packages/packages.sh"
    elif dry; then
        echo ""
        warn "Dry run stops here: the remaining steps read package lists from the checkout."
        exit 0
    else
        warn "packages/packages.sh not found in $DOTFILES - clone the repo first. Aborting."
        exit 1
    fi
}

# step_brew_bundle <Brewfile>...   (idempotent)
step_brew_bundle() {
    local f
    if ! has brew; then
        warn "Homebrew not available - skipping brew packages and stow install"
        return 0
    fi
    step "Install packages via Homebrew (brew bundle)"
    for f in "$@"; do
        info "Package list: $f"
    done
    if ask "Run brew bundle?"; then
        for f in "$@"; do
            run brew bundle --file "$f"
        done
    fi
}

# jj shares the Git backend (colocated) so gh and git tooling keep working
# while jj is the primary VCS. Only meaningful on a fresh clone; skipped when
# the checkout is already colocated.
#
# `jj git init --colocate` imports origin/master as an *untracked* remote
# bookmark (git.auto-local-bookmark defaults to false), so without the
# explicit track step a fresh checkout has no local master tracking origin.
step_jj_colocate() {
    if has jj && [[ -d "$DOTFILES/.git" ]] && [[ ! -d "$DOTFILES/.jj" ]]; then
        step "Colocate Jujutsu on the dotfiles repo"
        if ask "Initialize colocated jj in $DOTFILES?"; then
            run jj git init --colocate "$DOTFILES"
            run jj -R "$DOTFILES" bookmark track master --remote=origin
        fi
    fi
}

# stow aborts a whole package if any target is an existing *real* file (not a
# symlink). Fresh systems ship skeleton files (Ubuntu's ~/.profile from
# /etc/skel is the usual culprit) that collide with our dotfiles, so move any
# such file aside first. With --dotfiles, a package path like sh/dot-profile
# maps to ~/.profile, and dot-config/... to .config/..., so mirror that here.
backup_stow_conflicts() {
    local pkg="$1" src rel target
    while IFS= read -r src; do
        rel="$(printf '%s' "${src#"$pkg"/}" | sed -E 's,(^|/)dot-,\1.,g')"
        target="$HOME/$rel"
        [[ -e "$target" && ! -L "$target" ]] || continue
        run mv "$target" "$target.before-dotfiles"
    done < <(find "$pkg" -type f)
}

# step_stow <package>...   (packages are the folders under $DOTFILES/stow)
step_stow() {
    local pkg
    step "Stow dotfiles"
    if ! has stow; then
        warn "stow not installed - skipping (install Homebrew + brew bundle first)"
        return 0
    fi
    info "This symlinks config files to your home directory"
    info "Packages to stow: $*"
    if ask "Stow these packages?"; then
        cd "$DOTFILES/stow" || exit 1
        for pkg in "$@"; do
            if [[ -d "$pkg" ]]; then
                backup_stow_conflicts "$pkg"
                run stow --dotfiles --no-folding -t "$HOME" "$pkg"
            else
                warn "$pkg: no such directory in $DOTFILES/stow, skipping"
            fi
        done
    fi
}

# TPM + plugins. (The catppuccin theme is pinned in stow/tmux/dot-tmux.conf.)
step_tmux_plugins() {
    step "Install TPM (Tmux Plugin Manager)"
    if [[ -d ~/.tmux/plugins/tpm ]]; then
        info "TPM is already installed"
    elif ask "Install TPM?"; then
        run git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm
    fi

    step "Install tmux plugins"
    if [[ -f ~/.tmux/plugins/tpm/bin/install_plugins ]] || dry; then
        if ask "Install tmux plugins?"; then
            run "$HOME/.tmux/plugins/tpm/bin/install_plugins"
        fi
    else
        info "TPM not found, skipping"
    fi
}

step_nvim_sync() {
    step "Sync Neovim plugins"
    if has nvim; then
        if ask "Install/sync Neovim plugins headlessly?"; then
            run nvim --headless '+Lazy! sync' +qa
        fi
    else
        info "nvim not found, skipping"
    fi
}

# config.fish parses ~/.local_profile on startup; create it so fish doesn't
# error on a fresh machine. (fish stays a tmux default-command, not the login
# shell - see tmux.conf.)
step_local_profile() {
    [[ -f ~/.local_profile ]] || run touch ~/.local_profile
}

# Print the summary; returns non-zero if any step failed.
finish() {
    echo ""
    if [[ ${#FAILED[@]} -gt 0 ]]; then
        echo -e "${RED}Bootstrap completed with failures.${NC}"
        echo ""
        warn "${#FAILED[@]} step(s) failed - review and re-run as needed:"
        local c
        for c in "${FAILED[@]}"; do
            echo -e "      ${RED}✗${NC} $c"
        done
    elif dry; then
        echo -e "${GREEN}== Dry run complete, nothing was changed ==${NC}"
    else
        echo -e "${GREEN}== Bootstrap complete ==${NC}"
        echo ""
        info "Next steps:"
        info "  - Restart your terminal (or run: source ~/.profile)"
    fi
    echo ""

    [[ ${#FAILED[@]} -eq 0 ]]
}

# ============================================================================
# Restow (refresh symlinks after pulling dotfiles changes)
# ============================================================================

# stow 2.4+ is required for --dotfiles --no-folding to work together.
stow_is_current() {
    has stow || return 1
    local version major minor
    version="$(stow --version 2>&1 | grep -oE '[0-9]+\.[0-9]+' | head -1)"
    major="${version%%.*}"
    minor="${version#*.}"
    [[ "$major" -gt 2 ]] || [[ "$major" -eq 2 && "$minor" -ge 4 ]]
}

# restow_main <package>...
restow_main() {
    local pkg broken count output

    if ! stow_is_current; then
        warn "GNU Stow 2.4+ required (apt version is too old)"
        if ! load_brew; then
            echo -e "${RED}Homebrew is required to install stow 2.4+ (https://brew.sh)${NC}" >&2
            return 1
        fi
        run brew install stow || return 1
    fi

    cd "$DOTFILES/stow" || return 1
    step "Restow: $*"

    # Links left behind by files that were renamed or removed in the repo.
    # Stow's links are relative (".dotfiles/stow/..." from ~, "../../.dotfiles/..."
    # from deeper), so match on the directory name alone.
    broken="$({
        find ~ -maxdepth 1 -type l -lname '*.dotfiles/*' ! -exec test -e {} \; -print
        find ~/.config -maxdepth 6 -type l -lname '*.dotfiles/*' ! -exec test -e {} \; -print
    } 2>/dev/null || true)"
    if [[ -n "$broken" ]]; then
        count="$(wc -l <<< "$broken")"
        warn "Found $count broken symlink(s) pointing into the dotfiles:"
        head -20 <<< "$broken" | sed 's/^/      /'
        [[ "$count" -gt 20 ]] && info "  ... and $((count - 20)) more"
        if ask "Remove these broken symlinks?"; then
            while IFS= read -r pkg; do rm -f "$pkg"; done <<< "$broken"
            info "Removed $count broken symlink(s)"
        fi
    fi

    for pkg in "$@"; do
        if [[ ! -d "$pkg" ]]; then
            info "$pkg: SKIP (not found)"
        elif output="$(stow --dotfiles --no-folding -t "$HOME" "$pkg" 2>&1)"; then
            info "$pkg: OK"
        elif grep -q "existing target" <<< "$output"; then
            warn "$pkg: CONFLICT (file exists)"
            grep "existing target" <<< "$output" | head -2 | sed 's/^/      /'
            FAILED+=("stow $pkg")
        else
            warn "$pkg: FAILED"
            head -2 <<< "$output" | sed 's/^/      /'
            FAILED+=("stow $pkg")
        fi
    done

    [[ ${#FAILED[@]} -eq 0 ]]
}
