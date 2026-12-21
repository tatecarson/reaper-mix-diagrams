-- Program dynamic contour, after Moylan Fig 9.2 and the Waxahatchee "Fire" loudness
-- graph: one line for how loud the whole track feels over time, on a pp-ff axis, with
-- the reference dynamic level (RDL) as a dashed line labeled in a box on the left. Time
-- or measure numbers run along the bottom with the section bar underneath, as in the
-- other figures over time.
--
-- The line comes from the DYNAMIC CONTOUR track's envelope (project.contour.points, see
-- contour.lua): a square point steps, a linear one ramps, curves are drawn as curves.
-- Before the first point and after the last the level holds, as REAPER plays it.
-- What a figure covers (one section, a run, or the whole song) works as in the stereo
-- location graph (timeline.span). Pure: takes the table from model.read and returns a
-- shapes.lua doc. doc.no_rdl is true when the RDL isn't set.
--
-- With project.measured (model.read's LUFS-S readings, there only while the project's
-- overlay option is on; see loudness.lua) the figure also shows the measured short-term loudness: a dotted gray step line, one
-- step per 3 s window, under the contour and the RDL so they stay readable, read off a
-- LUFS axis on the right and named in a key under the section bar. opts.measured =
-- false leaves the overlay out. doc.no_measured is true when the overlay is on but this
-- figure has no reading to show, which a note under it says.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local timeline = dofile(here .. 'timeline.lua')
local figure = dofile(here .. 'figure.lua')
local contour = dofile(here .. 'contour.lua')
local loudness = dofile(here .. 'loudness.lua')
local axis = dofile(here .. 'dynamic_axis.lua')

local M = {}

M.DEFAULTS = {
  width = 820,
  min_plot_w = 380,
  plot_h = 280,
  margin = 24,
  bar_h = 26,
  line_width = 2,
}

M.RDL_SIZE = 11
M.MEASURED_DASH = { 2, 3 } -- dots, so it never reads as the RDL's dashes
M.MEASURED_NOTE = 'No measured loudness here: REAPER found no audio to measure on a track outside the ANALYSIS folder.'

M.span = timeline.span

local function rdl_box_w() return math.ceil(shapes.text_width('RDL', M.RDL_SIZE, 'bold')) + 10 end

-- Left of the plot: the RDL box, then the level labels, then the ticks. Also wide enough
-- for the 'Measures' and 'Sections' captions.
local function gutter()
  local w = rdl_box_w() + 8 + axis.names_width() + 12
  w = math.max(w, shapes.text_width('Measures', 10) + shapes.text_width('0:00', 10) / 2,
    shapes.text_width('Sections', 11, 'bold'))
  return math.ceil(w) + 6
end

-- Where a figure's time runs: the span it covers, or when the project has no sections
-- or spans yet, the drawn contour's own points.
local function time_window(project, o)
  local t0, t1, secs, heading = M.span(project, o)
  if not t0 then
    local pts = project.contour and project.contour.points or {}
    if #pts >= 2 and pts[#pts].time > pts[1].time then t0, t1 = pts[1].time, pts[#pts].time end
  end
  return t0, t1, secs, heading
end

