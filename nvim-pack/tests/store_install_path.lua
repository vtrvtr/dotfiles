-- Run from the dotfiles root: nvim --headless -u NONE -l nvim-pack/tests/store_install_path.lua
local pack_dir = vim.fn.stdpath("data") .. "/site/pack/core/opt"
for _, plugin in ipairs({ "store.nvim", "zpack.nvim" }) do
  local path = pack_dir .. "/" .. plugin
  assert(vim.fn.isdirectory(path) == 1, "Missing installed plugin: " .. path)
  vim.opt.runtimepath:append(path)
end

local fixture = vim.fn.tempname()
local managed = fixture .. "/managed"
local ok, err = xpcall(function()
  -- Home Manager links individual files out of a writable config directory.
  vim.env.XDG_CONFIG_HOME = fixture .. "/config"
  local config = vim.fn.stdpath("config")
  local plugins = config .. "/lua/plugins"
  vim.fn.mkdir(plugins, "p")
  vim.fn.mkdir(managed, "p")
  local source = managed .. "/store.lua"
  assert(vim.uv.fs_copyfile("nvim-pack/lua/plugins/store.lua", source))
  assert(vim.uv.fs_symlink(source, plugins .. "/store.lua"))
  assert(vim.fn.setfperm(managed, "r-x------") == 1)

  vim.o.columns = 120
  vim.o.lines = 40
  dofile(plugins .. "/store.lua").config()

  local list = assert(require("store.ui.list").new({
    width = 60, height = 20, row = 0, col = 0,
    repository_renderer = function() end,
    keymaps_applier = function() end,
    keymaps_applier_install = function() end,
  }))
  local snippet = 'return { "folke/todo-comments.nvim" }'
  list:render_install({ name = "todo-comments.nvim" }, snippet, "vim.pack")
  local buf = list.state.buf.install_id
  local path = plugins .. "/todo-comments.lua"
  local function save_header()
    return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
  end
  assert(vim.wait(100, function()
    return save_header() == "-- Save path: " .. path
  end), "Expected Store to save in the active config, got " .. tostring(save_header()))
  vim.api.nvim_buf_call(buf, function() vim.cmd.write() end)
  assert(vim.deep_equal(vim.fn.readfile(path), { snippet }), "Store did not write the spec")
  assert(require("zpack.import").module_in(config, "plugins.todo-comments") == path:sub(1, -5))
end, debug.traceback)
vim.fn.setfperm(managed, "rwx------")
vim.fn.delete(fixture, "rf")
assert(ok, err)
print("ok: Store saves a zpack spec alongside symlinked Neovim config files")
