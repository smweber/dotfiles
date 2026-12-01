#!/bin/bash
#
# Refresh the symlinks for a dev machine after pulling dotfiles changes.
# (Laptops/desktops use restow-host.sh; a machine with both roles runs both.)
#
# Usage: ./restow-dev.sh              # restow every dev package
#        ./restow-dev.sh fish nvim    # restow specific packages
#

set -uo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/bootstrap-lib.sh
source "$DOTFILES/lib/bootstrap-lib.sh"
# shellcheck source=packages/packages.sh
source "$DOTFILES/packages/packages.sh"

if [[ $# -gt 0 ]]; then
    restow_main "$@"
else
    # shellcheck disable=SC2046  # word-splitting the package list is intended
    restow_main $(stow_packages_dev)
fi
