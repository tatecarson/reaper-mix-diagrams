-- The neutral drawing format that every diagram layout produces and every renderer
-- (svg.lua, drawio.lua) consumes, so SVG and draw.io output always match. Pure.
--
-- doc = {
--   width = 800, height = 600,          -- canvas size in px; origin top-left, y down
--   title = 'Frequency Spectrum',       -- optional, for <title> / page name
--   background = '#ffffff',             -- optional
--   shapes = { ... },                   -- painted in order, later on top
-- }
--
-- Every shape may have `id` (string, e.g. 'source:Vocals') so renderers can name or
-- group the elements a student will want to edit. Colors are '#rrggbb'.
--
--   {kind='rect', x, y, w, h, fill, fill_opacity, stroke, stroke_width, dash, rx, pattern}
--   {kind='circle', cx, cy, r, fill, fill_opacity, stroke, stroke_width, dash}
--   {kind='line', x1, y1, x2, y2, stroke, stroke_width, dash}
--   {kind='polyline', points={x1, y1, x2, y2, ...}, stroke, stroke_width, dash}
--   {kind='polygon', points={...}, fill, fill_opacity, stroke, stroke_width, dash, pattern}
--   {kind='text', x, y, text, size, color, anchor, baseline, weight, italic, rotate, halo}
--
-- dash: list of dash/gap lengths, e.g. {4, 3}.
-- pattern: 'hatch' | 'crosshatch' | 'dots', drawn in the `stroke` color (black if none)
--   over the fill, for overlapping regions and black-and-white printing.
-- text: '\n' splits lines. anchor: 'start' | 'middle' | 'end' (default 'start').
--   baseline: 'alphabetic' (default) | 'middle' | 'top' | 'bottom', relative to y.
--   weight: 'normal' | 'bold'. rotate: degrees clockwise around (x, y).
--   halo: a color outlined behind the letters, so labels stay readable over patterns.
local M = {}

M.PATTERNS = { hatch = true, crosshatch = true, dots = true }
M.ANCHORS = { start = true, middle = true, ['end'] = true }
M.BASELINES = { alphabetic = true, middle = true, top = true, bottom = true }

local REQUIRED = {
  rect = { 'x', 'y', 'w', 'h' },
  circle = { 'cx', 'cy', 'r' },
  line = { 'x1', 'y1', 'x2', 'y2' },
  polyline = {},
  polygon = {},
  text = { 'x', 'y' },
}

local function finite(n) return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge end

-- Rough width in px of one line of Helvetica/Arial text, for sizing margins and boxes.
-- Errs a little wide; renderers can't measure fonts, so layouts should leave slack.
M.CHAR_WIDTH = { narrow = 0.3, normal = 0.56, wide = 0.85 }
function M.text_width(text, size, weight)
  local w = 0
  for ch in tostring(text):gmatch('[%z\1-\127\194-\244][\128-\191]*') do
    if ch:match('^[iljtfr%.,:;|!\'%s%-]$') then w = w + M.CHAR_WIDTH.narrow
    elseif ch:match('^[mwMW@%%]$') then w = w + M.CHAR_WIDTH.wide
    else w = w + M.CHAR_WIDTH.normal end
  end
  return w * (size or 12) * (weight == 'bold' and 1.08 or 1)
end

-- Widest line of a possibly multi-line label.
function M.block_width(text, size, weight)
  local widest = 0
  for line in (tostring(text) .. '\n'):gmatch('(.-)\n') do
    widest = math.max(widest, M.text_width(line, size, weight))
  end
  return widest
end

function M.is_color(c) return type(c) == 'string' and c:match('^#%x%x%x%x%x%x$') ~= nil end

-- Returns true, or false plus a message naming the first bad shape.
function M.validate(doc)
  if type(doc) ~= 'table' then return false, 'doc is not a table' end
  if not (finite(doc.width) and finite(doc.height) and doc.width > 0 and doc.height > 0) then
    return false, 'doc needs positive width and height'
  end
  if doc.background and not M.is_color(doc.background) then return false, 'bad background color' end
  if type(doc.shapes) ~= 'table' then return false, 'doc.shapes is not a list' end
  for i, s in ipairs(doc.shapes) do
    local where = ('shape %d (%s)'):format(i, tostring(s.kind))
    local req = REQUIRED[s.kind]
    if not req then return false, where .. ': unknown kind' end
    for _, k in ipairs(req) do
      if not finite(s[k]) then return false, where .. ': ' .. k .. ' must be a number' end
    end
    if s.kind == 'polyline' or s.kind == 'polygon' then
      local p = s.points
      if type(p) ~= 'table' or #p < 4 or #p % 2 ~= 0 then
        return false, where .. ': points needs x,y pairs'
      end
      for _, v in ipairs(p) do if not finite(v) then return false, where .. ': points must be numbers' end end
    end
    if s.kind == 'text' and type(s.text) ~= 'string' then return false, where .. ': text must be a string' end
    for _, k in ipairs({ 'fill', 'stroke', 'color', 'halo' }) do
      if s[k] ~= nil and not M.is_color(s[k]) then return false, where .. ': bad ' .. k .. ' color' end
    end
    if s.pattern and not M.PATTERNS[s.pattern] then return false, where .. ': unknown pattern' end
    if s.anchor and not M.ANCHORS[s.anchor] then return false, where .. ': unknown anchor' end
    if s.baseline and not M.BASELINES[s.baseline] then return false, where .. ': unknown baseline' end
  end
  return true
end

return M
