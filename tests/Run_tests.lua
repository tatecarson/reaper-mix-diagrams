-- Run in REAPER (Actions > Load ReaScript, or pass this file to REAPER on the command line).
-- Writes tests/results.txt. If the environment variable MIX_TEST_QUIT=1 is set, REAPER quits afterward.
local testdir = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local bundle = testdir .. '../'
local setup = dofile(bundle .. 'setup_check.lua')
local attrs = dofile(bundle .. 'attrs.lua')
local model = dofile(bundle .. 'model.lua')
local shapes = dofile(bundle .. 'shapes.lua')
local svg = dofile(bundle .. 'svg.lua')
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

local tmpdir = testdir .. 'tmp/'
real.RecursiveCreateDirectory(tmpdir, 0)

-- ---------------------------------------------------------------- shapes + svg (pure)

test('svg renders a known shape list exactly', function()
  local got = svg.render({ width = 200, height = 100, title = 'T & <test>', background = '#ffffff', shapes = {
    { kind = 'rect', x = 10, y = 10, w = 50.5, h = 20, fill = '#cc3333', fill_opacity = 0.4,
      stroke = '#000000', id = 'source:Vocals' },
    { kind = 'line', x1 = 0, y1 = 50, x2 = 200, y2 = 50, dash = { 4, 3 } },
    { kind = 'text', x = 100, y = 90, text = 'Verse 1', size = 10, anchor = 'middle' },
  } })
  local want = table.concat({
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" viewBox="0 0 200 100" font-family="Helvetica, Arial, sans-serif">',
    '<title>T &amp; &lt;test&gt;</title>',
    '<rect x="0" y="0" width="200" height="100" fill="#ffffff"/>',
    '<rect id="source:Vocals" x="10" y="10" width="50.5" height="20" fill="#cc3333" fill-opacity="0.4" stroke="#000000"/>',
    '<line x1="0" y1="50" x2="200" y2="50" fill="none" stroke="#000000" stroke-dasharray="4 3"/>',
    '<text x="100" y="90" font-size="10" fill="#000000" text-anchor="middle">Verse 1</text>',
    '</svg>', '' }, '\n')
  assert(got == want, '\n--- got:\n' .. got .. '--- want:\n' .. want)
end)

test('svg formats numbers compactly', function()
  assert(svg.num(12) == '12' and svg.num(-0.001) == '0' and svg.num(1 / 3) == '0.33' and svg.num(2.50) == '2.5')
end)

test('svg escapes text and attribute values', function()
  local out = svg.render({ width = 10, height = 10, shapes = {
    { kind = 'text', x = 0, y = 0, text = 'Vocals "DT" & <BG>', id = 'a"b' } } })
  assert(out:find('>Vocals &quot;DT&quot; &amp; &lt;BG&gt;</text>', 1, true), out)
  assert(out:find('id="a&quot;b"', 1, true), out)
end)

test('svg centers multi-line text blocks', function()
  local out = svg.render({ width = 100, height = 100, shapes = {
    { kind = 'text', x = 50, y = 50, text = 'Open\nHigh hat', size = 10, anchor = 'middle', baseline = 'middle' } } })
  -- baseline shift +3.5, minus half of one extra 12px line
  assert(out:find('<text x="50" y="47.5" font-size="10" fill="#000000" text-anchor="middle">'
    .. '<tspan x="50">Open</tspan><tspan x="50" dy="12">High hat</tspan></text>', 1, true), out)
end)

test('svg patterns get one def each and sit over a plain fill', function()
  local out = svg.render({ width = 100, height = 100, shapes = {
    { kind = 'rect', x = 0, y = 0, w = 10, h = 10, fill = '#f4cccc', stroke = '#b85450', pattern = 'dots' },
    { kind = 'rect', x = 20, y = 0, w = 10, h = 10, fill = '#ffffff', stroke = '#B85450', pattern = 'dots' },
    { kind = 'polygon', points = { 0, 0, 10, 0, 5, 8 }, fill = '#dae8fc', pattern = 'hatch' },
  } })
  local _, defs = out:gsub('<pattern ', '')
  assert(defs == 2, 'expected 2 pattern defs, got ' .. defs)
  assert(out:find('<rect x="0" y="0" width="10" height="10" fill="#f4cccc" stroke="#b85450"/>'
    .. '<rect x="0" y="0" width="10" height="10" fill="url(#pat-dots-b85450)" stroke="none"/>', 1, true), out)
  assert(out:find('fill="url(#pat-hatch-000000)"', 1, true), out) -- no stroke: black, not invisible
end)

test('svg draws a text halo underneath without duplicating the id', function()
  local out = svg.render({ width = 50, height = 20, shapes = {
    { kind = 'text', x = 5, y = 15, text = 'Vocals', halo = '#ffffff', id = 'label:Vocals' } } })
  assert(out:find('<text stroke="#ffffff" stroke-width="3" stroke-linejoin="round" x="5" y="15" font-size="12" fill="#ffffff">Vocals</text>'
    .. '<text id="label:Vocals" x="5" y="15" font-size="12" fill="#000000">Vocals</text>', 1, true), out)
  local _, ids = out:gsub('id="label:Vocals"', '')
  assert(ids == 1)
end)

