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
