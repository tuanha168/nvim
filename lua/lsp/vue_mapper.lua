local M = {}
local fs = vim.fs
local P, S = vim.lpeg.P, vim.lpeg.S
local string_token = P '"' * (P "\\" * P(1) + (P(1) - S '"\\')) ^ 0 * P '"'
local comment = P "//" * (P(1) - S "\r\n") ^ 0 + P "/*" * (P(1) - P "*/") ^ 0 * P "*/"
local whitespace = (S " \r\t\n" + comment) ^ 0
local trailing_comma = (P "," * #(whitespace * S "]}")) / ""
local jsonc = vim.lpeg.Cs((string_token + comment + trailing_comma + P(1)) ^ 0)

local function read(path)
  local file = io.open(path, "rb")
  if not file then return false end
  local text = file:read "*a"
  file:close()
  return text or false
end

local function decode(text)
  if not text then return end
  local ok, data = pcall(vim.json.decode, jsonc:match((text:gsub("^\239\187\191", ""))), { skip_comments = true })
  if ok and type(data) == "table" and not vim.islist(data) then return data end
end

local function config_files(root)
  local files = {}
  for name, kind in fs.dir(root, { plain = true }) do
    if (kind == "file" or kind == "link") and name:match("^tsconfig.*%.json$") then
      files[#files + 1] = fs.joinpath(root, name)
    end
  end
  table.sort(files)
  return files
end

local function has_vue_files(dir)
  local ignored = { node_modules = true, [".git"] = true, [".nuxt"] = true, [".output"] = true, dist = true }
  for name, kind in fs.dir(dir, {
    depth = math.huge,
    skip = function(path) return not ignored[fs.basename(path)] end,
  }) do
    if (kind == "file" or kind == "link") and name:match("%.vue$") then return true end
  end
  return false
end

local function config_path(path)
  for _, candidate in ipairs { path, path .. ".json", path .. "/tsconfig.json" } do
    local stat = vim.uv.fs_stat(candidate)
    if stat and stat.type == "file" then return fs.normalize(candidate, { expand_env = false }) end
  end
end

local function extends_path(dir, specifier, read_config)
  if specifier:sub(1, 1) == "/" then return config_path(specifier) end
  if vim.startswith(specifier, "./") or vim.startswith(specifier, "../") then
    local path = fs.joinpath(dir, specifier)
    return config_path(path) or (specifier:match("%.json$") and fs.normalize(path, { expand_env = false }))
  end

  while true do
    local package = fs.joinpath(dir, "node_modules", specifier)
    if vim.uv.fs_stat(package) then
      local manifest = read_config(package .. "/package.json")
      if manifest and type(manifest.tsconfig) == "string" then
        return config_path(fs.joinpath(package, manifest.tsconfig))
      end
    end
    local path = config_path(package)
    if path then return path end
    local parent = fs.dirname(dir)
    if not parent or parent == dir then return end
    dir = parent
  end
end

local function workspace(root)
  local files, projects, mappers = {}, {}, {}
  local complete_workspace = true
  local function read_config(path)
    if files[path] == nil then files[path] = read(path) end
    return decode(files[path])
  end

  local function visit(path, project, ancestors)
    local config = path and not ancestors[path] and read_config(path)
    if not config then
      if project then complete_workspace = false end
      return false
    end
    if config.contentMappers ~= nil then mappers[path] = true end
    ancestors[path] = true
    local bases = config.extends
    if type(bases) == "string" then bases = { bases } end
    local complete = bases == nil or vim.islist(bases)
    local has_mapper = config.contentMappers ~= nil
    for _, base in ipairs(complete and bases or {}) do
      local resolved = type(base) == "string" and extends_path(fs.dirname(path), base, read_config)
      local valid, inherited = visit(resolved, false, ancestors)
      complete = complete and valid
      has_mapper = has_mapper or inherited
    end
    ancestors[path] = nil

    if project and not projects[path] then
      complete_workspace = complete_workspace and complete
      projects[path] = { config = config, has_mapper = has_mapper }
      for _, ref in ipairs(vim.islist(config.references) and config.references or {}) do
        if type(ref) == "table" and type(ref.path) == "string" then
          local target = ref.path:sub(1, 1) == "/" and ref.path or fs.joinpath(fs.dirname(path), ref.path)
          if vim.fn.isdirectory(target) == 1 then target = fs.joinpath(target, "tsconfig.json") end
          visit(config_path(target) or fs.normalize(target, { expand_env = false }), true, {})
        end
      end
    end
    return complete, has_mapper
  end

  local roots = config_files(root)
  local jsconfig = fs.joinpath(root, "jsconfig.json")
  files[jsconfig] = read(jsconfig)
  if files[jsconfig] then visit(jsconfig, true, {}) end
  for _, path in ipairs(roots) do
    visit(path, fs.basename(path) == "tsconfig.json", {})
  end

  local package_root = fs.root(root, "package.json") or root
  local package = read_config(fs.joinpath(package_root, "package.json")) or {}
  local vue = false
  for _, key in ipairs { "dependencies", "devDependencies", "peerDependencies" } do
    local deps = package[key]
    vue = vue or (type(deps) == "table" and (deps.vue or deps.nuxt or deps["@vitejs/plugin-vue"]))
  end

  local vue_root = vim.fn.expand "$MASON/packages/vue-language-server-v4/node_modules/@vue/language-server"
  local virtual_path = fs.joinpath(vue_root, "tsconfig.nvim-vue.json")
  local overlays = {}
  if
    complete_workspace
    and vim.fn.executable(vim.fn.expand "$MASON/bin/vue-language-server-v4") == 1
    and vim.uv.fs_stat(fs.joinpath(vue_root, "node_modules/@vue/content-mapper/package.json"))
    and not vim.uv.fs_stat(virtual_path)
  then
    for path, project in pairs(projects) do
      local config, name = project.config, fs.basename(path)
      local solution = vim.islist(config.references)
        and #config.references > 0
        and (not vim.islist(config.files) or #config.files == 0)
        and (not vim.islist(config.include) or #config.include == 0)
      local includes_vue = vim.iter({ config.include or {}, config.files or {} }):any(function(list)
        return vim.islist(list) and vim.iter(list):any(function(value)
          return type(value) == "string" and value:match("%.vue$")
        end)
      end)
      local dir = fs.dirname(path)
      local canonical = name == "tsconfig.json" or name == "jsconfig.json"
      local app = vue and (name == "tsconfig.app.json"
        or (canonical and (dir == package_root or (not solution and not project.has_mapper and has_vue_files(dir)))))
      if not project.has_mapper and not solution and (includes_vue or app) and fs.relpath(root, path) then
        local bases = type(config.extends) == "string" and { config.extends } or config.extends or {}
        config.extends = vim.list_extend({ virtual_path }, bases)
        overlays[path] = vim.json.encode(config)
      end
    end
  end

  local required = vim.tbl_extend("force", mappers, overlays)
  if not next(required) and not (vue and (not complete_workspace or not next(projects))) then return end
  return {
    files = files,
    roots = roots,
    overlays = overlays,
    required = required,
    virtual_path = virtual_path,
    vue_root = vue_root,
  }
end

function M.separate_project(root, project)
  local mapper = workspace(root)
  if not mapper or not next(mapper.required) then return false end
  for _, name in ipairs { "tsconfig.json", "jsconfig.json" } do
    local path = fs.joinpath(project, name)
    if not mapper.files[path] and vim.fn.filereadable(path) == 1 then return true end
  end
  return false
end

local function changed(root, mapper)
  for path, text in pairs(mapper.files) do
    if read(path) ~= text then return true end
  end
  return not vim.deep_equal(config_files(root), mapper.roots)
end

function M.cmd(dispatchers, config)
  local mapper = workspace(config.root_dir)
  if mapper then
    for path in vim.spairs(mapper.required) do
      if vim.secure.read(path) ~= mapper.files[path] then
        mapper = nil
        break
      end
    end
  end
  config._vue_mapper = mapper
  local env = config.cmd_env
  if mapper and next(mapper.overlays) then
    env = vim.tbl_extend("force", {}, env or {})
    local node_path = env.NODE_PATH or vim.env.NODE_PATH
    env.NODE_PATH = vim.fn.expand "$MASON/packages/tsc/node_modules"
      .. (node_path and node_path ~= "" and ":" .. node_path or "")
  end
  return vim.lsp.rpc.start({ vim.fn.expand "$MASON/bin/tsc", "--lsp", "--stdio" }, dispatchers, {
    cwd = config.cmd_cwd or config.root_dir,
    env = env,
    detached = config.detached,
  })
end

function M.before_init(params, config)
  local mapper = config._vue_mapper
  if not mapper or not next(mapper.required) then return end
  if changed(config.root_dir, mapper) then
    config._vue_mapper = nil
    return
  end
  params.initializationOptions = vim.tbl_extend("force", params.initializationOptions or {}, { runExternalCode = true })
  params.capabilities.workspace.workspaceEdit.documentChanges = false
  if next(mapper.overlays) then
    params.workspaceFolders = vim.list_extend(vim.deepcopy(params.workspaceFolders), {
      { uri = vim.uri_from_fname(mapper.vue_root), name = mapper.vue_root },
    })
  end
end

local function open(client, path, text)
  client:notify("textDocument/didOpen", {
    textDocument = { uri = vim.uri_from_fname(path), languageId = "jsonc", version = 1, text = text },
  })
end

local function guard_document_scope(client)
  local notify = client.notify
  local root = client.config.root_dir
  client.notify = function(self, method, params, bufnr)
    if method ~= "textDocument/didOpen" or not bufnr or Chiruno.func.tsRoot(bufnr) == root then
      return notify(self, method, params, bufnr)
    end

    vim.schedule(function()
      if not vim.api.nvim_buf_is_loaded(bufnr) then return end
      for _, attached in ipairs(vim.lsp.get_clients { bufnr = bufnr, _uninitialized = true }) do
        if (attached == client or attached.name == "vue_ls4") and attached.config.root_dir == root then
          vim.lsp.buf_detach_client(bufnr, attached.id)
        end
      end
      if vim.lsp.is_enabled("tsc") then
        vim.api.nvim_exec_autocmds("FileType", { group = "nvim.lsp.enable", buffer = bufnr })
      end
    end)
    return false
  end
end

function M.on_init(client)
  local mapper = client.config._vue_mapper
  if not mapper then return end
  if next(mapper.required) then guard_document_scope(client) end
  local root = client.config.root_dir
  local restart_if_changed = function()
    if client:is_stopped() or not changed(root, mapper) then return end
    client:_restart(true)
    for _, vue in ipairs(vim.lsp.get_clients { name = "vue_ls4", _uninitialized = true }) do
      if vue.config.root_dir == root and not vue:is_stopped() then vue:_restart(true) end
    end
  end
  local dirs = { [root] = true }
  mapper.watchers = {}
  for path, text in pairs(mapper.files) do
    local dir = fs.dirname(path)
    if not text and not vim.uv.fs_stat(dir) then
      local poll = vim.uv.new_fs_poll()
      if poll then
        poll:start(path, 1000, vim.schedule_wrap(restart_if_changed))
        table.insert(mapper.watchers, poll)
      end
    else
      dirs[dir] = true
    end
  end
  local pending
  for dir in pairs(dirs) do
    local watcher = vim.uv.new_fs_event()
    if watcher then
      local started = watcher:start(dir, {}, vim.schedule_wrap(function(_, name)
        if
          not name
          or name == fs.basename(dir)
          or mapper.files[fs.joinpath(dir, name)] ~= nil
          or (dir == root and name:match("^tsconfig.*%.json$"))
        then
          if pending and not pending:is_closing() then pending:close() end
          pending = vim.defer_fn(restart_if_changed, 250)
        end
      end))
      if started then
        table.insert(mapper.watchers, watcher)
      else
        watcher:close()
      end
    end
  end
  restart_if_changed()
  if client:is_stopped() or not next(mapper.overlays) then return end
  open(client, mapper.virtual_path, vim.json.encode {
    contentMappers = { { package = "@vue/content-mapper", extensions = { ".vue" } } },
  })
  for path, text in vim.spairs(mapper.overlays) do
    open(client, path, text)
  end
end

function M.on_exit(_, _, client_id)
  local client = vim.lsp.get_client_by_id(client_id)
  local mapper = client and client.config._vue_mapper
  for _, watcher in ipairs(mapper and mapper.watchers or {}) do
    watcher:close()
  end
end

return M
