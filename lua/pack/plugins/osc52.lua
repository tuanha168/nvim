local function is_raspberry_pi()
  local model_paths = {
    "/proc/device-tree/model",
    "/sys/firmware/devicetree/base/model",
  }

  for _, path in ipairs(model_paths) do
    if vim.fn.filereadable(path) == 1 then
      local ok, lines = pcall(vim.fn.readfile, path)
      if ok and #lines > 0 and table.concat(lines, " "):find("Raspberry Pi", 1, true) then
        return true
      end
    end
  end

  return false
end

if not is_raspberry_pi() then return end

local osc52 = require "vim.ui.clipboard.osc52"
local copied = {}

local function copy(reg)
  local send = osc52.copy(reg)
  return function(lines, regtype)
    copied[reg] = { lines, regtype }
    send(lines, regtype)
  end
end

local function paste(reg)
  return function() return copied[reg] or {} end
end

vim.g.clipboard = {
  name = "OSC 52 (copy only)",
  copy = { ["+"] = copy "+", ["*"] = copy "*" },
  paste = { ["+"] = paste "+", ["*"] = paste "*" },
}
