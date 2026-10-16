local config = require("src.config")

local strings = require("strings." .. config.language)

local i18n = {}

function i18n.t(key, vars)
  local s = strings[key]
  if s == nil then
    return "<" .. key .. ">"
  end
  if vars then
    s = s:gsub("{(%w+)}", function(k)
      local v = vars[k]
      return v ~= nil and tostring(v) or "{" .. k .. "}"
    end)
  end
  return s
end

return i18n
