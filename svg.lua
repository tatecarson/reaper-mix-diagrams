-- Renders a shape list (see shapes.lua) to a standalone SVG file's text. Pure.
-- Word-friendly: presentation attributes only (no CSS), explicit width/height plus
-- viewBox, no dominant-baseline (vertical text alignment is computed here), and every
-- pattern fill sits over a plain fill, so a viewer that drops patterns still shows color.
local shapes = dofile(debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])') .. 'shapes.lua')

local M = {}
M.FONT = 'Helvetica, Arial, sans-serif'

local function num(n)
  if n == math.floor(n) and math.abs(n) < 1e15 then return string.format('%d', n) end
  local s = string.format('%.2f', n):gsub('0+$', ''):gsub('%.$', '')
  return s == '-0' and '0' or s
end
M.num = num

local function esc(s)
  return (tostring(s):gsub('[&<>"]', { ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;', ['"'] = '&quot;' }))
end
M.escape = esc

-- Attribute lists are name, value pairs built with L(...), which records the count in .n
-- so nil values (optional attributes) don't cut the list short the way # would.
local L = table.pack

-- Attribute list -> ' a="1" b="2"'. Skips nil and false values.
local function attrs(list)
  local out = {}
  for i = 1, list.n, 2 do
    local v = list[i + 1]
    if v ~= nil and v ~= false then
      if type(v) == 'number' then v = num(v) end
      out[#out + 1] = (' %s="%s"'):format(list[i], esc(v))
    end
  end
  return table.concat(out)
end

local function dash(s)
  if not s.dash then return nil end
  local parts = {}
  for i, v in ipairs(s.dash) do parts[i] = num(v) end
  return table.concat(parts, ' ')
end

local function points(p)
  local out = {}
  for i = 1, #p, 2 do out[#out + 1] = num(p[i]) .. ',' .. num(p[i + 1]) end
  return table.concat(out, ' ')
end

-- Fill/stroke attributes shared by closed shapes and lines.
local function paint(s, default_stroke)
  local stroke = s.stroke or default_stroke
  return L(
    'fill', s.fill or 'none',
    'fill-opacity', s.fill and s.fill_opacity,
    'stroke', stroke or 'none',
    'stroke-width', stroke and s.stroke_width,
    'stroke-dasharray', stroke and dash(s))
end

-- Joins attribute lists in order into one element.
local function element(name, ...)
  local list = { n = 0 }
  for _, part in ipairs({ ... }) do
    for i = 1, part.n do list.n = list.n + 1; list[list.n] = part[i] end
  end
  return '<' .. name .. attrs(list) .. '/>'
end

local function pattern_color(s) return s.stroke or '#000000' end
local function pattern_id(s) return 'pat-' .. s.pattern .. '-' .. pattern_color(s):sub(2):lower() end

local function pattern_def(kind, color, id)
  local open = ('<pattern id="%s" patternUnits="userSpaceOnUse" width="6" height="6"%s>')
    :format(id, kind == 'dots' and '' or ' patternTransform="rotate(45)"')
  local body
  if kind == 'hatch' then
    body = ('<line x1="0" y1="0" x2="0" y2="6" stroke="%s" stroke-width="1"/>'):format(color)
  elseif kind == 'crosshatch' then
    body = ('<line x1="0" y1="0" x2="0" y2="6" stroke="%s" stroke-width="1"/>'
      .. '<line x1="0" y1="0" x2="6" y2="0" stroke="%s" stroke-width="1"/>'):format(color, color)
  else
    body = ('<circle cx="3" cy="3" r="1.1" fill="%s"/>'):format(color)
  end
  return open .. body .. '</pattern>'
end

-- Approximate offsets from y to the alphabetic baseline, as a fraction of font size.
local BASELINE_SHIFT = { alphabetic = 0, middle = 0.35, top = 0.8, bottom = -0.22 }
M.LINE_HEIGHT = 1.2

local function with(s, changes)
  local copy = {}
  for k, v in pairs(s) do copy[k] = v end
  for k, v in pairs(changes) do copy[k] = v end
  return copy
end

local text_element

function text_element(s)
  if s.halo then
    -- A halo is the same text stroked thickly in the halo color, drawn first. This
    -- avoids paint-order, which Word ignores.
    local under = text_element(with(s, { halo = false, id = false, color = s.halo }))
      :gsub('^<text', ('<text stroke="%s" stroke-width="3" stroke-linejoin="round"'):format(s.halo), 1)
    return under .. text_element(with(s, { halo = false }))
  end
  local size = s.size or 12
  local lines = {}
  for line in (s.text .. '\n'):gmatch('(.-)\n') do lines[#lines + 1] = line end
  -- Multi-line blocks are positioned as a whole: 'middle' centers the block on y.
  local block = (#lines - 1) * size * M.LINE_HEIGHT
  local base = s.baseline or 'alphabetic'
  local y = s.y + size * BASELINE_SHIFT[base]
  if base == 'middle' then y = y - block / 2 elseif base == 'bottom' then y = y - block end
  local head = attrs(L(
    'id', s.id,
    'x', s.x, 'y', y, 'font-size', size, 'fill', s.color or '#000000',
    'text-anchor', s.anchor ~= 'start' and s.anchor,
    'font-weight', s.weight == 'bold' and 'bold',
    'font-style', s.italic and 'italic',
    'transform', s.rotate and ('rotate(%s %s %s)'):format(num(s.rotate), num(s.x), num(s.y))))
  if #lines == 1 then return '<text' .. head .. '>' .. esc(lines[1]) .. '</text>' end
  local spans = {}
  for i, line in ipairs(lines) do
    spans[i] = ('<tspan x="%s"%s>%s</tspan>'):format(num(s.x),
      i == 1 and '' or (' dy="%s"'):format(num(size * M.LINE_HEIGHT)), esc(line))
  end
  return '<text' .. head .. '>' .. table.concat(spans) .. '</text>'
end

local function overlay(s) return L('fill', 'url(#' .. pattern_id(s) .. ')', 'stroke', 'none') end

local function shape_element(s)
  local id = L('id', s.id)
  if s.kind == 'rect' then
    local geom = L('x', s.x, 'y', s.y, 'width', s.w, 'height', s.h, 'rx', s.rx)
    local out = element('rect', id, geom, paint(s))
    if s.pattern then out = out .. element('rect', geom, overlay(s)) end
    return out
  elseif s.kind == 'circle' then
    return element('circle', id, L('cx', s.cx, 'cy', s.cy, 'r', s.r), paint(s))
  elseif s.kind == 'line' then
    return element('line', id, L('x1', s.x1, 'y1', s.y1, 'x2', s.x2, 'y2', s.y2), paint(s, '#000000'))
  elseif s.kind == 'polyline' then
    -- Polylines are open paths: never filled.
    return element('polyline', id, L('points', points(s.points)),
      paint({ stroke = s.stroke, stroke_width = s.stroke_width, dash = s.dash }, '#000000'))
  elseif s.kind == 'polygon' then
    local geom = L('points', points(s.points))
    local out = element('polygon', id, geom, paint(s))
    if s.pattern then out = out .. element('polygon', geom, overlay(s)) end
    return out
  elseif s.kind == 'text' then
    return text_element(s)
  end
end

-- Returns the SVG text, or raises an error naming the first invalid shape.
function M.render(doc)
  local ok, err = shapes.validate(doc)
  if not ok then error('svg.render: ' .. err, 2) end
  local w, h = num(doc.width), num(doc.height)
  local out = {
    '<?xml version="1.0" encoding="UTF-8"?>',
    ('<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s" font-family="%s">')
      :format(w, h, w, h, M.FONT),
  }
  if doc.title then out[#out + 1] = '<title>' .. esc(doc.title) .. '</title>' end
  local defs, seen = {}, {}
  for _, s in ipairs(doc.shapes) do
    if s.pattern then
      local id = pattern_id(s)
      if not seen[id] then
        seen[id] = true
        defs[#defs + 1] = pattern_def(s.pattern, pattern_color(s), id)
      end
    end
  end
  if #defs > 0 then out[#out + 1] = '<defs>' .. table.concat(defs) .. '</defs>' end
  if doc.background then
    out[#out + 1] = ('<rect x="0" y="0" width="%s" height="%s" fill="%s"/>'):format(w, h, doc.background)
  end
  for _, s in ipairs(doc.shapes) do out[#out + 1] = shape_element(s) end
  out[#out + 1] = '</svg>'
  return table.concat(out, '\n') .. '\n'
end

return M
