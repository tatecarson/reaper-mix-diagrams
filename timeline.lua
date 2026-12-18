-- Time-axis pieces shared by every time-based diagram (form chart, frequency over time,
-- stereo location graph, dynamic contour): extent, scaling, span merging, and the
-- labeled section bar with timestamps or measure numbers. Pure.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')

local M = {}

-- 62.4 -> '1:02'; 3725 -> '1:02:05'.
function M.fmt_time(t)
  local s = math.floor(math.max(0, t) + 0.5)
  local h, m = s // 3600, (s % 3600) // 60
  s = s % 60
  if h > 0 then return string.format('%d:%02d:%02d', h, m, s) end
  return string.format('%d:%02d', m, s)
end

-- Earliest and latest time covered by sections or states; nil when the project is empty.
function M.extent(project)
  local t0, t1
  local function cover(a, b)
    t0 = t0 and math.min(t0, a) or a
    t1 = t1 and math.max(t1, b) or b
  end
  for _, s in ipairs(project.sections or {}) do cover(s.start, s.finish) end
  for _, src in ipairs(project.sources or {}) do
    for _, st in ipairs(src.states or {}) do cover(st.start, st.finish) end
  end
  if not t0 or t1 <= t0 then return nil end
  return t0, t1
end

-- Linear map from time to x.
function M.scale(t0, t1, x0, x1)
  local k = (x1 - x0) / (t1 - t0)
  return function(t) return x0 + (t - t0) * k end
end

M.GAP = 0.05 -- seconds: two spans this close count as touching

