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

-- The y of a band's top (a_top..z_top) or bottom (a_bot..z_bot) edge at x.
local function edge_at(b, x, a, z)
  if b.x1 - b.x0 < 0.01 then return a end
  return a + (z - a) * (x - b.x0) / (b.x1 - b.x0)
end

-- The part of a band between xa and xb, as its highest and lowest y there (it covers
-- every y between them somewhere in the span); nil if the band isn't there at all.
local function band_extent(b, xa, xb)
  local l, r = math.max(b.x0, xa), math.min(b.x1, xb)
  if r - l < 0.01 then return nil end
  return math.min(edge_at(b, l, b.a_top, b.z_top), edge_at(b, r, b.a_top, b.z_top)),
    math.max(edge_at(b, l, b.a_bot, b.z_bot), edge_at(b, r, b.a_bot, b.z_bot))
end

-- The part of a band that it covers throughout xa..xb: its lowest top and highest
-- bottom there. A slanted band has little or none of this across a wide span.
local function band_inside(b, xa, xb)
  local l, r = math.max(b.x0, xa), math.min(b.x1, xb)
  if r - l < 0.01 then return nil end
  return math.max(edge_at(b, l, b.a_top, b.z_top), edge_at(b, r, b.a_top, b.z_top)),
    math.min(edge_at(b, l, b.a_bot, b.z_bot), edge_at(b, r, b.a_bot, b.z_bot))
end

