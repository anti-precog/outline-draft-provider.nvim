local M = {
	name = "draft",
}

local SECTION_KINDS = { 2, 3, 4, 5, 6, 7 }
local CONTEXT = 13
local ns = vim.api.nvim_create_namespace("draft_outline_provider_hl")

local function kind_for_depth(depth)
	local idx = math.min(math.max(depth, 1), #SECTION_KINDS)
	return SECTION_KINDS[idx]
end

local function make_symbol(kind, text, start_row, with_children)
	local sym = {
		kind = kind,
		name = text,
		selectionRange = {
			start = { character = 0, line = start_row },
			["end"] = { character = 0, line = start_row },
		},
		range = {
			start = { character = 0, line = start_row },
			["end"] = { character = 0, line = start_row },
		},
	}
	if with_children then
		sym.children = {}
	end
	return sym
end

local function colorize_outline_buf(bufnr)
	if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
		return
	end
	vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)

	local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
	for row, line in ipairs(lines) do
		local prefix = line:match("^[ │├└─╴]*") or ""
		local indent = vim.fn.strdisplaywidth(prefix)
		local depth = math.min(math.max(math.floor(indent / 2) + 1, 1), 6)
		local text_start = line:find("[%w>%+<]")
		if text_start then
			vim.api.nvim_buf_set_extmark(bufnr, ns, row - 1, text_start - 1, {
				end_col = #line,
				hl_group = "@markup.heading." .. depth,
				priority = 200,
			})
		end
	end
end

local function attach_and_colorize()
	vim.schedule(function()
		for _, buf in ipairs(vim.api.nvim_list_bufs()) do
			if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "Outline" then
				colorize_outline_buf(buf)

				if not vim.b[buf].draft_outline_hl then
					vim.b[buf].draft_outline_hl = true
					vim.api.nvim_create_autocmd("TextChanged", {
						buffer = buf,
						callback = function()
							vim.schedule(function()
								colorize_outline_buf(buf)
							end)
						end,
					})
				end
			end
		end
	end)
end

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
		on_symbols({}, opts)
		return
	end

	local tree = parser:parse()[1]
	if not tree then
		on_symbols({}, opts)
		return
	end

	local success, query = pcall(vim.treesitter.query.get, "draft", "outline")
	if not success or not query then
		on_symbols({}, opts)
		return
	end

	local items = {}

	for id, node in query:iter_captures(tree:root(), bufnr, 0, -1) do
		local capture_name = query.captures[id]
		if capture_name == "section" or capture_name == "context" or capture_name == "end_context" then
			local start_row = node:range()
			local text = vim.treesitter.get_node_text(node, bufnr)
			table.insert(items, {
				row = start_row,
				type = capture_name,
				text = text,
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
			table.insert(parent.sym.children, sym)
		else
			table.insert(symbols, sym)
		end
	end

	for _, item in ipairs(items) do
		if item.type == "section" then
			local depth = #stack + 1
			local sym = make_symbol(kind_for_depth(depth), item.text, item.row, true)
			add_to_current(sym)
			table.insert(stack, { sym = sym, depth = depth })
		elseif item.type == "context" then
			local parent = stack[#stack]
			local kind = parent and kind_for_depth(parent.depth) or CONTEXT
			add_to_current(make_symbol(kind, item.text, item.row, false))
		elseif item.type == "end_context" then
			local parent = stack[#stack]
			local kind = parent and kind_for_depth(parent.depth) or CONTEXT
			add_to_current(make_symbol(kind, item.text, item.row, false))
			if parent then
				table.remove(stack)
			end
		end
	end

	on_symbols(symbols, opts)
	attach_and_colorize()
end

return M
