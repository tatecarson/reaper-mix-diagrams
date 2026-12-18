-- Draws a shapes.lua doc into an ImGui draw list, scaled to fit a box: the panel's live
-- preview of a figure. svg.lua is the reference for what each shape field means.
--
-- Two steps, so the work happens once per figure rather than once per frame:
--   ops = M.plan(doc, scale, measure)   pure: the doc as simple draw ops in px, relative
--                                       to the preview's top-left corner
--   M.paint(ImGui, dl, font, ops, x, y) the only part that calls ImGui
-- ImGui has no pattern fills or dashed lines, so plan() turns them into plain line
-- segments: dashes walk the outline, and hatching is clipped to the shape (even-odd, so
-- concave outlines such as the stereo graph's steps work). This module loads nothing
-- from REAPER; paint() gets the ImGui table from its caller.
local shapes = dofile(debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])') .. 'shapes.lua')

local M = {}

M.PATTERN_STEP = 6     -- px between hatch lines or dots in the figure (svg.lua's tile)
M.MIN_PATTERN_STEP = 4 -- screen px; tighter hatching at small scales turns into a smear
M.MAX_DOTS = 800       -- per shape; dots spread out past this to keep the panel fast
M.ASCENT = 0.8         -- top of an ImGui text line to its baseline, as a fraction of size
M.LINE_HEIGHT = 1.2    -- as svg.lua
-- Offsets from y to the alphabetic baseline, as a fraction of font size (as svg.lua).
local BASELINE_SHIFT = { alphabetic = 0, middle = 0.35, top = 0.8, bottom = -0.22 }

-- The scale that fits a doc_w x doc_h figure inside box_w x box_h (box_h optional),
-- never enlarging past max_scale (default 1). Returns scale, width, height.
function M.fit(doc_w, doc_h, box_w, box_h, max_scale)
  local s = math.min(box_w / doc_w, max_scale or 1)
  if box_h then s = math.min(s, box_h / doc_h) end
  s = math.max(s, 0)
  return s, doc_w * s, doc_h * s
end

-- '#rrggbb' plus opacity (0..1, default 1) -> ImGui's 0xRRGGBBAA.
function M.color(hex, opacity)
  local a = math.floor(255 * math.max(0, math.min(opacity or 1, 1)) + 0.5)
  return (tonumber(hex:sub(2, 7), 16) << 8) | a
end

-- A dashed path as solid pieces. points: flat {x1, y1, x2, y2, ...}; dash: dash/gap
-- lengths (an odd list repeats, as in SVG); closed: also run back to the first point.
-- The pattern carries on across corners. Returns a list of {x1, y1, x2, y2}.
function M.dash_segments(points, dash, closed)
  local pts = { table.unpack(points) }
  if closed then pts[#pts + 1], pts[#pts + 2] = points[1], points[2] end
  local d, total = {}, 0
  for _, v in ipairs(dash or {}) do d[#d + 1] = math.max(v, 0); total = total + math.max(v, 0) end
  if #d % 2 == 1 then for i = 1, #d do d[#d + 1] = d[i] end end
  local out = {}
  if total <= 0 then
    for i = 1, #pts - 3, 2 do out[#out + 1] = { pts[i], pts[i + 1], pts[i + 2], pts[i + 3] } end
    return out
  end
  local idx, remain = 1, d[1]
  for i = 1, #pts - 3, 2 do
    local x1, y1, x2, y2 = pts[i], pts[i + 1], pts[i + 2], pts[i + 3]
    local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    local pos = 0
    while pos < len - 1e-9 do
      local step = math.min(remain, len - pos)
      if idx % 2 == 1 and step > 0 then
        local a, b = pos / len, (pos + step) / len
        out[#out + 1] = { x1 + (x2 - x1) * a, y1 + (y2 - y1) * a, x1 + (x2 - x1) * b, y1 + (y2 - y1) * b }
      end
      pos, remain = pos + step, remain - step
      if remain <= 1e-9 then idx = idx % #d + 1; remain = d[idx] end
    end
  end
  return out
end

-- Where the line through (ox, oy) in direction (dx, dy) is inside a polygon (flat point
-- list), by the even-odd rule. Returns sorted {t0, t1, t0, t1, ...} along the direction.
function M.clip_line(ox, oy, dx, dy, poly)
  local ts, n = {}, #poly
  local dd = dx * dx + dy * dy
  for i = 1, n - 1, 2 do
    local ax, ay = poly[i], poly[i + 1]
    local bx, by = poly[(i + 1) % n + 1], poly[(i + 2) % n + 1]
    -- Which side of the line each end is on. A vertex exactly on the line counts as the
    -- negative side for both edges that meet there, so crossings always come in pairs.
    local sa = dx * (ay - oy) - dy * (ax - ox)
    local sb = dx * (by - oy) - dy * (bx - ox)
    if (sa > 0) ~= (sb > 0) then
      local f = sa / (sa - sb)
      local px, py = ax + (bx - ax) * f, ay + (by - ay) * f
      ts[#ts + 1] = ((px - ox) * dx + (py - oy) * dy) / dd
    end
  end
  table.sort(ts)
  return ts
end

-- Even-odd point-in-polygon test.
function M.inside(x, y, poly)
  local hit, n = false, #poly
  for i = 1, n - 1, 2 do
    local ax, ay = poly[i], poly[i + 1]
    local bx, by = poly[(i + 1) % n + 1], poly[(i + 2) % n + 1]
    if (ay > y) ~= (by > y) and x < ax + (bx - ax) * (y - ay) / (by - ay) then hit = not hit end
  end
  return hit
end

local function bounds(poly)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for i = 1, #poly - 1, 2 do
    x0, x1 = math.min(x0, poly[i]), math.max(x1, poly[i])
    y0, y1 = math.min(y0, poly[i + 1]), math.max(y1, poly[i + 1])
  end
  return x0, y0, x1, y1
end

-- Hatching for a polygon in screen px: a list of {x1, y1, x2, y2}. Lines run at 45
-- degrees like svg.lua's tile ('hatch' rises to the right; 'crosshatch' adds the other
-- diagonal), step px apart and anchored at the preview's corner, so neighboring shapes'
-- hatching lines up.
function M.hatch_segments(poly, kind, step)
  local out = {}
  local x0, y0, x1, y1 = bounds(poly)
  -- Family 1: x + y = c (rises to the right on screen). Family 2: x - y = c.
  local families = { { 1, -1, x0 + y0, x1 + y1 } }
  if kind == 'crosshatch' then families[2] = { 1, 1, x0 - y1, x1 - y0 } end
  local dc = step * math.sqrt(2)
  for _, f in ipairs(families) do
    local dx, dy, cmin, cmax = f[1], f[2], f[3], f[4]
    for k = math.ceil(cmin / dc), math.floor(cmax / dc) do
      local c = k * dc
      -- A point on the line: on x + y = c take (c, 0); on x - y = c take (c, 0) too.
      local ts = M.clip_line(c, 0, dx, dy, poly)
      for i = 1, #ts - 1, 2 do
        if ts[i + 1] - ts[i] > 1e-9 then -- a line grazing a corner has no length
          out[#out + 1] = { c + dx * ts[i], dy * ts[i], c + dx * ts[i + 1], dy * ts[i + 1] }
        end
      end
    end
  end
  return out
end

-- Dot centers for a 'dots' pattern, on a grid step px apart (widened past M.MAX_DOTS).
function M.dot_centers(poly, step)
  local x0, y0, x1, y1 = bounds(poly)
  while ((x1 - x0) / step + 1) * ((y1 - y0) / step + 1) > M.MAX_DOTS do step = step * 1.5 end
  local out = {}
  for i = math.floor(x0 / step), math.ceil(x1 / step) do
    local x = (i + 0.5) * step
    for j = math.floor(y0 / step), math.ceil(y1 / step) do
      local y = (j + 0.5) * step
      if x >= x0 and x <= x1 and y >= y0 and y <= y1 and M.inside(x, y, poly) then
        out[#out + 1] = { x, y }
      end
    end
  end
  return out, step
end

-- Removes repeated points (and a closing repeat of the first), which upset ImGui's fill.
local function tidy(points, scale)
  local out = {}
  for i = 1, #points - 1, 2 do
    local x, y = points[i] * scale, points[i + 1] * scale
    local n = #out
    if n == 0 or math.abs(out[n - 1] - x) > 1e-6 or math.abs(out[n] - y) > 1e-6 then
      out[n + 1], out[n + 2] = x, y
    end
  end
  local n = #out
  if n >= 4 and math.abs(out[1] - out[n - 1]) < 1e-6 and math.abs(out[2] - out[n]) < 1e-6 then
    out[n], out[n - 1] = nil, nil
  end
  return out
end

local function default_measure(text, size) return shapes.text_width(text, size) end

-- doc -> list of draw ops in px from the preview's top-left corner, at `scale` px per doc
-- unit. measure(text, size_px) gives a text's width in px (default: shapes.text_width's
-- estimate; the panel passes ImGui's own measurement). Ops:
--   {op='rect_fill', x0, y0, x1, y1, col, rounding}
--   {op='rect', x0, y0, x1, y1, col, rounding, thick}
--   {op='poly_fill', pts, col}            {op='poly', pts, col, closed, thick}
--   {op='circle_fill', x, y, r, col}      {op='circle', x, y, r, col, thick}
--   {op='line', x1, y1, x2, y2, col, thick}
--   {op='text', x, y, size, col, text}    x, y: top-left of the line
function M.plan(doc, scale, measure)
  measure = measure or default_measure
  local ops = {}
  local function add(op) ops[#ops + 1] = op end
  local function thick(s) return math.max((s.stroke_width or 1) * scale, 1) end
  local function lines(segs, col, t)
    for _, g in ipairs(segs) do add({ op = 'line', x1 = g[1], y1 = g[2], x2 = g[3], y2 = g[4], col = col, thick = t }) end
  end
  local pattern_step = math.max(M.PATTERN_STEP * scale, M.MIN_PATTERN_STEP)

  -- An outline given as points: dashed or solid.
  local function outline(s, pts, closed, default_stroke)
    local stroke = s.stroke or default_stroke
    if not stroke then return end
    local col, t = M.color(stroke), thick(s)
    if s.dash then
      local d = {}
      for i, v in ipairs(s.dash) do d[i] = v * scale end
      lines(M.dash_segments(pts, d, closed), col, t)
    else
      add({ op = 'poly', pts = pts, col = col, closed = closed, thick = t })
    end
  end

  local function pattern(s, pts)
    if not s.pattern then return end
    local col = M.color(s.stroke or '#000000')
    if s.pattern == 'dots' then
      local r = math.max(0.8, math.min(1.1 * scale, 1.6))
      for _, c in ipairs((M.dot_centers(pts, pattern_step))) do
        add({ op = 'circle_fill', x = c[1], y = c[2], r = r, col = col })
      end
    else
      lines(M.hatch_segments(pts, s.pattern, pattern_step), col, 1)
    end
  end

  local function text(s)
    local size = (s.size or 12)
    local px = size * scale
    if px < 1 then return end
    local raw = {}
    for line in (s.text .. '\n'):gmatch('(.-)\n') do raw[#raw + 1] = line end
    local block = (#raw - 1) * size * M.LINE_HEIGHT
    local base = s.baseline or 'alphabetic'
    local y = s.y + size * BASELINE_SHIFT[base]
    if base == 'middle' then y = y - block / 2 elseif base == 'bottom' then y = y - block end
    local angle = math.rad(s.rotate or 0)
    local cos, sin = math.cos(angle), math.sin(angle)
    local bold = s.weight == 'bold'
    local function draw(col, dx, dy)
      for i, line in ipairs(raw) do
        if line ~= '' then
          local w = measure(line, px)
          local shift = s.anchor == 'middle' and w / 2 or s.anchor == 'end' and w or 0
          -- Baseline start of this line in screen px, before rotation about (x, y).
          local bx, by = -shift, (y - s.y + (i - 1) * size * M.LINE_HEIGHT) * scale
          if s.rotate and s.rotate % 360 ~= 0 then
            -- ImGui can't turn text: set each letter upright along the turned baseline.
            local adv = 0
            for ch in line:gmatch(utf8.charpattern) do
              local cw = measure(ch, px)
              local lx, ly = bx + adv + cw / 2, by
              local rx, ry = lx * cos - ly * sin, lx * sin + ly * cos
              add({ op = 'text', x = s.x * scale + rx - cw / 2 + dx, y = s.y * scale + ry - M.ASCENT * px + dy,
                    size = px, col = col, text = ch })
              adv = adv + cw
            end
          else
            local tx, ty = s.x * scale + bx + dx, s.y * scale + by - M.ASCENT * px + dy
            add({ op = 'text', x = tx, y = ty, size = px, col = col, text = line })
            -- No bold font in the panel: a second copy a hair to the right thickens it.
            if bold then add({ op = 'text', x = tx + math.max(0.5, px * 0.04), y = ty, size = px, col = col, text = line }) end
          end
        end
      end
    end
    if s.halo then
      local h, o = M.color(s.halo), math.max(1, 1.5 * scale)
      for _, d in ipairs({ { -o, 0 }, { o, 0 }, { 0, -o }, { 0, o }, { -o, -o }, { o, -o }, { -o, o }, { o, o } }) do
        draw(h, d[1], d[2])
      end
    end
    draw(M.color(s.color or '#000000'), 0, 0)
  end

  add({ op = 'rect_fill', x0 = 0, y0 = 0, x1 = doc.width * scale, y1 = doc.height * scale,
        col = M.color(doc.background or '#ffffff'), rounding = 0 })
  for _, s in ipairs(doc.shapes) do
    local k = s.kind
    if k == 'rect' then
      local x0, y0, x1, y1 = s.x * scale, s.y * scale, (s.x + s.w) * scale, (s.y + s.h) * scale
      local rounding = (s.rx or 0) * scale
      local pts = { x0, y0, x1, y0, x1, y1, x0, y1 }
      if s.fill then add({ op = 'rect_fill', x0 = x0, y0 = y0, x1 = x1, y1 = y1, col = M.color(s.fill, s.fill_opacity), rounding = rounding }) end
      pattern(s, pts)
      if s.stroke and not s.dash then
        add({ op = 'rect', x0 = x0, y0 = y0, x1 = x1, y1 = y1, col = M.color(s.stroke), rounding = rounding, thick = thick(s) })
      else
        outline(s, pts, true)
      end
    elseif k == 'circle' then
      local cx, cy, r = s.cx * scale, s.cy * scale, s.r * scale
      if s.fill then add({ op = 'circle_fill', x = cx, y = cy, r = r, col = M.color(s.fill, s.fill_opacity) }) end
      if s.stroke and s.dash then
        local pts, n = {}, math.max(16, math.floor(r))
        for i = 0, n - 1 do
          local a = 2 * math.pi * i / n
          pts[#pts + 1], pts[#pts + 2] = cx + r * math.cos(a), cy + r * math.sin(a)
        end
        outline(s, pts, true)
      elseif s.stroke then
        add({ op = 'circle', x = cx, y = cy, r = r, col = M.color(s.stroke), thick = thick(s) })
      end
    elseif k == 'line' then
      local pts = { s.x1 * scale, s.y1 * scale, s.x2 * scale, s.y2 * scale }
      if s.dash then outline(s, pts, false, '#000000') else lines({ pts }, M.color(s.stroke or '#000000'), thick(s)) end
    elseif k == 'polyline' then
      -- Open paths, never filled (as svg.lua).
      outline(s, tidy(s.points, scale), false, '#000000')
    elseif k == 'polygon' then
      local pts = tidy(s.points, scale)
      if #pts >= 6 then
        if s.fill then add({ op = 'poly_fill', pts = pts, col = M.color(s.fill, s.fill_opacity) }) end
        pattern(s, pts)
        outline(s, pts, true)
      end
    elseif k == 'text' then
      text(s)
    end
  end
  return ops
end

-- The ImGui functions paint() calls, so tests can check them against the installed API.
M.IMGUI_FUNCTIONS = {
  'DrawList_AddRectFilled', 'DrawList_AddRect', 'DrawList_AddLine', 'DrawList_AddCircleFilled',
  'DrawList_AddCircle', 'DrawList_PathLineTo', 'DrawList_PathFillConcave', 'DrawList_PathStroke',
  'DrawList_AddTextEx', 'DrawFlags_None', 'DrawFlags_Closed',
}

-- Paints planned ops with their top-left corner at screen (x, y). font: ImGui.GetFont(ctx).
function M.paint(ImGui, dl, font, ops, x, y)
  local none, closed = ImGui.DrawFlags_None, ImGui.DrawFlags_Closed
  for i = 1, #ops do
    local o = ops[i]
    local k = o.op
    if k == 'line' then
      ImGui.DrawList_AddLine(dl, x + o.x1, y + o.y1, x + o.x2, y + o.y2, o.col, o.thick)
    elseif k == 'text' then
      ImGui.DrawList_AddTextEx(dl, font, o.size, x + o.x, y + o.y, o.col, o.text)
    elseif k == 'rect_fill' then
      ImGui.DrawList_AddRectFilled(dl, x + o.x0, y + o.y0, x + o.x1, y + o.y1, o.col, o.rounding)
    elseif k == 'rect' then
      ImGui.DrawList_AddRect(dl, x + o.x0, y + o.y0, x + o.x1, y + o.y1, o.col, o.rounding, none, o.thick)
    elseif k == 'circle_fill' then
      ImGui.DrawList_AddCircleFilled(dl, x + o.x, y + o.y, o.r, o.col)
    elseif k == 'circle' then
      ImGui.DrawList_AddCircle(dl, x + o.x, y + o.y, o.r, o.col, 0, o.thick)
    elseif k == 'poly_fill' or k == 'poly' then
      local p = o.pts
      for j = 1, #p - 1, 2 do ImGui.DrawList_PathLineTo(dl, x + p[j], y + p[j + 1]) end
      if k == 'poly_fill' then
        ImGui.DrawList_PathFillConcave(dl, o.col)
      else
        ImGui.DrawList_PathStroke(dl, o.col, o.closed and closed or none, o.thick)
      end
    end
  end
end

return M
