local function encode(s)
  return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function line_range()
  local from, to = vim.fn.line ".", vim.fn.line "."
  if vim.fn.mode():match "^[vV\22]" then
    from, to = math.min(vim.fn.line "v", to), math.max(vim.fn.line "v", to)
  end
  return from == to and (":L" .. from) or (":L" .. from .. "-L" .. to)
end

local function open_in_t3()
  local file = vim.api.nvim_buf_get_name(0)
  if file == "" then return vim.notify("Buffer has no file", vim.log.levels.WARN, { title = "T3" }) end
  local root = vim.fs.root(file, ".git")
  local remote = root and vim.trim(vim.fn.system { "git", "-C", root, "remote", "get-url", "origin" })
  local repo = root and vim.v.shell_error == 0 and Snacks.gitbrowse.get_repo(remote) or nil
  local path = repo and vim.fs.relpath(root, file) or file
  local url = "t3code://new?prompt=" .. encode("@" .. path .. " " .. line_range())
  if repo then url = url .. "&repo=" .. encode(repo) end
  local _, err = vim.ui.open(url)
  if err then vim.notify(err, vim.log.levels.ERROR, { title = "T3" }) end
end

require("which-key").add {
  { "<Leader>cc", open_in_t3, mode = { "n", "x" }, desc = "Open line/range in new T3 thread" },
}