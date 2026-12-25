function Chiruno.func.tsRoot(bufnr)
  local path = vim.api.nvim_buf_get_name(bufnr):gsub("/node_modules/.*", "")
  if path == "" then return vim.fn.getcwd() end
  return vim.fs.root(path, "package.json")
    or vim.fs.root(path, { "tsconfig.json", "jsconfig.json", ".git" })
    or vim.fn.getcwd()
end

return Chiruno.func.tsRoot
