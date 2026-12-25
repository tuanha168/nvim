local inlayHints = {
  includeInlayParameterNameHints = "all",
  includeInlayParameterNameHintsWhenArgumentMatchesName = false,
  includeInlayFunctionParameterTypeHints = true,
  includeInlayVariableTypeHintsWhenTypeMatchesName = false,
  includeInlayPropertyDeclarationTypeHints = true,
  includeInlayEnumMemberValueHints = true,
  -- includeInlayVariableTypeHints = true,
  -- includeInlayFunctionLikeReturnTypeHints = true,

  importModuleSpecifierPreference = "non-relative",
}

-- local home = os.getenv "HOME"

local function mappers_trusted(root)
  local found = false
  for _, tsconfig in ipairs(vim.fn.globpath(root, "tsconfig*.json", false, true)) do
    if
      vim.fn.filereadable(tsconfig) == 1
      and table.concat(vim.fn.readfile(tsconfig), "\n"):find('"contentMappers"%s*:')
    then
      if not vim.secure.read(tsconfig) then return false end
      found = true
    end
  end
  return found
end

local function vue_client(client)
  return vim.iter(vim.lsp.get_clients { name = "vue_ls4" }):find(
    function(vue) return vue.config.root_dir == client.config.root_dir end
  )
end

local function changedticks()
  return vim.iter(vim.api.nvim_list_bufs()):filter(vim.api.nvim_buf_is_loaded):fold({}, function(ticks, buf)
    ticks[buf] = vim.api.nvim_buf_get_changedtick(buf)
    return ticks
  end)
end

local function wrap_rename(client)
  local request = client.request

  client.request = function(self, method, params, handler, bufnr)
    local prepare = method == "textDocument/prepareRename"
    local vue = (prepare or method == "textDocument/rename") and vue_client(self)
    if not vue then return request(self, method, params, handler, bufnr) end

    if not bufnr or bufnr == 0 then bufnr = vim.api.nvim_get_current_buf() end
    handler = handler or vim.lsp.handlers[method]
    local ctx = { method = method, client_id = self.id, bufnr = bufnr, params = params }

    if vim.bo[bufnr].filetype == "vue" then
      local response = vue:request_sync(
        "vue/renameStart",
        { textDocument = params.textDocument, position = params.position },
        10000,
        bufnr
      )
      if response and response.err then
        handler(response.err, nil, ctx)
        return true
      end
      local start = response and response.result
      if type(start) == "table" then
        if prepare then
          handler(nil, { range = start.range, placeholder = start.placeholder }, ctx)
          return true
        end
        params = vim.tbl_extend("force", params, {
          textDocument = { uri = start.start.uri },
          position = start.start.position,
        })
      end
    end

    if prepare then return request(self, method, params, handler, bufnr) end

    local ticks = changedticks()
    return request(self, method, params, function(err, edit, context, config)
      if err or not edit or not edit.changes then return handler(err, edit, context, config) end
      local completion = vim.tbl_extend("force", params, { changes = edit.changes })
      vue:request("vue/completeRename", completion, function(vue_err, completed)
        for buf, tick in pairs(ticks) do
          if vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_changedtick(buf) ~= tick then
            return vim.notify("Rename dropped: a document changed meanwhile", vim.log.levels.WARN)
          end
        end
        if vue_err then vim.notify("Templates may still have the old name", vim.log.levels.WARN) end
        handler(nil, type(completed) == "table" and completed or edit, context, config)
      end, bufnr)
    end, bufnr)
  end
end

---@module "vim.lsp.client"
---@class vim.lsp.ClientConfig
return {
  cmd = { vim.fn.expand "$MASON/bin/tsc", "--lsp", "--stdio" },
  root_markers = { "tsconfig.json", "jsconfig.json", "package.json", ".git" },
  filetypes = {
    "javascript",
    "javascript.jsx",
    "javascriptreact",
    "typescript",
    "typescript.tsx",
    "typescriptreact",
    "vue",
  },
  compilerOptions = {
    noErrorTruncate = true,
  },
  -- init_options = {
  --   plugins = {
  --     {
  --       name = "@vue/typescript-plugin",
  --       location = vim.fn.expand "$MASON/packages/vue-language-server/node_modules/@vue/language-server/node_modules/@vue/typescript-plugin",
  --       languages = { "vue" },
  --     },
  --   },
  -- },
  capabilities = {
    general = { positionEncodings = { "utf-16" } },
  },
  before_init = function(params, config)
    if not mappers_trusted(config.root_dir) then return end
    params.initializationOptions = { runExternalCode = true }
    params.capabilities.workspace.workspaceEdit.documentChanges = false
  end,
  on_init = wrap_rename,
  settings = {
    typescript = {
      tsserver = {
        web = {
          projectWideIntellisense = {
            enabled = true,
          },
        },
      },
      inlayHints = vim.tbl_extend("force", inlayHints, {
        parameterNames = { enabled = "literals", suppressWhenArgumentMatchesName = true },
        parameterTypes = { enabled = true },
        variableTypes = { enabled = true },
        propertyDeclarationTypes = { enabled = true },
        functionLikeReturnTypes = { enabled = true },
        enumMemberValues = { enabled = true },
      }),
    },
    javascript = {
      inlayHints = inlayHints,
    },
  },
  root_dir = function(bufnr, on_dir)
    if vim.fn.executable(vim.fn.expand "$MASON/bin/tsc") == 0 then
      vim.notify_once("Install TypeScript with :MasonInstall tsc vue-language-server-v4", vim.log.levels.WARN)
      return
    end
    on_dir(Chiruno.func.tsRoot(bufnr))
  end,
  -- root_dir = function(bufnr, on_dir)
  --   if Chiruno.func.vueCheck("tsc", bufnr) ~= "tsc" then return end
  --   local root_markers = { "tsconfig.json", "jsconfig.json", "package.json", ".git" }
  --   on_dir(vim.fs.root(bufnr, root_markers) or vim.fn.getcwd())
  -- end,
}
