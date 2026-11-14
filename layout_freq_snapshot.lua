-- Frequency spectrum snapshot: for one section, each sounding source's frequency range
-- as a box on a log axis (high at the top), in the style of the course's Waxahatchee
-- "Fire" and In Your Eyes figures. Sources whose ranges don't overlap share a lane and
-- overlapping ones get their own, so boxes never hide each other. Optionally one panel
-- per tier. Pure: takes the table from model.read and returns a shapes.lua doc.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local timeline = dofile(here .. 'timeline.lua')
local geom = dofile(here .. 'editor_geom.lua')

local M = {}

M.DEFAULTS = {
  width = 640,        -- preferred total width; grows when many lanes need room
  plot_h = 400,
  margin = 24,
  label_size = 12,
  min_lane_w = 96,
  panels = 'single',  -- 'single' or 'tiers' (one panel per tier, like Waxahatchee Fig 3)
}

local BAND_LABELS = {
  { 'High', '1.3-20 kHz', 1300, 20000 },
  { 'Mid', '200 Hz-1.3 kHz', 200, 1300 },
  { 'Low', '20-200 Hz', 20, 200 },
}

-- The state of a source that holds during [t0, t1]: the one overlapping it longest.
function M.state_in(states, t0, t1)
  local best, best_overlap
  for _, st in ipairs(states or {}) do
    local overlap = math.min(st.finish, t1) - math.max(st.start, t0)
    if overlap > 1e-6 and (not best or overlap > best_overlap) then best, best_overlap = st, overlap end
  end
  return best
end

-- Interval partitioning: gives each entry {lo, hi} a .lane so entries in one lane never
-- overlap (touching is fine). Uses the fewest lanes possible. Returns the lane count.
function M.assign_lanes(entries)
  local sorted = {}
  for i, e in ipairs(entries) do sorted[i] = e end
  -- Ties keep the given order (the ANALYSIS folder order), so Guitar 1 comes before Guitar 2.
  local index = {}
  for i, e in ipairs(entries) do index[e] = i end
  table.sort(sorted, function(a, b)
    if a.lo ~= b.lo then return a.lo < b.lo end
    if a.hi ~= b.hi then return a.hi > b.hi end
    return index[a] < index[b]
  end)
  local tops = {}
  for _, e in ipairs(sorted) do
    local lane
    for i, top in ipairs(tops) do
      if top <= e.lo + 1e-9 then lane = i; break end
    end
    if not lane then lane = #tops + 1 end
    tops[lane] = e.hi
    e.lane = lane
  end
  return #tops
end

-- 'Verse 2 (1:02-1:31)' or 'Verse 2, mm. 32-45 (1:02-1:31)'.
function M.section_heading(project, sec)
  if not sec then return 'Whole song' end
  local times = timeline.fmt_time(sec.start) .. '-' .. timeline.fmt_time(sec.finish)
  if project.timebase == 'measures' and sec.start_measure then
    return ('%s, mm. %d-%d (%s)'):format(sec.name, sec.start_measure, sec.end_measure or sec.start_measure, times)
  end
  return ('%s (%s)'):format(sec.name, times)
end

-- Greedy word wrap to a pixel width.
local function wrap(text, width, size)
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

local function message_doc(title, message)
  return { width = 480, height = 120, title = title, background = '#ffffff', missing = {}, shapes = {
    { kind = 'text', x = 240, y = 40, text = title, size = 16, weight = 'bold', anchor = 'middle' },
    { kind = 'text', x = 240, y = 76, text = message, size = 12, anchor = 'middle', color = palette.MUTED },
  } }
end

