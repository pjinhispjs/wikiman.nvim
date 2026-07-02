local failed = 0
local function check(cond, msg)
	if cond then
		print("ok - " .. msg)
	else
		failed = failed + 1
		print("FAIL - " .. msg)
	end
end

local notifications = {}
vim.notify = function(msg)
	table.insert(notifications, msg)
end
local function notified(pattern)
	for _, msg in ipairs(notifications) do
		if msg:find(pattern) then
			return true
		end
	end
	return false
end

local function buffer_text()
	return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), " "):gsub("%s+", " ")
end

-- Collect highlighted span texts by group from the current buffer.
local function highlights(group)
	local ns = vim.api.nvim_get_namespaces().wikiman
	local out = {}
	for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
		if m[4].hl_group == group and m[4].end_col then
			local line = vim.api.nvim_buf_get_lines(0, m[2], m[2] + 1, false)[1]
			table.insert(out, line:sub(m[3] + 1, m[4].end_col))
		end
	end
	return out
end

-- Opening an article renders a man-page style buffer
vim.cmd("Wiki Python (programming language)")
check(
	vim.wait(5000, function()
		return vim.bo.filetype == "wikiman"
	end),
	"article buffer opens with wikiman filetype"
)
check(
	vim.api.nvim_buf_get_name(0):find("wiki://Python %(programming language%)$") ~= nil,
	"buffer is named after the article"
)
check(vim.bo.modifiable == false, "buffer is read-only")

local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
check(lines[1]:find("PYTHON %(PROGRAMMING LANGUAGE%)%(WIKI%)") ~= nil, "man-style header line")
check(vim.tbl_contains(lines, "HISTORY"), "section heading is uppercased at column 0")
check(vim.tbl_contains(lines, "   Version compatibility"), "subsection heading is indented")

local wrapped, too_long = false, false
for _, l in ipairs(lines) do
	if l:find("^       %S") then
		wrapped = true
	end
	if #l > 78 then
		too_long = true
	end
end
check(wrapped, "body text is indented like a man page")
check(not too_long, "no line exceeds the configured width")

local text = buffer_text()
check(not text:find("fake{color", 1, true), "inline style tags are dropped")
check(text:find("indentation.[1] Python", 1, true), "citation indicator is kept inline")
check(text:find("python.org <https://www.python.org/>", 1, true), "external links show their URL")
check(text:find("[image: Guido van Rossum in 2006]", 1, true), "figures render caption or alt text")

-- Code renders highlighted; <pre> blocks keep their line structure
check(vim.tbl_contains(highlights("WikimanCode"), "print"), "inline code is highlighted")
check(vim.tbl_contains(highlights("WikimanLink"), "print()"), "code inside a link stays a whole link span")
check(vim.tbl_contains(lines, "       def greet():"), "pre blocks keep their lines verbatim")
check(vim.tbl_contains(lines, '           print("hello")'), "pre blocks keep leading indentation")

-- Tables render as box-drawing grids
check(text:find("Release history", 1, true), "table caption is shown")
check(text:find("│ Version │ Released │", 1, true), "table header row renders in a grid")
check(
	text:find("┌─────────┬──────────┐", 1, true),
	"table has box-drawing borders"
)
check(text:find("│ 3.x", 1, true) and text:find("│ ongoing", 1, true), "rowspan cells expand into the grid")
check(text:find("• Python Software Foundation", 1, true), "list items render with bullets")

check(vim.tbl_contains(highlights("WikimanLink"), "programming language"), "wiki links are highlighted")
check(vim.tbl_contains(highlights("WikimanCitation"), "[1]"), "citations are highlighted")

-- K follows the link under the cursor to its exact target
local wikins = vim.api.nvim_get_namespaces().wikiman
for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, wikins, 0, -1, { details = true })) do
	if m[4].hl_group == "WikimanLink" then
		local line = vim.api.nvim_buf_get_lines(0, m[2], m[2] + 1, false)[1]
		if line:sub(m[3] + 1, m[4].end_col) == "programming language" then
			vim.api.nvim_win_set_cursor(0, { m[2] + 1, m[3] })
			break
		end
	end
end
notifications = {}
vim.cmd("normal K")
check(
	vim.wait(5000, function()
		return notified("fetching Programming language")
	end),
	"K on a link opens its href target, not the visible word"
)
vim.wait(200, function()
	return false
end)

vim.fn.search("readability")
notifications = {}
vim.cmd("normal K")
check(
	vim.wait(5000, function()
		return notified("fetching readability")
	end),
	"K on plain text still falls back to the word under the cursor"
)
vim.wait(200, function()
	return false
end)

-- q closes the window
check(#vim.api.nvim_tabpage_list_wins(0) == 2, "article opened in a split")
vim.cmd("normal q")
check(#vim.api.nvim_tabpage_list_wins(0) == 1, "q closes the article window")

-- A missing article notifies with suggestions instead of opening a buffer
notifications = {}
require("wikiman").open("Missingno")
check(
	vim.wait(5000, function()
		return notified('no article "Missingno"')
	end),
	"missing article shows a warning"
)
check(notified("Did you mean: Python"), "warning includes search suggestions")

-- Formulas are collapsed into readable text
require("wikiman").open("Chudnovsky algorithm")
check(
	vim.wait(5000, function()
		return vim.api.nvim_buf_get_name(0):find("Chudnovsky") ~= nil
	end),
	"math article opens"
)
text = buffer_text()
check(not text:find("displaystyle"), "no raw LaTeX wrapper in output")
check(text:find("Heegner number d=-163, the j-function", 1, true), "inline formula spliced into sentence")
check(text:find("sqrt(163)", 1, true), "sqrt is rendered readably")
check(text:find("-640320^3", 1, true), "superscripts are rendered readably")
check(text:find("1/π=12 Σ_(k=0)^∞", 1, true), "fractions, sums and symbols are converted")
check(
	text:find("(3k)! where this converges rapidly. In practice it is fast.", 1, true),
	"text after a formula continues the sentence"
)
check(text:find("The series was published"), "new paragraph after formula stays separate")
check(not text:find("[\1\2\3\5]"), "no sentinel bytes leak into the buffer")
check(text:find("fractions such as 22/7.", 1, true), "invisible word joiners are stripped")
check(not text:find("\226\129\160"), "no U+2060 characters remain")

local math_texts = highlights("WikimanMath")
local highlighted = table.concat(math_texts, " ")
check(vim.tbl_contains(math_texts, "d=-163"), "inline formula is highlighted")
check(vim.tbl_contains(math_texts, "22/7"), "word-joiner fraction is highlighted")
check(vim.tbl_contains(math_texts, "π"), "texhtml inline math is highlighted")
check(highlighted:find("Σ_(k=0)^∞", 1, true) ~= nil, "display formula is highlighted")
check(not highlighted:find("Heegner", 1, true), "prose around formulas is not highlighted")
vim.cmd("normal q")

-- Command-line completion
local comp = require("wikiman").complete("Pyth", "Wiki Pyth")
check(comp[1] == "Python (programming language)", "completion suggests full titles")

comp = require("wikiman").complete("pro", "Wiki Python pro")
check(comp[1] == "(programming language)", "completion trims the already-typed prefix")

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("all tests passed")
os.exit(0)
