local M = {}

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
function M.to_text(tex)
	local s = vim.trim(tex)
	if s:match("^%b{}$") == s then
		s = unbrace(s)
	end
	s = s:gsub("\\displaystyle%s*", ""):gsub("\\textstyle%s*", "")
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

return M
