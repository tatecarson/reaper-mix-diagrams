-- Run in REAPER (Actions > Load ReaScript, or pass this file to REAPER on the command line).
-- Writes tests/results.txt. If the environment variable MIX_TEST_QUIT=1 is set, REAPER quits afterward.
local testdir = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local bundle = testdir .. '../'
local setup = dofile(bundle .. 'setup_check.lua')
local attrs = dofile(bundle .. 'attrs.lua')
local model = dofile(bundle .. 'model.lua')
local real = reaper
local result = {}

local function test(name, fn)
  local ok, err = pcall(fn)
  result[#result + 1] = (ok and 'PASS ' or 'FAIL ') .. name .. (ok and '' or ': ' .. tostring(err))
end

-- A fake reaper table: real functions unless overridden; nil for names listed in `hide`.
local function fake(overrides, hide)
  hide = hide or {}
  return setmetatable(overrides or {}, {
    __index = function(_, k)
      for _, pattern in ipairs(hide) do if k:match(pattern) then return nil end end
      return real[k]
    end,
  })
end

test('parse_version handles REAPER and ReaImGui strings', function()
  local v = setup.parse_version('7.82/macOS-arm64')
  assert(v[1] == 7 and v[2] == 82 and #v == 2)
  v = setup.parse_version('0.10.0.2')
  assert(#v == 4 and v[2] == 10)
  assert(setup.parse_version(nil) == nil and setup.parse_version('dev') == nil)
end)

test('at_least compares numerically, not as text', function()
  assert(setup.at_least('0.10.0.2', '0.10'))
  assert(not setup.at_least('0.9.3.3', '0.10'))
  assert(setup.at_least('7.0', '7.0') and setup.at_least('7.82/macOS-arm64', '7.0'))
  assert(not setup.at_least('6.83/win64', '7.0'))
end)

test('check passes on this REAPER', function()
  local s = setup.check(real)
  assert(s.ok, 'problem: ' .. tostring(s.problem))
end)

test('check reports missing ReaImGui', function()
  local s = setup.check(fake({}, { '^ImGui_' }))
  assert(not s.ok and s.problem == 'imgui_missing' and s.imgui_version == nil)
  local msg = setup.message(s)
  assert(msg:find('ReaPack') and msg:find('Browse packages') and msg:find('not installed'))
end)

test('check reports old ReaImGui', function()
  local s = setup.check(fake({ ImGui_GetVersion = function() return '1.91', 19100, '0.9.3.3' end }))
  assert(s.problem == 'imgui_old' and setup.message(s):find('0.10 or newer'))
end)

test('check reports old REAPER first', function()
  local s = setup.check(fake({ GetAppVersion = function() return '6.83/win64' end }))
  assert(s.problem == 'reaper_old' and setup.message(s):find('reaper.fm'))
end)

test('entry script parses', function() assert(loadfile(bundle .. 'MUS109_Mix_Diagrams.lua')) end)

test('without ReaImGui the entry script shows install steps and opens no window', function()
  local shown, report
  _G.reaper = fake({ MB = function(msg) shown = msg; return 1 end,
                     defer = function() error('defer should not run') end }, { '^ImGui_' })
  MIX_DIAGRAMS_SMOKE = { frames = 1, done = function(rep) report = rep end }
  local ok, err = pcall(dofile, bundle .. 'MUS109_Mix_Diagrams.lua')
  _G.reaper, MIX_DIAGRAMS_SMOKE = real, nil
  assert(ok, err)
  assert(shown and shown:find('ReaImGui extension') and report.shown == 'install_message')
end)

-- ---------------------------------------------------------------- attrs (pure)

test('attrs coerce clamps, rounds ints and reads dynamics', function()
  assert(attrs.coerce('pan_l', -80) == -45 and attrs.coerce('pan_r', '12.5') == 12.5)
  assert(attrs.coerce('distance', 2.6) == 3 and attrs.coerce('density', 9) == 5)
  assert(attrs.coerce('freq_lo', 5) == 20 and attrs.coerce('freq_hi', 1e6) == 20000)
  assert(attrs.coerce('dynamic', ' MF ') == 'mf' and attrs.coerce('dynamic', 'loud') == nil)
  assert(attrs.coerce('pan_l', 'left') == nil and attrs.coerce('pan_l', 0 / 0) == nil)
  assert(attrs.coerce('nope', 1) == nil)
end)

test('attrs encode/decode round-trips', function()
  for name, v in pairs({ pan_l = -12.5, pan_r = 8, distance = 1, freq_lo = 187.25,
                         freq_hi = 4200, density = 4, dynamic = 'ff' }) do
    assert(attrs.decode(name, attrs.encode(name, v)) == v, name)
  end
  assert(attrs.encode('distance', 3) == '3' and attrs.decode('pan_l', '') == nil)
end)

test('attrs normalize fills defaults, flags unset, orders ranges', function()
  local v, unset = attrs.normalize({ freq_lo = 5000, freq_hi = 100, pan_l = 20, pan_r = -20 })
  assert(v.freq_lo == 100 and v.freq_hi == 5000 and v.pan_l == -20 and v.pan_r == 20)
  assert(v.distance == 3 and v.density == 3 and v.dynamic == 'mf')
  assert(unset.distance and unset.density and unset.dynamic and not unset.freq_lo and not unset.pan_l)
end)

-- ---------------------------------------------------------------- model (scratch project tab)

local tmpdir = testdir .. 'tmp/'
real.RecursiveCreateDirectory(tmpdir, 0)

-- Runs fn(proj) in a new project tab, then saves it to tests/tmp (so closing it never
-- prompts) and closes the tab. The project that was open before is left untouched.
local function in_scratch_project(name, fn)
  test(name, function()
    local before = real.EnumProjects(-1)
    real.Main_OnCommand(40859, 0) -- New project tab
    local proj = real.EnumProjects(-1)
    assert(proj ~= before, 'could not open a scratch project tab')
    local ok, err = pcall(fn, proj)
    real.Main_SaveProjectEx(proj, tmpdir .. 'model-test.rpp', 0)
    real.Main_OnCommand(40860, 0) -- Close current project tab
    real.SelectProjectInstance(before)
    if not ok then error(err, 0) end
  end)
end

local function depth_sum(proj)
  local s = 0
  for i = 0, real.CountTracks(proj) - 1 do
    s = s + real.GetMediaTrackInfo_Value(real.GetTrack(proj, i), 'I_FOLDERDEPTH')
  end
  return s
end

in_scratch_project('model builds ANALYSIS folder with tiers and keeps other tracks out', function(proj)
  local r = real
  assert(#model.read(r, proj).sources == 0)
  local before = r.CountTracks(proj)
  local root1 = model.ensure_root(r, proj)
  assert(model.ensure_root(r, proj) == root1 and r.CountTracks(proj) == before + 1, 'root not idempotent')
  model.add_source(r, proj, 'Vocals', { color = '#cc3333' })
  model.add_source(r, proj, 'Kick', { tier = 'Drums', color = '#e0a040' })
  model.add_source(r, proj, 'Snare', { tier = 'Drums' })
  model.add_source(r, proj, 'Bass')
  model.add_source(r, proj, 'Hi-hat', { tier = 'Drums' })
  r.InsertTrackAtIndex(r.CountTracks(proj), true) -- a student's own track after the folder
  r.GetSetMediaTrackInfo_String(r.GetTrack(proj, r.CountTracks(proj) - 1), 'P_NAME', 'Reference mix', true)
  assert(depth_sum(proj) == 0, 'folder depths do not balance: ' .. depth_sum(proj))
  local p = model.read(r, proj)
  local got = {}
  for _, s in ipairs(p.sources) do got[#got + 1] = s.name .. '/' .. (s.tier or '-') end
  assert(table.concat(got, ',') == 'Vocals/-,Kick/Drums,Snare/Drums,Hi-hat/Drums,Bass/-', table.concat(got, ','))
  assert(#p.tiers == 1 and p.tiers[1] == 'Drums')
  assert(p.sources[1].color == '#cc3333' and p.sources[2].color == '#e0a040' and p.sources[3].color == nil)
end)

in_scratch_project('model round-trips state attributes on items', function(proj)
  local r = real
  local vocals = model.add_source(r, proj, 'Vocals')
  local full = { pan_l = -12.5, pan_r = 8, distance = 1, freq_lo = 180, freq_hi = 4200, density = 4, dynamic = 'f' }
  model.add_state(r, vocals, 10, 14.5, full)
  model.add_state(r, vocals, 2, 6, { freq_lo = 60 })
  local states = model.read(r, proj).sources[1].states
  assert(#states == 2 and states[1].start == 2 and states[2].start == 10, 'states not sorted by start')
  assert(math.abs(states[2].finish - 14.5) < 1e-9)
  for k, v in pairs(full) do assert(states[2].attrs[k] == v, k .. ' = ' .. tostring(states[2].attrs[k])) end
  assert(next(states[2].unset) == nil, 'full state should have no unset attrs')
  local partial = states[1]
  assert(partial.attrs.freq_lo == 60 and partial.attrs.freq_hi == 1300 and partial.attrs.dynamic == 'mf')
  assert(not partial.unset.freq_lo and partial.unset.freq_hi and partial.unset.pan_l)
  model.write_attrs(r, partial.item, { freq_lo = false, dynamic = 'pp' })
  local again = model.read_state(r, partial.item)
  assert(again.unset.freq_lo and again.attrs.freq_lo == 200 and again.attrs.dynamic == 'pp')
end)

in_scratch_project('model reads sections, measures and settings', function(proj)
  local r = real
  model.add_section(r, proj, 'Verse 1', 10, 20, '#3366cc')
  model.add_section(r, proj, 'Intro', 0, 10)
  r.AddProjectMarker2(proj, false, 5, 0, 'a marker, not a section', -1, 0)
  local s = model.read(r, proj).sections
  assert(#s == 2 and s[1].name == 'Intro' and s[2].name == 'Verse 1')
  assert(s[2].start == 10 and s[2].finish == 20 and s[2].color == '#3366cc' and s[1].color == nil)
  local t = r.TimeMap2_beatsToTime(proj, 0, 3) -- start of the 4th measure
  local measure, beat = model.measure_at(r, proj, t)
  assert(measure == 4 and math.abs(beat - 1) < 1e-6, ('measure %s beat %s'):format(measure, beat))
  assert(model.read(r, proj).timebase == 'time')
  model.set_setting(r, proj, 'timebase', 'measures')
  assert(model.read(r, proj).timebase == 'measures')
end)

local function finish()
  local f = assert(io.open(testdir .. 'results.txt', 'w'))
  f:write(('REAPER %s, ReaImGui %s, %s\n'):format(real.GetAppVersion(),
    setup.reaimgui_version(real) or 'none', os.date('%Y-%m-%d %H:%M')))
  f:write(table.concat(result, '\n'), '\n')
  f:close()
  real.ShowConsoleMsg(table.concat(result, '\n') .. '\n')
  if os.getenv('MIX_TEST_QUIT') == '1' then real.Main_OnCommand(40004, 0) end -- File: Quit REAPER
end

-- Window smoke test runs across deferred frames, so results are written when it ends.
MIX_DIAGRAMS_SMOKE = { frames = 20, done = function(rep)
  MIX_DIAGRAMS_SMOKE = nil
  local ok = rep.shown == 'window' and rep.drawn > 0
  result[#result + 1] = (ok and 'PASS ' or 'FAIL ') .. 'with ReaImGui the window opens and draws'
    .. (ok and (' (' .. rep.drawn .. ' frames)') or (': ' .. tostring(rep.shown)))
  result[#result + 1] = (rep.dockable and 'PASS ' or 'FAIL ') .. 'window docking is enabled'
  finish()
end }
local ok, err = pcall(dofile, bundle .. 'MUS109_Mix_Diagrams.lua')
if not ok then
  MIX_DIAGRAMS_SMOKE = nil
  result[#result + 1] = 'FAIL with ReaImGui the window opens and draws: ' .. tostring(err)
  finish()
end
