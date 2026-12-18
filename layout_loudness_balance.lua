-- Loudness balance graph, after Moylan's musical balance graph: each source's dynamic
-- level (pp to ff) over time on one shared axis, so a reader can see which sources are
-- louder than others at any moment and how the balance shifts from section to section.
-- Time or measure numbers run along the bottom, with the section bar underneath, as in
-- the course's own Fire loudness graph.
--
-- Each dynamic marking is a horizontal band (pp at the bottom, ff at the top, shaded in
-- alternate stripes) and each source a step line. Inside every band each source has its
-- own lane, in the same order in every band, so sources at the same level run side by
-- side instead of hiding one another (with six levels, several sources usually share
-- one). A source's line breaks where it stops playing.
--
-- Sources are never told apart by color alone (color-blind readers, grayscale printing):
-- each also gets a line look (dash pattern and width, 8 before repeating), shown the
-- same way in the key, and its name is written on its line where there is room.
-- Optionally one panel per tier folder, stacked like the stereo location graph's tiers.
-- Sources that play but have no dynamic level set are listed under the figure and
-- returned in doc.missing; sources the student left out (source.hide_loudness) are not
-- drawn. Pure: takes the table from model.read and returns a shapes.lua doc.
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
  lane = 7,           -- px between neighboring sources' lines inside a level band
  min_band_h = 30,    -- each dynamic level's band, at least
  margin = 24,
  label_size = 9,
  bar_h = 26,
  panels = 'single',  -- 'single' or 'tiers' (one panel per tier folder)
}

M.LEVELS = attrs.DYNAMICS -- pp .. ff, quietest first

-- Line looks, given to sources in folder order: a dash pattern and a width, 8 distinct
-- before repeating (the line version of figure.LOOKS).
M.LINE_LOOKS = {
  { width = 2 },
  { width = 2, dash = { 7, 4 } },
  { width = 2, dash = { 2, 3 } },
  { width = 2, dash = { 9, 3, 2, 3 } },
  { width = 3.5 },
  { width = 3.5, dash = { 8, 4 } },
  { width = 3.5, dash = { 3, 3 } },
  { width = 3.5, dash = { 10, 3, 3, 3 } },
}

