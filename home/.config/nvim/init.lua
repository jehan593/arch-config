-- 1. Globals
vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- 2. Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath .. "/lua/lazy/init.lua") then
    local ok, output = pcall(vim.fn.system, {
        "git", "clone", "--filter=blob:none",
        "https://github.com/folke/lazy.nvim.git",
        "--branch=stable", lazypath,
    })
    if not ok or vim.v.shell_error ~= 0 then
        vim.notify("Could not install lazy.nvim. Check Git and your connection.\n" .. tostring(output),
            vim.log.levels.ERROR)
        return
    end
end
vim.opt.rtp:prepend(lazypath)

-- 3. Plugins
require("lazy").setup({
    -- Colorscheme
    {
        "gbprod/nord.nvim",
        priority = 1000,
        config = function()
            require("nord").setup({})
            vim.cmd.colorscheme("nord")
        end,
    },

    -- Telescope (fuzzy finder)
    {
        "nvim-telescope/telescope.nvim",
        tag = "v0.2.2",
        cmd = "Telescope",
        keys = {
            { "<leader>ff", "<cmd>Telescope find_files<CR>", desc = "Find Files" },
            { "<leader>fg", "<cmd>Telescope live_grep<CR>",  desc = "Live Grep" },
            { "<leader>fb", "<cmd>Telescope buffers<CR>",    desc = "Find Buffers" },
            { "<leader>fh", "<cmd>Telescope help_tags<CR>",  desc = "Help Tags" },
        },
        dependencies = { "nvim-lua/plenary.nvim" },
        opts = {},
    },
})

-- 4. Options
vim.opt.number         = true
vim.opt.relativenumber = true
vim.opt.cursorline     = true
vim.opt.scrolloff      = 8
vim.opt.tabstop        = 4
vim.opt.shiftwidth     = 4
vim.opt.expandtab      = true
vim.opt.clipboard      = "unnamedplus"
vim.opt.termguicolors  = true
vim.opt.wrap           = false
vim.opt.ignorecase = true
vim.opt.smartcase  = true
vim.opt.hlsearch   = true
vim.opt.incsearch  = true

-- 5. Keymaps
vim.keymap.set("i", "jk", "<Esc>")
vim.keymap.set("n", "<Esc>", "<cmd>nohlsearch<CR>")
vim.keymap.set("n", "<leader>q",  "<cmd>qa<CR>",  { desc = "Quit All" })
vim.keymap.set("n", "<leader>Q",  "<cmd>qa!<CR>", { desc = "Discard Changes and Quit All" })
vim.keymap.set("n", "<leader>wq", "<cmd>wq<CR>",  { desc = "Save and Quit" })
