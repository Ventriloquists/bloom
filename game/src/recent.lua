-- Hard mode's window of recently grown blooms: a list ordered oldest -> newest.
local Recent = {}

function Recent.has(list, id)
  for _, v in ipairs(list) do
    if v == id then return true end
  end
  return false
end

-- Moves `id` to the newest end, dropping the oldest entries beyond `size`.
function Recent.touch(list, id, size)
  for i, v in ipairs(list) do
    if v == id then
      table.remove(list, i)
      break
    end
  end
  list[#list + 1] = id
  while #list > size do table.remove(list, 1) end
end

-- Unordered pairs (self-pairs included) within `list` that have no recipe yet.
function Recent.untried(list, recipes, key)
  local n = 0
  for i = 1, #list do
    for j = i, #list do
      if not recipes[key(list[i], list[j])] then n = n + 1 end
    end
  end
  return n
end

return Recent
