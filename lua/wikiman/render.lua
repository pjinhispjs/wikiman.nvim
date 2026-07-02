local M = {}

local INDENT = 7

local SPAN_GROUP = {
	["\1"] = "WikimanMath",
	["\3"] = "WikimanLink",
	["\4"] = "WikimanCode",
	["\5"] = "WikimanCitation",
}

local function wrap(text, width, first_prefix, cont_prefix)
	local lines = {}
	local line, prefix = nil, first_prefix
	for word in text:gmatch("%S+") do
		if not line then
			line = prefix .. word
		elseif #line + 1 + #word > width then
			table.insert(lines, line)
			prefix = cont_prefix
			line = prefix .. word
		else
			line = line .. " " .. word
		end
	end
	if line then
		table.insert(lines, line)
	end
	return lines
end

-- Man-page style header/footer: left, centered middle, right-aligned right.
local function layout(left, mid, right, width)
	local gap = width - #left - #mid - #right
	if gap < 2 then
		return left
	end
	local lgap = math.floor(gap / 2)
	return left .. string.rep(" ", lgap) .. mid .. string.rep(" ", gap - lgap) .. right
end

local function ensure_blank(st)
	if st.lines[#st.lines] ~= "" then
		table.insert(st.lines, "")
	end
end

-- Wrap sentinel-marked text and convert the sentinels into column ranges.
-- links holds the target titles of \3 spans in order of appearance.
local function emit(st, text, first_prefix, cont_prefix, links)
	cont_prefix = cont_prefix or first_prefix
	local cur, target -- span group and link target still open from the previous line
	local wrapped = wrap(text, st.width, first_prefix, cont_prefix)
	for i, wline in ipairs(wrapped) do
		local clean, spans = "", {}
		local start = cur and #(i == 1 and first_prefix or cont_prefix) or nil
		for j = 1, #wline do
			local c = wline:sub(j, j)
			local g = SPAN_GROUP[c]
			if g then
				cur = g
				target = c == "\3" and links and table.remove(links, 1) or nil
				start = #clean
			elseif c == "\2" then
				if cur and start then
					table.insert(spans, { start, #clean, cur, target })
				end
				cur = nil
				target = nil
				start = nil
			else
				clean = clean .. c
			end
		end
		if cur and start then
			table.insert(spans, { start, #clean, cur, target })
		end
		table.insert(st.lines, clean)
		for _, sp in ipairs(spans) do
			if sp[2] > sp[1] then
				table.insert(st.hls, {
					row = #st.lines - 1,
					col = sp[1],
					end_col = sp[2],
					group = sp[3],
					target = sp[4],
				})
			end
		end
	end
end

-- Word-wrap a table cell to a column display width, hard-splitting
-- words that do not fit on their own line.
local function wrap_cell(text, width)
	local dw = vim.fn.strdisplaywidth
	local lines, line = {}, ""
	local function push(word)
		local cand = line == "" and word or line .. " " .. word
		if dw(cand) <= width then
			line = cand
		else
			if line ~= "" then
				table.insert(lines, line)
			end
			while dw(word) > width do
				local head = vim.fn.strcharpart(word, 0, width)
				table.insert(lines, head)
				word = word:sub(#head + 1)
			end
			line = word
		end
	end
	for word in text:gmatch("%S+") do
		push(word)
	end
	if line ~= "" or #lines == 0 then
		table.insert(lines, line)
	end
	return lines
end

-- Draw a table as a box-drawing grid. Colspan cells render as merged
-- segments across their columns; border junctions follow the actual cell
-- boundaries of the rows above and below.
local function render_table(st, block)
	local dw = vim.fn.strdisplaywidth
	local grid, occ, ncols = {}, {}, 0
	local header_rows = 0
	for r, row in ipairs(block.rows) do
		grid[r] = grid[r] or {}
		occ[r] = occ[r] or {}
		local c = 1
		local all_header = #row > 0
		for _, cell in ipairs(row) do
			while occ[r][c] do
				c = c + 1
			end
			for rr = r, r + cell.rowspan - 1 do
				occ[rr] = occ[rr] or {}
				grid[rr] = grid[rr] or {}
				grid[rr][c] = { text = rr == r and cell.text or "", span = cell.colspan }
				for cc = c, c + cell.colspan - 1 do
					occ[rr][cc] = true
					if cc > c then
						grid[rr][cc] = { covered = true }
					end
				end
			end
			c = c + cell.colspan
			all_header = all_header and cell.header
		end
		ncols = math.max(ncols, c - 1)
		if all_header and header_rows == r - 1 then
			header_rows = r
		end
	end
	local nrows = #grid
	if nrows == 0 or ncols == 0 then
		return
	end
	for r = 1, nrows do
		for c = 1, ncols do
			grid[r][c] = grid[r][c] or { text = "", span = 1 }
		end
	end

	-- column widths from unmerged cells; merged content wraps to fit
	local colw = {}
	local total = 0
	for c = 1, ncols do
		local w = 1
		for r = 1, nrows do
			local cell = grid[r][c]
			if not cell.covered and (cell.span or 1) == 1 then
				w = math.max(w, dw(cell.text))
			end
		end
		colw[c] = w
		total = total + w
	end
	-- shrink the widest columns until the table fits (or columns get narrow)
	local avail = st.width - INDENT - (3 * ncols + 1)
	while total > avail do
		local mi = 1
		for c = 2, ncols do
			if colw[c] > colw[mi] then
				mi = c
			end
		end
		if colw[mi] <= 8 then
			break
		end
		colw[mi] = colw[mi] - 1
		total = total - 1
	end

	-- cell boundaries per row: brk[r][c] is true when a bar follows column c
	local brk = {}
	for r = 1, nrows do
		brk[r] = {}
		local c = 1
		while c <= ncols do
			c = c + math.min(grid[r][c].span or 1, ncols - c + 1)
			if c <= ncols then
				brk[r][c - 1] = true
			end
		end
	end
	local function banner(r)
		return ncols > 1 and next(brk[r]) == nil
	end

	ensure_blank(st)
	if block.caption and block.caption ~= "" then
		emit(st, block.caption, string.rep(" ", INDENT))
	end
	local ind = string.rep(" ", INDENT)

	local function border(above, below)
		local parts = {}
		for c = 1, ncols do
			table.insert(parts, string.rep("─", colw[c] + 2))
			if c < ncols then
				local a = above and brk[above][c]
				local b = below and brk[below][c]
				table.insert(parts, (a and b and "┼") or (a and "┴") or (b and "┬") or "─")
			end
		end
		local left = (above and below and "├") or (below and "┌") or "└"
		local right = (above and below and "┤") or (below and "┐") or "┘"
		table.insert(st.lines, ind .. left .. table.concat(parts) .. right)
		table.insert(st.hls, { row = #st.lines - 1, group = "WikimanTableBorder" })
	end

	local function draw_row(r)
		local segs = {}
		local height = 1
		local c = 1
		while c <= ncols do
			local span = math.min(grid[r][c].span or 1, ncols - c + 1)
			local w = -3
			for cc = c, c + span - 1 do
				w = w + colw[cc] + 3
			end
			local cell = wrap_cell(grid[r][c].text or "", w)
			table.insert(segs, { w = w, lines = cell })
			height = math.max(height, #cell)
			c = c + span
		end
		for k = 1, height do
			local parts = {}
			for _, seg in ipairs(segs) do
				local s = seg.lines[k] or ""
				table.insert(parts, " " .. s .. string.rep(" ", seg.w - dw(s)) .. " ")
			end
			table.insert(st.lines, ind .. "│" .. table.concat(parts, "│") .. "│")
		end
	end

	border(nil, 1)
	for r = 1, nrows do
		draw_row(r)
		if r == nrows then
			border(r, nil)
		elseif r == header_rows or banner(r) or banner(r + 1) then
			border(r, r + 1)
		end
	end
end

-- Turn layout blocks into man-page lines. Returns the lines and a list of
-- { row, col?, end_col?, group } highlight entries (0-indexed; entries
-- without cols cover the whole line).
function M.render(title, blocks, opts)
	local tag = title:upper() .. "(WIKI)"
	local st = {
		width = opts.width,
		lines = { layout(tag, "Wikipedia", tag, opts.width), "" },
		hls = { { row = 0, group = "Comment" } },
	}
	local body = string.rep(" ", INDENT)

	local prev
	for _, b in ipairs(blocks) do
		if b.type == "heading" then
			ensure_blank(st)
			if b.level <= 2 then
				table.insert(st.lines, b.text:upper())
			else
				table.insert(st.lines, string.rep(" ", (b.level - 2) * 3) .. b.text)
			end
			table.insert(st.hls, { row = #st.lines - 1, group = "Title" })
			table.insert(st.lines, "")
		elseif b.type == "para" then
			ensure_blank(st)
			local pfx = string.rep(" ", INDENT + (b.indent or 0))
			emit(st, b.text, pfx, nil, b.links)
		elseif b.type == "item" then
			if prev ~= "item" then
				ensure_blank(st)
			end
			local base = string.rep(" ", INDENT + (b.depth - 1) * 2)
			emit(
				st,
				b.text,
				base .. b.marker .. " ",
				base .. string.rep(" ", vim.fn.strdisplaywidth(b.marker) + 1),
				b.links
			)
		elseif b.type == "kv" then
			if prev ~= "kv" then
				ensure_blank(st)
			end
			if b.value == "" then
				emit(st, b.key, body)
				table.insert(st.hls, { row = #st.lines - 1, group = "Title" })
			else
				emit(st, b.value, body .. b.key .. ": ", body .. "  ")
			end
		elseif b.type == "pre" then
			ensure_blank(st)
			for _, l in ipairs(b.lines) do
				table.insert(st.lines, l == "" and "" or string.rep(" ", INDENT) .. l)
				table.insert(st.hls, { row = #st.lines - 1, group = "WikimanCode" })
			end
		elseif b.type == "table" then
			render_table(st, b)
		end
		prev = b.type
	end

	ensure_blank(st)
	table.insert(st.lines, layout("Wikipedia", os.date("%Y-%m-%d"), tag, opts.width))
	table.insert(st.hls, { row = #st.lines - 1, group = "Comment" })
	return st.lines, st.hls
end

return M