function M.look(i) return M.LINE_LOOKS[(i - 1) % #M.LINE_LOOKS + 1] end

M.span = timeline.span

-- A source's states inside [t0, t1] as steps {start, finish, level} (level: 1 = pp ...
-- 6 = ff): clipped to the window, states with no dynamic level skipped, and touching
-- states at the same level merged (a split for some other value shouldn't show). Also
-- returns whether the source sounds in the window at all.
function M.blocks(states, t0, t1)
  local sorted = {}
  for _, st in ipairs(states or {}) do sorted[#sorted + 1] = st end
  table.sort(sorted, function(a, b) return a.start < b.start end)
  local out, sounds = {}, false
  for _, st in ipairs(sorted) do
    local s, f = math.max(st.start, t0), math.min(st.finish, t1)
    if f - s > 1e-6 then
      sounds = true
      local level = not (st.unset and st.unset.dynamic) and attrs.dynamic_index(st.attrs.dynamic)
      if level then
        local last = out[#out]
        if last and last.level == level and s <= last.finish + 0.05 then
          last.finish = math.max(last.finish, f)
        else
          out[#out + 1] = { start = s, finish = f, level = level }
        end
      end
    end
  end
  return out, sounds
end

-- Steps that touch in time, grouped into runs: each run is one unbroken line.
function M.runs(blocks)
  local runs = {}
  for i, b in ipairs(blocks) do
    if i > 1 and b.start <= blocks[i - 1].finish + 0.05 then
      table.insert(runs[#runs], b)
    else
      runs[#runs + 1] = { b }
    end
  end
  return runs
end

-- A panel's vertical layout for n sources: each level's band height, and a function
-- giving the y of a source's lane (1 = first in the panel) inside a level's band.
function M.bands(top, n, lane, min_band_h)
  local band_h = math.max(min_band_h, n * lane + lane)
  local function band_top(level) return top + (#M.LEVELS - level) * band_h end
  local function lane_y(level, k)
    return band_top(level) + (band_h - n * lane) / 2 + (k - 0.5) * lane
  end
  return band_h, band_top, lane_y
end

-- The points of a run's step line: flat through each step, straight up or down where
-- the level changes.
function M.line_points(run, x_of, y_of)
  local pts = {}
  local function push(x, y)
    local n = #pts
    if n >= 2 and math.abs(pts[n - 1] - x) < 0.01 and math.abs(pts[n] - y) < 0.01 then return end
    pts[n + 1], pts[n + 2] = x, y
  end
  for _, b in ipairs(run) do
    local y = y_of(b.level)
    local x0 = x_of(b.start)
    push(x0, y)
    push(math.max(x_of(b.finish), x0 + 1), y)
  end
  return pts
end

-- Names written on the lines. items: {text, segs = {{x0, x1, y}}} (one per run).
-- Each label sits on its own line with a white halo, at the first spot along the
-- run's longest flat stretch that doesn't touch a label already placed; runs with the
-- least room choose first, and a label that fits nowhere is left off (the key still
-- names it). Returns text shapes.
function M.line_labels(items, size)
  local h = size + 2
  local placed, out = {}, {}
  local function free(x, y, w)
    for _, p in ipairs(placed) do
      if x < p.x + p.w + 4 and p.x < x + w + 4 and y - h / 2 < p.y + h / 2 and p.y - h / 2 < y + h / 2 then
        return false
      end
    end
    return true
  end
  local function room(it)
    local best = 0
    for _, s in ipairs(it.segs) do best = math.max(best, s.x1 - s.x0) end
    return best
  end
  table.sort(items, function(a, b) return room(a) < room(b) end)
  for _, it in ipairs(items) do
    local w = shapes.text_width(it.text, size)
    local segs = {}
    for _, s in ipairs(it.segs) do segs[#segs + 1] = s end
    table.sort(segs, function(a, b) return a.x1 - a.x0 > b.x1 - b.x0 end)
    local done = false
    for _, s in ipairs(segs) do
      local x = s.x0 + 6
      while not done and x + w <= s.x1 - 4 do
        if free(x, s.y, w) then
          placed[#placed + 1] = { x = x, y = s.y, w = w }
          out[#out + 1] = { kind = 'text', x = x, y = s.y, text = it.text, size = size, baseline = 'middle',
                            halo = '#ffffff' }
          done = true
        end
        x = x + 12
      end
      if done then break end
    end
  end
  return out
end

-- Left of the plot: the level names; also the 'Time' / 'Sections' captions.
local function gutter()
  local w = 0
  for _, d in ipairs(M.LEVELS) do w = math.max(w, shapes.text_width(d, 13, 'bold')) end
  return math.ceil(math.max(w, timeline.caption_width())) + 16
end

-- opts: overrides for M.DEFAULTS, plus what to cover (see timeline.span), panels and
-- title. Returns a doc; doc.missing lists sources that play here but have no dynamic
-- level set anywhere in the span.
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end

  local t0, t1, secs, heading = M.span(project, o)
  local multi = #secs >= 2
  if multi and not (opts and opts.width) then o.width = math.min(1100, math.max(o.width, 560 + 90 * #secs)) end
  local title = o.title or ('Loudness Balance: ' .. heading)
  if not t0 then return figure.message_doc(title, 'Add sections and sources to draw a loudness balance graph.') end

  local entries, missing = {}, {}
  for i, src in ipairs(project.sources or {}) do
    if not src.hide_loudness then
      local blocks, sounds = M.blocks(src.states, t0, t1)
      if #blocks > 0 then
        local _, stroke = palette.for_source(src, i)
        local look = M.look(#entries + 1)
        entries[#entries + 1] = { name = src.name, tier = src.tier, stroke = stroke, blocks = blocks,
                                  line = look.width, dash = look.dash }
      elseif sounds then
        missing[#missing + 1] = src.name
      end
    end
  end
  if #entries == 0 and #missing == 0 then
    return figure.message_doc(title, (multi and 'No source plays here yet.' or 'No source plays in this section yet.')
      .. ' Mark spans on the Loudness tab.')
  end

  local panels = figure.panels(entries, project.tiers, o.panels)
  local stacked = #panels > 1

  -- Horizontal layout: level names | plot | key.
  local key_w = figure.key_width(entries)
  local x0 = o.margin + gutter()
  local plot_w = math.max(o.min_plot_w, o.width - o.margin - key_w - 24 - x0)
  local key_x = x0 + plot_w + 24
  local width = math.ceil(key_x + key_w + o.margin)
  local x_of = timeline.scale(t0, t1, x0, x0 + plot_w)

  -- Vertical layout: panels stacked, each with its tier name above it. A panel's bands
  -- are tall enough for a lane per source in it.
  local HEAD = 18
  local y = (project.title and 64 or 52) + (stacked and HEAD or 0)
  for _, p in ipairs(panels) do
    p.band_h, p.band_top, p.lane_y = M.bands(y, #p.entries, o.lane, o.min_band_h)
    p.top, p.bottom = y, y + #M.LEVELS * p.band_h
    y = p.bottom + 14 + HEAD
  end
  local top, bottom = panels[1].top, panels[#panels].bottom

  local out = {}
  local function add(s) out[#out + 1] = s end
  add({ kind = 'text', x = width / 2, y = 30, text = title, size = 16, weight = 'bold', anchor = 'middle' })
  if project.title then
    add({ kind = 'text', x = width / 2, y = 50, text = project.title, size = 12, anchor = 'middle', color = palette.MUTED })
  end

  -- Each panel: striped level bands, then the axis and level names.
  for i, p in ipairs(panels) do
    for level = 1, #M.LEVELS do
      local by = p.band_top(level)
      if level % 2 == 0 then
        add({ kind = 'rect', x = x0, y = by, w = plot_w, h = p.band_h, fill = palette.STRIPE })
      end
      if level < #M.LEVELS then
        add({ kind = 'line', x1 = x0, y1 = by, x2 = x0 + plot_w, y2 = by, stroke = '#dddddd' })
      end
    end
    if stacked then
      if i > 1 then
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

  -- The lines, one per unbroken run, and where each could carry its name.
  local label_items = {}
  for _, p in ipairs(panels) do
    for k, e in ipairs(p.entries) do
      local function y_of(level) return p.lane_y(level, k) end
      for _, run in ipairs(M.runs(e.blocks)) do
        add({ kind = 'polyline', points = M.line_points(run, x_of, y_of), stroke = e.stroke, stroke_width = e.line,
              dash = e.dash, id = 'source:' .. e.name })
        local segs = {}
        for _, b in ipairs(run) do segs[#segs + 1] = { x0 = x_of(b.start), x1 = x_of(b.finish), y = y_of(b.level) } end
        label_items[#label_items + 1] = { text = e.name, segs = segs }
      end
    end
  end
  local labels = M.line_labels(label_items, o.label_size)

  -- Axis lines and level names, drawn over the stripes.
  for _, p in ipairs(panels) do
    add({ kind = 'line', x1 = x0, y1 = p.top, x2 = x0, y2 = p.bottom, stroke = palette.INK })
    add({ kind = 'line', x1 = x0, y1 = p.bottom, x2 = x0 + plot_w, y2 = p.bottom, stroke = palette.INK })
    for level, name in ipairs(M.LEVELS) do
      local by = p.band_top(level)
      if level < #M.LEVELS then
        add({ kind = 'line', x1 = x0 - 6, y1 = by, x2 = x0, y2 = by, stroke = palette.INK })
      end
      add({ kind = 'text', x = x0 - 10, y = by + p.band_h / 2, text = name, size = 13, weight = 'bold', italic = true,
            anchor = 'end', baseline = 'middle' })
    end
  end

  local below = timeline.axis_below(add, project, secs, t0, t1, x_of, x0, plot_w, bottom, o.bar_h)

  for _, l in ipairs(labels) do add(l) end

  -- Key: each sample shows the source's color, dash and width.
  local key_bottom = figure.key(add, entries, key_x, top)

  local end_y = figure.missing_note(add, 'No dynamic level set for: ', missing, o.margin, below + 16, width - 2 * o.margin)
  return { width = width, height = math.ceil(math.max(end_y, key_bottom) + o.margin - 10), title = title,
           background = '#ffffff', missing = missing, shapes = out }
end

-- Figures to export. opts.cover: 'sections' (default, one figure each), 'song', or
-- 'range' (opts.from to opts.to); see timeline.build_all.
function M.build_all(project, opts) return timeline.build_all(project, opts, M.build) end

return M
