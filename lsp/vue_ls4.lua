local function api_connection(_, _, ctx)
  local vue = assert(vim.lsp.get_client_by_id(ctx.client_id))
  local typescript
  vim.wait(10000, function()
    typescript = vim.iter(vim.lsp.get_clients { name = "tsgo" }):find(
      function(client) return client.config.root_dir == vue.config.root_dir end
    )
    return typescript ~= nil
  end, 50)

  local response = typescript and typescript:request_sync("custom/initializeAPISession", vim.empty_dict(), 10000)
  if not response or response.err then
    return nil,
      response and response.err
        or vim.lsp.rpc.rpc_response_error(-32603, "TypeScript 7 language server is not ready")
  end

  return {
    pipe = response.result.pipe,
    packageJsonPath = vim.fn.expand "$MASON/packages/tsc/node_modules/typescript/package.json",
  }
end

return {
  cmd = { vim.fn.expand "$MASON/bin/vue-language-server-v4", "--stdio" },
  filetypes = { "vue" },
  handlers = { ["vue/typescriptApiConnection"] = api_connection },
  root_dir = function(bufnr, on_dir)
    if vim.fn.executable(vim.fn.expand "$MASON/bin/tsc") == 0 then return end
    if vim.fn.executable(vim.fn.expand "$MASON/bin/vue-language-server-v4") == 0 then
      vim.notify_once("Install Vue support with :MasonInstall vue-language-server-v4", vim.log.levels.WARN)
      return
    end
    on_dir(Chiruno.func.tsRoot(bufnr))
  end,
}
