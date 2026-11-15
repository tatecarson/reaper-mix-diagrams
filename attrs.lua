-- State attributes: what a student records about a sound source over a span of time.
-- Pure: no REAPER calls. Values are stored on items as P_EXT strings by model.lua.
local M = {}

M.PREFIX = 'mus109_'
M.DYNAMICS = { 'pp', 'p', 'mp', 'mf', 'f', 'ff' }

-- pan_* in degrees as in Moylan Fig 8.4: negative = left, 0 = center, positive = right.
-- The stereo speakers sit at +/-30; +/-45 is the widest phantom image.
-- pan_l_end / pan_r_end: where the image has moved to by the end of the span, for a
-- gradual pan (Fig 8.5's slanted edges). Unset = the image stays put (see M.moves).
-- distance: 1 = nearest the listener ... 5 = farthest back in the sound stage.
-- density: Moylan's pitch-area scale, 1 = sparse ... 5 = very dense.
M.SPEC = {
  { name = 'pan_l',    kind = 'number', min = -45, max = 45,    default = -5 },
  { name = 'pan_r',    kind = 'number', min = -45, max = 45,    default = 5 },
  { name = 'pan_l_end', kind = 'number', min = -45, max = 45,   default = -5 },
  { name = 'pan_r_end', kind = 'number', min = -45, max = 45,   default = 5 },
  { name = 'distance', kind = 'int',    min = 1,   max = 5,     default = 3 },
  { name = 'freq_lo',  kind = 'number', min = 20,  max = 20000, default = 200 },
  { name = 'freq_hi',  kind = 'number', min = 20,  max = 20000, default = 1300 },
  { name = 'density',  kind = 'int',    min = 1,   max = 5,     default = 3 },
  { name = 'dynamic',  kind = 'enum',   values = M.DYNAMICS,    default = 'mf' },
}

M.BY_NAME = {}
for _, spec in ipairs(M.SPEC) do M.BY_NAME[spec.name] = spec end

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

local function in_list(value, list)
  for _, v in ipairs(list) do if v == value then return true end end
  return false
end

-- Coerce one value to its spec, or nil if it can't be read.
function M.coerce(name, value)
  local spec = M.BY_NAME[name]
  if not spec or value == nil then return nil end
  if spec.kind == 'enum' then
    value = tostring(value):lower():match('^%s*(.-)%s*$')
    return in_list(value, spec.values) and value or nil
  end
  local n = tonumber(value)
  if not n or n ~= n or n == math.huge or n == -math.huge then return nil end
  if spec.kind == 'int' then n = math.floor(n + 0.5) end
  return clamp(n, spec.min, spec.max)
end

-- Stored text for a value. Numbers keep enough precision to round-trip.
function M.encode(name, value)
  local v = M.coerce(name, value)
  if v == nil then return nil end
  if type(v) == 'number' then
    if v == math.floor(v) then return string.format('%d', v) end
    return string.format('%.10g', v)
  end
  return v
end

function M.decode(name, text)
  if text == nil or text == '' then return nil end
  return M.coerce(name, text)
end

-- Returns a complete attribute table plus a set of names that fell back to defaults.
-- Ranges are put in order (pan_l <= pan_r, freq_lo <= freq_hi).
function M.normalize(raw)
  raw = raw or {}
  local out, unset = {}, {}
  for _, spec in ipairs(M.SPEC) do
    local v = M.coerce(spec.name, raw[spec.name])
    if v == nil then v, unset[spec.name] = spec.default, true end
    out[spec.name] = v
  end
  if out.pan_l > out.pan_r then out.pan_l, out.pan_r = out.pan_r, out.pan_l end
  if out.pan_l_end > out.pan_r_end then out.pan_l_end, out.pan_r_end = out.pan_r_end, out.pan_l_end end
  if out.freq_lo > out.freq_hi then out.freq_lo, out.freq_hi = out.freq_hi, out.freq_lo end
  return out, unset
end

-- Whether a state's stereo image moves during its span: its position and its end
-- position are both set. values, unset: from M.normalize.
function M.moves(values, unset)
  unset = unset or {}
  return not (unset.pan_l and unset.pan_r) and not unset.pan_l_end and not unset.pan_r_end
end

-- Stereo edges a fraction t (0 = start, 1 = end) of the way through a state's span.
function M.pan_at(values, unset, t)
  if not M.moves(values, unset) then return values.pan_l, values.pan_r end
  return values.pan_l + (values.pan_l_end - values.pan_l) * t, values.pan_r + (values.pan_r_end - values.pan_r) * t
end

function M.dynamic_index(value)
  for i, v in ipairs(M.DYNAMICS) do if v == value then return i end end
  return nil
end

return M