-- opts: overrides for M.DEFAULTS, plus what to cover (see timeline.span) and title.
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end

  local t0, t1, secs, heading = time_window(project, o)
  local multi = #secs >= 2
  if multi and not (opts and opts.width) then o.width = math.min(1100, math.max(o.width, 560 + 90 * #secs)) end
  local title = o.title or ('Dynamic Contour: ' .. heading)
  local c = project.contour
  if not c then
    return figure.message_doc(title, 'Create the dynamic contour track on the Loudness tab, then draw on it.')
  end
  if #c.points == 0 then
    return figure.message_doc(title, 'Draw the contour on the DYNAMIC CONTOUR track\'s Dynamic level lane.')
  end
  if not t0 then return figure.message_doc(title, 'Add sections to show when the contour happens.') end

  -- The measured-loudness overlay's step lines inside this figure.
  local measured = o.measured ~= false and project.measured or nil
  local lines = measured and loudness.steps(measured, t0, t1) or {}
  local shown = #lines > 0

  local x0 = o.margin + gutter()
  local plot_w = math.max(o.min_plot_w, o.width - o.margin - x0)
  local width = math.ceil(x0 + plot_w + o.margin + (shown and axis.LUFS_GUTTER or 0))
  local x_of = timeline.scale(t0, t1, x0, x0 + plot_w)
  local top = project.title and 64 or 52
  local bottom = top + o.plot_h
  local y_of = axis.y_mapper(top, bottom)

  local out = {}
  local function add(s) out[#out + 1] = s end
  add({ kind = 'text', x = width / 2, y = 30, text = title, size = 16, weight = 'bold', anchor = 'middle' })
  if project.title then
    add({ kind = 'text', x = width / 2, y = 50, text = project.title, size = 12, anchor = 'middle', color = palette.MUTED })
  end

  axis.draw(add, x0, plot_w, top, bottom)

  -- Measured LUFS-S: one axis for the whole song (from every reading, not only those in
  -- this figure), so a section's figure and the whole song's can be read against each
  -- other. The dotted steps go under the RDL and the contour.
  if shown then
    local values = {}
    for _, r in ipairs(measured) do values[#values + 1] = r.lufs end
    local lo, hi, step = loudness.range(values)
    local y_lufs = axis.draw_lufs(add, x0 + plot_w, top, bottom, lo, hi, step)
    for _, line in ipairs(lines) do
      local pts = {}
      for _, corner in ipairs(line) do pts[#pts + 1] = x_of(corner[1]); pts[#pts + 1] = y_lufs(corner[2]) end
      add({ kind = 'polyline', points = pts, stroke = palette.MUTED, stroke_width = 1.5, dash = M.MEASURED_DASH,
            id = 'measured' })
    end
  end

  -- The RDL: dashed across the plot, under the contour so the contour stays readable
  -- where they meet.
  local rdl = project.rdl
  if rdl then
    local y = y_of(rdl)
    add({ kind = 'line', x1 = x0, y1 = y, x2 = x0 + plot_w, y2 = y, stroke = palette.INK, stroke_width = 1.5,
          dash = { 6, 4 }, id = 'rdl' })
  end

  -- The contour.
  local pts = {}
  for _, p in ipairs(contour.path(c.points, t0, t1)) do
    pts[#pts + 1] = x_of(p.t)
    pts[#pts + 1] = y_of(p.v)
  end
  if #pts == 2 then pts[3], pts[4] = pts[1] + 0.01, pts[2] end
  add({ kind = 'polyline', points = pts, stroke = palette.INK, stroke_width = o.line_width, id = 'contour' })

  -- The RDL box, left of the level names (Moylan Fig 9.2).
  if rdl then
    local bw, bh = rdl_box_w(), M.RDL_SIZE + 7
    local y = y_of(rdl)
    add({ kind = 'rect', x = o.margin, y = y - bh / 2, w = bw, h = bh, fill = '#ffffff', stroke = palette.INK, id = 'rdl_label' })
    add({ kind = 'text', x = o.margin + bw / 2, y = y, text = 'RDL', size = M.RDL_SIZE, weight = 'bold', anchor = 'middle',
          baseline = 'middle' })
    -- Between two levels, carry the dashed line from the box across the label column;
    -- at a level it would cross that level's name, which sits beside the box instead.
    if math.abs(rdl - 2 * math.floor(rdl / 2 + 0.5)) > 0.6 then
      add({ kind = 'line', x1 = o.margin + bw, y1 = y, x2 = x0, y2 = y, stroke = palette.INK, stroke_width = 1.5,
            dash = { 6, 4 } })
    end
  end

  -- Time axis.
  local bars = timeline.barlines(secs)
  local ticks, caption = timeline.time_ticks(project, { barlines = bars }, t0, t1, plot_w)
  for _, tk in ipairs(ticks) do
    local x = x_of(tk.t)
    add({ kind = 'line', x1 = x, y1 = bottom, x2 = x, y2 = bottom + (tk.label and 6 or 3), stroke = palette.MUTED })
    if tk.label then
      add({ kind = 'text', x = x, y = bottom + 8, text = tk.label, size = 10, anchor = 'middle', baseline = 'top',
            color = palette.MUTED })
    end
  end
  local gap = 9
  local tk1 = ticks[1]
  if tk1 and tk1.label and x_of(tk1.t) - x0 < shapes.text_width(tk1.label, 10) / 2 + 4 then
    gap = math.max(gap, shapes.text_width(tk1.label, 10) / 2 - (x_of(tk1.t) - x0) + 6)
  end
  add({ kind = 'text', x = x0 - gap, y = bottom + 8, text = caption, size = 10, anchor = 'end', baseline = 'top' })

  -- Section names underneath.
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

  -- What each line is, once there is more than the contour and the RDL to tell apart.
  if shown then
    local entries = { { name = 'Contour you drew: how loud the track feels', line = o.line_width, stroke = palette.INK } }
    if rdl then entries[#entries + 1] = { name = 'RDL', line = 1.5, dash = { 6, 4 }, stroke = palette.INK } end
    entries[#entries + 1] = { name = 'Measured: LUFS-S of the audio file in 3 s windows (right axis), '
      .. 'before volume, fades and FX', line = 1.5, dash = M.MEASURED_DASH, stroke = palette.MUTED }
    below = figure.key(add, entries, x0, below + 6)
  elseif measured then
    for _, line in ipairs(figure.wrap(M.MEASURED_NOTE, plot_w, 11)) do
      add({ kind = 'text', x = x0, y = below, text = line, size = 11, italic = true, color = palette.MUTED })
      below = below + 15
    end
  end

  return { width = width, height = math.ceil(below + o.margin), title = title, background = '#ffffff',
           missing = {}, no_rdl = rdl == nil, no_measured = measured ~= nil and not shown, shapes = out }
end

-- Figures to export. opts.cover: 'song' (the usual one), 'sections' (one figure each) or
-- 'range' (opts.from to opts.to); see timeline.build_all.
function M.build_all(project, opts) return timeline.build_all(project, opts, M.build) end

return M
