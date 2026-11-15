-- The frequency axis shared by both frequency figures (snapshot and over time): a log
-- scale from 20 Hz to 20 kHz with high at the top, Low / Mid / High bands (200 Hz and
-- 1.3 kHz, as in the course's In Your Eyes figure), band names on the left, Hz ticks on
-- the right, and the "no range set" note. Pure; each function adds shapes via add().
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local geom = dofile(here .. 'editor_geom.lua')

local M = {}

M.BANDS = {
  { name = 'High', range = '1.3-20 kHz', lo = 1300, hi = 20000 },
  { name = 'Mid', range = '200 Hz-1.3 kHz', lo = 200, hi = 1300 },
  { name = 'Low', range = '20-200 Hz', lo = 20, hi = 200 },
}
M.RIGHT_TICKS = 34 -- room for the Hz tick labels right of the plot

function M.band_label(b) return b.name .. '\n' .. b.range end

-- Width needed left of the plot for the band names.
function M.gutter()
  local w = 0
  for _, b in ipairs(M.BANDS) do w = math.max(w, shapes.block_width(M.band_label(b), 11)) end
  return math.ceil(w) + 18
end

-- Frequency -> y, with high frequencies at top.
function M.y_mapper(top, bottom)
  return function(f) return geom.freq_x(f, bottom, top) end
end

-- Band shading, dashed band dividers and the two axis lines for one plot area.
-- overhang: how far the dividers reach left past the axis (to meet the band names).
function M.frame(add, x, w, top, bottom, y_of, overhang)
  for i, b in ipairs(M.BANDS) do
    if i % 2 == 0 then
      add({ kind = 'rect', x = x, y = y_of(b.hi), w = w, h = y_of(b.lo) - y_of(b.hi), fill = palette.STRIPE })
    end
  end
  for _, f in ipairs({ 200, 1300 }) do
    add({ kind = 'line', x1 = x - (overhang or 0), y1 = y_of(f), x2 = x + w, y2 = y_of(f),
          stroke = palette.GUIDE, dash = { 3, 3 } })
  end
  add({ kind = 'line', x1 = x, y1 = top, x2 = x, y2 = bottom, stroke = palette.INK })
  add({ kind = 'line', x1 = x, y1 = bottom, x2 = x + w, y2 = bottom, stroke = palette.INK })
end

-- Band names, right-aligned just left of x.
function M.band_labels(add, x, y_of)
  for _, b in ipairs(M.BANDS) do
    add({ kind = 'text', x = x - 12, y = (y_of(b.lo) + y_of(b.hi)) / 2, text = M.band_label(b), size = 11,
          anchor = 'end', baseline = 'middle' })
  end
end

-- Hz ticks just right of x.
function M.hz_ticks(add, x, top, y_of)
  for _, f in ipairs(geom.FREQ_TICKS) do
    add({ kind = 'line', x1 = x, y1 = y_of(f), x2 = x + 4, y2 = y_of(f), stroke = palette.MUTED })
    add({ kind = 'text', x = x + 7, y = y_of(f), text = geom.tick_label(f), size = 9, baseline = 'middle',
          color = palette.MUTED })
  end
  add({ kind = 'text', x = x + 7, y = top - 8, text = 'Hz', size = 9, color = palette.MUTED })
end

-- Greedy word wrap to a pixel width.
function M.wrap(text, width, size)
  local lines, line = {}, ''
  for word in text:gmatch('%S+') do
    local try = line == '' and word or (line .. ' ' .. word)
    if shapes.text_width(try, size) > width and line ~= '' then
      lines[#lines + 1] = line
      line = word
    else
      line = try
    end
  end
  if line ~= '' then lines[#lines + 1] = line end
  return lines
end

-- The "No frequency range set for: ..." note. Returns the y below it.
function M.missing_note(add, missing, x, y, width)
  if #missing == 0 then return y end
  for _, line in ipairs(M.wrap('No frequency range set for: ' .. table.concat(missing, ', '), width, 11)) do
    add({ kind = 'text', x = x, y = y, text = line, size = 11, italic = true, color = palette.MUTED })
    y = y + 15
  end
  return y
end

return M
