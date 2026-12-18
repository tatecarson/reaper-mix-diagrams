-- Renders a shape list (see shapes.lua) to an uncompressed .drawio file that opens and
-- edits in draw.io (app.diagrams.net and the desktop app). Pure.
--
-- Follows how the course's own draw.io figures are built (Waxahatchee "Fire"):
--   * a label centered on a box becomes that box's text (value), so the box and its name
--     move and edit together, instead of a separate text cell floating on top;
--   * fills are fillColor/strokeColor pairs; patterns use fillStyle=dots|hatch|cross-hatch;
--   * lines are edges with endArrow=none between two points.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')

local M = {}
M.FONT = 'Helvetica'

local FILL_STYLE = { dots = 'dots', hatch = 'hatch', crosshatch = 'cross-hatch' }

-- draw.io draws a pattern in the fill color with nothing underneath, so a pastel fill
-- makes faint dots. Patterned shapes use their (darker) outline color instead, as the
-- SVG does for its pattern lines.
local function fill_color(s)
  if s.pattern and s.stroke then return s.stroke end
  return s.fill or 'none'
end

local function num(n)
  if n == math.floor(n) and math.abs(n) < 1e15 then return string.format('%d', n) end
  local s = string.format('%.2f', n):gsub('0+$', ''):gsub('%.$', '')
  return s == '-0' and '0' or s
end

