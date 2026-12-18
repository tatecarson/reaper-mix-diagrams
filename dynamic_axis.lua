-- The pp-ff axis shared by the two loudness figures (dynamic contour and loudness
-- balance): ff at the top, the six level names on the left, a tick at each level and a
-- shorter one halfway between two levels. Pure; draw() adds shapes via add().
--
-- The plot's height is split into six equal bands, one per level, with the level's name at
-- its middle. The halfway steps of the contour's 11-step scale (contour.lua: 0 = pp ...
-- 10 = ff, odd = between two levels) are then the edges between the balance graph's
-- bands, so both figures read off the same axis.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local contour = dofile(here .. 'contour.lua')

local M = {}

M.LABEL_SIZE = 13
M.LABEL_GAP = 10 -- from the axis to the level names

-- Step on the 11-step scale -> y, for a plot from top to bottom; also returns the height
-- of one level's band.
function M.y_mapper(top, bottom)
  local band_h = (bottom - top) / #contour.NAMED
  return function(v)
    v = math.max(0, math.min(contour.TOP, v))
    return top + (contour.TOP - v) / 2 * band_h + band_h / 2
  end, band_h
end

-- Width of the widest level name.
function M.names_width()
  local w = 0
  for _, l in ipairs(contour.NAMED) do w = math.max(w, shapes.text_width(l[1], M.LABEL_SIZE, 'bold')) end
  return w
end

-- The axis lines of a plot (x, w, top, bottom), the ticks and the level names.
function M.draw(add, x, w, top, bottom)
  local y_of = M.y_mapper(top, bottom)
  add({ kind = 'line', x1 = x, y1 = top, x2 = x, y2 = bottom, stroke = palette.INK })
  add({ kind = 'line', x1 = x, y1 = bottom, x2 = x + w, y2 = bottom, stroke = palette.INK })
  for v = 0, contour.TOP do
    local named = v % 2 == 0
    add({ kind = 'line', x1 = x - (named and 6 or 3), y1 = y_of(v), x2 = x, y2 = y_of(v),
          stroke = named and palette.INK or palette.MUTED })
  end
  for _, l in ipairs(contour.NAMED) do
    add({ kind = 'text', x = x - M.LABEL_GAP, y = y_of(l[2]), text = l[1], size = M.LABEL_SIZE, weight = 'bold',
          italic = true, anchor = 'end', baseline = 'middle' })
  end
end

return M
