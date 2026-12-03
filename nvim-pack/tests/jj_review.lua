-- NVIM_APPNAME=nvim-pack nvim --headless -u NONE -l nvim-pack/tests/jj_review.lua
local config = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
for _, plugin in ipairs({ "diffview-plus.nvim", "jj.nvim" }) do
	vim.cmd.packadd(plugin)
end
local diffview = dofile(config .. "/lua/plugins/diffview.lua")
diffview.config(nil, diffview.opts)
dofile(config .. "/lua/plugins/jj.lua").config()

local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
local function jj(...)
	local argv = { "jj", "--no-pager", "--config", 'user.name="Test"', "--config", 'user.email="test@example.com"' }
	vim.list_extend(argv, { ... })
	local result = vim.system(argv, { cwd = root, text = true }):wait()
	assert(result.code == 0, result.stderr)
	return vim.trim(result.stdout)
end
local function rev(revset, field)
	return jj("log", "--no-graph", "-r", revset, "-T", field or "commit_id")
end

local function test()
	jj("git", "init", "--no-colocate")
	vim.cmd.cd(root)
	local path = root .. "/review.txt"
	vim.fn.writefile({ "base" }, path)
	jj("commit", "-m", "base")
	vim.fn.writefile({ "oldest selected change" }, root .. "/lower.txt")
	jj("commit", "-m", "oldest selected change")
	vim.fn.writefile({ "base", "reviewed change" }, path)
	jj("commit", "-m", "reviewed change")
	local previous_working_copy = rev("@", "change_id")
	local base, oldest, tip = rev("@---"), rev("@--"), rev("@-")

	-- Supply log rows through jj.nvim's actual selection parser and keymap.
	local log_buf = vim.api.nvim_create_buf(false, true)
	require("jj.ui.terminal").state.buf = log_buf
	vim.api.nvim_set_current_buf(log_buf)
	vim.api.nvim_buf_set_lines(log_buf, 0, -1, false, { "○ " .. tip, "○ " .. oldest, "│  oldest selected change" })
	require("jj.core.buffer").set_keymaps(log_buf, require("jj.cmd.log").log_keymaps())

	local working_file = vim.fn.bufadd(path)
	vim.fn.bufload(working_file)
	vim.api.nvim_buf_set_lines(working_file, -1, -1, false, { "unsaved work" })
	vim.cmd("normal! gg")
	vim.api.nvim_feedkeys("D", "mx", false)
	local lib = require("diffview.lib")
	local snapshot = assert(lib.get_current_view(), "expected read-only review when a repo buffer is unsaved")
	assert(vim.wait(5000, function()
		return snapshot.initialized
	end), "expected the snapshot to load")
	assert(snapshot.left.commit == oldest, "a single-revision review must use its parent as the baseline")
	assert(rev("@", "change_id") == previous_working_copy, "unsaved work must prevent checkout")
	assert(vim.bo[working_file].modified, "unsaved work must remain in the buffer")
	vim.cmd.DiffviewClose()
	vim.api.nvim_buf_delete(working_file, { force = true })

	local function review_selection(selection)
		vim.cmd("normal! " .. selection)
		assert(vim.fn.mode() == "V", "expected visual line selection")
		vim.api.nvim_feedkeys("D", "mx", false)
		local view = assert(lib.get_current_view(), "expected Diffview to open")
		assert(rev("@-") == tip, "the new working copy must be a child of the newest selected revision")
		assert(rev("@", "change_id") ~= previous_working_copy, "expected a separate change")
		assert(vim.wait(5000, function()
			local paths = vim.tbl_map(function(entry)
				return entry.path
			end, view.panel:ordered_file_list())
			return vim.tbl_contains(paths, "lower.txt") and vim.tbl_contains(paths, "review.txt")
		end), "expected changes from both selected revisions in the review")
		assert(view.left.commit == base, "the baseline must be the parent of the oldest selected revision")
		return view
	end

	review_selection("GVgg")
	vim.cmd.DiffviewClose()
	vim.api.nvim_buf_set_lines(log_buf, 0, -1, false, { "○ " .. oldest, "│  oldest selected change", "○ " .. tip })
	vim.b[log_buf].jj_log_reversed = true
	local view = review_selection("ggjVj")
	local entry = vim.iter(view.panel:ordered_file_list()):find(function(file)
		return file.path == "review.txt"
	end)
	view:set_file(assert(entry), true, true)
	assert(vim.wait(5000, function()
		local buf = vim.fn.bufnr(path)
		return buf ~= -1 and vim.bo[buf].modifiable and #vim.fn.win_findbuf(buf) > 0
	end), "expected the real working file to be visible and editable")

	local buf = vim.fn.bufnr(path)
	vim.api.nvim_buf_set_lines(buf, -1, -1, false, { "follow-up fix" })
	vim.api.nvim_buf_call(buf, function()
		vim.cmd.write()
	end)
	assert(jj("file", "show", "-r", "@-", "review.txt") == "base\nreviewed change", "reviewed commit was changed")
	assert(jj("file", "show", "-r", "@", "review.txt") == "base\nreviewed change\nfollow-up fix")
end

local ok, err = xpcall(test, debug.traceback)
if require("diffview.lib").get_current_view() then
	vim.cmd.DiffviewClose()
end
vim.cmd.cd(vim.fn.fnamemodify(config, ":h"))
for _, buf in ipairs(vim.api.nvim_list_bufs()) do
	if vim.fs.relpath(root, vim.api.nvim_buf_get_name(buf)) then
		vim.api.nvim_buf_delete(buf, { force = true })
	end
end
vim.fn.delete(root, "rf")
if not ok then
	error(err)
end
print("JJ follow-up review passed")
