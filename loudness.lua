-- Measured short-term loudness for the dynamic contour's overlay (bead mix-hy9.12, after
-- the spike in docs/LUFS-SPIKE.md). Pure: the gain-to-LUFS conversion, where the 3 s
-- windows go, how several tracks add, and what the overlay's axis shows. The REAPER call
-- that produces the gains is model.read_measured; everything here is math on plain
-- numbers, so it can be unit tested like contour.lua's.
--
-- REAPER's reaper.CalculateNormalization(source, 5, target, t, t + 3) returns the gain
-- that would bring the loudest 3 s window of that range to `target`, so the measured
-- loudness is target - 20*log10(gain). Silence gives a gain of exactly 1.0, which would
-- read as the target (-23 LUFS), so a gain of 1.0, or a failed call, is no reading.
--
-- The windows sit on the song, not on a figure: one every 3 s from the start of the first
-- audio item, so the whole-song figure and each section's
-- figure show the same windows.
local M = {}

M.WINDOW = 3   -- seconds
M.TARGET = -23 -- the LUFS CalculateNormalization is asked to normalise to
M.MODE = 5     -- CalculateNormalization mode: short-term LUFS maximum
M.FLOOR = -70  -- LUFS: quieter is silence (the BS.1770 gate), so it is no reading

-- The loudness a gain of `gain` to `target` means, in LUFS; nil when there is no reading
-- (a failed call, a gain that isn't a positive number, or exactly 1.0: silence).
function M.to_lufs(target, gain)
  if type(gain) ~= 'number' or gain ~= gain or gain == math.huge or gain <= 0 then return nil end
  if math.abs(gain - 1) < 1e-9 then return nil end
  return target - 20 * math.log(gain, 10)
end

-- Full 3 s windows from a to b, each {start, finish}. A last piece shorter than 3 s is
-- left off, because REAPER reads a range under 3 s a little low (docs/LUFS-SPIKE.md).
function M.windows(a, b)
  local out = {}
  local n = math.floor((b - a) / M.WINDOW + 1e-9)
  for k = 0, n - 1 do
    local s = a + k * M.WINDOW
    out[#out + 1] = { start = s, finish = a + (k + 1) * M.WINDOW }
  end
  return out
end

-- One track's audio items ({start, finish, offset, rate, key}) with the pieces of a split
-- item joined again, so splitting the song at its sections loses no windows. Two items
-- join when they touch or overlap and play the same file in the same place in time.
function M.merge(items)
  local sorted, out = {}, {}
  for i, m in ipairs(items) do sorted[i] = m end
  table.sort(sorted, function(a, b) return a.start < b.start end)
  local function anchor(m) return m.offset - m.start * m.rate end -- source time at project time 0
  for _, m in ipairs(sorted) do
    -- Look through every piece so far: another file's item can start between two of them.
    local piece
    for _, p in ipairs(out) do
      if m.key and m.key == p.key and m.rate == p.rate and m.low == p.low and m.high == p.high
        and m.start <= p.finish + 1e-4
        and math.abs(anchor(m) - anchor(p)) < 1e-3 then piece = p end
    end
    if piece then
      piece.finish = math.max(piece.finish, m.finish)
    else
      local copy = {}
      for k, v in pairs(m) do copy[k] = v end
      out[#out + 1] = copy
    end
  end
  return out
end

-- Where in item m's source ({start, finish, offset, rate, length}) the 3 s to measure for
-- window w begin, or nil when m doesn't sound through all of w or its file doesn't reach
-- (a looped item past the file's end). At another play rate a window plays more or less
-- than 3 s of the file; the middle 3 s stand for it, because REAPER needs exactly 3 s.
function M.source_start(m, w)
  local eps = 1e-6
  if m.start > w.start + eps or m.finish < w.finish - eps then return nil end
  local first, last = m.offset + (w.start - m.start) * m.rate, m.offset + (w.finish - m.start) * m.rate
  if m.rate < 0 then first, last = last, first end
  local low, high = m.low or 0, m.high or m.length -- section limits in the file
  if first < low - eps or last > high + eps then return nil end
  local middle = (first + last) / 2
  local from = middle - M.WINDOW / 2
  if from < low - eps or from + M.WINDOW > high + eps then return nil end
  return math.max(low, from)
end

-- Several tracks heard together: their powers add, as for signals that aren't locked
-- together. readings: LUFS values; nil without any, or when
-- together they are below M.FLOOR.
function M.combine(readings)
  local sum = 0
  for _, v in ipairs(readings or {}) do sum = sum + 10 ^ (v / 10) end
  if sum == 0 then return nil end
  local lufs = 10 * math.log(sum, 10)
  return lufs >= M.FLOOR and lufs or nil
end

M.MIN_SPAN = 20 -- LUFS: the shortest axis, so a nearly flat line still looks flat, not huge

-- The LUFS axis for readings: low end, high end and the distance between ticks, in whole
-- 5 LU with 2 LU of air, at least MIN_SPAN tall, with ticks 10 LU apart past 40 LU.
function M.range(values)
  local lo, hi = math.huge, -math.huge
  for _, v in ipairs(values or {}) do lo, hi = math.min(lo, v), math.max(hi, v) end
  if lo == math.huge then lo, hi = -35, -15 end
  lo = math.floor((lo - 2) / 5) * 5
  hi = math.ceil((hi + 2) / 5) * 5
  lo = math.min(lo, hi - M.MIN_SPAN)
  return lo, hi, hi - lo > 40 and 10 or 5
end

-- The readings ({start, lufs}) inside t0..t1 as step lines in time and LUFS: a reading
-- holds across its window, touching windows join, and a window without a reading breaks
-- the line. Each line is a list of corners {t, lufs}; a step is two corners at one time.
-- Readings before t0 or after t1 are clipped off, so a section's figure shows the part of
-- each window that falls inside the section.
function M.steps(readings, t0, t1)
  local lines, cur, ends = {}, nil, nil -- ends: where the current line's last window ends
  for _, r in ipairs(readings or {}) do
    local finish = r.finish or r.start + M.WINDOW
    if finish > t0 + 1e-6 and r.start < t1 - 1e-6 then
      local joined = cur and math.abs(r.start - ends) < 1e-6
      if not joined then
        cur = {}
        lines[#lines + 1] = cur
      end
      -- A step: the new level from where its window starts (or the figure does) to where
      -- the window ends (or the figure does).
      cur[#cur + 1] = { math.max(r.start, t0), r.lufs }
      cur[#cur + 1] = { math.min(finish, t1), r.lufs }
      ends = finish
    end
  end
  return lines
end

return M