-- Merge states into presence spans: splitting an item to change an attribute must not
-- show up as a gap. States are {start, finish}; gaps shorter than `gap` s are closed.
function M.merge_spans(states, gap)
  gap = gap or M.GAP
  local sorted = {}
  for _, s in ipairs(states or {}) do sorted[#sorted + 1] = { start = s.start, finish = s.finish } end
  table.sort(sorted, function(a, b) return a.start < b.start end)
  local out = {}
  for _, s in ipairs(sorted) do
    local last = out[#out]
    if last and s.start <= last.finish + gap then
      last.finish = math.max(last.finish, s.finish)
    else
      out[#out + 1] = s
    end
  end
  return out
end

-- Shortest section width that still fits every section label at `size`.
function M.px_per_second_for_labels(sections, size, pad)
  local need = 0
  for _, s in ipairs(sections) do
    local dur = s.finish - s.start
    if dur > 0 then need = math.max(need, (shapes.text_width(s.name, size) + pad) / dur) end
  end
  return need
end

-- Shrinks then truncates a label to fit `width`. Returns text, size (text may be '').
function M.fit_label(text, width, size, min_size)
  while size > min_size and shapes.text_width(text, size) > width do size = size - 1 end
  if shapes.text_width(text, size) <= width then return text, size end
  local chars = {}
  for ch in text:gmatch(utf8.charpattern) do chars[#chars + 1] = ch end
  for n = #chars - 1, 1, -1 do
    local t = table.concat(chars, '', 1, n) .. '…'
    if shapes.text_width(t, size) <= width then return t, size end
  end
  return '', size
end

local function boundary_label(project, section, at_end)
  if project.timebase == 'measures' and section.start_measure then
    return 'm. ' .. (at_end and (section.end_measure or section.start_measure) + 1 or section.start_measure)
  end
  return M.fmt_time(at_end and section.finish or section.start)
end

-- The labeled bar of sections plus boundary labels underneath.
-- opts: {x_of, y, h, size, min_size, first_index}. first_index: the song position of the
-- first section given (default 1), so a run of sections keeps the shading it has on the
-- other figures. Returns a shape list and the y below the labels.
function M.section_bar(project, opts)
  local out, x_of, y, h = {}, opts.x_of, opts.y, opts.h or 34
  local size, min_size = opts.size or 12, opts.min_size or 8
  local sections = project.sections or {}
  for i, s in ipairs(sections) do
    local x0, x1 = x_of(s.start), x_of(s.finish)
    out[#out + 1] = { kind = 'rect', x = x0, y = y, w = x1 - x0, h = h, fill = palette.for_section(s, (opts.first_index or 1) + i - 1),
                      stroke = palette.MUTED, id = 'section:' .. s.name }
    local text, fitted = M.fit_label(s.name, x1 - x0 - 6, size, min_size)
    if text ~= '' then
      out[#out + 1] = { kind = 'text', x = (x0 + x1) / 2, y = y + h / 2, text = text, size = fitted,
                        anchor = 'middle', baseline = 'middle' }
    end
  end
  -- Boundary labels at each section start, plus the end of a section when the next one
  -- doesn't start there. Two staggered rows; a label that fits neither row is dropped.
  local marks = {}
  for i, s in ipairs(sections) do
    marks[#marks + 1] = { x = x_of(s.start), text = boundary_label(project, s, false) }
    local nxt = sections[i + 1]
    if not nxt or nxt.start > s.finish + 0.01 then
      marks[#marks + 1] = { x = x_of(s.finish), text = boundary_label(project, s, true) }
    end
  end
  local label_size, row_h = 10, 13
  local row_end = { -math.huge, -math.huge }
  local rows_used = 0
  for _, m in ipairs(marks) do
    local w = shapes.text_width(m.text, label_size)
    for row = 1, 2 do
      if m.x - w / 2 > row_end[row] + 4 then
        row_end[row] = m.x + w / 2
        rows_used = math.max(rows_used, row)
        out[#out + 1] = { kind = 'line', x1 = m.x, y1 = y + h, x2 = m.x, y2 = y + h + 4 + (row - 1) * row_h,
                          stroke = palette.MUTED }
        out[#out + 1] = { kind = 'text', x = m.x, y = y + h + 5 + (row - 1) * row_h, text = m.text,
                          size = label_size, anchor = 'middle', baseline = 'top', color = palette.MUTED }
        break
      end
    end
  end
  return out, y + h + 6 + math.max(rows_used, 1) * row_h
end

-- ---------------------------------------------------------------- figures over time

-- 'Verse 2 (1:02-1:31)' or 'Verse 2, mm. 32-45 (1:02-1:31)'.
function M.section_heading(project, sec)
  if not sec then return 'Whole song' end
  local times = M.fmt_time(sec.start) .. '-' .. M.fmt_time(sec.finish)
  if project.timebase == 'measures' and sec.start_measure then
    return ('%s, mm. %d-%d (%s)'):format(sec.name, sec.start_measure, sec.end_measure or sec.start_measure, times)
  end
  return ('%s (%s)'):format(sec.name, times)
end

-- What a figure covers. opts.whole: the whole song. opts.from / opts.to: a run of
-- sections (indices, inclusive). Otherwise opts.section (index, default 1).
-- Returns t0, t1, the sections inside as {sec, index} in order, and a heading.
function M.span(project, opts)
  opts = opts or {}
  local sections = project.sections or {}
  if #sections == 0 or opts.whole then
    local t0, t1 = M.extent(project)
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
  if a == b then return first.start, first.finish, secs, M.section_heading(project, first) end
  local times = M.fmt_time(first.start) .. '-' .. M.fmt_time(last.finish)
  local heading
  if project.timebase == 'measures' and first.start_measure then
    heading = ('%s to %s, mm. %d-%d (%s)'):format(first.name, last.name, first.start_measure,
      last.end_measure or last.start_measure, times)
  else
    heading = ('%s to %s (%s)'):format(first.name, last.name, times)
  end
  return first.start, last.finish, secs, heading
end

-- Barlines across the sections a figure covers ({sec, index} list from M.span), in order
-- and without repeats where sections meet.
function M.barlines(secs)
  local bars = {}
  for _, s in ipairs(secs) do
    for _, b in ipairs(s.sec.barlines or {}) do
      if #bars == 0 or b.time > bars[#bars].time + 1e-6 then bars[#bars + 1] = b end
    end
  end
  return bars
end

M.TIME_STEPS = { 1, 2, 5, 10, 15, 20, 30, 60, 120, 300 }
M.MIN_LABEL_PX = 28 -- closest two measure numbers may sit on a time axis

-- Ticks for a time axis: {t, label?} plus the axis caption. Measure numbers when the
-- project labels measures and there are barlines (sec.barlines; thinned so labels don't
-- collide), otherwise round-second steps.
function M.time_ticks(project, sec, t0, t1, plot_w)
  local px_per_s = plot_w / (t1 - t0)
  if project.timebase == 'measures' and sec and sec.barlines and #sec.barlines > 1 then
    local bars = sec.barlines
    local measure_px = (bars[#bars].time - bars[1].time) / (#bars - 1) * px_per_s
    local every = 1
    while measure_px * every < M.MIN_LABEL_PX and every < 64 do every = every * 2 end
    local ticks = {}
    for i, b in ipairs(bars) do
      ticks[#ticks + 1] = { t = b.time, label = (i - 1) % every == 0 and tostring(b.measure) or nil }
    end
    return ticks, 'Measures'
  end
  local step = M.TIME_STEPS[#M.TIME_STEPS]
  for _, s in ipairs(M.TIME_STEPS) do
    if s * px_per_s >= 60 then step = s; break end
  end
  local ticks = {}
  local t = math.ceil(t0 / step - 1e-9) * step
  while t <= t1 + 1e-9 do
    ticks[#ticks + 1] = { t = t, label = M.fmt_time(t) }
    t = t + step
  end
  return ticks, 'Time'
end

-- Under a figure's plot: the time axis (ticks with times or measure numbers, and the
-- Time / Measures caption left of them), then the section bar with boundary times or
-- measures (Moylan Fig 8.5). secs: from M.span. x0, plot_w: the plot's left edge and
-- width; bottom: its lower edge. Returns the y below everything added.
function M.axis_below(add, project, secs, t0, t1, x_of, x0, plot_w, bottom, bar_h)
  local ticks, caption = M.time_ticks(project, { barlines = M.barlines(secs) }, t0, t1, plot_w)
  for _, tk in ipairs(ticks) do
    local x = x_of(tk.t)
    add({ kind = 'line', x1 = x, y1 = bottom, x2 = x, y2 = bottom + (tk.label and 6 or 3), stroke = palette.MUTED })
    if tk.label then
      add({ kind = 'text', x = x, y = bottom + 8, text = tk.label, size = 10, anchor = 'middle', baseline = 'top',
            color = palette.MUTED })
    end
  end
  -- Keep the caption clear of a time label centered on the axis itself.
  local gap = 9
  local tk1 = ticks[1]
  if tk1 and tk1.label and x_of(tk1.t) - x0 < shapes.text_width(tk1.label, 10) / 2 + 4 then
    gap = math.max(gap, shapes.text_width(tk1.label, 10) / 2 - (x_of(tk1.t) - x0) + 6)
  end
  add({ kind = 'text', x = x0 - gap, y = bottom + 8, text = caption, size = 10, anchor = 'end', baseline = 'top' })

  local below = bottom + 28
  if #secs > 0 then
    local covered = {}
    for k, s in ipairs(secs) do covered[k] = s.sec end
    local bar_y = below
    local bar
    bar, below = M.section_bar({ sections = covered, timebase = project.timebase },
      { x_of = x_of, y = bar_y, h = bar_h or 26, size = 11, first_index = secs[1].index })
    for _, s in ipairs(bar) do add(s) end
    add({ kind = 'text', x = x0 - 9, y = bar_y + (bar_h or 26) / 2, text = 'Sections', size = 11, weight = 'bold',
          anchor = 'end', baseline = 'middle' })
  end
  return below
end

-- Room the 'Time' / 'Measures' and 'Sections' captions need left of the plot (the time
-- caption sits left of the first time label, which is centered on the axis).
function M.caption_width()
  return math.max(shapes.text_width('Measures', 10) + shapes.text_width('0:00', 10) / 2,
    shapes.text_width('Sections', 11, 'bold'))
end

-- The figures one export makes, with build(project, opts) drawing each. opts.cover:
-- 'sections' (default, one figure each), 'song' (one figure), or 'range' (one figure
-- from opts.from to opts.to). Each figure is {section?, label?, doc}; label names a
-- figure that isn't one section.
function M.build_all(project, opts, build)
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
    return { { label = label, doc = build(project, o) } }
  end
  local out = {}
  for i = 1, math.max(#(project.sections or {}), 1) do
    -- The panel always passes its saved From/To; one figure per section must ignore them,
    -- because span prefers from/to over section.
    local o = with({ section = i })
    o.from, o.to, o.whole = nil, nil, nil
    out[#out + 1] = { section = project.sections and project.sections[i], doc = build(project, o) }
  end
  return out
end

return M
