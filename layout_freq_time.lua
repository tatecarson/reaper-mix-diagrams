-- Frequency spectrum over time, in the style of the course's In Your Eyes figure: for one
-- section, each source's frequency range as a box spanning when it plays, with time or
-- measures across the bottom, the shared Low / Mid / High log axis up the side, and a
-- key. Overlapping boxes are see-through; bigger boxes are drawn first so smaller ones
-- stay visible. Pure: takes the table from model.read and returns a shapes.lua doc.
--
-- Telling sources apart never depends on color alone (color-blind readers, grayscale
-- printing): each source also gets its own fill pattern and outline style, shown the same
-- way in the key, and boxes carry their names directly where there is room. Sources the
-- student left out (source.hide_freq_time) are not drawn.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local timeline = dofile(here .. 'timeline.lua')
local axis = dofile(here .. 'freq_axis.lua')
local snapshot = dofile(here .. 'layout_freq_snapshot.lua')

local M = {}

M.DEFAULTS = {
  width = 820,
  min_plot_w = 380,
  plot_h = 360,
  margin = 24,
  fill_opacity = 0.4,
  min_label_px = 28, -- closest two measure numbers may sit on the time axis
  box_label_size = 10,
}

local TIME_STEPS = { 1, 2, 5, 10, 15, 20, 30, 60, 120, 300 }

-- Non-color looks, given to sources in folder order: 8 distinct before repeating.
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

