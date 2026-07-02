local api = require("wikiman.api")
local html = require("wikiman.html")
local render = require("wikiman.render")

local M = {}

M.config = {
	lang = "en",
	open = "split", -- split | vsplit | tab
	width = 78,
}

function M.setup(opts)
	M.config = vim.tbl_deep_extend("force", M.config, opts or {})
end

local ns = vim.api.nvim_create_namespace("wikiman")
local bufs = {} -- title -> bufnr, so reopening an article reuses its buffer
local link_targets = {} -- bufnr -> { extmark_id -> article title }

-- Title of the link whose extmark is under the cursor, if any.
local function link_at_cursor(buf)
	local targets = link_targets[buf]
	if not targets then
		return nil
	end
	local pos = vim.api.nvim_win_get_cursor(0)
	local at = { pos[1] - 1, pos[2] }
	for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, at, at, { overlap = true })) do
		if targets[m[1]] then
			return targets[m[1]]
		end
	end
end

local function open_window(buf)
	local cmd = ({
		split = "sbuffer",
		vsplit = "vertical sbuffer",
		tab = "tab sbuffer",
	})[M.config.open] or "sbuffer"
	vim.cmd(cmd .. " " .. buf)
	for opt, val in pairs({ number = false, relativenumber = false, list = false, wrap = false }) do
		vim.api.nvim_set_option_value(opt, val, { scope = "local", win = 0 })
	end
end

local function set_keymaps(buf)
	local opts = { buffer = buf, nowait = true, silent = true }
	vim.keymap.set("n", "q", function()
		if #vim.api.nvim_tabpage_list_wins(0) > 1 then
			vim.cmd("close")
		else
			vim.cmd("bdelete")
		end
	end, opts)
	vim.keymap.set("n", "K", function()
		M.open(link_at_cursor(buf) or vim.fn.expand("<cword>"))
	end, opts)
	vim.keymap.set("x", "K", function()
		local text =
			table.concat(vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = vim.fn.mode() }), " ")
		vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "n", false)
		M.open(text)
	end, opts)
end

local function display(page)
	local buf = bufs[page.title]
	if buf and vim.api.nvim_buf_is_valid(buf) then
		local win = vim.fn.bufwinid(buf)
		if win ~= -1 then
			vim.api.nvim_set_current_win(win)
		else
			open_window(buf)
		end
		return
	end

	buf = vim.api.nvim_create_buf(false, true)
	bufs[page.title] = buf
	vim.api.nvim_buf_set_name(buf, "wiki://" .. page.title)

	for group, target in pairs({
		WikimanMath = "Special",
		WikimanLink = "Underlined",
		WikimanCode = "String",
		WikimanCitation = "Comment",
		WikimanTableBorder = "Comment",
	}) do
		vim.api.nvim_set_hl(0, group, { link = target, default = true })
	end
	local blocks = html.to_blocks(page.html)
	local lines, hls = render.render(page.title, blocks, { width = M.config.width })
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	link_targets[buf] = {}
	for _, h in ipairs(hls) do
		if h.end_col then
			local id = vim.api.nvim_buf_set_extmark(buf, ns, h.row, h.col, { end_col = h.end_col, hl_group = h.group })
			if h.target then
				link_targets[buf][id] = h.target
			end
		else
			vim.api.nvim_buf_set_extmark(buf, ns, h.row, 0, { end_row = h.row + 1, hl_group = h.group })
		end
	end
	for b in pairs(link_targets) do
		if not vim.api.nvim_buf_is_valid(b) then
			link_targets[b] = nil
		end
	end

	vim.bo[buf].modifiable = false
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].filetype = "wikiman"
	set_keymaps(buf)
	open_window(buf)
end

function M.open(title)
	title = vim.trim(title or "")
	if title == "" then
		return vim.notify("wikiman: no article name given", vim.log.levels.WARN)
	end
	vim.notify("wikiman: fetching " .. title .. " ...")
	api.fetch(title, M.config.lang, function(page, err)
		if page then
			return display(page)
		end
		if err ~= "not_found" then
			return vim.notify("wikiman: " .. err, vim.log.levels.ERROR)
		end
		api.search(title, M.config.lang, function(suggestions)
			local msg = ('wikiman: no article "%s"'):format(title)
			if #suggestions > 0 then
				msg = msg .. ". Did you mean: " .. table.concat(vim.list_slice(suggestions, 1, 5), ", ")
			end
			vim.notify(msg, vim.log.levels.WARN)
		end)
	end)
end

-- Command-line completion. Searches on the full argument text, then trims the
-- part of each title the user already typed before the current word, since
-- Vim replaces only the current word with the chosen candidate.
function M.complete(arglead, cmdline)
	local args = cmdline and cmdline:match("^%s*%S+%s+(.*)$") or arglead
	if vim.trim(args) == "" then
		return {}
	end
	local titles = api.search_sync(args, M.config.lang)
	local before = args:sub(1, #args - #arglead):lower()
	local out = {}
	for _, t in ipairs(titles) do
		if before == "" then
			table.insert(out, t)
		elseif t:lower():sub(1, #before) == before then
			table.insert(out, t:sub(#before + 1))
		end
	end
	return out
end

return M
