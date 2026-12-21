-- Spike mix-hy9.3: can REAPER's built-in loudness analysis give short-term loudness
-- (LUFS-S, 3 s windows) without an extension? This measures synthetic signals and
-- writes a table of numbers; it builds nothing. docs/LUFS-SPIKE.md reads the results.
--
-- It is standalone: tests/Run_tests.lua does not load it. Use tests/run_lufs_render.sh
-- for the real-render branch in the VM. To run the dry comparisons locally, use private REAPER
-- that tests/run_isolated.sh starts, with this file in place of tests/Run_tests.lua:
--   MIX_TEST_QUIT=1 /Applications/REAPER.app/Contents/MacOS/REAPER -cfgfile <res>/reaper.ini \
--     -newinst -nosplash -new "$PWD/tests/lufs_spike.lua"
-- It writes tests/tmp/lufs_spike.txt (git-ignored), prints progress to
-- /tmp/lufs_progress.txt and quits when MIX_TEST_QUIT=1. LUFS_SPIKE_RENDER=1 also runs
-- a real render to file through RENDER_STATS (it writes the master mix, ignores stems-only
-- and leaves REAPER's render window open, so REAPER does not quit and needs closing).
--
-- Routes compared on the same audio:
--   A. reaper.CalculateNormalization(PCM_source, 5, target, start, end): "LUFS-S max"
--      over a range of a take's source media.
--   B. Dry-run loudness actions run through GetSetProjectInfo_String("RENDER_STATS", <action>).
--   C. Reference: ITU-R BS.1770 K-weighting and windows in plain Lua, over the WAV
--      samples read with io. GetAudioAccessorSamples was tried for this and returns no
--      values from Lua in 7.86 (see docs/LUFS-SPIKE.md).

if not MIX_LUFS_READY then
  local path, ticks = debug.getinfo(1, 'S').source:sub(2), 0
  local function mark(s)
    local f = io.open('/tmp/lufs_progress.txt', 'a')
    if f then f:write(('%s %s\n'):format(os.date('%H:%M:%S'), s)); f:close() end
  end
  local function wait()
    ticks = ticks + 1
    if ticks < 10 then return reaper.defer(wait) end -- REAPER swaps in the startup project after a command-line script
    MIX_LUFS_READY = true
    local ok, err = xpcall(dofile, debug.traceback, path)
    MIX_LUFS_READY = nil
    if not ok then
      reaper.ShowConsoleMsg('LUFS spike failed: ' .. tostring(err) .. '\n')
      mark('ERROR ' .. tostring(err))
    end
  end
  mark('script started')
  reaper.defer(wait)
  return
end

local r = reaper
local testdir = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local tmpdir = testdir .. 'tmp/'
local function mark(s)
  local f = io.open('/tmp/lufs_progress.txt', 'a')
  if f then f:write(('%s %s\n'):format(os.date('%H:%M:%S'), s)); f:close() end
end
r.RecursiveCreateDirectory(tmpdir, 0)
local SR = 48000
local out = assert(io.open(tmpdir .. 'lufs_spike.txt', 'w'))
local function say(...)
  local parts = {}
  for i = 1, select('#', ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  local line = table.concat(parts, '\t')
  out:write(line, '\n'); out:flush()
  r.ShowConsoleMsg(line .. '\n')
end
local function f2(x)
  if x == nil then return 'nil' end
  if x ~= x then return 'nan' end
  if x == math.huge then return 'inf' end
  if x == -math.huge then return '-inf' end
  if math.abs(x) > 1e5 then return ('%.3g'):format(x) end
  return ('%.2f'):format(x)
end
local function amp(db) return 10 ^ (db / 20) end
local function sine(t, hz, db) return amp(db) * math.sin(2 * math.pi * hz * t) end
local function dbg(g) return g > 0 and 20 * math.log(g, 10) or -math.huge end

-- ------------------------------------------------------------------ synthetic signals (32-bit float WAV, stereo, 48 kHz)

local ORDER = { 'sine_m18', 'sine_m28', 'sine_50hz', 'sine_10k', 'left_only', 'quiet_m68', 'quiet_m80', 'silence', 'step', 'burst' }
local signals = {}
local function signal(name, secs, fn)
  local part = {}
  for i = 0, secs * SR - 1 do
    local t = i / SR
    part[#part + 1] = string.pack('<ff', fn(t, 1) or 0, fn(t, 2) or 0)
  end
  local data, path, bytes = table.concat(part), ('%slufs_%s.wav'):format(tmpdir, name), secs * SR * 8
  local f = assert(io.open(path, 'wb'))
  f:write('RIFF', string.pack('<I4', 36 + bytes), 'WAVE', 'fmt ', string.pack('<I4HHIIHH', 16, 3, 2, SR, SR * 8, 8, 32),
    'data', string.pack('<I4', bytes), data)
  f:close()
  signals[name] = { path = path, secs = secs }
end

-- A stereo 1 kHz sine at -18 dBFS peak measures about -18.0 LUFS (RMS -21.01 per channel, +3.01 for two channels,
-- +0.67 dB K-weighting at 1 kHz, -0.691 offset). Every expected number in the tables follows from that and the
-- reference column measures it.
signal('sine_m18', 10, function(t) return sine(t, 1000, -18) end)      -- steady, both channels
signal('sine_m28', 10, function(t) return sine(t, 1000, -28) end)      -- steady, 10 dB lower
signal('sine_50hz', 6, function(t) return sine(t, 50, -18) end)        -- K-weighting: low
signal('sine_10k', 6, function(t) return sine(t, 10000, -18) end)      -- K-weighting: high
signal('left_only', 6, function(t, c) if c == 1 then return sine(t, 1000, -18) end end)
signal('quiet_m68', 6, function(t) return sine(t, 1000, -68) end)      -- -71 LUFS: under the -70 LUFS gate
signal('quiet_m80', 6, function(t) return sine(t, 1000, -80) end)      -- -83 LUFS
signal('silence', 6, function() return 0 end)
-- 20 dB steps: quiet (-28 dBFS) 0-4 s, loud (-8 dBFS) 4-7 s, quiet 7-10 s.
signal('step', 10, function(t) return sine(t, 1000, (t >= 4 and t < 7) and -8 or -28) end)
-- A 1 s burst (loud, 4-5 s) inside quiet: no 3 s window holds more than a third of the burst.
signal('burst', 10, function(t) return sine(t, 1000, (t >= 4 and t < 5) and -8 or -28) end)
mark('signals written')

-- ------------------------------------------------------------------ C. reference: BS.1770 K-weighting in plain Lua over the WAV

-- y = b*x + a*y with a the negated denominator of the BS.1770 filters at 48 kHz.
local function biquad(x, b, a)
  local y, x1, x2, y1, y2 = {}, 0, 0, 0, 0
  for i = 1, #x do
    local v = x[i]
    local o = b[1] * v + b[2] * x1 + b[3] * x2 + a[1] * y1 + a[2] * y2
    x2, x1, y2, y1 = x1, v, y1, o
    y[i] = o
  end
  return y
end
local SHELF = { { 1.53512485958697, -2.69169618940638, 1.19839281085285 }, { 1.69065929318241, -0.73248077421585 } }
local HIPASS = { { 1, -2, 1 }, { 1.99004745483398, -0.99007225036621 } }

local function read_wav(path) -- our own float32 stereo 48 kHz files: 44-byte header, interleaved frames
  local f = assert(io.open(path, 'rb'))
  local data = f:read('*a')
  f:close()
  local frames = (#data - 44) // 8
  local l, rm = {}, {}
  for i = 0, frames - 1 do
    l[i + 1], rm[i + 1] = string.unpack('<ff', data, 45 + i * 8)
  end
  return { left = l, right = rm, frames = frames }
end
-- K-weight both channels once and keep the running power sums, so any window is two lookups.
local function weighted(block)
  local p = {}
  for _, ch in ipairs({ block.left, block.right }) do
    local y = biquad(biquad(ch, SHELF[1], SHELF[2]), HIPASS[1], HIPASS[2])
    local cp = { [0] = 0 }
    for i = 1, #y do cp[i] = cp[i - 1] + y[i] * y[i] end
    p[#p + 1] = cp
  end
  return p, block.frames
end
local W = {}
for _, name in ipairs(ORDER) do W[name] = table.pack(weighted(read_wav(signals[name].path))) end -- { cp, frames }
-- BS.1770 loudness of the 3 s window [t, t+3); samples outside the file count as silence.
local function ref_window3(name, t)
  local cp, frames = W[name][1], W[name][2]
  local i0 = math.max(0, math.floor(t * SR + 0.5))
  local i1 = math.min(frames, math.floor((t + 3) * SR + 0.5))
  local sum = 0
  for _, c in ipairs(cp) do if i1 > i0 then sum = sum + (c[i1] - c[i0]) / (3 * SR) end end
  return sum > 0 and -0.691 + 10 * math.log(sum, 10) or -math.huge
end
-- The range [t0, t1) shorter than 3 s, counted as its content in a 3 s window (silence outside the range).
local function ref_short(name, t0, t1)
  local cp, frames = W[name][1], W[name][2]
  local i0 = math.max(0, math.floor(t0 * SR + 0.5))
  local i1 = math.min(frames, math.floor(t1 * SR + 0.5))
  local sum = 0
  for _, c in ipairs(cp) do if i1 > i0 then sum = sum + (c[i1] - c[i0]) / (3 * SR) end end
  return sum > 0 and -0.691 + 10 * math.log(sum, 10) or -math.huge
end
-- What mode 5 should be over range [t0, t1): max of 3 s windows inside a range of 3 s or more, padded
-- content for a shorter range.
local function ref_max3(name, t0, t1)
  if t1 - t0 < 3 then return ref_short(name, t0, t1) end
  local best = -math.huge
  for k = 0, math.floor((t1 - t0 - 3) / 0.05 + 1e-9) do
    local v = ref_window3(name, t0 + k * 0.05)
    if v > best then best = v end
  end
  return best
end
mark('reference computed')

-- ------------------------------------------------------------------ project: one track per signal

local function open_scratch()
  local path = tmpdir .. 'lufs_scratch.rpp'
  local f = assert(io.open(path, 'w'))
  f:write('<REAPER_PROJECT 0.1 "7.0" 0\n>\n')
  f:close()
  r.Main_openProject('noprompt:' .. path)
  return r.EnumProjects(-1)
end
local proj = open_scratch()
local takes, sources, items = {}, {}, {}
for i, name in ipairs(ORDER) do
  r.InsertTrackAtIndex(i - 1, false)
  local tr = r.GetTrack(proj, i - 1)
  r.GetSetMediaTrackInfo_String(tr, 'P_NAME', name, true)
  local item = r.AddMediaItemToTrack(tr)
  local take = r.AddTakeToMediaItem(item)
  local src = r.PCM_Source_CreateFromFile(signals[name].path)
  r.SetMediaItemTake_Source(take, src)
  r.SetMediaItemInfo_Value(item, 'D_LENGTH', signals[name].secs)
  takes[name], sources[name], items[name] = take, src, item
end
r.UpdateArrange()
mark('project built')

-- ------------------------------------------------------------------ A. CalculateNormalization

say(('REAPER %s, signals %d Hz stereo 32-bit float, %s'):format(r.GetAppVersion(), SR, os.date('%Y-%m-%d %H:%M')))
say('')
say('A. CalculateNormalization(PCM_source, mode, target, start, end)')
say('The return is a linear gain: gain = 10 ^ ((target - measured) / 20), so measured = target - 20*log10(gain).')
local MODES = { [0] = 'LUFS-I', [1] = 'RMS-I', [2] = 'peak', [3] = 'true peak', [4] = 'LUFS-M max', [5] = 'LUFS-S max' }
local TARGET = -23
local function raw(src, mode, s, e)
  local ok, v = pcall(r.CalculateNormalization, src, mode, TARGET, s, e)
  if not ok then return nil, ('error: %s'):format(tostring(v):gsub('^.*: ', '')) end
  if type(v) ~= 'number' then return nil, 'returned ' .. tostring(v) end
  return v
end
local function measured(src, mode, s, e)
  local g, why = raw(src, mode, s, e)
  if not g then return nil, why end
  return TARGET - dbg(g)
end
do
  local ok1 = pcall(r.CalculateNormalization, takes.sine_m18, 0, TARGET, 0, 0)
  say(('first argument: a take -> %s; a PCM_source (GetMediaItemTake_Source) -> %s'):
    format(ok1 and 'accepted' or 'error "PCM_source expected"', raw(sources.sine_m18, 0, 0, 0) and 'accepted' or 'error'))
  local g23, g13, g33 = raw(sources.sine_m18, 0, 0, 0), r.CalculateNormalization(sources.sine_m18, 0, -13, 0, 0),
    r.CalculateNormalization(sources.sine_m18, 0, -33, 0, 0)
  say(('target -23 / -13 / -33: gains %s / %s / %s -> measured %s / %s / %s LUFS (same reading)'):
    format(f2(g23), f2(g13), f2(g33), f2(-23 - dbg(g23)), f2(-13 - dbg(g13)), f2(-33 - dbg(g33))))
end

say('')
say('whole files against the reference: mode 5 is compared with the loudest 3 s BS.1770 window in the file;')
say('LUFS-I is shown for information (the reference here does not gate). Silence and sub-gate files return gain 1.0,')
say('so measured == target (-23.00): read that as "nothing measured", not as loudness.')
say('signal\tLUFS-S max\tref max 3 s\tdiff\tLUFS-I')
for _, name in ipairs(ORDER) do
  local secs = signals[name].secs
  local v, why = measured(sources[name], 5, 0, 0)
  local ref = ref_max3(name, 0, secs)
  local vi = measured(sources[name], 0, 0, 0)
  local ratio = v and ref > -math.huge and f2(v - ref) or '-'
  say(('%s\t%s\t%s\t%s\t%s'):format(name, v and f2(v) or why, f2(ref), ratio, vi and f2(vi) or '-'))
end

say('')
say('every mode on the steady -18 dBFS stereo 1 kHz sine and on silence')
say('mode\tsine -18 dBFS\tsilence')
for mode = 0, 5 do
  local v = measured(sources.sine_m18, mode, 0, 0)
  local s = measured(sources.silence, mode, 0, 0)
  say(('%s\t%s\t%s'):format(MODES[mode], f2(v), f2(s)))
end
say(('raw return on silence: mode 5 = %s, mode 0 = %s (gain 1.0 in every mode)'):format(
  tostring(raw(sources.silence, 5, 0, 0)), tostring(raw(sources.silence, 0, 0, 0))))
say('quiet_m80 is -80 dBFS peak = -80 LUFS, below the -70 LUFS absolute gate: LUFS-I reads -23.00 (gain 1.0), LUFS-S does not gate.')

say('')
say('3 s windows (mode 5, range [t, t+3)) every 0.5 s against the reference BS.1770 meter')
say('signal\twindow start\tREAPER LUFS-S\treference\tdifference')
for _, name in ipairs({ 'step', 'burst' }) do
  for t = 0, 7, 0.5 do
    local v, why = measured(sources[name], 5, t, t + 3)
    local ref = ref_window3(name, t)
    say(('%s\t%.1f\t%s\t%s\t%s'):format(name, t, v and f2(v) or why, f2(ref), v and f2(v - ref) or '-'))
  end
end

say('')
say('ranges shorter than 3 s (padded with silence to 3 s, reference = range content in a 3 s window) and ranges')
say('longer than 3 s (the loudest 3 s window inside the range); step: loud -8.0 LUFS at 4-7 s, quiet -28.0; burst:')
say('loud 4-5 s only; past the file end [-1,2) or [8,11) the missing samples are silence (-29.75 expected)')
say('signal\tstart\tend\tREAPER LUFS-S max\treference\tdifference')
for _, w in ipairs({ { 'step', 3, 6 }, { 'step', 4, 7 }, { 'step', 4, 5 }, { 'step', 4, 4.5 }, { 'step', 2, 8 }, { 'step', 8, 11 }, { 'step', -1, 2 },
  { 'burst', 3.5, 6.5 }, { 'burst', 4, 5 }, { 'burst', 4, 4.5 }, { 'burst', 0, 10 },
  { 'sine_m18', 0, 1 }, { 'sine_m18', 0, 2 }, { 'sine_m18', 2, 3 }, { 'sine_m18', 4, 5 }, { 'sine_m18', 4, 4.5 } }) do
  local v, why = measured(sources[w[1]], 5, w[2], w[3])
  local ref = ref_max3(w[1], w[2], w[3])
  say(('%s\t%.1f\t%.1f\t%s\t%s\t%s'):format(w[1], w[2], w[3], v and f2(v) or why, f2(ref),
    v and f2(v - ref) or '-'))
end

say('')
say('does CalculateNormalization see take volume or a fade? window [0,3) of step, quiet (-28.0 LUFS in the source)')
local plain = measured(sources.step, 5, 0, 3)
r.SetMediaItemTakeInfo_Value(takes.step, 'D_VOL', amp(-6))
r.UpdateArrange()
local withvol = measured(sources.step, 5, 0, 3)
local withvol_take = measured(r.GetMediaItemTake_Source(takes.step), 5, 0, 3)
r.SetMediaItemTakeInfo_Value(takes.step, 'D_VOL', 1)
r.SetMediaItemInfo_Value(items.step, 'D_FADEINLEN', 2)
r.UpdateArrange()
local withfade = measured(sources.step, 5, 0, 3)
r.SetMediaItemInfo_Value(items.step, 'D_FADEINLEN', 0)
r.UpdateArrange()
say(('take volume -6 dB: %s LUFS (source object %s), fade-in 2 s: %s LUFS; plain %s'):format(
  f2(withvol), f2(withvol_take), f2(withfade), f2(plain)))

say('')
say(('track meter Track_GetPeakInfo while stopped (0 = meter value, 1024 = LUFS-M, 1025 = LUFS-S): %s, %s, %s'):format(
  f2(r.Track_GetPeakInfo(r.GetTrack(proj, 8), 0)),
  f2(r.Track_GetPeakInfo(r.GetTrack(proj, 8), 1024)), f2(r.Track_GetPeakInfo(r.GetTrack(proj, 8), 1025))))

say('')
say('timing (mean of repeated calls, r.time_precise)')
local function timed(label, n, fn)
  local t0 = r.time_precise()
  local v
  for _ = 1, n do v = fn() end
  local dt = (r.time_precise() - t0) / n
  say(('%s\t%.2f ms per call'):format(label, dt * 1000))
  return dt
end
local d3 = timed('LUFS-S max, 3 s window on a 48 kHz float file', 100, function() return raw(sources.sine_m18, 5, 1, 4) end)
timed('LUFS-I, whole 10 s file', 20, function() return raw(sources.sine_m18, 0, 0, 0) end)
timed('LUFS-S max, same 3 s window again (cached?)', 100, function() return raw(sources.sine_m18, 5, 1, 4) end)
timed('true peak, 3 s window', 50, function() return raw(sources.sine_m18, 3, 1, 4) end)
say(('a 0.5 s hop is 2 windows per second of audio: %.0f x real time; 3 min of audio for one source = %.1f s in all'):
  format(1 / (2 * d3), 360 * d3))

-- ------------------------------------------------------------------ B. RENDER_STATS with a dry-run action

say('')
say('B. GetSetProjectInfo_String(proj, "RENDER_STATS", "<action>", false) follows the doc\'s note that valuestr can name an')
say('   action to run before returning statistics. Action numbers come from kbd_enumerateActions (they may differ by build):')
local actions = {}
do
  local i = 0
  while true do
    local cmd, name = r.kbd_enumerateActions(0, i)
    if cmd == 0 then break end
    if name:find('dry run render') then actions[#actions + 1] = { cmd, name } end
    i = i + 1
  end
  local function find(word)
    for _, a in ipairs(actions) do if a[2]:find(word, 1, true) then return a[1], a[2] end end
  end
  local dry_tracks, dry_tracks_name = find('selected tracks within time selection')
  local dry_items, dry_items_name = find('selected items, including')
  local dry_src, dry_src_name = find('selected items source media')
  say(('   selected tracks within time selection = action %s: %s'):format(tostring(dry_tracks), tostring(dry_tracks_name)))
  say(('   selected items including FX = action %s: %s'):format(tostring(dry_items), tostring(dry_items_name)))
  say(('   selected items source media = action %s: %s'):format(tostring(dry_src), tostring(dry_src_name)))
  -- stem: the step track with take -6 dB and track -6 dB, time selection 4-7 s (the loud part)
  local tr = r.GetTrack(proj, 8)
  r.SetMediaItemTakeInfo_Value(takes.step, 'D_VOL', amp(-6))
  r.SetMediaTrackInfo_Value(tr, 'D_VOL', amp(-6))
  r.GetSet_LoopTimeRange2(proj, true, false, 4, 7, false)
  r.SetOnlyTrackSelected(tr)
  r.SetMediaItemSelected(items.step, true)
  r.UpdateArrange()
  say('expected: the loud 3 s of step is -8.0 LUFS as source media; through the -6 dB take and -6 dB track fader -20.0 LUFS')
  local function dry(label, cmd, n)
    if not cmd then return end
    local t0 = r.time_precise()
    local ok, a, b = pcall(r.GetSetProjectInfo_String, proj, 'RENDER_STATS', tostring(cmd), false)
    local dt = r.time_precise() - t0
    say(('%s (action %d, %s)'):format(label, cmd, ok and ('returns in %.2f s'):format(dt) or ('error ' .. tostring(a))))
    say('  stats: ' .. tostring(ok and b or a))
  end
  dry('selected tracks within time selection [4,7)', dry_tracks)
  dry('selected items including FX (whole item, 0-10 s)', dry_items)
  dry('selected items source media (whole item)', dry_src)
  say('A direct Main_OnCommand on these actions leaves the dry-run results window open, and read after it,')
  say('GetSetProjectInfo_String("RENDER_STATS") does not return until that window is closed. Not run here.')
  r.GetSet_LoopTimeRange2(proj, true, false, 0, 0, false)
  r.SetMediaItemSelected(items.step, false)
  r.SetMediaItemTakeInfo_Value(takes.step, 'D_VOL', 1)
  r.SetMediaTrackInfo_Value(tr, 'D_VOL', 1)
  r.UpdateArrange()
end

if MIX_LUFS_RENDER or os.getenv('LUFS_SPIKE_RENDER') == '1' then
  say('')
  say('B2. a real render to a file through the same valuestr path (env LUFS_SPIKE_RENDER=1; REAPER leaves its render')
  say('    window open and ignores stems-only here): 10 tracks, only step selected, take -6 dB and track -6 dB,')
  say('    RENDER_SETTINGS=2 (stems only), time selection 4-7 s. A selected-track stem would be the -20.0 dBFS step.')
  local tr = r.GetTrack(proj, 8)
  r.SetMediaItemTakeInfo_Value(takes.step, 'D_VOL', amp(-6))
  r.SetMediaTrackInfo_Value(tr, 'D_VOL', amp(-6))
  r.SetOnlyTrackSelected(tr)
  r.UpdateArrange()
  local dir = tmpdir .. 'lufs_render/'
  r.RecursiveCreateDirectory(dir, 0)
  local function seti(k, v) return r.GetSetProjectInfo(proj, k, v, true) end
  seti('RENDER_SETTINGS', 2) -- stems only
  seti('RENDER_BOUNDSFLAG', 2) -- time selection
  r.GetSetProjectInfo_String(proj, 'RENDER_FILE', dir, true)
  r.GetSetProjectInfo_String(proj, 'RENDER_PATTERN', 'stem', true)
  r.GetSetProjectInfo_String(proj, 'RENDER_FORMAT', 'evaw', true)
  seti('RENDER_NORMALIZE', 0)
  seti('RENDER_CHANNELS', 2)
  seti('RENDER_SRATE', 48000)
  seti('RENDER_ADDTOPROJ', 0)
  seti('RENDER_DITHER', 16)
  seti('RENDER_TAILFLAG', 0)
  -- needs the time selection 4-7 s again
  r.GetSet_LoopTimeRange2(proj, true, false, 4, 7, false)
  local before = r.GetSetProjectInfo(proj, 'RENDER_SETTINGS', 0, false)
  local t0 = r.time_precise()
  local ok, a, b = pcall(r.GetSetProjectInfo_String, proj, 'RENDER_STATS', '42230', false)
  local after = r.GetSetProjectInfo(proj, 'RENDER_SETTINGS', 0, false)
  say(('42230 render project to file: %s in %.2f s; RENDER_SETTINGS before %s, after %s'):format(
    ok and ('returns'):format() or ('error ' .. tostring(a)), r.time_precise() - t0, f2(before), f2(after)))
  say('  stats: ' .. tostring(ok and b or a))
  local f = io.open(dir .. 'stem.wav', 'rb')
  if f then
    local head = f:read(44); f:close()
    local rf = r.PCM_Source_CreateFromFile(dir .. 'stem.wav')
    local function m(mode, s, e) local g = r.CalculateNormalization(rf, mode, -23, s, e); return -23 - dbg(g) end
    say(('  stem.wav written, %s, %s ch, %s Hz, %s s'):format(head:sub(1, 4) == 'RIFF' and 'RIFF/WAVE' or 'odd header',
      r.GetMediaSourceNumChannels(rf), r.GetMediaSourceSampleRate(rf), r.GetMediaSourceLength(rf)))
    say(('  CalculateNormalization on the written file: LUFS-S max [0,3) %s, LUFS-I %s'):format(
      f2(m(5, 0, 3)), f2(m(0, 0, 0))))
    say('  Not -20.0 dBFS: the valuestr render wrote all 10 tracks mixed (the master mix), even though RENDER_SETTINGS')
    say('  was 2 (stems only) and one track was selected, and it reset RENDER_SETTINGS to 0. Use the dry-run actions')
    say('  in B for one post-fader stem; B2 only records that valuestr cannot render a selected stem to a file.')
  else
    say('  no stem.wav was written')
  end
  r.GetSet_LoopTimeRange2(proj, true, false, 0, 0, false)
  r.SetMediaItemTakeInfo_Value(takes.step, 'D_VOL', 1)
  r.SetMediaTrackInfo_Value(tr, 'D_VOL', 1)
  say('NOTE: REAPER keeps its render window open after 42230; close it to let REAPER quit.')
  out:close()
  if MIX_LUFS_RENDER then
    assert(io.open(tmpdir .. 'lufs-render-done', 'w')):close()
  end
  return
end

-- ------------------------------------------------------------------ C, continued: the accessor route

say('')
say('C. GetAudioAccessorSamples from Lua: what does the binding do?')
do
  local acc = r.CreateTakeAudioAccessor(takes.sine_m18)
  local buf = {}
  for i = 1, 480 * 2 do buf[i] = 0 end
  local nret = select('#', r.GetAudioAccessorSamples(acc, SR, 2, 0, 480, buf))
  local nonzero = 0
  for i = 1, #buf do if buf[i] ~= 0 then nonzero = nonzero + 1 end end
  say(('take accessor, (accessor, rate, channels, start, frames, table): %d values returned, %d of %d buffer entries changed'):
    format(nret, nonzero, #buf))
  local str = string.rep('\0', 480 * 2 * 8)
  nret = select('#', r.GetAudioAccessorSamples(acc, SR, 2, 0, 480, str))
  say(('take accessor, same with a string buffer: %d values returned'):format(nret))
  nret = select('#', r.GetAudioAccessorSamples(acc, 0, 480, SR, 2, buf))
  say(('take accessor, argument order (accessor, start, frames, rate, channels, table): %d values returned'):format(nret))
  local tr = r.GetTrack(proj, 0)
  local tacc = r.CreateTrackAudioAccessor(tr)
  nret = select('#', r.GetAudioAccessorSamples(tacc, SR, 2, 0, 480, buf))
  say(('track accessor, same call: %d values returned'):format(nret))
  r.DestroyAudioAccessor(tacc)
  r.DestroyAudioAccessor(acc)
end

-- ------------------------------------------------------------------ finish

mark('done')
out:close()
if os.getenv('MIX_TEST_QUIT') == '1' then
  r.Main_SaveProject(proj, false) -- a saved tab closes without a prompt
  if r.IsProjectDirty(proj) == 0 then r.Main_OnCommand(40004, 0) end -- File: Quit REAPER
end