-- A source's states inside [t0, t1] as boxes {start, finish, lo, hi}: clipped to the
-- window, states with no range skipped, and touching states with the same range merged
-- (a split for some other value shouldn't split the box). Also returns whether the
-- source sounds in the window at all.
function M.blocks(states, t0, t1)
  local sorted = {}
  for _, st in ipairs(states or {}) do sorted[#sorted + 1] = st end
  table.sort(sorted, function(a, b) return a.start < b.start end)
  local out, sounds = {}, false
  for _, st in ipairs(sorted) do
    local s, f = math.max(st.start, t0), math.min(st.finish, t1)
    if f - s > 1e-6 then
      sounds = true
      if not (st.unset and st.unset.freq_lo and st.unset.freq_hi) then
        local lo, hi = st.attrs.freq_lo, st.attrs.freq_hi
        local last = out[#out]
        if last and last.lo == lo and last.hi == hi and s <= last.finish + 0.05 then
          last.finish = math.max(last.finish, f)
        else
          out[#out + 1] = { start = s, finish = f, lo = lo, hi = hi }
        end
      end
    end
  end
  return out, sounds
end

-- Ticks for the time axis: {t, label?} plus the axis caption. Measure numbers when the
-- project labels measures and the section has barlines (thinned so labels don't collide),
-- otherwise round-second steps.
function M.time_ticks(project, sec, t0, t1, plot_w)
  local px_per_s = plot_w / (t1 - t0)
  if project.timebase == 'measures' and sec and sec.barlines and #sec.barlines > 1 then
    local bars = sec.barlines
    local measure_px = (bars[#bars].time - bars[1].time) / (#bars - 1) * px_per_s
    local every = 1
    while measure_px * every < M.DEFAULTS.min_label_px and every < 64 do every = every * 2 end
    local ticks = {}
    for i, b in ipairs(bars) do
      ticks[#ticks + 1] = { t = b.time, label = (i - 1) % every == 0 and tostring(b.measure) or nil }
    end
    return ticks, 'Measures'
  end
  local step = TIME_STEPS[#TIME_STEPS]
  for _, s in ipairs(TIME_STEPS) do
    if s * px_per_s >= 60 then step = s; break end
  end
  local ticks = {}
  local t = math.ceil(t0 / step - 1e-9) * step
  while t <= t1 + 1e-9 do
    ticks[#ticks + 1] = { t = t, label = timeline.fmt_time(t) }
    t = t + step
  end
  return ticks, 'Time'
end

local function message_doc(title, message)
  return { width = 480, height = 120, title = title, background = '#ffffff', missing = {}, shapes = {
    { kind = 'text', x = 240, y = 40, text = title, size = 16, weight = 'bold', anchor = 'middle' },
    { kind = 'text', x = 240, y = 76, text = message, size = 12, anchor = 'middle', color = palette.MUTED },
  } }
end

-- What a figure covers. opts.whole: the whole song. opts.from / opts.to: a run of
-- sections (indices, inclusive). Otherwise opts.section (index, default 1).
-- Returns t0, t1, the sections inside as {sec, index} in order, and a heading.
function M.span(project, opts)
  opts = opts or {}
  local sections = project.sections or {}
  if #sections == 0 or opts.whole then
    local t0, t1 = timeline.extent(project)
    local secs = {}
    for i, s in ipairs(sections) do secs[#secs + 1] = { sec = s, index = i } end
    return t0, t1, secs, 'Whole song'
  end
  local function clamp(i) return math.max(1, math.min(i, #sections)) end
  local a = clamp(opts.from or opts.section or 1)
  local b = math.max(a, clamp(opts.to or a))
  local secs = {}
  for i = a, b do secs[#secs + 1] = { sec = sections[i], index = i } end
  local first, last = sections[a], sections[b]
  if a == b then return first.start, first.finish, secs, snapshot.section_heading(project, first) end
  local times = timeline.fmt_time(first.start) .. '-' .. timeline.fmt_time(last.finish)
  local heading
  if project.timebase == 'measures' and first.start_measure then
    heading = ('%s to %s, mm. %d-%d (%s)'):format(first.name, last.name, first.start_measure,
      last.end_measure or last.start_measure, times)
  else
    heading = ('%s to %s (%s)'):format(first.name, last.name, times)
  end
  return first.start, last.finish, secs, heading
end

-- opts: overrides for M.DEFAULTS, plus what to cover (see M.span) and title.
-- A figure covering two or more sections gets a strip of section names above the plot
-- and dashed lines at the section boundaries, and widens a little per section.
-- Returns a doc; doc.missing lists sources that play but have no range set anywhere here.
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end

  local t0, t1, secs, heading = M.span(project, o)
  local multi = #secs >= 2
  if multi and not (opts and opts.width) then o.width = math.min(1100, math.max(o.width, 560 + 90 * #secs)) end
  -- Barlines across every section covered, for measure ticks.
  local bars, sec = {}, nil
  for _, s in ipairs(secs) do
    for _, b in ipairs(s.sec.barlines or {}) do
      if #bars == 0 or b.time > bars[#bars].time + 1e-6 then bars[#bars + 1] = b end
    end
  end
  if #secs > 0 then sec = { barlines = bars } end
  local title = o.title or ('Frequency Over Time: ' .. heading)
  if not t0 then return message_doc(title, 'Add sections and sources to draw frequency over time.') end

  local entries, missing = {}, {}
  for i, src in ipairs(project.sources or {}) do
    if not src.hide_freq_time then
      local blocks, sounds = M.blocks(src.states, t0, t1)
      if #blocks > 0 then
        local fill, stroke = palette.for_source(src, i)
        local look = M.look(#entries + 1)
        entries[#entries + 1] = { name = src.name, fill = fill, stroke = stroke, blocks = blocks,
                                  pattern = look.pattern, dash = look.dash }
      elseif sounds then
        missing[#missing + 1] = src.name
      end
    end
  end
  if #entries == 0 and #missing == 0 then
    return message_doc(title, (multi and 'No source plays here yet.' or 'No source plays in this section yet.')
      .. ' Mark spans on the Frequency tab.')
  end

  -- Horizontal layout: band names | plot | Hz ticks | key.
  local key_w = 40
  for _, e in ipairs(entries) do key_w = math.max(key_w, shapes.text_width(e.name, 11) + 34) end
  key_w = math.ceil(key_w)
  local x0 = o.margin + axis.gutter()
  local plot_w = math.max(o.min_plot_w, o.width - o.margin - key_w - 20 - axis.RIGHT_TICKS - x0)
  local key_x = x0 + plot_w + axis.RIGHT_TICKS + 20
  local width = math.ceil(key_x + key_w + o.margin)
  local x_of = timeline.scale(t0, t1, x0, x0 + plot_w)

  local strip_y = project.title and 64 or 52
  local STRIP_H = 22
  local top = multi and strip_y + STRIP_H + 6 or strip_y
  local bottom = top + o.plot_h
  local y_of = axis.y_mapper(top, bottom)

  local out = {}
  local function add(s) out[#out + 1] = s end
  add({ kind = 'text', x = width / 2, y = 30, text = title, size = 16, weight = 'bold', anchor = 'middle' })
  if project.title then
    add({ kind = 'text', x = width / 2, y = 50, text = project.title, size = 12, anchor = 'middle', color = palette.MUTED })
  end
  axis.frame(add, x0, plot_w, top, bottom, y_of, 8)

  -- Section strip and boundary lines, so a reader can tell where each section falls.
  if multi then
    for k, s in ipairs(secs) do
      local sx0, sx1 = x_of(math.max(s.sec.start, t0)), x_of(math.min(s.sec.finish, t1))
      if sx1 > sx0 then
        add({ kind = 'rect', x = sx0, y = strip_y, w = sx1 - sx0, h = STRIP_H, fill = palette.for_section(s.sec, s.index),
              stroke = palette.MUTED, id = 'section:' .. s.sec.name })
        local text, size = timeline.fit_label(s.sec.name, sx1 - sx0 - 6, 11, 8)
        if text ~= '' then
          add({ kind = 'text', x = (sx0 + sx1) / 2, y = strip_y + STRIP_H / 2, text = text, size = size,
                anchor = 'middle', baseline = 'middle' })
        end
        if k > 1 then
          add({ kind = 'line', x1 = sx0, y1 = top, x2 = sx0, y2 = bottom, stroke = palette.GUIDE, dash = { 4, 3 } })
        end
      end
    end
  end

  -- Boxes, biggest first so smaller ones stay visible on top.
  local boxes, name_of, order_of = {}, {}, {}
  for ei, e in ipairs(entries) do
    for _, b in ipairs(e.blocks) do
      local bx0, bx1 = x_of(b.start), x_of(b.finish)
      local y_top, y_bot = y_of(b.hi), y_of(b.lo)
      if y_bot - y_top < 4 then
        local mid = (y_top + y_bot) / 2
        y_top, y_bot = mid - 2, mid + 2
      end
      local box = { kind = 'rect', x = bx0, y = y_top, w = math.max(bx1 - bx0, 1), h = y_bot - y_top, rx = 1,
                    fill = e.fill, fill_opacity = o.fill_opacity, stroke = e.stroke, stroke_width = 1.5,
                    pattern = e.pattern, dash = e.dash, id = 'source:' .. e.name }
      boxes[#boxes + 1] = box
      name_of[box], order_of[box] = e.name, ei
    end
  end
  table.sort(boxes, function(a, b)
    if a.w * a.h ~= b.w * b.h then return a.w * a.h > b.w * b.h end
    return a.x < b.x
  end)
  for _, b in ipairs(boxes) do add(b) end

  -- Names on the boxes. Boxes in exactly the same place share one label, listing the
  -- names in ANALYSIS folder order.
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
  -- Smaller boxes choose spots first: they have the least room.
  table.sort(items, function(a, b) return a.box.w * a.box.h < b.box.w * b.box.h end)
  local box_labels = M.place_labels(items, o.box_label_size)

  axis.band_labels(add, x0, y_of)
  axis.hz_ticks(add, x0 + plot_w, top, y_of)

  -- Time axis.
  local ticks, caption = M.time_ticks(project, sec, t0, t1, plot_w)
  for _, tk in ipairs(ticks) do
    local x = x_of(tk.t)
    add({ kind = 'line', x1 = x, y1 = bottom, x2 = x, y2 = bottom + (tk.label and 6 or 3), stroke = palette.MUTED })
    if tk.label then
      add({ kind = 'text', x = x, y = bottom + 8, text = tk.label, size = 10, anchor = 'middle', baseline = 'top',
            color = palette.MUTED })
    end
  end
  add({ kind = 'text', x = x0 + plot_w / 2, y = bottom + 36, text = caption, size = 11, anchor = 'middle' })

  for _, l in ipairs(box_labels) do add(l) end

  -- Key: each swatch shows the source's color, pattern and outline.
  add({ kind = 'text', x = key_x, y = top + 4, text = 'Key', size = 12, weight = 'bold', baseline = 'top' })
  for i, e in ipairs(entries) do
    local y = top + 24 + (i - 1) * 22
    add({ kind = 'rect', x = key_x, y = y, w = 24, h = 16, rx = 1, fill = e.fill, fill_opacity = o.fill_opacity,
          stroke = e.stroke, stroke_width = 1.5, pattern = e.pattern, dash = e.dash })
    add({ kind = 'text', x = key_x + 30, y = y + 8, text = e.name, size = 11, baseline = 'middle' })
  end
  local key_bottom = top + 24 + #entries * 22

  local y = axis.missing_note(add, missing, o.margin, math.max(bottom + 58, key_bottom + 10), width - 2 * o.margin)
  return { width = width, height = math.ceil(math.max(y, key_bottom) + o.margin - 10), title = title,
           background = '#ffffff', missing = missing, shapes = out }
end

-- One doc per section (or one for the whole song when there are no sections).
-- opts.cover: 'sections' (default, one figure each), 'song' (one figure), or 'range'
-- (one figure from opts.from to opts.to). Each figure is {section?, label?, doc}; label
-- names a figure that isn't one section.
function M.build_all(project, opts)
  opts = opts or {}
  local out = {}
  if opts.cover == 'song' or opts.cover == 'range' then
    local o = {}
    for k, v in pairs(opts) do o[k] = v end
    o.whole = opts.cover == 'song'
    local _, _, secs = M.span(project, o)
    local label = 'whole song'
    if opts.cover == 'range' and #secs == 1 then label = secs[1].sec.name
    elseif opts.cover == 'range' and #secs > 1 then label = ('%s to %s'):format(secs[1].sec.name, secs[#secs].sec.name) end
    return { { label = label, doc = M.build(project, o) } }
  end
  local n = #(project.sections or {})
  for i = 1, math.max(n, 1) do
    local o = {}
    for k, v in pairs(opts or {}) do o[k] = v end
    o.section = i
    out[#out + 1] = { section = project.sections and project.sections[i], doc = M.build(project, o) }
  end
  return out
end

return M
