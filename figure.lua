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

-- A plain rect as a band (the form the stereo graph's slanted bands also use): its top and
-- bottom y at its left edge (a_top, a_bot) and at its right edge (z_top, z_bot).
function M.rect_band(r)
  return { x0 = r.x, x1 = r.x + r.w, a_top = r.y, a_bot = r.y + r.h, z_top = r.y, z_bot = r.y + r.h }
end

-- The part of a band between xa and xb, as its highest and lowest y there; nil if the
-- band isn't there at all.
local function band_extent(b, xa, xb)
  local l, r = math.max(b.x0, xa), math.min(b.x1, xb)
  if r - l < 0.01 then return nil end
  local function at(x, a, z) return a + (z - a) * (x - b.x0) / (b.x1 - b.x0) end
  return math.min(at(l, b.a_top, b.z_top), at(r, b.a_top, b.z_top)),
    math.max(at(l, b.a_bot, b.z_bot), at(r, b.a_bot, b.z_bot))
end

-- The first uncovered spot for a label `w` wide and at least `h` tall in `box`, as far
-- left and then as far up as it goes. Returns x, y and the height free there, or nil.
local function open_spot(box, covers, w, h)
  local xs = { box.x }
  for _, c in ipairs(covers) do if c.x1 > box.x then xs[#xs + 1] = c.x1 end end
  table.sort(xs)
  for _, x in ipairs(xs) do
    if x + w > box.x + box.w then return nil end
    local taken = {}
    for _, c in ipairs(covers) do
      local top, bot = band_extent(c, x, x + w)
      if top then taken[#taken + 1] = { top = top, bot = bot } end
    end
    table.sort(taken, function(a, b) return a.top < b.top end)
    taken[#taken + 1] = { top = box.y + box.h, bot = box.y + box.h }
    local y = box.y
    for _, t in ipairs(taken) do
      local free = math.min(t.top, box.y + box.h) - y
      if free >= h then return x, y, free end
      y = math.max(y, t.bot)
    end
  end
end

-- Place labels inside boxes, each where nothing drawn on top of its box covers it, so a
-- name is never read as belonging to a smaller box. A label with no such spot is left off
-- (the key still names it). Labels can't collide: each stays inside its own box, and the
-- labels of the boxes below stay out of that box.
-- items: {box = rect, text, covers = bands drawn over the box}. Returns text shapes.
function M.place_labels(items, size)
  local out = {}
  for _, it in ipairs(items) do
    local x, y, free = open_spot(it.box, it.covers, shapes.text_width(it.text, size) + 10, size + 1)
    if x then
      out[#out + 1] = { kind = 'text', x = x + 5, y = y + math.min(3, (free - size) / 2), text = it.text, size = size,
                        baseline = 'top', halo = '#ffffff' }
    end
  end
  return out
end

-- Names for everything drawn, given in drawing order (see biggest_first). Each entry:
-- {name, order = place in ANALYSIS folder order, bands = the area it covers (see
-- rect_band), label_box = rect its name may go in, or nil}. Entries whose label boxes are
-- in exactly the same place share one label, listing the names in folder order.
-- Returns text shapes.
function M.box_labels(drawn, size)
  local items, by_spot = {}, {}
  for i, d in ipairs(drawn) do
    local b = d.label_box
    if b then
      local spot = ('%.1f %.1f %.1f %.1f'):format(b.x, b.y, b.w, b.h)
      if not by_spot[spot] then
        by_spot[spot] = { box = b, drawn = {} }
        items[#items + 1] = by_spot[spot]
      end
      table.insert(by_spot[spot].drawn, d)
      by_spot[spot].last = i
    end
  end
  for _, it in ipairs(items) do
    table.sort(it.drawn, function(a, b) return a.order < b.order end)
    local names = {}
    for i, d in ipairs(it.drawn) do names[i] = d.name end
    it.text = table.concat(names, ', ')
    it.covers = {}
    for i = it.last + 1, #drawn do
      for _, band in ipairs(drawn[i].bands) do it.covers[#it.covers + 1] = band end
    end
  end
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