-- opts: overrides for M.DEFAULTS, plus section (index into project.sections; default 1)
-- and title. Returns a doc; doc.missing lists sources that play but have no range set.
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end

  local sections = project.sections or {}
  local sec = #sections > 0 and sections[o.section or 1] or nil
  local t0, t1
  if sec then
    t0, t1 = sec.start, sec.finish
  else
    t0, t1 = timeline.extent(project)
  end
  local heading = M.section_heading(project, sec)
  local title = o.title or ('Frequency Spectrum: ' .. heading)
  if not t0 then return message_doc(title, 'Add sections and sources to draw a frequency spectrum.') end

  -- Gather what sounds in this section.
  local entries, missing = {}, {}
  for i, src in ipairs(project.sources or {}) do
    local st = M.state_in(src.states, t0, t1)
    if st then
      if st.unset and st.unset.freq_lo and st.unset.freq_hi then
        missing[#missing + 1] = src.name
      else
        local fill, stroke = palette.for_source(src, i)
        entries[#entries + 1] = {
          name = src.name, tier = src.tier, lo = st.attrs.freq_lo, hi = st.attrs.freq_hi,
          density = not (st.unset and st.unset.density) and st.attrs.density or nil,
          fill = fill, stroke = stroke,
        }
      end
    end
  end
  if #entries == 0 and #missing == 0 then
    return message_doc(title, 'No source plays in this section yet. Mark spans on the Frequency tab.')
  end

  -- Panels: one, or one per tier (untiered sources first).
  local panels = {}
  if o.panels == 'tiers' and #(project.tiers or {}) > 0 then
    local by = { [''] = {} }
    local order = { '' }
    for _, t in ipairs(project.tiers) do by[t] = {}; order[#order + 1] = t end
    for _, e in ipairs(entries) do table.insert(by[e.tier or ''] or by[''], e) end
    for _, name in ipairs(order) do
      if #by[name] > 0 then panels[#panels + 1] = { name = name, entries = by[name] } end
    end
  end
  if #panels == 0 then panels = { { name = '', entries = entries } } end
  local total_lanes = 0
  for _, p in ipairs(panels) do
    p.lanes = math.max(1, M.assign_lanes(p.entries))
    total_lanes = total_lanes + p.lanes
  end

  -- Horizontal layout.
  local gutter = 0
  for _, b in ipairs(BAND_LABELS) do gutter = math.max(gutter, shapes.block_width(b[1] .. '\n' .. b[2], 11)) end
  gutter = math.ceil(gutter) + 18
  local right_ticks, panel_gap = 34, 24
  local base = o.width - 2 * o.margin - gutter - right_ticks - panel_gap * (#panels - 1)
  local plot_w = math.max(base, total_lanes * o.min_lane_w)
  local x0 = o.margin + gutter
  local width = math.ceil(x0 + plot_w + panel_gap * (#panels - 1) + right_ticks + o.margin)

  -- Vertical layout: log frequency, high at the top.
  local top = (project.title and 64 or 52) + (#panels > 1 and 18 or 0)
  local bottom = top + o.plot_h
  local function y_of(f) return geom.freq_x(f, bottom, top) end

  local out, boxes, labels = {}, {}, {}
  local function add(s) out[#out + 1] = s end
  add({ kind = 'text', x = width / 2, y = 30, text = title, size = 16, weight = 'bold', anchor = 'middle' })
  if project.title then
    add({ kind = 'text', x = width / 2, y = 50, text = project.title, size = 12, anchor = 'middle', color = palette.MUTED })
  end

  local px = x0
  for pi, p in ipairs(panels) do
    p.x = px
    p.w = plot_w * p.lanes / total_lanes
    px = px + p.w + panel_gap
    -- Band shading and dividers.
    for bi, b in ipairs(BAND_LABELS) do
      if bi % 2 == 0 then
        add({ kind = 'rect', x = p.x, y = y_of(b[4]), w = p.w, h = y_of(b[3]) - y_of(b[4]), fill = palette.STRIPE })
      end
    end
    for _, f in ipairs({ 200, 1300 }) do
      add({ kind = 'line', x1 = p.x - (pi == 1 and 8 or 0), y1 = y_of(f), x2 = p.x + p.w, y2 = y_of(f),
            stroke = palette.GUIDE, dash = { 3, 3 } })
    end
    add({ kind = 'line', x1 = p.x, y1 = top, x2 = p.x, y2 = bottom, stroke = palette.INK })
    add({ kind = 'line', x1 = p.x, y1 = bottom, x2 = p.x + p.w, y2 = bottom, stroke = palette.INK })
    if #panels > 1 and p.name ~= '' then
      add({ kind = 'text', x = p.x + p.w / 2, y = top - 8, text = p.name, size = 12, weight = 'bold', anchor = 'middle' })
    end
    -- Boxes, then labels on top of every box.
    local lane_w = p.w / p.lanes
    for _, e in ipairs(p.entries) do
      local bx = p.x + (e.lane - 1) * lane_w + 5
      local bw = lane_w - 10
      local y_top, y_bot = y_of(e.hi), y_of(e.lo)
      if y_bot - y_top < 6 then
        local mid = (y_top + y_bot) / 2
        y_top, y_bot = mid - 3, mid + 3
      end
      boxes[#boxes + 1] = { kind = 'rect', x = bx, y = y_top, w = bw, h = y_bot - y_top, rx = 2,
                            fill = e.fill, stroke = e.stroke, id = 'source:' .. e.name }
      local text, size = timeline.fit_label(e.name, bw - 6, o.label_size, 8)
      local h = y_bot - y_top
      -- The density line shares the name's size: shrink both (down to 9) to fit it,
      -- or leave the density off.
      local density = e.density and geom.DENSITY_LONG[e.density]:lower()
      if density then
        local s = size
        while s > 9 and shapes.text_width(density, s) > bw - 6 do s = s - 1 end
        if shapes.text_width(density, s) <= bw - 6 then size = s else density = nil end
      end
      if density and h >= 2 * size + 10 and text ~= '' then
        labels[#labels + 1] = { kind = 'text', x = bx + bw / 2, y = (y_top + y_bot) / 2,
                                text = text .. '\n' .. density, size = size, anchor = 'middle', baseline = 'middle',
                                halo = '#ffffff' }
      elseif text ~= '' then
        labels[#labels + 1] = { kind = 'text', x = bx + bw / 2, y = (y_top + y_bot) / 2, text = text, size = size,
                                anchor = 'middle', baseline = 'middle', halo = '#ffffff' }
      end
    end
  end
  for _, b in ipairs(boxes) do add(b) end
  for _, l in ipairs(labels) do add(l) end

  -- Band names on the left, Hz ticks on the right.
  for _, b in ipairs(BAND_LABELS) do
    add({ kind = 'text', x = x0 - 12, y = (y_of(b[3]) + y_of(b[4])) / 2, text = b[1] .. '\n' .. b[2], size = 11,
          anchor = 'end', baseline = 'middle' })
  end
  local last = panels[#panels]
  local rx = last.x + last.w
  for _, f in ipairs(geom.FREQ_TICKS) do
    add({ kind = 'line', x1 = rx, y1 = y_of(f), x2 = rx + 4, y2 = y_of(f), stroke = palette.MUTED })
    add({ kind = 'text', x = rx + 7, y = y_of(f), text = geom.tick_label(f), size = 9, baseline = 'middle',
          color = palette.MUTED })
  end
  add({ kind = 'text', x = rx + 7, y = top - 8, text = 'Hz', size = 9, color = palette.MUTED })

  -- Note for sources that play here but have no range yet.
  local y = bottom + 24
  if #missing > 0 then
    for _, line in ipairs(wrap('No frequency range set for: ' .. table.concat(missing, ', '), width - 2 * o.margin, 11)) do
      add({ kind = 'text', x = o.margin, y = y, text = line, size = 11, italic = true, color = palette.MUTED })
      y = y + 15
    end
  end

  return { width = width, height = math.ceil(y + o.margin - 10), title = title, background = '#ffffff',
           missing = missing, shapes = out }
end

-- One doc per section (or one for the whole song when there are no sections).
function M.build_all(project, opts)
  local out = {}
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
