# Brewfile - base Homebrew packages for every machine (macOS + Linux/linuxbrew).
# Installed by both bootstrap-host.sh and bootstrap-dev.sh.
#
# Install with: brew bundle --file Brewfile
# `brew bundle` is idempotent - safe to re-run any time.
#
# Development tooling and LLM agents live in Brewfile.dev (dev machines only);
# macOS-only packages and casks live in Brewfile.macos (hosts only).

# GNU Stow 2.4+ (apt's version is too old for --dotfiles --no-folding)
brew "stow"

# Shell / terminal core
brew "fish"
brew "tmux"
brew "neovim"
brew "mosh"       # roaming-friendly SSH replacement
brew "tree-sitter-cli"  # parser generator for nvim-treesitter (:TSUpdate)

# Version control
brew "jj"         # jujutsu VCS (the dotfiles checkout is colocated)
brew "gh"         # GitHub CLI (used by bootstrap-host.sh for SSH key upload)

# Search / viewing
brew "fzf"
brew "ripgrep"
brew "bat"

# CLI utilities
brew "btop"
brew "tree"
brew "jq"
brew "socat"      # host end of devvm's dynamic smol port forwards
