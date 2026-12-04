#!/bin/bash
#
# Refresh the symlinks for a laptop/desktop after pulling dotfiles changes.
# (Dev machines use restow-dev.sh; a machine with both roles runs both.)
#
# Usage: ./restow-host.sh              # restow every host package
#        ./restow-host.sh fish nvim    # restow specific packages
#

set -uo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/bootstrap-lib.sh
source "$DOTFILES/lib/bootstrap-lib.sh"
# shellcheck source=packages/packages.sh
source "$DOTFILES/packages/packages.sh"

detect_os
detect_gui

# These augment the machine-owned zsh config; ~/.zshrc is not stowed.
install_devvm_zsh_completion
install_rex_fish_zsh_hook

if [[ $# -gt 0 ]]; then
    restow_main "$@"
else
    # shellcheck disable=SC2046  # word-splitting the package list is intended
    restow_main $(stow_packages_host "$OS" "$HAS_GUI")
fi
