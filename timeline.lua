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

-- Merge states into presence spans: splitting an item to change an attribute must not
-- show up as a gap. States are {start, finish}; gaps shorter than `gap` s are closed.
function M.merge_spans(states, gap)
  gap = gap or 0.05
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
-- opts: {x_of, y, h, size, min_size}. Returns a shape list and the y below the labels.
function M.section_bar(project, opts)
  local out, x_of, y, h = {}, opts.x_of, opts.y, opts.h or 34
  local size, min_size = opts.size or 12, opts.min_size or 8
  local sections = project.sections or {}
  for i, s in ipairs(sections) do
    local x0, x1 = x_of(s.start), x_of(s.finish)
    out[#out + 1] = { kind = 'rect', x = x0, y = y, w = x1 - x0, h = h, fill = palette.for_section(s, i),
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

return M