-- The y at which a label `h` tall fits between top and bot at x..x + w, off what is
-- drawn over it, and the height free there; nil when there is no room.
local function free_y(covers, x, w, top, bot, h)
  local taken = {}
  for _, c in ipairs(covers) do
    local ctop, cbot = band_extent(c, x, x + w)
    if ctop then taken[#taken + 1] = { top = ctop, bot = cbot } end
  end
  table.sort(taken, function(a, b) return a.top < b.top end)
  taken[#taken + 1] = { top = bot, bot = bot }
  local y = top
  for _, t in ipairs(taken) do
    local free = math.min(t.top, bot) - y
    if free >= h then return y, free end
    y = math.max(y, t.bot)
  end
end

-- The first uncovered spot for a label `w` wide and at least `h` tall in `box`, as far
-- left and then as far up as it goes. Returns x, y and the height free there, or nil.
local function open_spot(box, covers, w, h)
  local xs = { box.x }
  for _, c in ipairs(covers) do if c.x1 > box.x then xs[#xs + 1] = c.x1 end end
  table.sort(xs)
  for _, x in ipairs(xs) do
    if x + w > box.x + box.w then return nil end
    local y, free = free_y(covers, x, w, box.y, box.y + box.h, h)
    if y then return x, y, free end
  end
end

-- The first uncovered spot for a label inside one of `bands` (the source's own shape),
-- as far left and then as far up as it goes. Unlike open_spot this searches along a
-- slanted band, so a band that moves across its whole span can still hold its name.
-- Returns x, y, the height free there, and the most room the bands have anywhere (even
-- where something drawn over them covers it), or nil and that room.
local function own_spot(bands, covers, w, h)
  local room = 0
  for _, b in ipairs(bands) do
    local x = b.x0
    while x + w <= b.x1 + 0.01 do
      local top, bot = band_inside(b, x, x + w)
      if top then
        if bot - top > room then room = bot - top end
        if bot - top >= h then
          local y, free = free_y(covers, x, w, top, bot, h)
          if y then return x, y, free, room end
        end
      end
      x = x + 4
    end
  end
  return nil, nil, nil, room
end

-- A spot for a label just above or below `box`, where no other source's band is drawn
-- and no label has gone yet, inside `bounds` when given. Above first, then below, and as
-- far left as it goes. Returns x, y and the height free there, or nil.
local function outside_spot(box, others, placed, w, h, bounds)
  for _, y in ipairs({ box.y - h - 2, box.y + box.h + 2 }) do
    if not bounds or (y >= bounds.top and y + h <= bounds.bottom) then
      local x = box.x
      while x + w <= box.x + box.w + 0.01 do
        local free = true
        for _, o in ipairs(others) do
          local top, bot = band_extent(o, x, x + w)
          if top and top < y + h and y < bot then free = false; break end
        end
        if free then
          for _, p in ipairs(placed) do
            if x < p.x + p.w and p.x < x + w and y < p.y + p.h and p.y < y + h then free = false; break end
          end
        end
        if free then return x, y, h end
        x = x + 4
      end
    end
  end
end

-- The box a set of bands occupies.
local function bands_box(bands)
  local x0, x1, top, bot = math.huge, -math.huge, math.huge, -math.huge
  for _, b in ipairs(bands) do
    x0, x1 = math.min(x0, b.x0), math.max(x1, b.x1)
    top, bot = math.min(top, b.a_top, b.z_top), math.max(bot, b.a_bot, b.z_bot)
  end
  return { x = x0, y = top, w = math.max(x1 - x0, 0), h = math.max(bot - top, 0) }
end

-- Place labels in their boxes, each where nothing drawn on top of its box covers it, so
-- a name is never read as belonging to a smaller box. A band that could hold its name
-- but is covered in the middle is named just above or below it instead, where no other
-- source's band is drawn. A label with no such spot is left off (the key still names
-- it). Labels can't collide: each stays inside its own box or just beside it, and the
-- labels of the boxes below stay out of that box.
-- items: {box = rect its name may go in (or nil: only its own bands), text, covers =
-- bands drawn over the box, own = bands the item itself covers (optional), spill = try
-- just outside it when no spot is inside (optional), others = bands of the other sources
-- (needed with spill), bounds = {top, bottom} to stay inside (optional)}. Returns text
-- shapes.
function M.place_labels(items, size)
  local out, placed = {}, {}
  local h = size + 1
  for _, it in ipairs(items) do
    local w = shapes.text_width(it.text, size) + 10
    local x, y, free
    if it.box then x, y, free = open_spot(it.box, it.covers, w, h) end
    local room = it.box and it.box.h or 0
    if not x and it.own then
      local own_y, own_free, own_room
      x, y, free, own_room = own_spot(it.own, it.covers, w, h)
      room = math.max(room, own_room or 0)
    end
    if not x and it.spill and room >= h then
      x, y, free = outside_spot(it.box or (it.own and bands_box(it.own)), it.others or {}, placed, w, h, it.bounds)
    end
    if x then
      local label = { kind = 'text', x = x + 5, y = y + math.min(3, (free - size) / 2), text = it.text, size = size,
                      baseline = 'top', halo = '#ffffff' }
      out[#out + 1] = label
      placed[#placed + 1] = { x = label.x, y = label.y, w = shapes.text_width(it.text, size), h = size }
    end
  end
  return out
end

-- Names for everything drawn, given in drawing order (see biggest_first). Each entry:
-- {name, order = place in ANALYSIS folder order, bands = the area it covers (see
-- rect_band), label_box = rect its name may go in, or nil (then the name is searched for
-- in its bands)}. Entries whose label boxes are in exactly the same place share one label,
-- listing the names in folder order. An entry with spill = true may put its name just
-- outside its box or bands when it is covered, but never on another source's bands;
-- bounds = {top, bottom} keeps it inside its panel. Returns text shapes.
function M.box_labels(drawn, size)
  local items, by_spot = {}, {}
  for i, d in ipairs(drawn) do
    local bands = d.bands or {}
    local b = d.label_box
    local spot = b and ('%.1f %.1f %.1f %.1f'):format(b.x, b.y, b.w, b.h)
    local it = spot and by_spot[spot]
    if not it then
      it = { box = b, drawn = {}, own = {}, last = i }
      if spot then by_spot[spot] = it end
      items[#items + 1] = it
    end
    table.insert(it.drawn, d)
    for _, band in ipairs(bands) do it.own[#it.own + 1] = band end
    it.last = i
    it.spill = it.spill or d.spill
    it.bounds = it.bounds or d.bounds
  end
  for _, it in ipairs(items) do
    table.sort(it.drawn, function(a, b) return a.order < b.order end)
    local names, mine = {}, {}
    for i, d in ipairs(it.drawn) do names[i] = d.name; mine[d] = true end
    it.text = table.concat(names, ', ')
    it.covers = {}
    for i = it.last + 1, #drawn do
      for _, band in ipairs(drawn[i].bands or {}) do it.covers[#it.covers + 1] = band end
    end
    it.others = {}
    for _, d in ipairs(drawn) do
      if not mine[d] then
        for _, band in ipairs(d.bands or {}) do it.others[#it.others + 1] = band end
      end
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