test('svg never fills polylines', function()
  local out = svg.render({ width = 10, height = 10, shapes = {
    { kind = 'polyline', points = { 0, 0, 5, 5, 10, 0 }, fill = '#ff0000', stroke_width = 2 } } })
  assert(out:find('<polyline points="0,0 5,5 10,0" fill="none" stroke="#000000" stroke-width="2"/>', 1, true), out)
end)

test('shapes.validate names the first bad shape', function()
  local function bad(list) return select(2, shapes.validate({ width = 10, height = 10, shapes = list })) end
  local ok_shape = { kind = 'line', x1 = 0, y1 = 0, x2 = 1, y2 = 1 }
  assert(bad({ ok_shape, { kind = 'blob' } }):find('shape 2 %(blob%)'))
  assert(bad({ { kind = 'rect', x = 0, y = 0 / 0, w = 1, h = 1 } }):find('y must be a number'))
  assert(bad({ { kind = 'rect', x = 0, y = 0, w = 1, h = 1, fill = 'red' } }):find('bad fill color'))
  assert(bad({ { kind = 'polygon', points = { 0, 0, 1 } } }):find('x,y pairs'))
  assert(bad({ { kind = 'text', x = 0, y = 0 } }):find('text must be a string'))
  assert(not shapes.validate({ width = 0, height = 10, shapes = {} }))
  local ok, err = pcall(svg.render, { width = 10, height = 10, shapes = { { kind = 'blob' } } })
  assert(not ok and tostring(err):find('svg.render: shape 1'))
end)

-- A small frequency-spectrum figure in the style of the Waxahatchee example, written to
-- tests/tmp/sample.svg for checking by eye (xmllint, a browser, or Word).
test('shapes.text_width estimates are ordered and scale with size', function()
  assert(shapes.text_width('iiii', 12) < shapes.text_width('aaaa', 12))
  assert(shapes.text_width('aaaa', 12) < shapes.text_width('MMMM', 12))
  assert(math.abs(shapes.text_width('Keys', 24) - 2 * shapes.text_width('Keys', 12)) < 1e-9)
  assert(shapes.block_width('Mid\n200 Hz-1.3 kHz', 11) == shapes.text_width('200 Hz-1.3 kHz', 11))
  assert(shapes.text_width('Bass', 12, 'bold') > shapes.text_width('Bass', 12))
end)

test('svg writes a sample frequency spectrum figure', function()
  local s, labels = {}, {}
  local function add(t) s[#s + 1] = t end
  local bands = { { 'High', '1.3-20 kHz', 120 }, { 'Mid', '200 Hz-1.3 kHz', 245 }, { 'Low', '20-200 Hz', 360 } }
  local gutter = 0
  for _, b in ipairs(bands) do gutter = math.max(gutter, shapes.block_width(b[1] .. '\n' .. b[2], 11)) end
  local axis = math.ceil(gutter) + 24
  local right = axis + 480
  add({ kind = 'text', x = (axis + right) / 2, y = 24, text = 'Frequency Spectrum: Verse 2 (1:02-1:31)',
        size = 16, anchor = 'middle', weight = 'bold' })
  add({ kind = 'line', x1 = axis, y1 = 50, x2 = axis, y2 = 420 })
  add({ kind = 'line', x1 = axis, y1 = 420, x2 = right, y2 = 420 })
  for _, b in ipairs(bands) do
    add({ kind = 'text', x = axis - 10, y = b[3], text = b[1] .. '\n' .. b[2], size = 11, anchor = 'end', baseline = 'middle' })
  end
  for _, y in ipairs({ 180, 310 }) do add({ kind = 'line', x1 = axis - 8, y1 = y, x2 = right, y2 = y, stroke = '#999999', dash = { 2, 4 } }) end
  -- Boxes first, labels last, so overlapping boxes never cover a name.
  local function box(name, y, h, fill, stroke, extra)
    local r = { kind = 'rect', x = axis + 30, y = y, w = 420, h = h, fill = fill, stroke = stroke, id = 'source:' .. name }
    for k, v in pairs(extra or {}) do r[k] = v end
    add(r)
    labels[#labels + 1] = { kind = 'text', x = axis + 240, y = y + h / 2, text = name, size = 12, anchor = 'middle', baseline = 'middle' }
  end
  box('String Synth', 70, 100, '#fff2cc', '#d6b656')
  box('Vocals', 150, 140, '#f8cecc', '#b85450', { fill_opacity = 0.6, pattern = 'dots' })
  box('Keys', 200, 60, '#fff2cc', '#d6b656')
  box('Guitar 1', 262, 22, '#dae8fc', '#6c8ebf')
  box('Guitar 2', 286, 22, '#dae8fc', '#6c8ebf')
  box('Bass', 340, 50, '#e1d5e7', '#9673a6')
  labels[2].y, labels[2].halo = 160, '#ffffff' -- Vocals: the visible band above Keys, over dots
  for _, t in ipairs(labels) do add(t) end
  local f = assert(io.open(tmpdir .. 'sample.svg', 'w'))
  f:write(svg.render({ width = right + 20, height = 440, title = 'Frequency Spectrum', background = '#ffffff', shapes = s }))
  f:close()
end)

-- ---------------------------------------------------------------- model (scratch project tab)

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
