-- Plugin: NicolasGB/jj.nvim
-- Installed via store.nvim

local function selected_review_range()
	local buf = vim.api.nvim_get_current_buf()
	local lines, first = require("jj.utils").get_visual_selection(buf)
	if not lines then
		return
	end

	local parser = require("jj.core.parser")
	local revisions = parser.get_all_revsets(lines) or {}
	if not parser.get_revset(lines[1]) then
		-- A selection can start in a revision's description, below its graph row.
		for row = first - 1, 1, -1 do
			local rev = parser.get_revset(vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1])
			if rev then
				table.insert(revisions, 1, rev)
				break
			end
		end
	end

	if #revisions >= 2 then
		if vim.b[buf].jj_log_reversed then
			return { oldest = revisions[1], newest = revisions[#revisions] }
		end
		return { oldest = revisions[#revisions], newest = revisions[1] }
	end
end

local function open_range_snapshot(range)
	local get_commit_id = require("jj.utils").get_commit_id
	-- Diffview compares snapshots. Use the oldest revision's parent so its own changes are visible.
	local base = get_commit_id(string.format("parents(%s) | (%s & root())", range.oldest, range.oldest))
	if not base then
		return
	end
	local tip = get_commit_id(range.newest)
	if tip then
		vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "n", false)
		vim.cmd.DiffviewOpen(base .. ".." .. tip)
	end
end

local function enable_follow_up_review()
	local log = require("jj.cmd.log")
	local open_single_snapshot = log.handle_log_diff
	local runner = require("jj.core.runner")

	log.handle_log_diff = function()
		local previous_tab = vim.api.nvim_get_current_tabpage()
		local range = selected_review_range()
		if range then
			open_range_snapshot(range)
		else
			open_single_snapshot()
		end
		if vim.api.nvim_get_current_tabpage() == previous_tab then
			return
		end

		local view = require("diffview.lib").get_current_view()
		if not (view and view.adapter and view.adapter.config_key == "jj" and view.left and view.right) then
			return
		end
		local base, tip = view.left.commit, view.right.commit
		if not (base and tip and view.set_revs) then
			return
		end

		local root = view.adapter.ctx.toplevel
		for _, buf in ipairs(vim.api.nvim_list_bufs()) do
			local name = vim.api.nvim_buf_get_name(buf)
			if vim.bo[buf].modified and vim.bo[buf].buftype == "" and name ~= "" and vim.fs.relpath(root, name) then
				vim.notify(
					"Save or discard unsaved repo buffers before starting an editable JJ review.",
					vim.log.levels.WARN
				)
				return
			end
		end

		local _, ok = runner.execute({ "jj", "-R", root, "new", "--", tip }, "Could not create JJ follow-up change")
		if ok then
			vim.cmd.checktime()
			-- A single revision compares the fixed base to the working copy.
			view:set_revs(base)
		end
	end
end

return {
	"nicolasgb/jj.nvim",
	event = "VeryLazy",
	dependencies = {
		"folke/snacks.nvim", -- Optional, only needed if you use pickers

		-- One of these two if you want to use them as your diff backend

		-- "esmuellert/codediff.nvim",
	},

	config = function()
		local jj = require("jj")
		jj.setup({
			terminal = {
				cursor_render_delay = 10, -- Adjust if cursor position isn't restoring correctly
			},
			diff = {
				backend = "diffview",
			},
			cmd = {
				describe = {
					editor = {
						type = "buffer",
						keymaps = {
							close = { "q", "<Esc>", "<C-c>" }, -- Enable <Esc> in the editor
						},
					},
				},
				bookmark = {
					prefix = "",
				},
				keymaps = {
					-- Log buffer keymaps (set to nil to disable)
					log = {
						edit_immutable = "<S-CR>", -- Edit revision (ignore immutability)
						describe = "d", -- Describe revision under cursor
						diff = "<S-d>", -- Review the selected range in an editable follow-up change
						edit = "e", -- Edit revision under cursor
						new = "n", -- Create new change branching off
						new_after = "<C-n>", -- Create new change after revision
						new_after_immutable = "<S-n>", -- Create new change after (ignore immutability)
						redo = "u", -- Redo last undone operation
						abandon = "a", -- Abandon revision under cursor
						bookmark = "b", -- Create or move bookmark to revision under cursor
						fetch = "f", -- Fetch from remote
						push = "p", -- Push bookmark of revision under cursor
						push_all = "<S-p>", -- Push all changes to remote
						open_pr = "o", -- Open PR/MR for revision under cursor
						open_pr_list = "<S-o>", -- Open PR/MR by selecting from all bookmarks
						rebase = "r", -- Enter rebase mode targeting revision under cursor or selected revisions
						rebase_mode = {
							onto = { "<CR>", "o" }, -- Select revision under cursor as rebase onto destination
							after = "a", -- Rebase after revision under cursor
							before = "b", -- Rebase before revision under cursor
							onto_immutable = { "<S-CR>", "<S-o>" }, -- Select revision  as a rebase onto destination (ignore immutability)
							after_immutable = "<S-a>", -- Rebase after revision under cursor (ignore immutability)
							before_immutable = "<S-b>", -- Rebase before revision under cursor (ignore immutability)
							exit_mode = { "<Esc>", "<C-c>" }, -- Exit rebase mode
						},
						squash = "s", -- Enter squash mode targeting revision under cursor or selected revisions
						squash_mode = {
							into = "<CR>", -- Squash into revision under cursor
							into_immutable = "<S-CR>", -- Squash into revision under cursor (ignore immutability)
							exit_mode = { "<Esc>", "<C-c>" }, -- Exit squash mode
						},
						quick_squash = "<S-s>", -- Quick squash revision under cursor into its parent (ignore immutability)
						split = "<C-s>", -- Split the revision under cursor
						history = "<S-h>", -- Show a history-aware diff for the selected revision range
						change_revset = "<C-r>", -- Change the revset(s) being viewed in the log buffer
						tag_set = "<S-t>", -- Create a tag on the revision under cursor
						summary = "l", -- Show summary tooltip for revision under cursor
						select_next_revision = "gj", -- Move cursor to the next revision in the log
						select_prev_revision = "gk", -- Move cursor to the previous revision in the log
						summary_tooltip = {
							diff = "<S-d>", -- Diff file at this revision
							edit = "<CR>", -- Edit revision and open file
							edit_immutable = "<S-CR>", -- Edit revision (ignore immutability) and open file
						},
					},
				},
			},
			highlights = {
				editor = {
					-- Customize colors if desired
					modified = { fg = "#89ddff" },
				},
			},
		})

		enable_follow_up_review()

		-- Core commands
		local cmd = require("jj.cmd")
		vim.keymap.set("n", "<leader>jd", cmd.describe, { desc = "JJ describe" })
		vim.keymap.set("n", "<leader>jj", cmd.log, { desc = "JJ log" })
		vim.keymap.set("n", "<leader>je", cmd.edit, { desc = "JJ edit" })
		vim.keymap.set("n", "<leader>jn", cmd.new, { desc = "JJ new" })
		vim.keymap.set("n", "<leader>js", cmd.status, { desc = "JJ status" })
		vim.keymap.set("n", "<leader>sj", cmd.squash, { desc = "JJ squash" })
		vim.keymap.set("n", "<leader>ju", cmd.undo, { desc = "JJ undo" })
		vim.keymap.set("n", "<leader>jy", cmd.redo, { desc = "JJ redo" })
		vim.keymap.set("n", "<leader>jr", cmd.rebase, { desc = "JJ rebase" })
		vim.keymap.set("n", "<leader>jbc", cmd.bookmark_create, { desc = "JJ bookmark create" })
		vim.keymap.set("n", "<leader>jbd", cmd.bookmark_delete, { desc = "JJ bookmark delete" })
		vim.keymap.set("n", "<leader>jbm", cmd.bookmark_move, { desc = "JJ bookmark move" })
		vim.keymap.set("n", "<leader>jts", cmd.tag_set, { desc = "JJ tag set" })
		vim.keymap.set("n", "<leader>jtd", cmd.tag_delete, { desc = "JJ tag delete" })
		vim.keymap.set("n", "<leader>jtp", cmd.tag_push, { desc = "JJ tag push" })
		vim.keymap.set("n", "<leader>ja", cmd.abandon, { desc = "JJ abandon" })
		vim.keymap.set("n", "<leader>jf", cmd.fetch, { desc = "JJ fetch" })
		vim.keymap.set("n", "<leader>jp", cmd.push, { desc = "JJ push" })
		vim.keymap.set(
			"n",
			"<leader>jpr",
			cmd.open_pr,
			{ desc = "JJ open PR from bookmark in current revision or parent" }
		)
		vim.keymap.set("n", "<leader>jpl", function()
			cmd.open_pr({ list_bookmarks = true })
		end, { desc = "JJ open PR listing available bookmarks" })

		-- Diff commands
		local diff = require("jj.diff")
		vim.keymap.set("n", "<leader>df", function()
			diff.open_vdiff()
		end, { desc = "JJ diff current buffer" })
		vim.keymap.set("n", "<leader>dF", function()
			diff.open_hdiff()
		end, { desc = "JJ hdiff current buffer" })

		-- Pickers
		local picker = require("jj.picker")
		vim.keymap.set("n", "<leader>gj", function()
			picker.status()
		end, { desc = "JJ Picker status" })
		vim.keymap.set("n", "<leader>jgh", function()
			picker.file_history()
		end, { desc = "JJ Picker history" })

		-- Some functions like `log` can take parameters
		vim.keymap.set("n", "<leader>jL", function()
			cmd.log({
				revisions = "'all()'", -- equivalent to jj log -r ::
			})
		end, { desc = "JJ log all" })

		-- This is an alias i use for moving bookmarks its so good
		vim.keymap.set("n", "<leader>jt", function()
			cmd.j("tug")
			cmd.log({})
		end, { desc = "JJ tug" })
	end,
}
