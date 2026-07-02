if vim.g.loaded_wikiman then
	return
end
vim.g.loaded_wikiman = 1

vim.api.nvim_create_user_command("Wiki", function(opts)
	require("wikiman").open(opts.args)
end, {
	nargs = "+",
	complete = function(arglead, cmdline)
		return require("wikiman").complete(arglead, cmdline)
	end,
	desc = "Open a Wikipedia article as a man page",
})
