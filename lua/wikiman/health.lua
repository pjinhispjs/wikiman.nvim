local M = {}

function M.check()
	vim.health.start("wikiman")
	if vim.fn.has("nvim-0.10") == 1 then
		vim.health.ok("NeoVim 0.10+")
	else
		vim.health.error("NeoVim 0.10 or later is required")
	end
	if vim.fn.executable("curl") == 1 then
		vim.health.ok("curl found: " .. vim.fn.exepath("curl"))
	else
		vim.health.error("curl not found on $PATH", { "Install curl with your system package manager." })
	end
end

return M