-- Escape for an XML attribute value.
local function attr(s)
  return (tostring(s):gsub('[&<>"\n]', { ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;', ['"'] = '&quot;', ['\n'] = '&#10;' }))
end

-- Cell values are HTML (html=1): escape each line, join with <br>.
local function html_value(text)
  local lines = {}
  for line in (tostring(text) .. '\n'):gmatch('(.-)\n') do
    lines[#lines + 1] = (line:gsub('[&<>]', { ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;' }))
  end
  return table.concat(lines, '<br>')
end

-- Ordered key/value pairs -> 'k=v;k=v;'. Bare entries (no '=') are style names.
local function style(parts)
  local out = {}
  for _, p in ipairs(parts) do
    if p[2] ~= nil and p[2] ~= false then
      out[#out + 1] = p[2] == true and p[1] or (p[1] .. '=' .. (type(p[2]) == 'number' and num(p[2]) or p[2]))
    end
  end
  return table.concat(out, ';') .. ';'
end

local function stroke_parts(s, default_stroke)
  local stroke = s.stroke or default_stroke
  return {
    { 'strokeColor', stroke or 'none' },
    { 'strokeWidth', stroke and s.stroke_width },
    { 'dashed', stroke and s.dash and 1 },
    { 'dashPattern', stroke and s.dash and table.concat((function()
      local t = {}
      for i, v in ipairs(s.dash) do t[i] = num(v) end
      return t
    end)(), ' ') },
    -- Without this draw.io multiplies the pattern by the stroke width, so thick lines
    -- would get longer dashes than in the SVG.
    { 'fixDash', stroke and s.dash and 1 },
  }
end

local function font_parts(t)
  local fs = (t.weight == 'bold' and 1 or 0) + (t.italic and 2 or 0)
  return {
    { 'fontFamily', M.FONT },
    { 'fontSize', t.size or 12 },
    { 'fontColor', t.color or '#000000' },
    { 'fontStyle', fs > 0 and fs },
  }
end

local function concat(...)
  local out = {}
  for _, list in ipairs({ ... }) do for _, p in ipairs(list) do out[#out + 1] = p end end
  return out
end

-- Pair each centered label with the topmost box it sits in. Returns rect -> label and a
-- set of merged labels.
local function merge_labels(list)
  local label_of, merged = {}, {}
  for i, t in ipairs(list) do
    if t.kind == 'text' and t.anchor == 'middle' and t.baseline == 'middle' and not t.rotate then
      for j = i - 1, 1, -1 do
        local r = list[j]
        if r.kind == 'rect' and r.id and not label_of[r]
          and math.abs(t.x - (r.x + r.w / 2)) < 1 and t.y >= r.y - 0.5 and t.y <= r.y + r.h + 0.5 then
          label_of[r], merged[t] = t, true
          break
        end
      end
    end
  end
  return label_of, merged
end

-- Where a standalone text cell goes: draw.io places text in a box, SVG at a baseline.
local function text_box(t)
  local size = t.size or 12
  local n = 1
  for _ in t.text:gmatch('\n') do n = n + 1 end
  local w = math.ceil(shapes.block_width(t.text, size, t.weight) * 1.1) + 6
  local h = math.ceil(n * size * 1.2) + 4
  local x = t.x
  if t.anchor == 'middle' then x = t.x - w / 2 elseif t.anchor == 'end' then x = t.x - w end
  local base = t.baseline or 'alphabetic'
  local y
  if base == 'middle' then y = t.y - h / 2
  elseif base == 'top' then y = t.y - 2
  elseif base == 'bottom' then y = t.y - h + 2
  else y = t.y - size * 0.95 - 2 end
  return x, y, w, h
end

-- Returns the .drawio XML text, or raises an error naming the first invalid shape.
function M.render(doc)
  local ok, err = shapes.validate(doc)
  if not ok then error('drawio.render: ' .. err, 2) end
  local cells, next_id = {}, 2
  local function cell(attrs, geometry)
    local id = 'c' .. next_id
    next_id = next_id + 1
    cells[#cells + 1] = ('        <mxCell id="%s" %s parent="1">\n%s        </mxCell>'):format(id, attrs, geometry)
  end
  local function vertex(value, st, x, y, w, h)
    cell(('value="%s" style="%s" vertex="1"'):format(attr(value), attr(st)),
      ('          <mxGeometry x="%s" y="%s" width="%s" height="%s" as="geometry" />\n'):format(num(x), num(y), num(w), num(h)))
  end
  local function edge(st, pts)
    local inner = {}
    inner[#inner + 1] = ('            <mxPoint x="%s" y="%s" as="sourcePoint" />'):format(num(pts[1]), num(pts[2]))
    inner[#inner + 1] = ('            <mxPoint x="%s" y="%s" as="targetPoint" />'):format(num(pts[#pts - 1]), num(pts[#pts]))
    if #pts > 4 then
      local mid = {}
      for i = 3, #pts - 2, 2 do mid[#mid + 1] = ('              <mxPoint x="%s" y="%s" />'):format(num(pts[i]), num(pts[i + 1])) end
      inner[#inner + 1] = '            <Array as="points">\n' .. table.concat(mid, '\n') .. '\n            </Array>'
    end
    cell(('value="" style="%s" edge="1"'):format(attr(st)),
      '          <mxGeometry relative="1" as="geometry">\n' .. table.concat(inner, '\n') .. '\n          </mxGeometry>\n')
  end

  local label_of, merged = merge_labels(doc.shapes)
  for _, s in ipairs(doc.shapes) do
    if s.kind == 'rect' then
      local label = label_of[s]
      local parts = concat({
        { 'rounded', s.rx and s.rx > 0 and 1 or 0 },
        { 'absoluteArcSize', s.rx and s.rx > 0 and 1 },
        { 'arcSize', s.rx and s.rx > 0 and s.rx * 2 },
        { 'whiteSpace', 'wrap' }, { 'html', 1 },
        { 'fillColor', fill_color(s) },
        { 'fillOpacity', s.fill and s.fill_opacity and math.floor(s.fill_opacity * 100 + 0.5) },
        { 'fillStyle', s.pattern and FILL_STYLE[s.pattern] },
      }, stroke_parts(s), label and concat({ { 'align', 'center' }, { 'verticalAlign', 'middle' } }, font_parts(label),
        { { 'labelBackgroundColor', s.pattern and label.halo } }) or {})
      vertex(label and html_value(label.text) or '', style(parts), s.x, s.y, s.w, s.h)
    elseif s.kind == 'circle' then
      vertex('', style(concat({ { 'ellipse', true }, { 'whiteSpace', 'wrap' }, { 'html', 1 },
        { 'fillColor', s.fill or 'none' },
        { 'fillOpacity', s.fill and s.fill_opacity and math.floor(s.fill_opacity * 100 + 0.5) } }, stroke_parts(s))),
        s.cx - s.r, s.cy - s.r, 2 * s.r, 2 * s.r)
    elseif s.kind == 'line' then
      edge(style(concat({ { 'endArrow', 'none' }, { 'html', 1 }, { 'rounded', 0 } }, stroke_parts(s, '#000000'))),
        { s.x1, s.y1, s.x2, s.y2 })
    elseif s.kind == 'polyline' then
      edge(style(concat({ { 'endArrow', 'none' }, { 'html', 1 }, { 'rounded', 0 } }, stroke_parts(s, '#000000'))), s.points)
    elseif s.kind == 'polygon' then
      local p = s.points
      local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
      for i = 1, #p, 2 do
        x0, x1 = math.min(x0, p[i]), math.max(x1, p[i])
        y0, y1 = math.min(y0, p[i + 1]), math.max(y1, p[i + 1])
      end
      local w, h = math.max(x1 - x0, 1e-6), math.max(y1 - y0, 1e-6)
      local coords = {}
      for i = 1, #p, 2 do coords[#coords + 1] = ('[%s,%s]'):format(num((p[i] - x0) / w), num((p[i + 1] - y0) / h)) end
      vertex('', style(concat({ { 'shape', 'mxgraph.basic.polygon' }, { 'polyCoords', '[' .. table.concat(coords, ',') .. ']' },
        { 'polyline', 0 }, { 'html', 1 }, { 'fillColor', fill_color(s) },
        { 'fillOpacity', s.fill and s.fill_opacity and math.floor(s.fill_opacity * 100 + 0.5) },
        { 'fillStyle', s.pattern and FILL_STYLE[s.pattern] } }, stroke_parts(s))), x0, y0, w, h)
    elseif s.kind == 'text' and not merged[s] then
      local x, y, w, h = text_box(s)
      local align = s.anchor == 'middle' and 'center' or (s.anchor == 'end' and 'right' or 'left')
      vertex(html_value(s.text), style(concat({ { 'text', true }, { 'html', 1 }, { 'whiteSpace', 'nowrap' },
        { 'align', align }, { 'verticalAlign', 'middle' }, { 'spacing', 0 },
        { 'strokeColor', 'none' }, { 'fillColor', 'none' } }, font_parts(s),
        { { 'labelBackgroundColor', s.halo }, { 'rotation', s.rotate } })), x, y, w, h)
    end
  end

  local w, h = num(doc.width), num(doc.height)
  return table.concat({
    '<mxfile host="MUS 109 Mix Diagrams" type="device">',
    ('  <diagram id="mus109" name="%s">'):format(attr(doc.title or 'Diagram')),
    ('    <mxGraphModel grid="0" gridSize="10" guides="1" tooltips="1" connect="0" arrows="0" fold="1" page="1" pageScale="1" pageWidth="%s" pageHeight="%s" background="%s" math="0" shadow="0">')
      :format(w, h, doc.background or 'none'),
    '      <root>',
    '        <mxCell id="0" />',
    '        <mxCell id="1" parent="0" />',
    table.concat(cells, '\n'),
    '      </root>',
    '    </mxGraphModel>',
    '  </diagram>',
    '</mxfile>',
  }, '\n') .. '\n'
end

return M
