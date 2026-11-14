-- Geometry, snapping and labels for the span editor's drag controls. Pure.
--
-- Stereo arc: the listener sits at (cx, cy) facing up. Angles are degrees from straight
-- ahead, negative = left, as in Moylan Fig 8.4 (speakers at +/-30, images up to +/-45).
-- Frequency band: a log axis from 20 Hz to 20 kHz split into Low / Mid / High at
-- 200 Hz and 1.3 kHz, the bands the course's In Your Eyes example uses.
local M = {}

M.PAN_MAX = 45
M.SPEAKER = 30
M.MIN_WIDTH = 2       -- degrees: a click makes a narrow image, not a zero-width one
M.FREQ_MIN, M.FREQ_MAX = 20, 20000
M.BANDS = {
  { name = 'Low', lo = 20, hi = 200 },
  { name = 'Mid', lo = 200, hi = 1300 },
  { name = 'High', lo = 1300, hi = 20000 },
}
M.FREQ_TICKS = { 50, 100, 200, 500, 1000, 2000, 5000, 10000 }

M.DISTANCE = { '1 Close', '2', '3 Middle', '4', '5 Far' }
M.DENSITY = { '1 Sparse', '2', '3', '4', '5 Very dense' }
M.DENSITY_LONG = { 'Sparse', 'Moderately sparse', 'Moderately dense', 'Dense', 'Very dense' }

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- ------------------------------------------------------------ stereo arc

function M.arc_point(cx, cy, radius, deg)
  local t = math.rad(deg)
  return cx + radius * math.sin(t), cy - radius * math.cos(t)
end

-- ImGui's PathArcTo measures radians clockwise from +x; straight ahead is -90 degrees.
function M.imgui_angle(deg) return math.rad(deg - 90) end

-- Angle from the listener to a point, clamped to the arc. Points level with or below
-- the listener count as the far left or right edge.
function M.angle_at(cx, cy, mx, my)
  local dx, dy = mx - cx, cy - my
  if dy < 1 then dy = 1 end
  return clamp(math.deg(math.atan(dx, dy)), -M.PAN_MAX, M.PAN_MAX)
end

function M.snap(x, step) step = step or 1; return math.floor(x / step + 0.5) * step end

-- Two drag endpoints -> pan_l, pan_r, snapped to whole degrees, at least MIN_WIDTH wide.
function M.pan_range(a0, a1)
  local lo, hi = M.snap(math.min(a0, a1)), M.snap(math.max(a0, a1))
  if hi - lo < M.MIN_WIDTH then
    local c = (lo + hi) / 2
    lo, hi = c - M.MIN_WIDTH / 2, c + M.MIN_WIDTH / 2
    if lo < -M.PAN_MAX then lo, hi = -M.PAN_MAX, -M.PAN_MAX + M.MIN_WIDTH end
    if hi > M.PAN_MAX then lo, hi = M.PAN_MAX - M.MIN_WIDTH, M.PAN_MAX end
  end
  return lo, hi
end

-- -20 -> '20° L', 0 -> 'C', 12.5 -> '13° R'.
function M.fmt_angle(deg)
  local d = math.floor(math.abs(deg) + 0.5)
  if d == 0 then return 'C' end
  return ('%d° %s'):format(d, deg < 0 and 'L' or 'R')
end

function M.fmt_pan(lo, hi)
  if math.abs(hi - lo) <= M.MIN_WIDTH + 1e-9 then return 'point image at ' .. M.fmt_angle((lo + hi) / 2) end
  return ('%s to %s (%d° wide)'):format(M.fmt_angle(lo), M.fmt_angle(hi), math.floor(hi - lo + 0.5))
end

-- ------------------------------------------------------------ frequency axis

local LOG_MIN, LOG_MAX = math.log(M.FREQ_MIN, 10), math.log(M.FREQ_MAX, 10)

function M.freq_x(f, x0, x1)
  local t = (math.log(clamp(f, M.FREQ_MIN, M.FREQ_MAX), 10) - LOG_MIN) / (LOG_MAX - LOG_MIN)
  return x0 + t * (x1 - x0)
end

function M.freq_at(x, x0, x1)
  local t = clamp((x - x0) / (x1 - x0), 0, 1)
  return 10 ^ (LOG_MIN + t * (LOG_MAX - LOG_MIN))
end

-- Round to two significant figures: 187 -> 190, 1234 -> 1200, 47.3 -> 47.
function M.nice_freq(f)
  f = clamp(f, M.FREQ_MIN, M.FREQ_MAX)
  local p = 10 ^ (math.floor(math.log(f, 10)) - 1)
  return clamp(math.floor(f / p + 0.5) * p, M.FREQ_MIN, M.FREQ_MAX)
end

-- Two drag endpoints (Hz) -> freq_lo, freq_hi. A click (or tiny drag) marks a
-- third-octave band around the point.
function M.freq_range(f0, f1)
  local lo, hi = math.min(f0, f1), math.max(f0, f1)
  if hi / lo < 1.12 then
    local c = math.sqrt(lo * hi)
    lo, hi = c / 2 ^ (1 / 6), c * 2 ^ (1 / 6)
  end
  lo, hi = M.nice_freq(lo), M.nice_freq(hi)
  if hi <= lo then hi = M.nice_freq(lo * 1.25) end
  return lo, hi
end

function M.fmt_freq(f)
  if f < 1000 then return ('%d Hz'):format(math.floor(f + 0.5)) end
  local k = ('%.1f'):format(f / 1000):gsub('%.0$', '')
  return k .. ' kHz'
end

function M.tick_label(f)
  if f < 1000 then return tostring(math.floor(f)) end
  return ('%dk'):format(math.floor(f / 1000))
end

-- Which named bands a range touches: 'Mid', 'Low to Mid', ...
function M.band_span(lo, hi)
  local first, last
  for _, b in ipairs(M.BANDS) do
    if hi > b.lo and lo < b.hi then
      first = first or b.name
      last = b.name
    end
  end
  if not first then return '' end
  return first == last and first or (first .. ' to ' .. last)
end

-- '#rrggbb' -> 0xRRGGBBAA for ImGui draw lists.
function M.rgba(hex, alpha)
  return (tonumber(hex:sub(2), 16) << 8) | math.floor((alpha or 1) * 255 + 0.5)
end

return M
