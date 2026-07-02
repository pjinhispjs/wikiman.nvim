if vim.g.loaded_wikiman then
	return
end
vim.g.loaded_wikiman = 1

if vim.fn.has("nvim-0.10") == 0 then
	vim.notify("wikiman.nvim requires NeoVim 0.10 or later", vim.log.levels.ERROR)
	return
end

vim.api.nvim_create_user_command("Wiki", function(opts)
	require("wikiman").open(opts.args)
end, {
	nargs = "+",
	complete = function(arglead, cmdline)
		return require("wikiman").complete(arglead, cmdline)
	end,
	desc = "Open a Wikipedia article as a man page",
})
