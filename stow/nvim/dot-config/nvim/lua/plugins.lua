-- <c-h/j/k/l>: move between vim splits, and out to the neighbouring pane of
-- the multiplexer at the edge. Inside tmux that is vim-tmux-navigator's job.
-- In a Rex pane outside tmux ($REX_BLOCK set, $TMUX not), the same thing is
-- done here: try the vim window first, and if the cursor did not move, ask Rex
-- to focus the pane in that direction. (Rex's own config passes these keys
-- through to vim, see ~/.config/rex/init.lua.)
local function navigate(key, tmux_cmd, rex_dir)
  return function()
    if vim.env.REX_BLOCK == nil or vim.env.TMUX ~= nil then
      vim.cmd(tmux_cmd)
      return
    end
    local win = vim.api.nvim_get_current_win()
    vim.cmd('wincmd ' .. key)
    if vim.api.nvim_get_current_win() == win then
      vim.fn.jobstart({ 'rex', 'focus', rex_dir }, { detach = true })
    end
  end
end

-- lazy.nvim plugin specification
return {
  -- Change Behaviour
  'tpope/vim-sensible',
  {
    'nvim-lualine/lualine.nvim',
    dependencies = { 'nvim-tree/nvim-web-devicons' },
  },
  {
    'christoomey/vim-tmux-navigator',
    cmd = {
      'TmuxNavigateLeft',
      'TmuxNavigateDown',
      'TmuxNavigateUp',
      'TmuxNavigateRight',
      'TmuxNavigatePrevious',
      'TmuxNavigatorProcessList',
    },
    -- The plugin's own <c-h/j/k/l> mappings are turned off: it would install
    -- them when it loads and replace the Rex-aware ones set here.
    init = function()
      vim.g.tmux_navigator_no_mappings = 1
      vim.keymap.set('n', '<c-h>', navigate('h', 'TmuxNavigateLeft', 'left'))
      vim.keymap.set('n', '<c-j>', navigate('j', 'TmuxNavigateDown', 'down'))
      vim.keymap.set('n', '<c-k>', navigate('k', 'TmuxNavigateUp', 'up'))
      vim.keymap.set('n', '<c-l>', navigate('l', 'TmuxNavigateRight', 'right'))
    end,
    keys = {
      { '<c-\\>', '<cmd><C-U>TmuxNavigatePrevious<cr>' },
    },
  },
  {
    'nvim-tree/nvim-tree.lua',
    dependencies = { 'nvim-tree/nvim-web-devicons' },
  },
  'chrisbra/Colorizer',

  -- VCS Signs (for jj/git)
  {
    'algmyr/vcsigns.nvim',
    dependencies = { 'algmyr/vclib.nvim' },
    config = function()
      require('vcsigns').setup {
        target_commit = 1,  -- Nice default for jj with new+squash flow.
      }

      -- Keybindings
      local function map(mode, lhs, rhs, desc, opts)
        local options = { noremap = true, silent = true, desc = desc }
        if opts then options = vim.tbl_extend('force', options, opts) end
        vim.keymap.set(mode, lhs, rhs, options)
      end

      map('n', '[r', function() require('vcsigns.actions').target_older_commit(0, vim.v.count1) end, 'Move diff target back')
      map('n', ']r', function() require('vcsigns.actions').target_newer_commit(0, vim.v.count1) end, 'Move diff target forward')
      map('n', '[c', function() require('vcsigns.actions').hunk_prev(0, vim.v.count1) end, 'Go to previous hunk')
      map('n', ']c', function() require('vcsigns.actions').hunk_next(0, vim.v.count1) end, 'Go to next hunk')
      map('n', '[C', function() require('vcsigns.actions').hunk_prev(0, 9999) end, 'Go to first hunk')
      map('n', ']C', function() require('vcsigns.actions').hunk_next(0, 9999) end, 'Go to last hunk')
      map('n', '<leader>su', function() require('vcsigns.actions').hunk_undo(0) end, 'Undo hunks under cursor')
      map('v', '<leader>su', function() require('vcsigns.actions').hunk_undo(0) end, 'Undo hunks in range')
      map('n', '<leader>sd', function() require('vcsigns.actions').toggle_hunk_diff(0) end, 'Show hunk diffs inline in the current buffer')
      map('n', '<leader>sf', function() require('vcsigns.fold').toggle(0) end, 'Fold outside hunks')
    end,
  },
  -- VCS diffs with diftastic
  -- See https://github.com/clabby/difftastic.nvim?tab=readme-ov-file#requirements for installing fork of difft
  {
    "clabby/difftastic.nvim",
    dependencies = { "MunifTanjim/nui.nvim" },
    config = function()
      require("difftastic-nvim").setup({
        download = true,
        highlight_mode = "treesitter",
        scroll_to_first_hunk = true,
      })

      vim.keymap.set('n', '<leader>d', function()
        local diff = vim.fn.system('jj diff --stat')
        local rev = diff:match('0 files changed') and '@-' or '@'
        vim.cmd('Difft ' .. rev)
        vim.defer_fn(function()
          for _, win in ipairs(vim.api.nvim_list_wins()) do
            local buf = vim.api.nvim_win_get_buf(win)
            if vim.bo[buf].filetype == '' then
              vim.api.nvim_buf_call(buf, function() vim.cmd('filetype detect') end)
            end
          end
        end, 100)
      end, { desc = 'Difftastic diff (@ or @- if empty)' })
    end,
  },

  -- Themes
  { 'catppuccin/nvim', name = 'catppuccin' },
  'joshdick/onedark.vim',
  'rakr/vim-one',

  -- Development
  'tpope/vim-sleuth',
  'APZelos/blamer.nvim',

  -- LSP & Completion
  'neovim/nvim-lspconfig',
  {
    'hrsh7th/nvim-cmp',
    dependencies = {
      'hrsh7th/cmp-nvim-lsp',
      'hrsh7th/cmp-buffer',
      'hrsh7th/cmp-path',
      'L3MON4D3/LuaSnip',
      'saadparwaiz1/cmp_luasnip',
    },
  },

  -- Symbol outline & fuzzy finder
  'stevearc/aerial.nvim',
  {
    'nvim-telescope/telescope.nvim',
    dependencies = { 'nvim-lua/plenary.nvim' },
  },

  -- Treesitter
  {
    'nvim-treesitter/nvim-treesitter',
    lazy = false,
    build = ':TSUpdate',
  },
  { -- needed since nvim-treesitter rewrite doesn't support autoinstall
    'mks-h/treesitter-autoinstall.nvim',
    dependencies = { 'nvim-treesitter/nvim-treesitter' },
    config = function()
      require('treesitter-autoinstall').setup({
        ignore = { 'NvimTree', 'difft-tree', 'TelescopePrompt', 'aerial' },
      })
    end
  },

  -- Autoformatting
  'stevearc/conform.nvim',

  -- Writing
  'junegunn/goyo.vim',
}
