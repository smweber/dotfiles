#!/bin/bash
#
# Bootstrap a development VM (or any machine that should carry dev tooling).
# https://github.com/smweber/dotfiles
#
#   curl -fsSL https://raw.githubusercontent.com/smweber/dotfiles/master/bootstrap-dev.sh | bash
#
# This is the default devvm template hook, so it never prompts: every step
# runs unattended. It installs the terminal base plus the development tools
# and LLM agents (Brewfile + Brewfile.dev) and stows the shell/editor config.
# It does not touch the machine itself (hostname, SSH keys, GUI apps) - that
# is bootstrap-host.sh. Both scripts can be run on the same machine.
#

set -uo pipefail

usage() {
    cat <<'EOF'
Usage: bootstrap-dev.sh [--dry-run]

  --dry-run  Print the commands that would run without changing anything.
EOF
}

# Source lib/bootstrap-lib.sh from beside this script, or fetch it when the
# script was piped from curl or fetched alone by a devvm `url:` hook (so it
# always matches this script's version).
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

has_claude() {
    has claude ||
        [[ -x "$HOME/.local/bin/claude" ]] ||
        [[ -x "$HOME/.claude/local/claude" ]]
}

# check_agent_tool <display name> <check command...>
check_agent_tool() {
    local name="$1"; shift
    if "$@"; then
        info "$name is installed"
    else
        warn "$name was not installed by Brewfile.dev"
    fi
}

# Install the tools mise manages: the shared list stowed from
# stow/mise/dot-config/mise/conf.d, plus whatever this machine's own mise config
# names. Already-installed tools are left alone (`mise up` upgrades them).
step_mise_tools() {
    step "Install mise tools"
    if has mise || dry; then
        run mise install --yes
    else
        warn "mise not found; skipping (it comes from Brewfile.dev)"
    fi
}

step_agent_tools() {
    step "Check agent tools"
    check_agent_tool "Codex" has codex
    check_agent_tool "Claude Code" has_claude
}

# Point Claude Code's statusLine at scripts/claude-statusline-command.sh, leaving
# the rest of ~/.claude/settings.json alone.
step_claude_statusline() {
    local settings="$HOME/.claude/settings.json"
    local command="$DOTFILES/scripts/claude-statusline-command.sh"
    local tmp

    has_claude || return 0
    step "Configure Claude Code statusline"
    if ! has jq; then
        warn "jq not found; skipping"
        return 0
    fi
    if [[ -f "$settings" ]] && jq -e --arg command "$command" \
        '.statusLine == {"type": "command", "command": $command}' \
        "$settings" >/dev/null 2>&1; then
        info "Claude Code statusline is already configured"
        return 0
    fi
    if dry; then
        info "Would set statusLine in $settings"
        return 0
    fi

    mkdir -p "$(dirname "$settings")"
    [[ -f "$settings" ]] || printf '{}\n' > "$settings"
    tmp="$(mktemp)"
    if jq --arg command "$command" \
        '.statusLine = {"type": "command", "command": $command}' \
        "$settings" > "$tmp"; then
        mv "$tmp" "$settings"
        info "Configured Claude Code statusline"
    else
        rm -f "$tmp"
        warn "Could not update $settings (is it valid JSON?)"
        FAILED+=("configure Claude Code statusline")
    fi
}

main() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run) DRY_RUN=1 ;;
            -h | --help) usage; exit 0 ;;
            *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
        esac
        shift
    done

    load_lib
    detect_os

    banner "Dotfiles bootstrap: dev machine"
    echo -e "Detected OS: ${BLUE}$OS${NC}"
    ASSUME_YES=1 # never prompt
    apply_run_mode

    step_homebrew
    step_clone_dotfiles
    step_brew_bundle "$DOTFILES/packages/Brewfile" "$DOTFILES/packages/Brewfile.dev"
    step_jj_colocate

    # shellcheck disable=SC2046  # word-splitting the package list is intended
    step_stow $(stow_packages_dev)
    step_tmux_plugins
    step_nvim_sync
    step_local_profile
    step_mise_tools

    step_agent_tools
    step_claude_statusline

    echo ""
    info "Authenticate inside this machine when ready:"
    info "  gh auth login"
    info "  codex login"
    info "  claude"

    finish
}

main "$@"
