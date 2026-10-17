-- Checksummed writes keep a verified previous copy for interrupted-write recovery.
local Storage = {}

local function checksum(data)
  return love.data.encode("string", "hex", love.data.hash("sha256", data))
end

local function decode(data)
  if not data then return nil end
  local digest, body = data:match("^BLOOMCRAFT\t1\t(%x+)\n(.*)$")
  if digest then
    if checksum(body) == digest then return body end
    return nil
  end
  -- Original garden and mode files remain readable.
  if data:match("^V\t1\n") and data:sub(-1) == "\n" or data == "hard\n" then return data end
end

function Storage.read(file)
  local failures = {}
  for _, path in ipairs({ file, file .. ".bak" }) do
    if love.filesystem.getInfo(path) then
      local data, err = love.filesystem.read(path)
      local body = decode(data)
      if body then return body, nil, path ~= file end
      failures[#failures + 1] = path .. ": " .. (err or "invalid checksum or file format")
    end
  end
  if #failures > 0 then return nil, table.concat(failures, "; ") end
end

function Storage.write(file, body)
  local data = "BLOOMCRAFT\t1\t" .. checksum(body) .. "\n" .. body
  if love.filesystem.getInfo(file) then
    local previous, err = love.filesystem.read(file)
    if not previous then return nil, err end
    if decode(previous) then
      local ok, backupErr = love.filesystem.write(file .. ".bak", previous)
      if not ok then return nil, backupErr end
      local backup = love.filesystem.read(file .. ".bak")
      if backup ~= previous then return nil, "backup verification failed: " .. file end
    end
  end
  local ok, err = love.filesystem.write(file, data)
  if not ok then return nil, err end
  if love.filesystem.read(file) ~= data then return nil, "save verification failed: " .. file end
  return true
end

function Storage.erase(file)
  for _, path in ipairs({ file .. ".bak", file }) do
    if love.filesystem.getInfo(path) then
      local ok, err = love.filesystem.remove(path)
      if not ok then return nil, err end
    end
  end
  return true
end

return Storage
