-- "Listen in parts": mus109_listen_in_parts.jsfx in REAPER's Monitoring FX, so a student
-- hears their own track one octave band at a time, or as mid, side, left or right.
-- Monitoring FX is heard but never saved in a project or rendered, and REAPER keeps it
-- outside undo and every project, so nothing here is an undo step. The effect starts on
-- the whole mix whenever REAPER restores it (its @serialize).
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. 'model.lua')

local M = {}
M.FX_FILE = 'mus109_listen_in_parts.jsfx'
M.FX_NAME = 'JS:MUS109/' .. M.FX_FILE
-- The effect's two sliders, in its order; 0 on both is the whole mix.
M.BAND_PARAM, M.SIGNAL_PARAM = 0, 1
M.BANDS = { '31.5 Hz', '63 Hz', '125 Hz', '250 Hz', '500 Hz', '1 kHz', '2 kHz', '4 kHz', '8 kHz', '16 kHz' }
M.SIGNALS = { 'mid', 'side', 'left', 'right' }

local MONITORING = 0x1000000 -- added to an index in the master track's Monitoring FX
-- REAPER's "Monitoring FX: Toggle bypass", its MONITOR FX button: it turns off the whole
-- chain, whatever each effect says.
M.BYPASS_ACTION = 41884

local function chain_bypassed(r) return r.GetToggleCommandState(M.BYPASS_ACTION) == 1 end

-- What a choice sounds like, for the panel's footer: '500 Hz band, side only'. band and
-- signal are the slider values; nil when both are 0 (the whole mix).
function M.describe(band, signal)
  local parts = {}
  local b, s = M.BANDS[math.floor(band + 0.5)], M.SIGNALS[math.floor(signal + 0.5)]
  if b then parts[#parts + 1] = b .. ' band' end
  if s then parts[#parts + 1] = s .. ' only' end
  return #parts > 0 and table.concat(parts, ', ') or nil
end

-- Every copy of the effect in Monitoring FX, as FX indices on the master track.
function M.instances(r)
  local master, found = r.GetMasterTrack(0), {}
  for i = 0, r.TrackFX_GetRecCount(master) - 1 do
    local fx = MONITORING + i
    local ok, ident = r.TrackFX_GetNamedConfigParm(master, fx, 'fx_ident')
    local _, name = r.TrackFX_GetFXName(master, fx, '')
    if (ok and ident:find('mus109_listen_in_parts', 1, true)) or name:find('MUS 109 Listen in parts', 1, true) then
      found[#found + 1] = fx
    end
  end
  return found, master
end

-- What is being filtered out right now, described, or nil when the whole mix is heard.
function M.filtering(r)
  if chain_bypassed(r) then return nil end
  local found, master = M.instances(r)
  for _, fx in ipairs(found) do
    if r.TrackFX_GetEnabled(master, fx) and not r.TrackFX_GetOffline(master, fx) then
      local text = M.describe(r.TrackFX_GetParam(master, fx, M.BAND_PARAM),
        r.TrackFX_GetParam(master, fx, M.SIGNAL_PARAM))
      if text then return text end
    end
  end
  return nil
end

-- Back to the whole mix.
function M.normal(r)
  local found, master = M.instances(r)
  for _, fx in ipairs(found) do
    r.TrackFX_SetParam(master, fx, M.BAND_PARAM, 0)
    r.TrackFX_SetParam(master, fx, M.SIGNAL_PARAM, 0)
  end
  return true, 'You are hearing the whole mix again.'
end

-- Put the effect in Monitoring FX, once, switched on. Returns its FX index and the
-- master track, or nil and why not.
function M.add(r)
  local ok, err = model.install_fx(r, M.FX_FILE)
  if not ok then return nil, 'Could not install Listen in parts: ' .. tostring(err) end
  local found, master = M.instances(r)
  local fx = found[1]
  if not fx then
    local i = r.TrackFX_AddByName(master, M.FX_NAME, true, -1)
    if i < 0 then return nil, 'REAPER could not load ' .. M.FX_NAME end
    fx = i & MONITORING ~= 0 and i or MONITORING + i
  end
  r.TrackFX_SetOffline(master, fx, false)
  r.TrackFX_SetEnabled(master, fx, true)
  if chain_bypassed(r) then r.Main_OnCommand(M.BYPASS_ACTION, 0) end
  return fx, master
end

-- The panel's button: add the effect if needed and show its window.
function M.open(r)
  local fx, master = M.add(r)
  if not fx then return false, master end
  r.TrackFX_Show(master, fx, 3) -- its own floating window
  return true, 'Listen in parts is on: pick a band or a signal in its window. It changes only what you hear.'
end

return M
