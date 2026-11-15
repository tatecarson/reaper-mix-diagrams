-- Stereo location graph over time, after Moylan Fig 8.4 / 8.5: each source's stereo
-- image (pan_l to pan_r, in degrees) as a band spanning when it plays, on a vertical
-- axis with Left at the top and Right at the bottom (L / C / R at -30 / 0 / +30, the
-- speaker positions, plus degree ticks out to 45). Time or measure numbers run along the
-- bottom, with the section bar (names plus boundary times or measures) underneath, as in
-- Fig 8.5. Optionally one panel (tier) per tier folder, stacked like Fig 8.5's two tiers.
--
-- Shares its conventions with layout_freq_time.lua: what a figure covers (one section, a
-- run, or the whole song), see-through bands drawn biggest first, a key on the right, and
-- sources told apart by fill pattern and outline as well as color, with names written
-- inside the bands where there is room. Sources that play but have no stereo location
-- set are listed under the figure and returned in doc.missing. Sources the student left
-- out (source.hide_stereo_time) are not drawn.
-- Pure: takes the table from model.read and returns a shapes.lua doc.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local timeline = dofile(here .. 'timeline.lua')
local axis = dofile(here .. 'freq_axis.lua')
local freq_time = dofile(here .. 'layout_freq_time.lua')

local M = {}

M.DEFAULTS = {
  width = 820,
  min_plot_w = 380,
  plot_h = 270,       -- one panel
  tier_plot_h = 180,  -- each panel when there are several tiers
  margin = 24,
  fill_opacity = 0.4,
  box_label_size = 10,
  bar_h = 26,
  panels = 'single',  -- 'single' or 'tiers' (one panel per tier folder, like Fig 8.5)
}

M.MAX_DEG = 45
M.PAD = 6 -- px between the 45° marks and the panel edges
-- Degree ticks as in Fig 8.4. The speakers (±30°) are labeled L and R.
M.TICKS = { -45, -30, -20, -10, 0, 10, 20, 30, 45 }
M.MAJOR = { [-30] = 'L', [0] = 'C', [30] = 'R' }

M.look = freq_time.look
M.place_labels = freq_time.place_labels
M.span = freq_time.span
M.time_ticks = freq_time.time_ticks

function M.tick_label(deg)
  return M.MAJOR[deg] or (math.abs(deg) .. '°')
end

-- Degrees -> y for a panel: left (negative) at the top, right at the bottom.
function M.y_mapper(top, bottom)
  local y0, y1 = top + M.PAD, bottom - M.PAD
  return function(deg)
    deg = math.max(-M.MAX_DEG, math.min(M.MAX_DEG, deg))
    return y0 + (deg + M.MAX_DEG) / (2 * M.MAX_DEG) * (y1 - y0)
  end
end

