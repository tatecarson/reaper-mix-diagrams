-- Stereo location graph over time, after Moylan Fig 8.4 / 8.5: each source's stereo
-- image (pan_l to pan_r, in degrees) as a band spanning when it plays, on a vertical
-- axis with Left at the top and Right at the bottom (L / C / R at -30 / 0 / +30, the
-- speaker positions, plus degree ticks out to 45). Time or measure numbers run along the
-- bottom, with the section bar (names plus boundary times or measures) underneath, as in
-- Fig 8.5. Optionally one panel (tier) per tier folder, stacked like Fig 8.5's two tiers.
-- A span with an end position (attrs.moves) is a gradual pan: its band slants from where
-- the image starts to where it ends, like Fig 8.5's moving piano and voice.
--
-- Shares its conventions with layout_freq_time.lua through figure.lua and timeline.lua:
-- what a figure covers (one section, a run, or the whole song), see-through bands drawn
-- biggest first, a key on the right, and sources told apart by fill pattern and outline
-- as well as color, with names written inside the bands where there is room. Sources that play but have no stereo location
-- set are listed under the figure and returned in doc.missing. Sources the student left
-- out (source.hide_stereo_time) are not drawn.
-- Pure: takes the table from model.read and returns a shapes.lua doc.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local timeline = dofile(here .. 'timeline.lua')
local figure = dofile(here .. 'figure.lua')
local attrs = dofile(here .. 'attrs.lua')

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

M.look = figure.look
M.span = timeline.span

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

-- A source's states inside [t0, t1] as bands {start, finish, l, r, l2, r2}: l / r are
-- the edges at the start and l2 / r2 at the finish (equal unless the image moves).
-- Clipped to the window (a move clipped partway is cut where it is at the window edge),
-- states with no stereo location skipped, and touching still states in the same place
-- merged (a split for some other value shouldn't split the band). Also returns whether
-- the source sounds in the window at all.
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
        local dur = st.finish - st.start
        local l, r = attrs.pan_at(st.attrs, st.unset, (s - st.start) / dur)
        local l2, r2 = attrs.pan_at(st.attrs, st.unset, (f - st.start) / dur)
        local still = l == l2 and r == r2
        local last = out[#out]
        if still and last and last.l == last.l2 and last.r == last.r2 and last.l == l and last.r == r
          and s <= last.finish + 0.05 then
          last.finish = math.max(last.finish, f)
        else
          out[#out + 1] = { start = s, finish = f, l = l, r = r, l2 = l2, r2 = r2 }
        end
      end
    end
  end
  return out, sounds
end

-- Top and bottom y of a band's edges at one moment, at least `min_h` apart (a point
-- source still shows).
local function edge_ys(y_of, l, r, min_h)
  local y_top, y_bot = y_of(l), y_of(r)
  if y_bot - y_top < min_h then
    local mid = (y_top + y_bot) / 2
    y_top, y_bot = mid - min_h / 2, mid + min_h / 2
  end
  return y_top, y_bot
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

-- opts: overrides for M.DEFAULTS, plus what to cover (see timeline.span), panels
-- and title. Returns a doc; doc.missing lists sources that play here but have no stereo
-- location set anywhere in the span.
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end

  local t0, t1, secs, heading = M.span(project, o)
  local multi = #secs >= 2
  if multi and not (opts and opts.width) then o.width = math.min(1100, math.max(o.width, 560 + 90 * #secs)) end
  local bars = timeline.barlines(secs)
  local title = o.title or ('Stereo Location: ' .. heading)
  if not t0 then return figure.message_doc(title, 'Add sections and sources to draw a stereo location graph.') end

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
    return figure.message_doc(title, (multi and 'No source plays here yet.' or 'No source plays in this section yet.')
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
  local key_w = figure.key_width(entries)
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

  -- Bands, biggest first so smaller ones stay visible on top. A still band is a rect; a
  -- moving one is a polygon, labeled inside the part that every moment of it covers.
  local draws, label_boxes, name_of, order_of = {}, {}, {}, {}
  for ei, e in ipairs(entries) do order_of[e] = ei end
  for _, p in ipairs(panels) do
    for _, e in ipairs(p.entries) do
      for _, b in ipairs(e.blocks) do
        local bx0, bx1 = x_of(b.start), math.max(x_of(b.finish), x_of(b.start) + 1)
        local a_top, a_bot = edge_ys(p.y_of, b.l, b.r, 5)
        local z_top, z_bot = edge_ys(p.y_of, b.l2, b.r2, 5)
        local look = { fill = e.fill, fill_opacity = o.fill_opacity, stroke = e.stroke, stroke_width = 1.5,
                       pattern = e.pattern, dash = e.dash, id = 'source:' .. e.name }
        local shape, label_box
        if a_top == z_top and a_bot == z_bot then
          shape = { kind = 'rect', x = bx0, y = a_top, w = bx1 - bx0, h = a_bot - a_top, rx = 1 }
          label_box = shape
        else
          shape = { kind = 'polygon', points = { bx0, a_top, bx1, z_top, bx1, z_bot, bx0, a_bot } }
          local in_top, in_bot = math.max(a_top, z_top), math.min(a_bot, z_bot)
          if in_bot > in_top then label_box = { x = bx0, y = in_top, w = bx1 - bx0, h = in_bot - in_top } end
        end
        for k, v in pairs(look) do shape[k] = v end
        local top_y, bot_y = math.min(a_top, z_top), math.max(a_bot, z_bot)
        draws[#draws + 1] = { shape = shape, x = bx0, w = bx1 - bx0, h = bot_y - top_y }
        if label_box then
          label_boxes[#label_boxes + 1] = label_box
          name_of[label_box], order_of[label_box] = e.name, order_of[e]
        end
      end
    end
  end
  figure.biggest_first(draws)
  for _, d in ipairs(draws) do add(d.shape) end

  -- Names on the bands; bands in exactly the same place share one label.
  local box_labels = figure.box_labels(label_boxes, name_of, order_of, o.box_label_size)

  for _, p in ipairs(panels) do degree_labels(add, x0, p.y_of) end

  -- Time axis under the last panel.
  local ticks, caption = timeline.time_ticks(project, { barlines = bars }, t0, t1, plot_w)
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
      { x_of = x_of, y = bar_y, h = o.bar_h, size = 11, first_index = secs[1].index })
    for _, s in ipairs(bar) do add(s) end
    add({ kind = 'text', x = x0 - 9, y = bar_y + o.bar_h / 2, text = 'Sections', size = 11, weight = 'bold',
          anchor = 'end', baseline = 'middle' })
  end

  for _, l in ipairs(box_labels) do add(l) end

  -- Key: each swatch shows the source's color, pattern and outline.
  local key_bottom = figure.key(add, entries, key_x, top, o.fill_opacity)

  local end_y = figure.missing_note(add, 'No stereo location set for: ', missing, o.margin, below + 16, width - 2 * o.margin)
  return { width = width, height = math.ceil(math.max(end_y, key_bottom) + o.margin - 10), title = title,
           background = '#ffffff', missing = missing, shapes = out }
end

-- Figures to export. opts.cover: 'sections' (default, one figure each), 'song', or
-- 'range' (opts.from to opts.to); see timeline.build_all.
function M.build_all(project, opts) return timeline.build_all(project, opts, M.build) end

return M
