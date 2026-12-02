-- Loads the addon the way the game does: every file listed in LevelPath.toc, in order, each called
-- with (addonName, namespace). Each call returns a fresh namespace, so tests never share state.
local M = {}

M.ROOT = "addon/LevelPath/"
M.TOC = M.ROOT .. "LevelPath.toc"

---Files listed in a .toc, in order, with forward slashes.
function M.tocFiles(tocPath)
  local files = {}
  local handle = assert(io.open(tocPath or M.TOC, "r"))
  for line in handle:lines() do
    line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
    if line ~= "" and not line:match("^#") then
      files[#files + 1] = (line:gsub("\\", "/"))
    end
  end
  handle:close()
  return files
end

---Directives (## Key: Value) from a .toc.
function M.tocDirectives(tocPath)
  local directives = {}
  local handle = assert(io.open(tocPath or M.TOC, "r"))
  for line in handle:lines() do
    local key, value = line:gsub("\r$", ""):match("^##%s*([^:]+):%s*(.-)%s*$")
    if key then
      directives[key] = value
    end
  end
  handle:close()
  return directives
end

---Load the addon into a fresh namespace.
---@param opts {globals: table|nil, upTo: string|nil}|nil
---  globals: extra globals visible while files load (CreateFrame is absent unless given, so the
---  bootstrap does not auto-boot); upTo: stop after loading this file.
---@return table namespace
function M.load(opts)
  opts = opts or {}
  local ns = {}
  local env = setmetatable(opts.globals or {}, { __index = _G })
  for _, rel in ipairs(M.tocFiles()) do
    local chunk = assert(loadfile(M.ROOT .. rel))
    setfenv(chunk, env)
    chunk("LevelPath", ns)
    if opts.upTo and rel == opts.upTo then
      break
    end
  end
  return ns
end

---Lua files under the addon folder (relative, forward slashes), found without external libraries.
function M.luaFilesOnDisk()
  local files = {}
  local isWindows = package.config:sub(1, 1) == "\\"
  local cmd = isWindows and ('dir /b /s /a-d "' .. M.ROOT:gsub("/", "\\") .. '*.lua"')
    or ('find "' .. M.ROOT .. '" -type f -name "*.lua"')
  local pipe = assert(io.popen(cmd))
  for path in pipe:lines() do
    path = path:gsub("\\", "/")
    local rel = path:match("addon/LevelPath/(.+)$")
    if rel then
      files[#files + 1] = rel
    end
  end
  pipe:close()
  table.sort(files)
  return files
end

function M.readFile(path)
  local handle = assert(io.open(path, "r"))
  local text = handle:read("*a")
  handle:close()
  return text
end

return M
