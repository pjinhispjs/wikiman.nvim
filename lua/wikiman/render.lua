local M = {}

local INDENT = 7

local function wrap(text, width, indent)
	local prefix = string.rep(" ", indent)
	local lines = {}
	local line = prefix
	for word in text:gmatch("%S+") do
		if line == prefix then
			line = prefix .. word
		elseif #line + 1 + #word > width then
			table.insert(lines, line)
			line = prefix .. word
		else
			line = line .. " " .. word
		end
	end
	if line ~= prefix then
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

-- Turn a TextExtracts plain-text article into man-page style lines.
-- Returns the lines and a list of { row = 0-indexed line, group = hl group }.
function M.render(title, extract, opts)
	local width = opts.width
	local tag = title:upper() .. "(WIKI)"
	local lines = { layout(tag, "Wikipedia", tag, width), "" }
	local hls = { { row = 0, group = "Comment" } }

	for _, raw in ipairs(vim.split(extract, "\n")) do
		local eq, heading = raw:match("^(=+)%s*(.-)%s*=+%s*$")
		if eq and heading and heading ~= "" then
			if lines[#lines] ~= "" then
				table.insert(lines, "")
			end
			if #eq <= 2 then
				table.insert(lines, heading:upper())
			else
				table.insert(lines, "   " .. heading)
			end
			table.insert(hls, { row = #lines - 1, group = "Title" })
			table.insert(lines, "")
		elseif raw:match("%S") then
			vim.list_extend(lines, wrap(raw, width, INDENT))
			table.insert(lines, "")
		end
	end

	if lines[#lines] ~= "" then
		table.insert(lines, "")
	end
	table.insert(lines, layout("Wikipedia", os.date("%Y-%m-%d"), tag, width))
	table.insert(hls, { row = #lines - 1, group = "Comment" })
	return lines, hls
end

return M
