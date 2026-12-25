function Chiruno.func.tsRoot(bufnr)
  local path = vim.api.nvim_buf_get_name(bufnr)
  if path == "" then return vim.fn.getcwd() end
  local package_path = path:gsub("/node_modules/.*", "")
  local root = vim.fs.root(package_path, "package.json")
    or vim.fs.root(package_path, { "tsconfig.json", "jsconfig.json", ".git" })
    or vim.fn.getcwd()
  local project = vim.fs.root(package_path, { { "tsconfig.json", "jsconfig.json" } })
  if project and project ~= root and vim.fs.relpath(root, project) then
    if require("lsp.vue_mapper").separate_project(root, project) then return project end
  end
  return root
end

return Chiruno.func.tsRoot
