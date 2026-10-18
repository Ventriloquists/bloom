local Storage = require("src.storage")
local Settings = {}
local file = "settings.sav"

function Settings.read()
  local data, err, recovered = Storage.read(file)
  if err then return nil, err end
  local settings = { helpSeen = false, reducedMotion = false, questMin = false, shopOpen = false }
  if data then
    settings.helpSeen = data:find("\nhelp\t1\n", 1, true) ~= nil
    settings.reducedMotion = data:find("\nmotion\t1\n", 1, true) ~= nil
    settings.questMin = data:find("\nquestmin\t1\n", 1, true) ~= nil
    settings.shopOpen = data:find("\nshop\t1\n", 1, true) ~= nil
  end
  return settings, nil, recovered
end

function Settings.write(settings)
  return Storage.write(file, "V\t1\nhelp\t" .. (settings.helpSeen and "1" or "0")
    .. "\nmotion\t" .. (settings.reducedMotion and "1" or "0")
    .. "\nquestmin\t" .. (settings.questMin and "1" or "0")
    .. "\nshop\t" .. (settings.shopOpen and "1" or "0") .. "\n")
end

return Settings
