local MAX_LINES = 30000
local MAX_FILESIZE = 200 * 1024
local PARSERS = {
	"bash",
	"c",
	"cpp",
	"css",
	"csv",
	"dockerfile",
	"go",
	"gomod",
	"gotmpl",
	"gowork",
	"graphql",
	"html",
	"javascript",
	"json",
	"lua",
	"markdown",
	"markdown_inline",
	"psv",
	"python",
	"query",
	"ruby",
	"rust",
	"sql",
	"toml",
	"tsv",
	"tsx",
	"typescript",
	"vim",
	"vimdoc",
	"xml",
	"yaml",
}

local function disable_highlight(_, bufnr)
	local filename = vim.api.nvim_buf_get_name(bufnr)
	local ok, stat = pcall(vim.uv.fs_stat, filename)

	if ok and stat and stat.size > MAX_FILESIZE then
		return true
	end

	return vim.api.nvim_buf_line_count(bufnr) > MAX_LINES
end

local treesitter = require("nvim-treesitter")
local treesitter_group = vim.api.nvim_create_augroup("treesitter-start", { clear = true })

treesitter.setup({
	install_dir = vim.fn.stdpath("data") .. "/site",
})

if vim.fn.executable("tree-sitter") == 1 then
	treesitter.install(PARSERS)
end

vim.api.nvim_create_autocmd("FileType", {
	group = treesitter_group,
	callback = function(event)
		if disable_highlight(nil, event.buf) then
			return
		end

		pcall(vim.treesitter.start, event.buf)
	end,
})
