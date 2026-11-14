-- Colors for diagrams. Pure.
-- Sources without a track color get the draw.io pastel pairs used in the course's own
-- figures (Waxahatchee "Fire", In Your Eyes), so tool output looks like what students saw.
local M = {}

M.DEFAULTS = {
  { fill = '#fff2cc', stroke = '#d6b656' }, -- yellow
  { fill = '#dae8fc', stroke = '#6c8ebf' }, -- blue
  { fill = '#f8cecc', stroke = '#b85450' }, -- red
  { fill = '#e1d5e7', stroke = '#9673a6' }, -- purple
  { fill = '#d5e8d4', stroke = '#82b366' }, -- green
  { fill = '#ffe6cc', stroke = '#d79b00' }, -- orange
  { fill = '#f5f5f5', stroke = '#666666' }, -- gray
}

M.INK = '#000000'
M.MUTED = '#666666'
M.GUIDE = '#999999'
M.STRIPE = '#f7f7f7'

local function rgb(hex)
  return tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16)
end

local function hex(r, g, b)
  local function c(v) return math.max(0, math.min(255, math.floor(v + 0.5))) end
  return string.format('#%02x%02x%02x', c(r), c(g), c(b))
end

-- Blend a toward b by t (0 = a, 1 = b).
function M.mix(a, b, t)
  local r1, g1, b1 = rgb(a)
  local r2, g2, b2 = rgb(b)
  return hex(r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t)
end

-- Fill and stroke for the i-th source. A student's track color becomes the outline,
-- and a light tint of it the fill, so dark REAPER colors still leave labels readable.
function M.for_source(source, i)
  if source and source.color then
    return M.mix(source.color, '#ffffff', 0.7), M.mix(source.color, '#000000', 0.15)
  end
  local pair = M.DEFAULTS[((i or 1) - 1) % #M.DEFAULTS + 1]
  return pair.fill, pair.stroke
end

-- Section fill: a tint of the region color, or alternating light grays.
function M.for_section(section, i)
  if section and section.color then return M.mix(section.color, '#ffffff', 0.75) end
  return (i or 1) % 2 == 1 and '#f2f2f2' or '#e4e4e4'
end

return M