-- A source's states inside [t0, t1] as bands {start, finish, l, r}: clipped to the
-- window, states with no stereo location skipped, and touching states with the same
-- location merged (a split for some other value shouldn't split the band). Also returns
-- whether the source sounds in the window at all.
function M.blocks(states, t0, t1)
  local sorted = {}
  for _, st in ipairs(states or {}) do sorted[#sorted + 1] = st end
  table.sort(sorted, function(a, b) return a.start < b.start end)
  local out, sounds = {}, false
  for _, st in ipairs(sorted) do
    local s, f = math.max(st.start, t0), math.min(st.finish, t1)
    if f - s > 1e-6 then
      sounds = true
      if not (st.unset and st.unset.pan_l and st.unset.pan_r) then
        local l, r = st.attrs.pan_l, st.attrs.pan_r
        local last = out[#out]
        if last and last.l == l and last.r == r and s <= last.finish + 0.05 then
          last.finish = math.max(last.finish, f)
        else
          out[#out + 1] = { start = s, finish = f, l = l, r = r }
        end
      end
    end
  end
  return out, sounds
end

local function message_doc(title, message)
  return { width = 480, height = 120, title = title, background = '#ffffff', missing = {}, shapes = {
    { kind = 'text', x = 240, y = 40, text = title, size = 16, weight = 'bold', anchor = 'middle' },
    { kind = 'text', x = 240, y = 76, text = message, size = 12, anchor = 'middle', color = palette.MUTED },
  } }
end

-- Left of the plot: L / C / R and the degree ticks; also the 'Time' / 'Sections' captions.
local function gutter()
  local w = 0
  for _, d in ipairs(M.TICKS) do
    local major = M.MAJOR[d]
    w = math.max(w, major and shapes.text_width(major, 12, 'bold') or shapes.text_width(M.tick_label(d), 9))
  end
  w = math.max(w, shapes.text_width('Measures', 10), shapes.text_width('Sections', 11, 'bold'))
  return math.ceil(w) + 16
end

-- One panel's frame: dashed L / C / R guides across, axis lines, and the degree labels.
local function frame(add, x, w, top, bottom, y_of)
  for d in pairs(M.MAJOR) do
    add({ kind = 'line', x1 = x, y1 = y_of(d), x2 = x + w, y2 = y_of(d), stroke = palette.GUIDE, dash = { 3, 3 } })
  end
  add({ kind = 'line', x1 = x, y1 = top, x2 = x, y2 = bottom, stroke = palette.INK })
  add({ kind = 'line', x1 = x, y1 = bottom, x2 = x + w, y2 = bottom, stroke = palette.INK })
end

local function degree_labels(add, x, y_of)
  for _, d in ipairs(M.TICKS) do
    local y = y_of(d)
    if M.MAJOR[d] then
      add({ kind = 'line', x1 = x - 6, y1 = y, x2 = x, y2 = y, stroke = palette.INK })
      add({ kind = 'text', x = x - 9, y = y, text = M.MAJOR[d], size = 12, weight = 'bold', anchor = 'end',
            baseline = 'middle' })
    else
      add({ kind = 'line', x1 = x - 4, y1 = y, x2 = x, y2 = y, stroke = palette.MUTED })
      add({ kind = 'text', x = x - 7, y = y, text = M.tick_label(d), size = 9, anchor = 'end', baseline = 'middle',
            color = palette.MUTED })
    end
  end
end

local function missing_note(add, missing, x, y, width)
  if #missing == 0 then return y end
  for _, line in ipairs(axis.wrap('No stereo location set for: ' .. table.concat(missing, ', '), width, 11)) do
    add({ kind = 'text', x = x, y = y, text = line, size = 11, italic = true, color = palette.MUTED })
    y = y + 15
  end
  return y
end

-- opts: overrides for M.DEFAULTS, plus what to cover (see layout_freq_time.span), panels
-- and title. Returns a doc; doc.missing lists sources that play here but have no stereo
-- location set anywhere in the span.
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end

  local t0, t1, secs, heading = M.span(project, o)
  local multi = #secs >= 2
  if multi and not (opts and opts.width) then o.width = math.min(1100, math.max(o.width, 560 + 90 * #secs)) end
  local bars = {}
  for _, s in ipairs(secs) do
    for _, b in ipairs(s.sec.barlines or {}) do
      if #bars == 0 or b.time > bars[#bars].time + 1e-6 then bars[#bars + 1] = b end
    end
  end
  local title = o.title or ('Stereo Location: ' .. heading)
  if not t0 then return message_doc(title, 'Add sections and sources to draw a stereo location graph.') end

  local entries, missing = {}, {}
  for i, src in ipairs(project.sources or {}) do
    if not src.hide_stereo_time then
      local blocks, sounds = M.blocks(src.states, t0, t1)
      if #blocks > 0 then
        local fill, stroke = palette.for_source(src, i)
        local look = M.look(#entries + 1)
        entries[#entries + 1] = { name = src.name, tier = src.tier, fill = fill, stroke = stroke, blocks = blocks,
                                  pattern = look.pattern, dash = look.dash }
      elseif sounds then
        missing[#missing + 1] = src.name
      end
    end
  end
  if #entries == 0 and #missing == 0 then
    return message_doc(title, (multi and 'No source plays here yet.' or 'No source plays in this section yet.')
      .. ' Mark spans on the Space tab.')
  end

  -- Panels: one, or one per tier (untiered sources first), in ANALYSIS folder order.
  local panels = {}
  if o.panels == 'tiers' and #(project.tiers or {}) > 0 then
    local by, order = { [''] = {} }, { '' }
    for _, t in ipairs(project.tiers) do by[t] = {}; order[#order + 1] = t end
    for _, e in ipairs(entries) do table.insert(by[e.tier or ''] or by[''], e) end
    for _, name in ipairs(order) do
      if #by[name] > 0 then panels[#panels + 1] = { name = name, entries = by[name] } end
    end
  end
  if #panels <= 1 then panels = { { name = '', entries = entries } } end
  local stacked = #panels > 1
  local plot_h = stacked and o.tier_plot_h or o.plot_h

  -- Horizontal layout: degree labels | plot | key.
  local key_w = 40
  for _, e in ipairs(entries) do key_w = math.max(key_w, shapes.text_width(e.name, 11) + 34) end
  key_w = math.ceil(key_w)
  local x0 = o.margin + gutter()
  local plot_w = math.max(o.min_plot_w, o.width - o.margin - key_w - 24 - x0)
  local key_x = x0 + plot_w + 24
  local width = math.ceil(key_x + key_w + o.margin)
  local x_of = timeline.scale(t0, t1, x0, x0 + plot_w)

  -- Vertical layout: panels stacked, each with its tier name above it.
  local HEAD = 18
  local y = (project.title and 64 or 52) + (stacked and HEAD or 0)
  for _, p in ipairs(panels) do
    p.top, p.bottom = y, y + plot_h
    p.y_of = M.y_mapper(p.top, p.bottom)
    y = p.bottom + 14 + HEAD
  end
  local top, bottom = panels[1].top, panels[#panels].bottom

  local out = {}
  local function add(s) out[#out + 1] = s end
  add({ kind = 'text', x = width / 2, y = 30, text = title, size = 16, weight = 'bold', anchor = 'middle' })
  if project.title then
    add({ kind = 'text', x = width / 2, y = 50, text = project.title, size = 12, anchor = 'middle', color = palette.MUTED })
  end
  for i, p in ipairs(panels) do
    frame(add, x0, plot_w, p.top, p.bottom, p.y_of)
    if stacked then
      if i > 1 then
        -- A heavier rule between tiers, as in Fig 8.5.
        local ry = p.top - HEAD - 7
        add({ kind = 'line', x1 = o.margin, y1 = ry, x2 = x0 + plot_w, y2 = ry, stroke = palette.INK, stroke_width = 2 })
      end
      add({ kind = 'text', x = x0, y = p.top - 6, text = p.name ~= '' and p.name or 'Other sources', size = 11,
            weight = 'bold' })
    end
  end

  -- Section boundaries through every panel.
  for k, s in ipairs(secs) do
    local sx = x_of(s.sec.start)
    if k > 1 and sx > x0 + 0.5 and sx < x0 + plot_w - 0.5 then
      add({ kind = 'line', x1 = sx, y1 = top, x2 = sx, y2 = bottom, stroke = palette.GUIDE, dash = { 4, 3 } })
    end
  end

  -- Bands, biggest first so smaller ones stay visible on top (within each panel).
  local boxes, name_of, order_of = {}, {}, {}
  for ei, e in ipairs(entries) do order_of[e] = ei end
  for _, p in ipairs(panels) do
    for _, e in ipairs(p.entries) do
      for _, b in ipairs(e.blocks) do
        local bx0, bx1 = x_of(b.start), x_of(b.finish)
        local y_top, y_bot = p.y_of(b.l), p.y_of(b.r)
        if y_bot - y_top < 5 then
          local mid = (y_top + y_bot) / 2
          y_top, y_bot = mid - 2.5, mid + 2.5
        end
        local box = { kind = 'rect', x = bx0, y = y_top, w = math.max(bx1 - bx0, 1), h = y_bot - y_top, rx = 1,
                      fill = e.fill, fill_opacity = o.fill_opacity, stroke = e.stroke, stroke_width = 1.5,
                      pattern = e.pattern, dash = e.dash, id = 'source:' .. e.name }
        boxes[#boxes + 1] = box
        name_of[box], order_of[box] = e.name, order_of[e]
      end
    end
  end
  table.sort(boxes, function(a, b)
    if a.w * a.h ~= b.w * b.h then return a.w * a.h > b.w * b.h end
    return a.x < b.x
  end)
  for _, b in ipairs(boxes) do add(b) end

  -- Names on the bands. Bands in exactly the same place share one label, listing the
  -- names in ANALYSIS folder order; smaller bands choose spots first.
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
  local box_labels = M.place_labels(items, o.box_label_size)

  for _, p in ipairs(panels) do degree_labels(add, x0, p.y_of) end

  -- Time axis under the last panel.
  local ticks, caption = M.time_ticks(project, { barlines = bars }, t0, t1, plot_w)
  for _, tk in ipairs(ticks) do
    local x = x_of(tk.t)
    add({ kind = 'line', x1 = x, y1 = bottom, x2 = x, y2 = bottom + (tk.label and 6 or 3), stroke = palette.MUTED })
    if tk.label then
      add({ kind = 'text', x = x, y = bottom + 8, text = tk.label, size = 10, anchor = 'middle', baseline = 'top',
            color = palette.MUTED })
    end
  end
  add({ kind = 'text', x = x0 - 9, y = bottom + 8, text = caption, size = 10, anchor = 'end', baseline = 'top' })

  -- Section names underneath, with boundary times or measures (Fig 8.5).
  local below = bottom + 28
  if #secs > 0 then
    local covered = {}
    for k, s in ipairs(secs) do covered[k] = s.sec end
    local bar_y = below
    local bar
    bar, below = timeline.section_bar({ sections = covered, timebase = project.timebase },
      { x_of = x_of, y = bar_y, h = o.bar_h, size = 11 })
    local k = 0
    for _, s in ipairs(bar) do
      -- Keep each section's fill as on the other figures (alternation by song position).
      if s.kind == 'rect' and (s.id or ''):match('^section:') then
        k = k + 1
        s.fill = palette.for_section(secs[k].sec, secs[k].index)
      end
      add(s)
    end
    add({ kind = 'text', x = x0 - 9, y = bar_y + o.bar_h / 2, text = 'Sections', size = 11, weight = 'bold',
          anchor = 'end', baseline = 'middle' })
  end

  for _, l in ipairs(box_labels) do add(l) end

  -- Key: each swatch shows the source's color, pattern and outline.
  add({ kind = 'text', x = key_x, y = top + 4, text = 'Key', size = 12, weight = 'bold', baseline = 'top' })
  for i, e in ipairs(entries) do
    local ky = top + 24 + (i - 1) * 22
    add({ kind = 'rect', x = key_x, y = ky, w = 24, h = 16, rx = 1, fill = e.fill, fill_opacity = o.fill_opacity,
          stroke = e.stroke, stroke_width = 1.5, pattern = e.pattern, dash = e.dash })
    add({ kind = 'text', x = key_x + 30, y = ky + 8, text = e.name, size = 11, baseline = 'middle' })
  end
  local key_bottom = top + 24 + #entries * 22

  local end_y = missing_note(add, missing, o.margin, below + 16, width - 2 * o.margin)
  return { width = width, height = math.ceil(math.max(end_y, key_bottom) + o.margin - 10), title = title,
           background = '#ffffff', missing = missing, shapes = out }
end

-- Figures to export. opts.cover: 'sections' (default, one figure each), 'song' (one
-- figure), or 'range' (one figure from opts.from to opts.to). Each figure is
-- {section?, label?, doc}; label names a figure that isn't one section.
function M.build_all(project, opts)
  opts = opts or {}
  local function with(extra)
    local o = {}
    for k, v in pairs(opts) do o[k] = v end
    for k, v in pairs(extra) do o[k] = v end
    return o
  end
  if opts.cover == 'song' or opts.cover == 'range' then
    local o = with({ whole = opts.cover == 'song' })
    local _, _, secs = M.span(project, o)
    local label = 'whole song'
    if opts.cover == 'range' and #secs == 1 then label = secs[1].sec.name
    elseif opts.cover == 'range' and #secs > 1 then label = ('%s to %s'):format(secs[1].sec.name, secs[#secs].sec.name) end
    return { { label = label, doc = M.build(project, o) } }
  end
  local out = {}
  for i = 1, math.max(#(project.sections or {}), 1) do
    out[#out + 1] = { section = project.sections and project.sections[i], doc = M.build(project, with({ section = i })) }
  end
  return out
end

return M
