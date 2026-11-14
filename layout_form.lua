-- Form chart: the song's sections on a timeline, with one row per sound source showing
-- when it plays. Rows follow the ANALYSIS folder order, grouped under tier headings.
-- Pure: takes the table from model.read and returns a shapes.lua doc.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local timeline = dofile(here .. 'timeline.lua')

local M = {}

M.DEFAULTS = {
  width = 900,          -- preferred total width; grows so every section label fits
  max_plot_width = 1800,
  margin = 24,
  bar_h = 34,
  row_h = 22,
  tier_h = 20,
  label_size = 12,
}

local function empty_doc(title, message)
  return { width = 480, height = 120, title = title, background = '#ffffff', shapes = {
    { kind = 'text', x = 240, y = 40, text = title, size = 16, weight = 'bold', anchor = 'middle' },
    { kind = 'text', x = 240, y = 76, text = message, size = 12, anchor = 'middle', color = palette.MUTED },
  } }
end

-- opts: overrides for M.DEFAULTS, plus title.
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end
  local title = o.title or ('Form' .. (project.title and (': ' .. project.title) or ''))

  local t0, t1 = timeline.extent(project)
  if not t0 then
    return empty_doc(title, 'Add sections (regions) or sources to the ANALYSIS folder to draw a form chart.')
  end
  local sources = project.sources or {}

  -- Left gutter fits the longest source or tier name.
  local gutter = 60
  for _, s in ipairs(sources) do gutter = math.max(gutter, shapes.text_width(s.name, o.label_size)) end
  for _, t in ipairs(project.tiers or {}) do gutter = math.max(gutter, shapes.text_width(t, 11, 'bold')) end
  gutter = math.ceil(gutter) + 16

  -- Plot width: the preferred width, widened so section names fit, within a cap.
  local total = t1 - t0
  local base = o.width - 2 * o.margin - gutter
  local pps = math.max(base / total, timeline.px_per_second_for_labels(project.sections or {}, o.label_size, 10))
  local plot_w = math.min(pps * total, o.max_plot_width)
  local x0 = o.margin + gutter
  local x1 = x0 + plot_w
  local x_of = timeline.scale(t0, t1, x0, x1)
  local width = math.ceil(x1 + o.margin)

  -- Layers, painted in this order: header and section bar, row stripes, section guides,
  -- source bars, then all row labels on top.
  local out, stripes, guides, bars, labels = {}, {}, {}, {}, {}
  local function add(s) out[#out + 1] = s end

  add({ kind = 'text', x = width / 2, y = 30, text = title, size = 16, weight = 'bold', anchor = 'middle' })

  local bar, y = timeline.section_bar(project, { x_of = x_of, y = 52, h = o.bar_h, size = o.label_size })
  for _, s in ipairs(bar) do add(s) end
  if #(project.sections or {}) > 0 then
    add({ kind = 'text', x = x0 - 10, y = 52 + o.bar_h / 2, text = 'Sections', size = 11, anchor = 'end',
          baseline = 'middle', weight = 'bold' })
  end
  y = y + 10

  -- Rows.
  local grid_top = y
  if #sources == 0 then
    add({ kind = 'text', x = x0, y = y + 14, text = 'No sources yet: add tracks to the ANALYSIS folder.',
          size = 12, color = palette.MUTED })
    y = y + 28
  end
  local current_tier = nil
  local row = 0
  for i, src in ipairs(sources) do
    if src.tier ~= current_tier then
      current_tier = src.tier
      if current_tier then
        labels[#labels + 1] = { kind = 'text', x = o.margin, y = y + o.tier_h / 2 + 2, text = current_tier,
                                size = 11, weight = 'bold', baseline = 'middle' }
        y = y + o.tier_h
      end
    end
    row = row + 1
    if row % 2 == 0 then
      stripes[#stripes + 1] = { kind = 'rect', x = x0, y = y, w = plot_w, h = o.row_h, fill = palette.STRIPE }
    end
    local fill, stroke = palette.for_source(src, i)
    for _, span in ipairs(timeline.merge_spans(src.states)) do
      local bx0, bx1 = x_of(span.start), x_of(span.finish)
      bars[#bars + 1] = { kind = 'rect', x = bx0, y = y + 3, w = math.max(bx1 - bx0, 1), h = o.row_h - 6,
                          rx = 2, fill = fill, stroke = stroke, id = 'source:' .. src.name }
    end
    labels[#labels + 1] = { kind = 'text', x = x0 - 10, y = y + o.row_h / 2, text = src.name,
                            size = o.label_size, anchor = 'end', baseline = 'middle' }
    y = y + o.row_h
  end
  local grid_bottom = y

  -- Section boundaries through the rows; adjacent sections share one line.
  local seen = {}
  for _, s in ipairs(project.sections or {}) do
    for _, t in ipairs({ s.start, s.finish }) do
      local x = x_of(t)
      local key = math.floor(x * 10 + 0.5)
      if not seen[key] then
        seen[key] = true
        guides[#guides + 1] = { kind = 'line', x1 = x, y1 = grid_top - 4, x2 = x, y2 = grid_bottom,
                                stroke = palette.GUIDE, dash = { 3, 3 } }
      end
    end
  end

  for _, layer in ipairs({ stripes, guides, bars }) do
    for _, s in ipairs(layer) do add(s) end
  end
  add({ kind = 'line', x1 = x0, y1 = grid_bottom, x2 = x1, y2 = grid_bottom, stroke = palette.MUTED })
  for _, l in ipairs(labels) do add(l) end

  return { width = width, height = math.ceil(grid_bottom + o.margin), title = title,
           background = '#ffffff', shapes = out }
end

return M
