-- Pieces shared by the diagram layouts, whatever their axes: the placeholder figure
-- shown when there is nothing to draw, the "not set for: ..." note, word wrap, and the
-- parts that tell sources apart without relying on color (non-color looks, box labels
-- that don't collide, and the key). Pure; functions that draw add shapes via add().
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')

local M = {}

-- A small figure with the title and a hint, for when there is nothing to draw yet.
function M.message_doc(title, message)
  return { width = 480, height = 120, title = title, background = '#ffffff', missing = {}, shapes = {
    { kind = 'text', x = 240, y = 40, text = title, size = 16, weight = 'bold', anchor = 'middle' },
    { kind = 'text', x = 240, y = 76, text = message, size = 12, anchor = 'middle', color = palette.MUTED },
  } }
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

-- A wrapped note such as 'No frequency range set for: Bass, Keys'. Returns the y below it.
function M.missing_note(add, prefix, missing, x, y, width)
  if #missing == 0 then return y end
  for _, line in ipairs(M.wrap(prefix .. table.concat(missing, ', '), width, 11)) do
    add({ kind = 'text', x = x, y = y, text = line, size = 11, italic = true, color = palette.MUTED })
    y = y + 15
  end
  return y
end

-- Non-color looks, 8 distinct before repeating. Pass look() a source's position among all
-- the project's sources (its index in project.sources), not among the ones a figure
-- draws: a silent, hidden or unset source still counts, so each source keeps its look in
-- every figure. With more than 8 sources, two in one figure can share a look; their names
-- and the key still tell them apart.
M.LOOKS = {
  {},
  { pattern = 'hatch' },
  { pattern = 'dots' },
  { pattern = 'crosshatch' },
  { dash = { 5, 3 } },
  { pattern = 'hatch', dash = { 5, 3 } },
  { pattern = 'dots', dash = { 5, 3 } },
  { pattern = 'crosshatch', dash = { 5, 3 } },
}

function M.look(i) return M.LOOKS[(i - 1) % #M.LOOKS + 1] end

-- Place labels inside boxes, top-left first, moving down to avoid labels already placed;
-- a label that doesn't fit anywhere in its box is left off (the key still names it).
-- items: {box = rect, text}. Returns text shapes.
function M.place_labels(items, size)
  local placed, out = {}, {}
  local h = size + 3
  local function free(x, y, w)
    for _, p in ipairs(placed) do
      if x < p.x + p.w and p.x < x + w and y < p.y + h and p.y < y + h then return false end
    end
    return true
  end
  for _, it in ipairs(items) do
    local b = it.box
    local w = shapes.text_width(it.text, size) + 4
    if w <= b.w - 6 and h <= b.h - 4 then
      local y = b.y + 3
      while y + h <= b.y + b.h - 1 do
        if free(b.x + 4, y, w) then
          placed[#placed + 1] = { x = b.x + 4, y = y, w = w }
          out[#out + 1] = { kind = 'text', x = b.x + 5, y = y, text = it.text, size = size, baseline = 'top',
                            halo = '#ffffff' }
          break
        end
        y = y + h
      end
    end
  end
  return out
end

-- Names for a list of drawn boxes. Boxes in exactly the same place share one label,
-- listing the names in `order_of` order (ANALYSIS folder order), and smaller boxes
-- choose spots first because they have the least room.
-- name_of[box] / order_of[box]: each box's source name and position. Returns text shapes.
function M.box_labels(boxes, name_of, order_of, size)
  local items, by_spot = {}, {}
  for _, b in ipairs(boxes) do
    local spot = ('%.1f %.1f %.1f %.1f'):format(b.x, b.y, b.w, b.h)
    if not by_spot[spot] then
      by_spot[spot] = { box = b, boxes = {} }
      items[#items + 1] = by_spot[spot]
    end
    table.insert(by_spot[spot].boxes, b)
  end
  for _, it in ipairs(items) do
    table.sort(it.boxes, function(a, b) return order_of[a] < order_of[b] end)
    local names = {}
    for i, b in ipairs(it.boxes) do names[i] = name_of[b] end
    it.text = table.concat(names, ', ')
  end
  table.sort(items, function(a, b) return a.box.w * a.box.h < b.box.w * b.box.h end)
  return M.place_labels(items, size)
end

-- Sort boxes biggest first, so smaller ones are drawn on top and stay visible.
function M.biggest_first(boxes)
  table.sort(boxes, function(a, b)
    if a.w * a.h ~= b.w * b.h then return a.w * a.h > b.w * b.h end
    return a.x < b.x
  end)
  return boxes
end

-- Width the key needs for these entries ({name}).
function M.key_width(entries)
  local w = 40
  for _, e in ipairs(entries) do w = math.max(w, shapes.text_width(e.name, 11) + 34) end
  return math.ceil(w)
end

-- The key: each swatch shows the source's color, pattern and outline, the same as its
-- boxes. entries: {name, fill, stroke, pattern, dash}; an entry with `line` (a stroke
-- width) is drawn on its figure as a line, so its swatch is a line in that width and dash.
-- Returns the y below the key.
function M.key(add, entries, x, top, fill_opacity)
  add({ kind = 'text', x = x, y = top + 4, text = 'Key', size = 12, weight = 'bold', baseline = 'top' })
  for i, e in ipairs(entries) do
    local y = top + 24 + (i - 1) * 22
    if e.line then
      add({ kind = 'line', x1 = x, y1 = y + 8, x2 = x + 24, y2 = y + 8, stroke = e.stroke, stroke_width = e.line,
            dash = e.dash })
    else
      add({ kind = 'rect', x = x, y = y, w = 24, h = 16, rx = 1, fill = e.fill, fill_opacity = fill_opacity,
            stroke = e.stroke, stroke_width = 1.5, pattern = e.pattern, dash = e.dash })
    end
    add({ kind = 'text', x = x + 30, y = y + 8, text = e.name, size = 11, baseline = 'middle' })
  end
  return top + 24 + #entries * 22
end

-- Entries ({tier}) as panels {name, entries}: with mode 'tiers', one per tier folder
-- (sources outside any tier first, as name ''), in ANALYSIS folder order; otherwise, or
-- when only one panel would have sources, a single panel.
function M.panels(entries, tiers, mode)
  local panels = {}
  if mode == 'tiers' and #(tiers or {}) > 0 then
    local by, order = { [''] = {} }, { '' }
    for _, t in ipairs(tiers) do by[t] = {}; order[#order + 1] = t end
    for _, e in ipairs(entries) do table.insert(by[e.tier or ''] or by[''], e) end
    for _, name in ipairs(order) do
      if #by[name] > 0 then panels[#panels + 1] = { name = name, entries = by[name] } end
    end
  end
  if #panels <= 1 then panels = { { name = '', entries = entries } } end
  return panels
end

return M
