-- Which spans "Carry into the next section" copies. Works on the model.read tables; pure.
--
-- The section copied from is the one the edit cursor is in. A source is carried when one
-- of its spans is still sounding at that section's end and it has nothing marked in the
-- next section yet: spans that already exist there are never overwritten or added to,
-- since a gap between them may be a deliberate silence.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local timeline = dofile(here .. 'timeline.lua')

local M = {}

-- How far a span may miss a boundary and still count as reaching it (or not crossing
-- it): the same gap merge_spans closes, so a carried span reads as one with the old one.
M.TOL = timeline.GAP

-- The section containing time t and the one after it, from sections in start order.
-- A section includes its start but not its end, so a cursor on a boundary is in the
-- later one. Where regions overlap, the one that started last wins. Either may be nil.
function M.sections_at(sections, t)
  local current
  for _, s in ipairs(sections or {}) do
    if t >= s.start - 1e-6 and t < s.finish - 1e-6 then current = s end
  end
  if not current then return nil end
  for _, s in ipairs(sections) do
    if s.start > current.start + 1e-6 and s.finish > current.finish + 1e-6 then return current, s end
  end
  return current
end

-- The span still sounding at the end of the section: of those that reach it, the one
-- that started last.
local function state_at_end(states, section)
  local best
  for _, st in ipairs(states or {}) do
    if st.start < section.finish - M.TOL and st.finish >= section.finish - M.TOL
        and (not best or st.start > best.start) then
      best = st
    end
  end
  return best
end

-- Whether a span takes up any of the section beyond the tolerance at its edges.
local function occupies(st, section)
  return st.finish > section.start + M.TOL and st.start < section.finish - M.TOL
end

local function any_occupies(states, section)
  for _, st in ipairs(states or {}) do
    if occupies(st, section) then return true end
  end
  return false
end

-- What carrying from current into nxt does:
--   copies  = {{source, state, start, finish}}: the new spans, each over the next section
--   kept    = names of sources left alone because nxt already has spans for them
--   stopped = names of sources that played in current but stopped before its end
function M.plan(project, current, nxt)
  local out = { copies = {}, kept = {}, stopped = {} }
  for _, src in ipairs(project.sources or {}) do
    local st = state_at_end(src.states, current)
    if any_occupies(src.states, nxt) then
      if st then out.kept[#out.kept + 1] = src.name end
    elseif st then
      -- Spans may miss the region's edges by a hair; butt up to them instead of overlapping.
      local start, finish = nxt.start, nxt.finish
      for _, other in ipairs(src.states) do
        if other.finish > start and other.finish <= nxt.start + M.TOL then start = other.finish end
        if other.start < finish and other.start >= nxt.finish - M.TOL then finish = other.start end
      end
      out.copies[#out.copies + 1] = { source = src, state = st, start = start, finish = finish }
    elseif any_occupies(src.states, current) then
      out.stopped[#out.stopped + 1] = src.name
    end
  end
  return out
end

return M
