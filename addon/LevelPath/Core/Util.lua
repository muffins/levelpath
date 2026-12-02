-- Small helpers shared by every layer. Pure Lua: no WoW API.
local _, LP = ...

local Util = {}
LP.Util = Util

local floor = math.floor

-- Highest bit index that a Lua 5.1 number (an IEEE double) represents exactly.
local MAX_EXACT_BIT = 52

---Test one bit of a mask using exact double arithmetic.
---Quest race masks can exceed 32 bits (Forever's Skyborne races use bits 32 and 33), and WoW's
---`bit` library truncates to 32 bits, so bit.band would silently give wrong answers here.
---@param mask number|nil
---@param bitIndex integer 0-based
---@return boolean
function Util.HasBit(mask, bitIndex)
  if type(bitIndex) ~= "number" or bitIndex < 0 or bitIndex > MAX_EXACT_BIT or bitIndex % 1 ~= 0 then
    error("bit index out of range: " .. tostring(bitIndex), 2)
  end
  if type(mask) ~= "number" or mask <= 0 then
    return false
  end
  return floor(mask / 2 ^ bitIndex) % 2 == 1
end

---Quest data uses 0 or nil to mean "no restriction".
---@param mask number|nil
---@param bitIndex integer
---@return boolean
function Util.MaskAllows(mask, bitIndex)
  if mask == nil or mask == 0 then
    return true
  end
  return Util.HasBit(mask, bitIndex)
end

---@param bitIndex integer
---@return number
function Util.BitValue(bitIndex)
  return 2 ^ bitIndex
end

---@param value number
---@param lo number
---@param hi number
---@return number
function Util.Clamp(value, lo, hi)
  if value < lo then
    return lo
  elseif value > hi then
    return hi
  end
  return value
end

---@param t table
---@return table
function Util.ShallowCopy(t)
  local copy = {}
  for k, v in pairs(t) do
    copy[k] = v
  end
  return copy
end

---Recursive merge: values in `override` win; nested tables merge rather than replace.
---Neither input is modified.
---@param base table
---@param override table|nil
---@return table
function Util.Merge(base, override)
  local out = {}
  for k, v in pairs(base) do
    out[k] = type(v) == "table" and Util.Merge(v, nil) or v
  end
  if override then
    for k, v in pairs(override) do
      if type(v) == "table" and type(out[k]) == "table" then
        out[k] = Util.Merge(out[k], v)
      elseif type(v) == "table" then
        out[k] = Util.Merge(v, nil)
      else
        out[k] = v
      end
    end
  end
  return out
end

---Keys of a table in a stable order: numbers ascending, then strings ascending.
---@param t table
---@return table
function Util.SortedKeys(t)
  local keys = {}
  for k in pairs(t) do
    keys[#keys + 1] = k
  end
  table.sort(keys, function(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then
      return ta == "number"
    end
    return a < b
  end)
  return keys
end

---@param t table
---@return integer
function Util.Count(t)
  local n = 0
  for _ in pairs(t) do
    n = n + 1
  end
  return n
end

---Convert a list of values to a set {[value] = true}.
---@param list table|nil
---@return table
function Util.ToSet(list)
  local set = {}
  if list then
    for _, v in ipairs(list) do
      set[v] = true
    end
  end
  return set
end
