local ns = vim.api.nvim_create_namespace "nvim.multicursor"

local function has_cursors()
  return #vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { limit = 1 }) > 0
end

local dim_search = "Search:MultiCursorMatch,CurSearch:MultiCursorMatch,IncSearch:MultiCursorMatch"

local function continued()
  return has_cursors()
    or vim.deep_equal(vim.b.multicursor_last, vim.api.nvim_win_get_cursor(0))
end

local function refresh()
  if not has_cursors() and vim.bo.follow then vim.bo.follow = false end

  local active = continued()
  if active and vim.w.multicursor_winhl == nil then
    vim.w.multicursor_winhl = vim.wo.winhighlight
    vim.wo.winhighlight = vim.wo.winhighlight == "" and dim_search or vim.wo.winhighlight .. "," .. dim_search
  elseif not active and vim.w.multicursor_winhl ~= nil then
    vim.wo.winhighlight = vim.w.multicursor_winhl
    vim.w.multicursor_winhl = nil
  end
end

vim.api.nvim_create_autocmd({ "CursorMoved", "TextChanged", "InsertLeave", "BufEnter" }, {
  group = vim.api.nvim_create_augroup("multicursor_match", {}),
  callback = refresh,
})

vim.keymap.set("n", "<Esc>", function()
  vim.cmd.nohlsearch()
  if not (has_cursors() or vim.b.multicursor_last) then return end
  vim.api.nvim_buf_clear_namespace(0, ns, 0, -1)
  vim.b.multicursor_last = nil
  refresh()
end, { desc = "No highlight, clear multicursors" })

local function start(pattern)
  vim.fn.setreg("/", pattern)
  vim.v.hlsearch = 1
  vim.b.multicursor_last = vim.api.nvim_win_get_cursor(0)
  refresh()
end

local function cursor_extmark()
  local row, col = vim.pos.cursor(0):to_extmark()
  return row, col, #vim.api.nvim_buf_get_extmarks(0, ns, { row, col }, { row, col }, { limit = 1 }) > 0
end

local function on_cursor()
  local _, _, exists = cursor_extmark()
  return exists or vim.deep_equal(vim.b.multicursor_last, vim.api.nvim_win_get_cursor(0))
end

local function keep_cursor()
  local row, col, exists = cursor_extmark()
  if not exists then vim.api.nvim_buf_set_extmark(0, ns, row, col, {}) end
end

local function add_next()
  keep_cursor()
  vim.bo.follow = true
  vim.fn.search(vim.fn.getreg "/", "w")
  vim.b.multicursor_last = vim.api.nvim_win_get_cursor(0)
  refresh()
end

local function skip(key, flags)
  vim.keymap.set("n", key, function()
    if not continued() then return vim.cmd.normal { vim.v.count1 .. key, bang = true } end
    if on_cursor() then keep_cursor() end
    vim.bo.follow = false
    vim.fn.search(vim.fn.getreg "/", flags)
    refresh()
    vim.schedule(function() vim.bo.follow = true end)
  end, { desc = "Multicursor: move only the primary cursor to the match" })
end

skip("n", "w")
skip("N", "bw")

vim.keymap.set("n", "<C-e>", function()
  if continued() then
    if on_cursor() then return add_next() end
    vim.b.multicursor_last = vim.api.nvim_win_get_cursor(0)
    return refresh()
  end

  local word = vim.fn.expand "<cword>"
  if word == "" then return end

  local pattern = "\\V\\<" .. vim.fn.escape(word, "\\") .. "\\>"
  local lnum, col = unpack(vim.api.nvim_win_get_cursor(0))
  for _, match in ipairs(vim.fn.matchbufline("%", pattern, lnum, lnum)) do
    if match.byteidx + #match.text > col then
      vim.api.nvim_win_set_cursor(0, { lnum, match.byteidx })
      break
    end
  end
  start(pattern)
end, { desc = "Multicursor: word under cursor, then add next match" })

vim.keymap.set("x", "<C-e>", function()
  vim.cmd "normal! \27"
  local text = vim.fn.getregion(vim.fn.getpos "'<", vim.fn.getpos "'>", { type = vim.fn.visualmode() })
  vim.api.nvim_win_set_cursor(0, vim.api.nvim_buf_get_mark(0, "<"))
  start("\\V" .. table.concat(vim.tbl_map(function(line) return vim.fn.escape(line, "\\") end, text), "\\n"))
  add_next()
end, { desc = "Multicursor: keep selection, add next match" })
