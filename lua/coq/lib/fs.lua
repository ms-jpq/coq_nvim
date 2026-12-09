local lib = require "coq.lib"

local M = {}

local normalize_separators = function(path)
  return lib.is_windows and (string.gsub(path, "\\", "/")) or path
end

---@param path string
---@return string
M.dirname = function(path)
  path = normalize_separators(path)
  if lib.is_windows and string.match(path, "^%a:/?$") then
    return path
  end
  local head = string.match(path, "^(.*)/")
  if not head then
    return "."
  end
  if string.match(head, "^/*$") then
    return string.match(path, "^/+")
  end
  head = string.gsub(head, "/+$", "")
  return lib.is_windows and string.match(head, "^%a:$") and head .. "/" or head
end

---@param path string
---@return string
M.basename = function(path)
  path = normalize_separators(path)
  if lib.is_windows and string.match(path, "^%a:/?$") then
    return ""
  end
  return string.match(path, "[^/]*$")
end

return M
