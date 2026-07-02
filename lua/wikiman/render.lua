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

local SYMBOLS = {
	infty = "∞",
	pi = "π",
	cdot = "·",
	times = "×",
	pm = "±",
	leq = "≤",
	le = "≤",
	geq = "≥",
	ge = "≥",
	neq = "≠",
	ne = "≠",
	approx = "≈",
	equiv = "≡",
	propto = "∝",
	sum = "Σ",
	prod = "Π",
	int = "∫",
	partial = "∂",
	alpha = "α",
	beta = "β",
	gamma = "γ",
	delta = "δ",
	epsilon = "ε",
	varepsilon = "ε",
	theta = "θ",
	lambda = "λ",
	mu = "μ",
	sigma = "σ",
	phi = "φ",
	varphi = "φ",
	omega = "ω",
	Gamma = "Γ",
	Delta = "Δ",
	Theta = "Θ",
	Lambda = "Λ",
	Sigma = "Σ",
	Phi = "Φ",
	Omega = "Ω",
	to = "→",
	rightarrow = "→",
	mapsto = "↦",
	["in"] = "∈",
	subset = "⊂",
	cup = "∪",
	cap = "∩",
	ldots = "…",
	dots = "…",
	cdots = "⋯",
	sim = "~",
	log = "log",
	ln = "ln",
	exp = "exp",
	sin = "sin",
	cos = "cos",
	tan = "tan",
	max = "max",
	min = "min",
	lim = "lim",
	mod = "mod",
	bmod = "mod",
}

-- Wikipedia templates emit invisible formatting characters. Word joiners
-- (U+2060) come in pairs around inline math like 22/7, so those become
-- formula sentinels for highlighting. The rest is stripped: soft hyphen,
-- zero-width space, stray joiners, the invisible math operators
-- U+2061-U+2064, and the BOM.
local function preprocess(s)
	s = s:gsub("\226\129\160([^\n]-)\226\129\160", "\1%1\2")
	return (s:gsub("\194\173", ""):gsub("\226\128\139", ""):gsub("\226\129[\160-\164]", ""):gsub("\239\187\191", ""))
end

-- Strip the outer braces of a %b{} capture.
local function unbrace(braced)
	return vim.trim(braced:sub(2, -2))
end

-- Parenthesize unless the expression is a single simple token.
local function group(s)
	if s:find("[%s+%-*/=^_]") then
		return "(" .. s .. ")"
	end
	return s
end

-- Best-effort conversion of Wikipedia's formula LaTeX into readable text.
local function latex_to_text(tex)
	local s = tex
	s = s:gsub("\\left%s*", ""):gsub("\\right%s*", "")
	s = s:gsub("\\operatorname%s*(%b{})", unbrace)
	s = s:gsub("\\math%a+%s*(%b{})", unbrace)
	s = s:gsub("\\text%s*(%b{})", unbrace)
	repeat
		local before = s
		s = s:gsub("\\[td]?frac%s*(%b{})%s*(%b{})", function(a, b)
			return group(unbrace(a)) .. "/" .. group(unbrace(b))
		end)
		s = s:gsub("\\sqrt%s*(%b{})", function(a)
			return "sqrt(" .. unbrace(a) .. ")"
		end)
	until s == before
	s = s:gsub("([_^])%s*(%b{})", function(op, a)
		return op .. group(unbrace(a))
	end)
	s = s:gsub("\\[,;:!]", " ")
	s = s:gsub("\\(%a+)", function(cmd)
		return " " .. (SYMBOLS[cmd] or cmd) .. " "
	end)
	s = s:gsub("[{}]", "")
	s = s:gsub("%s*([=/_^])%s*", "%1")
	s = s:gsub("%s+", " ")
	return vim.trim(s)
end

-- Turn a TextExtracts plain-text article into man-page style lines.
-- Returns the lines and a list of { row = 0-indexed line, group = hl group }.
--
-- Formulas arrive as a dump of indented lines (the exploded MathML symbols)
-- followed by the LaTeX source in a {\displaystyle ...} block. Only the LaTeX
-- is kept, converted to readable text and spliced back into the sentence.
function M.render(title, extract, opts)
	local width = opts.width
	local tag = title:upper() .. "(WIKI)"
	local lines = { layout(tag, "Wikipedia", tag, width), "" }
	local hls = { { row = 0, group = "Comment" } }

	local para, after_math = {}, false
	-- Formulas are bracketed with \1/\2 sentinel bytes so their positions
	-- survive word-wrapping; here they become column ranges for highlighting.
	local function flush()
		after_math = false
		if #para == 0 then
			return
		end
		local text = table.concat(para, " "):gsub("%s+([,.;:!?])", "%1")
		local in_math = false
		for _, wline in ipairs(wrap(text, width, INDENT)) do
			local clean, spans = "", {}
			local start = in_math and INDENT or nil
			for i = 1, #wline do
				local c = wline:sub(i, i)
				if c == "\1" then
					start = #clean
				elseif c == "\2" then
					if start then
						table.insert(spans, { start, #clean })
					end
					start = nil
				else
					clean = clean .. c
				end
			end
			in_math = start ~= nil
			if start then
				table.insert(spans, { start, #clean })
			end
			table.insert(lines, clean)
			for _, sp in ipairs(spans) do
				table.insert(hls, { row = #lines - 1, col = sp[1], end_col = sp[2], group = "WikimanMath" })
			end
		end
		table.insert(lines, "")
		para = {}
	end

	for _, raw in ipairs(vim.split(preprocess(extract), "\n")) do
		local eq, heading = raw:match("^(=+)%s*(.-)%s*=+%s*$")
		if eq and heading and heading ~= "" then
			flush()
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
		elseif raw:match("^%s%s") then
			-- lines indented by 2+ spaces only occur in formula dumps
			local braced = raw:match("^%s*(%b{})%s*$")
			local tex = braced and braced:match("^{\\[a-z]*style%s*(.*)}$")
			if tex then
				local formula = latex_to_text(tex)
				if formula ~= "" then
					table.insert(para, "\1" .. formula .. "\2")
					after_math = true
				end
			end
		elseif vim.trim(raw) == "" then
			flush()
		else
			-- a single leading space marks text resuming after a formula;
			-- lowercase or punctuation right after one does too
			local line = raw:gsub("^ ", "")
			local continues = (raw:match("^ ") and #para > 0) or (after_math and line:match("^[%l,;:.%)%]]"))
			if not continues then
				flush()
			end
			table.insert(para, line)
			after_math = false
		end
	end
	flush()

	if lines[#lines] ~= "" then
		table.insert(lines, "")
	end
	table.insert(lines, layout("Wikipedia", os.date("%Y-%m-%d"), tag, width))
	table.insert(hls, { row = #lines - 1, group = "Comment" })
	return lines, hls
end

return M
