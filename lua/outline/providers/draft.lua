local M = {
	name = "draft",
}

local SECTION = 2
local CONTEXT = 13

function M.supports_buffer(bufnr, config)
	local ft = vim.bo[bufnr].filetype
	if config and config.filetypes then
		for _, ft_check in ipairs(config.filetypes) do
			if ft_check == ft then
				return true
			end
		end
	end
	return ft == "draft"
end

function M.request_symbols(on_symbols, opts)
	local bufnr = vim.api.nvim_get_current_buf()
	local ok, parser = pcall(vim.treesitter.get_parser, bufnr, "draft")
	if not ok or not parser then
		return on_symbols({}, opts)
	end

	local tree = parser:parse()[1]
	if not tree then
		return on_symbols({}, opts)
	end

	local success, query = pcall(vim.treesitter.query.get, "draft", "outline")
	if not success or not query then
		return on_symbols({}, opts)
	end

	local items = {}

	for id, node in query:iter_captures(tree:root(), bufnr, 0, -1) do
		local capture_name = query.captures[id]
		local start_row = node:range()
		local text = vim.treesitter.get_node_text(node, bufnr)

		if capture_name == "section" then
			table.insert(items, {
				row = start_row,
				type = "section",
				symbol = {
					kind = SECTION,
					name = text,
					selectionRange = {
						start = { character = 0, line = start_row },
						["end"] = { character = 0, line = start_row },
					},
					range = {
						start = { character = 0, line = start_row },
						["end"] = { character = 0, line = start_row },
					},
					children = {},
				},
			})
		elseif capture_name == "context" or capture_name == "end_context" then
			table.insert(items, {
				row = start_row,
				type = capture_name,
				symbol = {
					kind = CONTEXT,
					name = text,
					selectionRange = {
						start = { character = 0, line = start_row },
						["end"] = { character = 0, line = start_row },
					},
					range = {
						start = { character = 0, line = start_row },
						["end"] = { character = 0, line = start_row },
					},
				},
			})
		end
	end

	table.sort(items, function(a, b)
		return a.row < b.row
	end)

	local symbols = {}
	local stack = {}

	local function add_to_current(sym)
		local parent = stack[#stack]
		if parent then
			parent.children = parent.children or {}
			table.insert(parent.children, sym)
		else
			table.insert(symbols, sym)
		end
	end

	for _, item in ipairs(items) do
		if item.type == "section" then
			add_to_current(item.symbol)
			table.insert(stack, item.symbol)
		elseif item.type == "context" then
			add_to_current(item.symbol)
		elseif item.type == "end_context" then
			add_to_current(item.symbol)
			table.remove(stack)
		end
	end

	on_symbols(symbols, opts)
end

return M
