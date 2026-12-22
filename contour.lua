-- The program dynamic contour (Moylan Fig 9.2): one pp-ff line for the whole track, drawn
-- by the student as the "Dynamic level" envelope of mus109_dynamic_contour.jsfx on a
-- DYNAMIC CONTOUR track, plus the reference dynamic level (RDL). Pure: the dynamic scale,
-- reading envelope points out of a track chunk, and turning points into a line.
--
-- The scale has 11 steps, the JSFX slider's values: 0 = pp, 2 = p, 4 = mp, 6 = mf,
-- 8 = f, 10 = ff, and the odd steps sit between two levels ("between mp and mf"), so a
-- level such as Moylan's RDL between mp and mf can be recorded. Envelope points keep
-- whatever value they are given, so values in between steps are allowed too.
local M = {}

M.LEVELS = { 'pp', 'between pp and p', 'p', 'between p and mp', 'mp', 'between mp and mf', 'mf',
             'between mf and f', 'f', 'between f and ff', 'ff' }
M.TOP = #M.LEVELS - 1          -- 10 = ff
M.NAMED = { { 'pp', 0 }, { 'p', 2 }, { 'mp', 4 }, { 'mf', 6 }, { 'f', 8 }, { 'ff', 10 } }

-- Where the JSFX lives: <resource>/Effects/<FX_DIR>/<FX_FILE>, added as FX_NAME.
M.FX_FILE = 'mus109_dynamic_contour.jsfx'
M.FX_DIR = 'MUS109'
M.FX_NAME = 'JS:' .. M.FX_DIR .. '/' .. M.FX_FILE
M.TRACK_NAME = 'DYNAMIC CONTOUR'

-- REAPER envelope point shapes.
M.SHAPE = { linear = 0, square = 1, slow = 2, fast_start = 3, fast_end = 4, bezier = 5 }

-- A level on the scale, clamped to 0..TOP, or nil if it isn't a number.
function M.coerce(v)
  v = tonumber(v)
  if not v or v ~= v or v == math.huge or v == -math.huge then return nil end
  return math.max(0, math.min(M.TOP, v))
end

-- 'mf', 'between mp and mf': the name of the nearest step.
function M.level_name(v)
  v = M.coerce(v)
  if not v then return nil end
  return M.LEVELS[math.floor(v + 0.5) + 1]
end

-- Whether a JS line in a chunk ('<JS MUS109/mus109_dynamic_contour.jsfx ""') is ours.
function M.is_our_fx(line)
  return line:find(M.FX_FILE:gsub('%.jsfx$', ''), 1, true) ~= nil and line:match('^%s*<JS') ~= nil
end

-- Envelope points of our JSFX's Dynamic level envelope, read from a track state chunk:
-- {{time, value, shape, tension}, ...} in time order. For when REAPER can't load the
-- JSFX (opened on a computer that doesn't have it), so the API can't reach the envelope;
-- REAPER still keeps it in the chunk. The batch export reads a student's file this way too.
-- Only the first such FX counts, as in model.contour_fx. Returns nil when there is none.
function M.parse_chunk(chunk)
  local found, ours, env, points = false, false, false, {}
  for line in (chunk or ''):gmatch('[^\r\n]+') do
    if line:match('^%s*<JS') then
      ours = not found and M.is_our_fx(line)
      found = found or ours
    elseif line:match('^%s*BYPASS') or line:match('^%s*<VST') or line:match('^%s*<AU') or line:match('^%s*<CLAP') then
      ours = false -- the next FX in the chain starts
    elseif ours and line:match('^%s*<PARMENV%s+0[%s:]') then
      env = true
    elseif env and line:match('^%s*>') then
      env, ours = false, false
    elseif env then
      local t, v, rest = line:match('^%s*PT%s+(%S+)%s+(%S+)%s*(.*)$')
      if t and tonumber(t) and tonumber(v) then
        local shape, tension = rest:match('^(%S+)%s*(%S*)')
        points[#points + 1] = { time = tonumber(t), value = tonumber(v), shape = math.floor(tonumber(shape) or 0),
                                tension = tonumber(tension) or 0 }
      end
    end
  end
  if not found then return nil end
  table.sort(points, function(a, b) return a.time < b.time end)
  return points
end

-- How far (0..1) a segment of the given shape has gone at fraction u of its length.
-- Linear and square are exact; REAPER's curves are approximated (a bezier is drawn as
-- slow start/end), which is plenty for a figure drawn by ear.
local function ease(shape, u)
  if shape == M.SHAPE.square then return 0 end
  if shape == M.SHAPE.slow or shape == M.SHAPE.bezier then return u * u * (3 - 2 * u) end
  if shape == M.SHAPE.fast_start then return 1 - (1 - u) * (1 - u) end
  if shape == M.SHAPE.fast_end then return u * u end
  return u
end

local CURVE_STEPS = 16

-- The contour at time t: before the first point it holds the first value, after the
-- last it holds the last (as REAPER plays an envelope). nil without points.
function M.value_at(points, t)
  local n = #(points or {})
  if n == 0 then return nil end
  if t <= points[1].time then return points[1].value end
  for i = 1, n - 1 do
    local a, b = points[i], points[i + 1]
    if t < b.time then
      local len = b.time - a.time
      if len <= 0 then return b.value end
      return a.value + (b.value - a.value) * ease(a.shape, (t - a.time) / len)
    end
  end
  return points[n].value
end

-- The contour between t0 and t1 as a list of {t, v} corners: steps where a point is
-- square, straight lines where it is linear, and a few corners along a curve.
-- Empty without points.
function M.path(points, t0, t1)
  local n = #(points or {})
  if n == 0 or t1 <= t0 then return {} end
  local raw = {}
  local function push(t, v)
    local last = raw[#raw]
    if last and math.abs(last.t - t) < 1e-9 and math.abs(last.v - v) < 1e-9 then return end
    raw[#raw + 1] = { t = t, v = v }
  end
  push(math.min(t0, points[1].time), points[1].value)
  for i = 1, n do
    local a, b = points[i], points[i + 1]
    push(a.time, a.value)
    if b and b.time > a.time then
      if a.shape == M.SHAPE.square then
        push(b.time, a.value)
      elseif a.shape ~= M.SHAPE.linear and a.shape >= 0 and a.shape <= M.SHAPE.bezier then
        for k = 1, CURVE_STEPS - 1 do
          local u = k / CURVE_STEPS
          push(a.time + (b.time - a.time) * u, a.value + (b.value - a.value) * ease(a.shape, u))
        end
      end
    end
  end
  push(math.max(t1, points[n].time), points[n].value)

  -- Clip to [t0, t1]. Where the line jumps exactly at an edge, keep only the part inside.
  local out = {}
  for i = 1, #raw do
    local p, q = raw[i], raw[i + 1]
    if p.t >= t0 and p.t <= t1 then
      local skip = (p.t == t0 and q and q.t == t0) or (p.t == t1 and #out > 0 and out[#out].t == t1)
      if not skip then out[#out + 1] = { t = p.t, v = p.v } end
    end
    if q then
      for _, edge in ipairs({ t0, t1 }) do
        if p.t < edge and q.t > edge then
          out[#out + 1] = { t = edge, v = p.v + (q.v - p.v) * (edge - p.t) / (q.t - p.t) }
        end
      end
    end
  end
  -- raw is in time order, and a crossing is added between its two corners, so out is
  -- too (no sort: it would scramble the two corners of a jump, which share a time).
  return out
end

return M
