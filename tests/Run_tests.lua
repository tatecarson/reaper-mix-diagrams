-- Run in REAPER (Actions > Load ReaScript, or pass this file to REAPER on the command line).
-- Writes tests/results.txt. If the environment variable MIX_TEST_QUIT=1 is set, REAPER quits afterward.

-- When REAPER is started with this file on the command line, it runs the script before
-- it finishes starting up, then replaces the current project tab with the startup
-- project. Wait a few frames so the tests' own project tabs aren't swapped out mid-run.
if not MIX_TESTS_READY then
  local path, ticks = debug.getinfo(1, 'S').source:sub(2), 0
  local function wait()
    ticks = ticks + 1
    if ticks < 10 then return reaper.defer(wait) end
    MIX_TESTS_READY = true
    local ok, err = pcall(dofile, path)
    MIX_TESTS_READY = nil
    if not ok then reaper.ShowConsoleMsg('Test runner failed: ' .. tostring(err) .. '\n') end
  end
  reaper.defer(wait)
  return
end

local testdir = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local bundle = testdir .. '../'
local setup = dofile(bundle .. 'setup_check.lua')
local attrs = dofile(bundle .. 'attrs.lua')
local model = dofile(bundle .. 'model.lua')
local shapes = dofile(bundle .. 'shapes.lua')
local svg = dofile(bundle .. 'svg.lua')
local palette = dofile(bundle .. 'palette.lua')
local timeline = dofile(bundle .. 'timeline.lua')
local layout_form = dofile(bundle .. 'layout_form.lua')
local actions = dofile(bundle .. 'actions.lua')
local geom = dofile(bundle .. 'editor_geom.lua')
local layout_freq = dofile(bundle .. 'layout_freq_snapshot.lua')
local export = dofile(bundle .. 'export.lua')
local drawio = dofile(bundle .. 'drawio.lua')
local report = dofile(bundle .. 'report.lua')
local layout_freq_time = dofile(bundle .. 'layout_freq_time.lua')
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

-- ---------------------------------------------------------------- Check Setup action

local check_dir = testdir .. 'tmp/check/'
real.RecursiveCreateDirectory(check_dir, 0)

local function read_file(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local text = f:read('a')
  f:close()
  return text
end

local function put_file(path, text)
  local f = assert(io.open(path, 'wb'))
  f:write(text)
  f:close()
end

-- Run the action against a fake reaper table that records the message box and console
-- instead of showing them. opts: overrides, hide, dir, tmp, project (path of the saved project).
local function run_check(opts)
  opts = opts or {}
  local shown = { boxes = 0, console = '' }
  local over = {
    MB = function(text) shown.boxes, shown.box = shown.boxes + 1, text return 1 end,
    ShowConsoleMsg = function(text) shown.console = shown.console .. text end,
    ClearConsole = function() end,
    EnumProjects = function() return 'proj', opts.project or '' end,
  }
  for k, v in pairs(opts.overrides or {}) do over[k] = v end
  MIX_CHECK_SETUP = { reaper = fake(over, opts.hide), dir = opts.dir or bundle, tmp = opts.tmp or check_dir }
  local ok, report = pcall(dofile, bundle .. 'MUS109_Check_Setup.lua')
  MIX_CHECK_SETUP = nil
  if not ok then error(report, 0) end
  assert(shown.boxes == 1 and shown.box == report.box and shown.console == report.text .. '\n')
  local by = {}
  for _, c in ipairs(report.checks) do by[c.name] = c end
  return report, by
end

local HELPER = 'ReaImGui helper file (imgui.lua)'

test('check setup passes on this REAPER and reports versions to paste', function()
  local report = run_check()
  assert(report.ok and report.failures == 0, report.text)
  assert(report.text:find(real.GetAppVersion(), 1, true) and report.text:find(real.GetOS(), 1, true))
  assert(report.text:find(setup.reaimgui_version(real), 1, true) and report.text:find('RESULT: PASS', 1, true))
  assert(not io.open(check_dir .. 'MUS109_write_test.tmp'), 'write test left its file behind')
end)

test('check setup tells a student without ReaImGui what to do', function()
  local report, by = run_check({ hide = { '^ImGui_', '^ReaPack_' } })
  assert(not report.ok and report.failures == 1, report.text)
  assert(by.ReaImGui.status == 'FAIL' and by.ReaImGui.help == 'Step 1: install ReaPack')
  assert(by[HELPER].status == 'SKIP' and report.box:find('ReaImGui: not installed', 1, true))
  assert(report.box:find('docs/INSTALL.md', 1, true) and report.box:find('Tate', 1, true))
  local _, with_reapack = run_check({ hide = { '^ImGui_' }, overrides = { ReaPack_BrowsePackages = function() end } })
  assert(with_reapack.ReaImGui.help == 'Step 2: install ReaImGui with ReaPack')
end)

test('check setup reports old installs, each on its own line', function()
  local report, by = run_check({ overrides = {
    GetAppVersion = function() return '6.83/win64' end,
    GetOS = function() return 'Win64' end,
    ImGui_GetVersion = function() return '1.91', 19100, '0.9.3.3' end,
  } })
  assert(report.failures == 2, report.text)
  assert(by['REAPER version'].status == 'FAIL' and by['REAPER version'].fix:find('reaper.fm'))
  assert(by.ReaImGui.status == 'FAIL' and by.ReaImGui.detail:find('0.9.3.3', 1, true))
  assert(report.text:find('Computer: Windows', 1, true) and report.box:find('choose Select All, then press Ctrl+C', 1, true))
end)

test('check setup catches a missing or broken imgui.lua', function()
  local function with_builtin(folder)
    local _, by = run_check({ overrides = { ImGui_GetBuiltinPath = function() return folder end } })
    return by[HELPER]
  end
  local c = with_builtin(check_dir .. 'nowhere')
  assert(c.status == 'FAIL' and c.detail:find('not found', 1, true) and c.fix)
  put_file(check_dir .. 'imgui.lua', 'return function( -- cut off')
  c = with_builtin(check_dir)
  assert(c.status == 'FAIL' and c.detail:find('does not load', 1, true), c.detail)
  os.remove(check_dir .. 'imgui.lua')
end)

test('check setup names missing and damaged tool files', function()
  local partial = check_dir .. 'partial/'
  real.RecursiveCreateDirectory(partial, 0)
  local names = { 'MUS109_Mix_Diagrams.lua', 'setup_check.lua', 'ui.lua' }
  for _, name in ipairs(names) do put_file(partial .. name, read_file(bundle .. name)) end
  put_file(partial .. 'model.lua', '')
  local report, by = run_check({ dir = partial })
  local c = by['Mix Diagrams files']
  assert(c.status == 'FAIL' and c.detail:find('actions.lua', 1, true), report.text)
  assert(c.detail:find('damaged: model.lua', 1, true), c.detail)

  os.remove(partial .. 'setup_check.lua')
  report, by = run_check({ dir = partial })
  assert(by['Version checks'].status == 'FAIL' and by['Mix Diagrams files'].detail:find('setup_check.lua', 1, true))
  for _, name in ipairs({ 'MUS109_Mix_Diagrams.lua', 'ui.lua', 'model.lua' }) do os.remove(partial .. name) end
end)

test('check setup suggests ReaPack Reinstall when ReaPack installed the script', function()
  local empty = check_dir .. 'missing/'
  real.RecursiveCreateDirectory(empty, 0)
  local report, by = run_check({ dir = empty, overrides = {
    ReaPack_GetOwner = function(path)
      assert(path == empty .. 'MUS109_Mix_Diagrams.lua', path)
      return { name = 'MUS109_Mix_Diagrams.lua' }
    end,
    ReaPack_FreeEntry = function() end,
  } })
  local c = by['Mix Diagrams files']
  assert(c.status == 'FAIL' and c.fix:find('ReaPack', 1, true) and c.fix:find('Reinstall', 1, true), c.fix)
  assert(c.help == 'Step 4: install MUS 109 Mix Diagrams with ReaPack', c.help)
  assert(by['Version checks'].fix:find('Reinstall', 1, true), by['Version checks'].fix)

  -- Without ReaPack ownership (a zip copy, an older ReaPack, or an error querying it),
  -- the fix is the zip instructions.
  report, by = run_check({ dir = empty, overrides = { ReaPack_GetOwner = function() return nil end } })
  c = by['Mix Diagrams files']
  assert(c.fix:find('unzip', 1, true) and c.help == 'Step 5: load and run MUS 109 Mix Diagrams from the ZIP', c.fix)
  report, by = run_check({ dir = empty, overrides = { ReaPack_GetOwner = function() error('not owned') end } })
  assert(by['Mix Diagrams files'].help == 'Step 5: load and run MUS 109 Mix Diagrams from the ZIP')
  report, by = run_check({ dir = empty, hide = { '^ReaPack_' } })
  assert(by['Mix Diagrams files'].help == 'Step 5: load and run MUS 109 Mix Diagrams from the ZIP')
end)

test('index.xml lists every package file once with the right Action List entries', function()
  local xml = assert(read_file(bundle .. 'index.xml'), 'index.xml is missing')
  local version = assert(read_file(bundle .. 'MUS109_Mix_Diagrams.lua'):match("local VERSION = '([^']+)'"))
  assert(xml:match('<index version="1" name="MUS109">'), 'index header')
  assert(xml:match('<category name="Mix Diagrams">'))
  assert(xml:match('<reapack name="MUS109_Mix_Diagrams%.lua" type="script" desc="MUS 109 Mix Diagrams">'))
  assert(select(2, xml:gsub('<reapack ', '')) == 1, 'one package')
  local ver, author, time = xml:match('<version name="([^"]+)" author="([^"]+)" time="([^"]+)">')
  assert(ver == version and author == 'Tate Carson', tostring(ver) .. ' by ' .. tostring(author))
  assert(time and #time == 20 and time:match('^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$'), tostring(time))

  -- Files added since a version was tagged stay out of the index until the next release:
  -- the tag doesn't have them, so listing them would break installs (docs/REAPACK.md).
  -- This entry stops applying as soon as VERSION changes.
  local unreleased = ({ ['0.0.5'] = { ['listen.lua'] = true, ['mus109_listen_in_parts.jsfx'] = true } })[version] or {}
  local want = {}
  real.EnumerateFiles(bundle, -1)
  local i = 0
  while true do
    local name = real.EnumerateFiles(bundle, i)
    if not name then break end
    if (name:match('%.lua$') or name:match('%.jsfx$')) and not unreleased[name] then want[name] = true end
    i = i + 1
  end
  local mains = { ['MUS109_Mix_Diagrams.lua'] = true, ['MUS109_Check_Setup.lua'] = true,
                  ['MUS109_Export_All_Projects.lua'] = true }
  local seen, total, main_count = {}, 0, 0
  local base = 'https://github.com/tatecarson/reaper-mix-diagrams/raw/v' .. version .. '/'
  for attrs, url in xml:gmatch('<source([^>]*)>([^<]+)</source>') do
    total = total + 1
    local file = attrs:match('file="([^"]+)"') or 'MUS109_Mix_Diagrams.lua'
    assert(want[file], 'index.xml lists an unexpected file: ' .. file)
    assert(not seen[file], 'index.xml lists ' .. file .. ' twice')
    seen[file] = true
    assert(url == base .. file, 'wrong URL for ' .. file .. ': ' .. url)
    assert(not attrs:find('type=', 1, true), 'source has a type: ' .. file)
    local main = attrs:match('main="main"') ~= nil
    assert(main == (mains[file] == true), 'main="main" only on the three entry scripts: ' .. file)
    if main then main_count = main_count + 1 end
  end
  for name in pairs(want) do assert(seen[name], 'index.xml does not list ' .. name) end
  assert(main_count == 3 and total == (function() local n = 0 for _ in pairs(want) do n = n + 1 end return n end)(),
    ('%d files, %d entry scripts'):format(total, main_count))
end)

test('check setup reports a missing or empty contour or listen effect', function()
  local CONTOUR, LISTEN = 'mus109_dynamic_contour.jsfx', 'mus109_listen_in_parts.jsfx'
  assert(CONTOUR == dofile(bundle .. 'contour.lua').FX_FILE, 'Check Setup looks for the wrong effect file')
  assert(LISTEN == dofile(bundle .. 'listen.lua').FX_FILE, 'Check Setup looks for the wrong effect file')
  local copy = check_dir .. 'bundle/'
  real.RecursiveCreateDirectory(copy, 0)
  local names = { CONTOUR, LISTEN }
  real.EnumerateFiles(bundle, -1)
  local i = 0
  while true do
    local name = real.EnumerateFiles(bundle, i)
    if not name then break end
    if name:match('%.lua$') then names[#names + 1] = name end
    i = i + 1
  end
  for _, name in ipairs(names) do put_file(copy .. name, read_file(bundle .. name)) end

  local report, by = run_check({ dir = copy })
  local c = by['Mix Diagrams files']
  assert(report.ok and c.status == 'PASS', report.text)

  for _, FX in ipairs({ CONTOUR, LISTEN }) do
    os.remove(copy .. FX)
    report, by = run_check({ dir = copy })
    c = by['Mix Diagrams files']
    assert(not report.ok and report.failures == 1 and c.status == 'FAIL', report.text)
    assert(c.detail:find('missing: ' .. FX .. ' (looked in', 1, true), c.detail)
    assert(c.fix:find('unzip', 1, true) and report.box:find(FX, 1, true))

    put_file(copy .. FX, '')
    report, by = run_check({ dir = copy })
    assert(by['Mix Diagrams files'].detail:find('damaged: ' .. FX, 1, true), report.text)
    put_file(copy .. FX, read_file(bundle .. FX))
  end
  for _, name in ipairs(names) do os.remove(copy .. name) end
end)

-- The action finds the tool's files by reading dofile lines, so every load must name its file there.
test('check setup can see every file the tool loads', function()
  local i = 0
  real.EnumerateFiles(bundle, -1)
  while true do
    local name = real.EnumerateFiles(bundle, i)
    if not name then break end
    if name:match('%.lua$') and name ~= 'MUS109_Check_Setup.lua' then
      for line in io.lines(bundle .. name) do
        if not line:match('^%s*%-%-') and line:find('dofile%s*%(') then
          assert(line:find("'[%w_%-]+%.lua'"), name .. ' has a dofile without a file name: ' .. line)
        end
      end
    end
    i = i + 1
  end
  assert(i > 10, 'listed no files')
end)

test('check setup tests saving in the project folder, or a temporary one', function()
  local _, by = run_check({ project = check_dir .. 'song.rpp' })
  assert(by['Saving files'].status == 'PASS' and by['Saving files'].detail:find('project folder', 1, true))
  _, by = run_check({ project = check_dir .. 'nowhere/song.rpp' })
  assert(by['Saving files'].status == 'FAIL' and by['Saving files'].fix:find('Save project as', 1, true))
  _, by = run_check({ tmp = check_dir .. 'nowhere' })
  assert(by['Saving files'].status == 'FAIL' and by['Saving files'].detail:find('temporary folder', 1, true))
end)

test('check setup points at headings that are in INSTALL.md', function()
  local headings = {}
  for line in io.lines(bundle .. 'docs/INSTALL.md') do
    local h = line:match('^#+%s+(.-)%s*$')
    if h then headings[h] = true end
  end
  local n = 0
  local source = read_file(bundle .. 'MUS109_Check_Setup.lua')
  for _, pattern in ipairs({ "'(Step %d: [^']+)'", "'(%d%. Copy [^']+)'", "'(If you see [^']+)'", "'(Check your setup)'" }) do
    for h in source:gmatch(pattern) do
      n = n + 1
      assert(headings[h], 'no heading "' .. h .. '" in INSTALL.md')
    end
  end
  assert(n >= 6, 'found only ' .. n .. ' references')
end)

-- Tests can't type into the panel, so guard the one way typing broke: with
-- InputTextFlags_EnterReturnsTrue, ImGui only hands back typed text on Enter, and the
-- Add buttons saw an empty name.
test('panel text boxes never use EnterReturnsTrue', function()
  for _, file in ipairs({ 'ui.lua', 'ui_spans.lua', 'ui_contour.lua' }) do
    local n = 0
    for line in io.lines(bundle .. file) do
      if not line:match('^%s*%-%-') and line:find('EnterReturnsTrue', 1, true) then n = n + 1 end
    end
    assert(n == 0, file .. ' uses EnterReturnsTrue in code')
  end
end)

-- Tests can't click the panel either. BeginDisabled treats nil as a missing argument,
-- which defaults to true, so `a and b` (nil when a is unset) disabled the "Moves during
-- this span" checkbox for good. Every argument must be an expression that is always a
-- boolean: `not x`, a comparison, or a literal.
test('panel BeginDisabled calls always pass a boolean', function()
  for _, file in ipairs({ 'ui.lua', 'ui_spans.lua', 'ui_contour.lua' }) do
    for line in io.lines(bundle .. file) do
      local arg = not line:match('^%s*%-%-') and line:match('BeginDisabled%(ctx,%s*([^%)]*)%)')
      if arg then
        local boolean = arg:match('^not ') or arg:match('[=~<>]=') or arg:match('[<>]')
          or arg == 'true' or arg == 'false'
        assert(boolean, ('%s: BeginDisabled(ctx, %s) may pass nil'):format(file, arg))
      end
    end
  end
end)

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

test('attrs record a gradual pan as an end position', function()
  local v, unset = attrs.normalize({ pan_l = 10, pan_r = 30 })
  assert(unset.pan_l_end and unset.pan_r_end and not attrs.moves(v, unset), 'no end position: the image stays put')
  local l, r = attrs.pan_at(v, unset, 0.5)
  assert(l == 10 and r == 30)
  v, unset = attrs.normalize({ pan_l = 10, pan_r = 30, pan_l_end = -10, pan_r_end = -40 })
  assert(attrs.moves(v, unset) and v.pan_l_end == -40 and v.pan_r_end == -10, 'end edges are put in order too')
  l, r = attrs.pan_at(v, unset, 0.25)
  assert(l == 10 + (-40 - 10) * 0.25 and r == 30 + (-10 - 30) * 0.25)
  v, unset = attrs.normalize({ pan_l_end = -10, pan_r_end = 0 })
  assert(not attrs.moves(v, unset), 'an end position alone (no start) is not a move')
  assert(attrs.decode('pan_l_end', attrs.encode('pan_l_end', -12.5)) == -12.5)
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

-- ---------------------------------------------------------------- timeline, palette, form chart (pure)

test('timeline formats times', function()
  assert(timeline.fmt_time(0) == '0:00' and timeline.fmt_time(62.4) == '1:02')
  assert(timeline.fmt_time(59.6) == '1:00' and timeline.fmt_time(3725) == '1:02:05')
end)

test('timeline merges split states into presence spans', function()
  local m = timeline.merge_spans({ { start = 10, finish = 20 }, { start = 0, finish = 10 }, { start = 20.02, finish = 25 },
                                   { start = 30, finish = 40 } })
  assert(#m == 2 and m[1].start == 0 and m[1].finish == 25 and m[2].start == 30, 'got ' .. #m .. ' spans')
  assert(#timeline.merge_spans({}) == 0 and timeline.extent({ sections = {}, sources = {} }) == nil)
end)

test('timeline fits labels by shrinking, then truncating', function()
  local t, size = timeline.fit_label('Verse', 200, 12, 8)
  assert(t == 'Verse' and size == 12)
  t, size = timeline.fit_label('Verse 1', shapes.text_width('Verse 1', 10), 12, 8)
  assert(t == 'Verse 1' and size <= 10)
  t, size = timeline.fit_label('Instrumental Break', 40, 12, 8)
  assert(size == 8 and t:sub(-3) == '…' and shapes.text_width(t, 8) <= 40, t)
  assert(timeline.fit_label('Outro', 2, 12, 8) == '')
end)

test('palette tints track colors and cycles defaults', function()
  local fill, stroke = palette.for_source({ color = '#cc3333' }, 1)
  assert(fill == palette.mix('#cc3333', '#ffffff', 0.7) and stroke == palette.mix('#cc3333', '#000000', 0.15))
  assert(palette.mix('#000000', '#ffffff', 0.5) == '#808080')
  assert(palette.for_source({}, 8) == palette.for_source({}, 1) and palette.for_source({}, 2) ~= palette.for_source({}, 1))
end)

-- "Fire" as described in the course's Waxahatchee analysis: verses only, instruments added verse by verse.
local function fire_project(timebase)
  local sections = {}
  local marks = { { 'Intro', 0, 20 }, { 'Verse 1', 20, 62 }, { 'Verse 2', 62, 91 }, { 'Verse 3', 91, 112 },
                  { 'Verse 4', 112, 140 }, { 'Outro', 140, 170 } }
  for i, m in ipairs(marks) do
    sections[i] = { name = m[1], start = m[2], finish = m[3], start_measure = math.floor(m[2] / 2) + 1,
                    end_measure = math.floor(m[3] / 2) }
  end
  local function src(name, tier, spans, color)
    local states = {}
    for _, s in ipairs(spans) do states[#states + 1] = { start = s[1], finish = s[2] } end
    return { name = name, tier = tier, color = color, states = states }
  end
  return {
    title = 'Fire', timebase = timebase or 'time', sections = sections, tiers = { 'Drums' },
    sources = {
      src('Keys', nil, { { 0, 62 }, { 62, 170 } }),            -- split for an attribute change
      src('String Synth', nil, { { 4, 170 } }),
      src('Low Synth', nil, { { 8, 170 } }),
      src('Guitar 1', nil, { { 26, 170 } }, '#3366cc'),
      src('Guitar 2', nil, { { 26, 170 } }, '#3366cc'),
      src('Vocals', nil, { { 62, 165 } }),
      src('Vocals DT', nil, { { 91, 165 } }),
      src('Vocals BG', nil, { { 140, 165 } }),
      src('Bass', nil, { { 62, 140 } }),
      src('Kick', 'Drums', { { 20, 160 } }),
      src('Snare', 'Drums', { { 30, 160 } }),
      src('Hi-hat', 'Drums', { { 30, 112 }, { 118, 160 } }),
      src('Toms', 'Drums', { { 112, 140 } }),
    },
  }
end

local function find_all(doc, pred)
  local out = {}
  for _, s in ipairs(doc.shapes) do if pred(s) then out[#out + 1] = s end end
  return out
end

local function has_text(doc, text) return #find_all(doc, function(s) return s.kind == 'text' and s.text == text end) > 0 end

-- Every section rect's label (if any) must fit inside it.
local function section_labels_fit(doc)
  for _, r in ipairs(find_all(doc, function(s) return s.kind == 'rect' and (s.id or ''):match('^section:') end)) do
    for _, t in ipairs(find_all(doc, function(s)
      return s.kind == 'text' and math.abs(s.x - (r.x + r.w / 2)) < 0.01 and math.abs(s.y - (r.y + r.h / 2)) < 0.01 end)) do
      if shapes.text_width(t.text, t.size) > r.w - 6 + 1e-6 then return false, t.text end
    end
  end
  return true
end

local function write_file(name, text)
  local f = assert(io.open(tmpdir .. name, 'w'))
  f:write(text)
  f:close()
end

local function write_svg(doc, name) write_file(name, svg.render(doc)) end

test('form chart draws sections, merged source spans and tier headings', function()
  local doc = layout_form.build(fire_project())
  assert(shapes.validate(doc))
  assert(doc.title == 'Form: Fire' and has_text(doc, 'Form: Fire'))
  local secs = find_all(doc, function(s) return s.kind == 'rect' and (s.id or ''):match('^section:') end)
  assert(#secs == 6, 'sections: ' .. #secs)
  local left, right = secs[1].x, secs[6].x + secs[6].w
  local function bars(name) return find_all(doc, function(s) return s.id == 'source:' .. name end) end
  assert(#bars('Keys') == 1, 'split Keys states should merge into one bar')
  assert(#bars('Hi-hat') == 2, 'a real gap should stay a gap')
  for _, b in ipairs(find_all(doc, function(s) return (s.id or ''):match('^source:') end)) do
    assert(b.x >= left - 0.01 and b.x + b.w <= right + 0.01, 'bar outside the plot: ' .. b.id)
  end
  assert(has_text(doc, 'Drums') and has_text(doc, 'Sections') and has_text(doc, 'Toms'))
  assert(has_text(doc, '0:00') and has_text(doc, '1:02') and has_text(doc, '2:50'))
  assert(section_labels_fit(doc))
  -- Labels are painted after every bar, so no bar covers a name.
  local last_bar, first_label = 0, math.huge
  for i, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then last_bar = i end
    if s.kind == 'text' and s.text == 'Keys' then first_label = math.min(first_label, i) end
  end
  assert(first_label > last_bar, 'labels must come after bars')
  write_svg(doc, 'form.svg')
end)

test('form chart labels measures when the project timebase is measures', function()
  local doc = layout_form.build(fire_project('measures'))
  assert(has_text(doc, 'm. 1') and has_text(doc, 'm. 11') and has_text(doc, 'm. 86') and not has_text(doc, '1:02'))
  write_svg(doc, 'form-measures.svg')
end)

test('form chart widens for short sections and fits or trims their labels', function()
  local p = fire_project()
  table.insert(p.sections, 4, { name = 'Pre-Chorus', start = 89, finish = 91 })
  p.sections[3].finish = 89
  local doc = layout_form.build(p)
  assert(doc.width > 900, 'expected a wider chart, got ' .. doc.width)
  assert(section_labels_fit(doc))
  p.sections[4].finish, p.sections[5].start = 89.3, 89.3 -- very short: hits the width cap
  doc = layout_form.build(p)
  assert(doc.width <= 1800 + 400, 'width cap ignored: ' .. doc.width)
  local ok, label = section_labels_fit(doc)
  assert(ok, 'label overflows: ' .. tostring(label))
end)

test('form chart handles empty and section-less projects', function()
  local doc = layout_form.build({ sections = {}, sources = {}, tiers = {} })
  assert(shapes.validate(doc) and has_text(doc, 'Form'))
  local p = fire_project()
  p.sections = {}
  doc = layout_form.build(p)
  assert(shapes.validate(doc) and not has_text(doc, 'Sections') and #find_all(doc, function(s) return s.id == 'source:Keys' end) == 1)
  p = fire_project()
  p.sources = {}
  doc = layout_form.build(p)
  assert(shapes.validate(doc) and has_text(doc, 'No sources yet: add tracks to the ANALYSIS folder.'))
end)

-- ---------------------------------------------------------------- frequency snapshot (pure)

-- "Fire" with frequency values, loosely after the Waxahatchee frequency figure.
local function freq_project(timebase)
  local p = fire_project(timebase)
  local values = {
    ['Keys'] = { { freq_lo = 300, freq_hi = 1200 } },
    ['String Synth'] = { { freq_lo = 1300, freq_hi = 12000, density = 2 } },
    ['Low Synth'] = { {} }, -- plays, but no range set yet
    ['Guitar 1'] = { { freq_lo = 250, freq_hi = 2500 } },
    ['Guitar 2'] = { { freq_lo = 250, freq_hi = 2500 } },
    ['Vocals'] = { { freq_lo = 250, freq_hi = 5000, density = 4 } },
    ['Vocals DT'] = { { freq_lo = 250, freq_hi = 5000 } },
    ['Vocals BG'] = { { freq_lo = 300, freq_hi = 4000 } }, -- outro only: not in Verse 2
    ['Bass'] = { { freq_lo = 40, freq_hi = 200 } },
    ['Kick'] = { { freq_lo = 40, freq_hi = 120 } },
    ['Snare'] = { { freq_lo = 150, freq_hi = 1000 } },
    ['Hi-hat'] = { { freq_lo = 5000, freq_hi = 16000 }, { freq_lo = 5000, freq_hi = 16000 } },
    ['Toms'] = { { freq_lo = 80, freq_hi = 400 } },
  }
  for _, src in ipairs(p.sources) do
    for i, st in ipairs(src.states) do
      local raw = (values[src.name] or {})[i] or (values[src.name] or {})[1] or {}
      st.attrs, st.unset = attrs.normalize(raw)
    end
  end
  return p
end

local function boxes_of(doc)
  local out = {}
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then out[s.id:sub(8)] = s end
  end
  return out
end

test('freq snapshot picks the state that covers most of a section', function()
  local states = { { start = 0, finish = 10, v = 'a' }, { start = 10, finish = 40, v = 'b' }, { start = 50, finish = 60, v = 'c' } }
  assert(layout_freq.state_in(states, 5, 30).v == 'b')
  assert(layout_freq.state_in(states, 0, 12).v == 'a')
  assert(layout_freq.state_in(states, 41, 49) == nil and layout_freq.state_in({}, 0, 1) == nil)
end)

test('freq snapshot packs non-overlapping ranges into shared lanes', function()
  local e = { { lo = 100, hi = 200 }, { lo = 200, hi = 400 }, { lo = 150, hi = 300 }, { lo = 500, hi = 900 } }
  assert(layout_freq.assign_lanes(e) == 2)
  assert(e[1].lane == e[2].lane, 'touching ranges should share a lane')
  assert(e[3].lane ~= e[1].lane, 'overlapping ranges need separate lanes')
  assert(layout_freq.assign_lanes({}) == 0)
end)

test('freq snapshot draws one section with lanes, a log axis and a missing note', function()
  local doc = layout_freq.build(freq_project(), { section = 3 })
  assert(shapes.validate(doc))
  assert(doc.title == 'Frequency Spectrum: Verse 2 (1:02-1:31)', doc.title)
  local b = boxes_of(doc)
  for _, name in ipairs({ 'Keys', 'String Synth', 'Guitar 1', 'Guitar 2', 'Vocals', 'Bass', 'Kick', 'Snare', 'Hi-hat' }) do
    assert(b[name], 'missing box for ' .. name)
  end
  assert(not b['Vocals BG'] and not b['Low Synth'] and not b['Toms'], 'only sources sounding in Verse 2 with a range')
  assert(#doc.missing == 1 and doc.missing[1] == 'Low Synth')
  assert(has_text(doc, 'No frequency range set for: Low Synth'))
  assert(b['String Synth'].y < b['Keys'].y and b['Keys'].y < b['Bass'].y, 'higher frequencies should sit higher')
  -- Octaves take equal height on a log axis.
  local function y_mid(f) return geom.freq_x(f, 0, 1) end
  assert(math.abs((y_mid(200) - y_mid(100)) - (y_mid(2000) - y_mid(1000))) < 1e-9)
  -- Boxes whose ranges overlap must not overlap on the page.
  local names = {}
  for n in pairs(b) do names[#names + 1] = n end
  for i = 1, #names do
    for j = i + 1, #names do
      local p, q = b[names[i]], b[names[j]]
      local y_overlap = math.min(p.y + p.h, q.y + q.h) - math.max(p.y, q.y)
      local x_overlap = math.min(p.x + p.w, q.x + q.w) - math.max(p.x, q.x)
      assert(not (y_overlap > 0.5 and x_overlap > 0.5), names[i] .. ' covers ' .. names[j])
    end
  end
  assert(has_text(doc, 'High\n1.3-20 kHz') and has_text(doc, '1k') and has_text(doc, 'Fire'))
  assert(b['Guitar 1'].x < b['Guitar 2'].x, 'same ranges keep the ANALYSIS folder order')
  -- Every label (each line) fits inside its box.
  for _, s in ipairs(doc.shapes) do
    if s.kind == 'text' and s.halo then
      local box
      for _, r in pairs(b) do
        if math.abs(s.x - (r.x + r.w / 2)) < 0.01 and s.y >= r.y - 0.01 and s.y <= r.y + r.h + 0.01 then box = r end
      end
      assert(box, 'label without a box: ' .. s.text)
      assert(shapes.block_width(s.text, s.size) <= box.w - 6 + 1e-6, 'label overflows its box: ' .. s.text)
    end
  end
  write_svg(doc, 'freq-verse2.svg')
end)

test('freq snapshot labels measures and splits panels by tier', function()
  local doc = layout_freq.build(freq_project('measures'), { section = 3, panels = 'tiers' })
  assert(doc.title == 'Frequency Spectrum: Verse 2, mm. 32-45 (1:02-1:31)', doc.title)
  assert(has_text(doc, 'Drums'), 'tier panel heading')
  local b = boxes_of(doc)
  for _, drum in ipairs({ 'Kick', 'Snare', 'Hi-hat' }) do
    for _, other in ipairs({ 'Keys', 'Vocals', 'Bass' }) do
      assert(b[drum].x > b[other].x + b[other].w, drum .. ' should be in the Drums panel, right of ' .. other)
    end
  end
  write_svg(doc, 'freq-tiers.svg')
end)

test('freq snapshot builds one figure per section and handles empty projects', function()
  local all = layout_freq.build_all(freq_project())
  assert(#all == 6 and all[1].section.name == 'Intro' and all[6].doc.title:find('Outro', 1, true))
  for _, f in ipairs(all) do assert(shapes.validate(f.doc)) end
  local p = freq_project()
  p.sections = {}
  local whole = layout_freq.build(p)
  assert(whole.title == 'Frequency Spectrum: Whole song' and shapes.validate(whole))
  local empty = layout_freq.build({ sections = {}, sources = {}, tiers = {} })
  assert(shapes.validate(empty) and #empty.missing == 0)
end)

-- ---------------------------------------------------------------- frequency over time (pure)

local function st(start, finish, raw)
  local values, unset = attrs.normalize(raw or {})
  return { start = start, finish = finish, attrs = values, unset = unset }
end

test('freq over time merges touching spans with the same range and clips to the section', function()
  local states = { st(0, 10, { freq_lo = 100, freq_hi = 200 }), st(10, 20, { freq_lo = 100, freq_hi = 200 }),
                   st(20, 30, { freq_lo = 100, freq_hi = 400 }), st(30, 40) }
  local b, sounds = layout_freq_time.blocks(states, 5, 35)
  assert(sounds and #b == 2, 'blocks: ' .. #b)
  assert(b[1].start == 5 and b[1].finish == 20 and b[1].hi == 200 and b[2].start == 20 and b[2].hi == 400)
  b, sounds = layout_freq_time.blocks(states, 50, 60)
  assert(#b == 0 and not sounds)
  b, sounds = layout_freq_time.blocks(states, 31, 35)
  assert(#b == 0 and sounds, 'a span with no range still counts as sounding')
end)

test('freq over time picks round time steps or thinned measure numbers', function()
  local ticks, caption = layout_freq_time.time_ticks({ timebase = 'time' }, nil, 62, 91, 400)
  assert(caption == 'Time' and ticks[1].t == 65 and ticks[1].label == '1:05' and ticks[2].t == 70, 'time ticks')
  local bars = {}
  for m = 32, 46 do bars[#bars + 1] = { measure = m, time = 62 + (m - 32) * 2 } end
  ticks, caption = layout_freq_time.time_ticks({ timebase = 'measures' }, { barlines = bars }, 62, 91, 400)
  assert(caption == 'Measures' and #ticks == 15, 'one tick per barline')
  assert(ticks[1].label == '32' and ticks[2].label == nil and ticks[3].label == '34', 'labels thinned to every other measure')
end)

local function freq_time_project(timebase)
  local p = freq_project(timebase)
  for _, src in ipairs(p.sources) do
    if src.name == 'Vocals' then
      -- The vocal opens up partway through Verse 2.
      src.states = { st(62, 75, { freq_lo = 250, freq_hi = 5000 }), st(75, 165, { freq_lo = 250, freq_hi = 8000 }) }
    end
  end
  for _, s in ipairs(p.sections) do
    s.barlines = {}
    for m = s.start_measure, s.end_measure + 1 do
      local t = (m - 1) * 2
      if t >= s.start and t <= s.finish then s.barlines[#s.barlines + 1] = { measure = m, time = t } end
    end
  end
  return p
end

test('freq over time draws boxes across the section with a key and a missing note', function()
  local doc = layout_freq_time.build(freq_time_project(), { section = 3 })
  assert(shapes.validate(doc))
  assert(doc.title == 'Frequency Over Time: Verse 2 (1:02-1:31)', doc.title)
  local rects = {}
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then
      local n = s.id:sub(8)
      rects[n] = rects[n] or {}
      table.insert(rects[n], s)
    end
  end
  assert(#rects['Vocals'] == 2, 'the vocal range change makes two boxes')
  table.sort(rects['Vocals'], function(a, b) return a.x < b.x end)
  local v1, v2 = rects['Vocals'][1], rects['Vocals'][2]
  assert(math.abs(v1.x + v1.w - v2.x) < 0.01 and v2.y < v1.y, 'second vocal box starts where the first ends, and reaches higher')
  assert(#rects['Keys'] == 1 and not rects['Toms'] and not rects['Low Synth'])
  -- Every box stays inside the plot, and the Keys box covers the whole section.
  local keys = rects['Keys'][1]
  for _, list in pairs(rects) do
    for _, r in ipairs(list) do
      assert(r.x >= keys.x - 0.01 and r.x + r.w <= keys.x + keys.w + 0.01, 'box outside the section')
      assert(r.fill_opacity and r.fill_opacity < 1, 'boxes are see-through')
    end
  end
  -- Bigger boxes come first so small ones are drawn on top.
  local last_area = math.huge
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then
      assert(s.w * s.h <= last_area + 1e-6, 'boxes should be drawn biggest first')
      last_area = s.w * s.h
    end
  end
  for _, name in ipairs({ 'Key', 'Vocals', 'Keys', 'Bass', 'Kick', 'Time', '1:05' }) do
    assert(has_text(doc, name), 'missing text ' .. name)
  end
  assert(#doc.missing == 1 and doc.missing[1] == 'Low Synth' and has_text(doc, 'No frequency range set for: Low Synth'))
  write_svg(doc, 'freq-time-verse2.svg')
  write_file('freq-time-verse2.drawio', drawio.render(doc))
  local m = layout_freq_time.build(freq_time_project('measures'), { section = 3 })
  assert(has_text(m, 'Measures') and has_text(m, '32') and m.title:find('mm. 32-45', 1, true))
  write_svg(m, 'freq-time-measures.svg')
  assert(#layout_freq_time.build_all(freq_time_project()) == 6)
  assert(shapes.validate(layout_freq_time.build({ sections = {}, sources = {}, tiers = {} })))
end)

test('freq over time gives sources looks that do not rely on color', function()
  local seen = {}
  for i = 1, 8 do
    local l = layout_freq_time.look(i)
    local key = tostring(l.pattern) .. '/' .. tostring(l.dash and table.concat(l.dash, ' '))
    assert(not seen[key], 'look repeats within the first 8: ' .. key)
    seen[key] = true
  end
  assert(layout_freq_time.look(9) == layout_freq_time.look(1))

  local doc = layout_freq_time.build(freq_time_project(), { section = 3 })
  -- Each source's boxes share one look, distinct from every other source's (9 sources: the
  -- 9th repeats the 1st's look but has a different color).
  local look_of = {}
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then
      local key = tostring(s.pattern) .. '/' .. tostring(s.dash and table.concat(s.dash, ' '))
      local name = s.id:sub(8)
      assert(look_of[name] == nil or look_of[name] == key, name .. ' boxes disagree on their look')
      look_of[name] = key
    end
  end
  -- Key swatches show the same look as the source's boxes: a swatch is the rect just
  -- before its name in the key.
  for i, s in ipairs(doc.shapes) do
    local prev = doc.shapes[i - 1]
    if s.kind == 'text' and look_of[s.text] and prev and prev.kind == 'rect' and not prev.id and prev.w == 24 then
      assert(tostring(prev.pattern) .. '/' .. tostring(prev.dash and table.concat(prev.dash, ' ')) == look_of[s.text],
        'key swatch for ' .. s.text .. ' does not match its boxes')
    end
  end
  -- Box labels sit inside a box and never overlap each other; identical boxes share one.
  local labels = {}
  for _, s in ipairs(doc.shapes) do
    if s.kind == 'text' and s.halo then labels[#labels + 1] = s end
  end
  assert(#labels >= 4, 'expected several box labels, got ' .. #labels)
  local function box_of(l)
    for _, s in ipairs(doc.shapes) do
      if (s.id or ''):match('^source:') and l.x >= s.x and l.x + shapes.text_width(l.text, l.size) <= s.x + s.w
        and l.y >= s.y and l.y + l.size <= s.y + s.h then return s end
    end
  end
  for i, a in ipairs(labels) do
    assert(box_of(a), 'label outside every box: ' .. a.text)
    for j = i + 1, #labels do
      local b = labels[j]
      local wa, wb = shapes.text_width(a.text, a.size), shapes.text_width(b.text, b.size)
      local overlap = a.x < b.x + wb and b.x < a.x + wa and a.y < b.y + b.size + 3 and b.y < a.y + a.size + 3
      assert(not overlap, ('labels overlap: %s / %s'):format(a.text, b.text))
    end
  end
  -- In Verse 2 smaller boxes cover the guitars' box, so only the key names them there.
  assert(not has_text(doc, 'Guitar 1, Guitar 2') and has_text(doc, 'Guitar 1') and has_text(doc, 'Guitar 2'))
  assert(has_text(layout_freq_time.build(freq_time_project(), { whole = true }), 'Guitar 1, Guitar 2'),
    'identical guitar boxes should share one label')
  write_svg(doc, 'freq-time-verse2.svg')
  write_file('freq-time-verse2.drawio', drawio.render(doc))
end)

test('freq over time leaves out sources the student unchecked', function()
  local p = freq_time_project()
  for _, s in ipairs(p.sources) do
    if s.name ~= 'Vocals' and s.name ~= 'Bass' and s.name ~= 'Kick' then s.hide_freq_time = true end
  end
  local doc = layout_freq_time.build(p, { section = 3 })
  local names = {}
  for _, s in ipairs(doc.shapes) do if (s.id or ''):match('^source:') then names[s.id:sub(8)] = true end end
  assert(names.Vocals and names.Bass and names.Kick and not names.Keys and not names['Guitar 1'])
  assert(not has_text(doc, 'Keys') and #doc.missing == 0, 'hidden sources leave the key and the missing note')
  write_svg(doc, 'freq-time-picked.svg')
end)

test('freq over time covers a run of sections or the whole song', function()
  local p = freq_time_project('measures')
  local function strip_and_dividers(doc)
    local strip, dashed = {}, 0
    for _, s in ipairs(doc.shapes) do
      if (s.id or ''):match('^section:') then strip[#strip + 1] = s.id:sub(9) end
      if s.kind == 'line' and s.dash and s.x1 == s.x2 then dashed = dashed + 1 end
    end
    return strip, dashed
  end
  local one = layout_freq_time.build(p, { section = 3 })
  local _, base_dashed = strip_and_dividers(one)
  assert(#strip_and_dividers(one) == 0, 'a one-section figure has no section strip')

  local run = layout_freq_time.build(p, { from = 2, to = 3 })
  assert(shapes.validate(run))
  local first = p.sections[2]
  assert(run.title:find('Frequency Over Time: ' .. first.name .. ' to Verse 2, mm. ', 1, true), run.title)
  local strip, dashed = strip_and_dividers(run)
  assert(#strip == 2 and strip[1] == first.name and strip[2] == 'Verse 2', table.concat(strip, ', '))
  assert(dashed - base_dashed == 1, 'one dashed line at the section boundary')
  -- Keys plays in both sections, so its boxes reach across the run.
  local lo_x, hi_x = math.huge, -math.huge
  for _, s in ipairs(run.shapes) do
    if s.id == 'source:Keys' then lo_x, hi_x = math.min(lo_x, s.x), math.max(hi_x, s.x + s.w) end
  end
  assert(hi_x > lo_x, 'Keys plays across the run')

  local song = layout_freq_time.build(p, { whole = true })
  assert(shapes.validate(song))
  assert(song.title == 'Frequency Over Time: Whole song', song.title)
  assert(#strip_and_dividers(song) == #p.sections and song.width > run.width, 'whole song: every section, wider figure')
  write_svg(song, 'freq-time-whole-song.svg')
  write_svg(run, 'freq-time-run.svg')

  local figs = layout_freq_time.build_all(p, { cover = 'range', from = 2, to = 3 })
  assert(#figs == 1 and figs[1].label == first.name .. ' to Verse 2' and not figs[1].section)
  figs = layout_freq_time.build_all(p, { cover = 'range', from = 3, to = 3 })
  assert(#figs == 1 and figs[1].label == 'Verse 2' and figs[1].doc.title:find('Over Time: Verse 2, mm. ', 1, true))
  figs = layout_freq_time.build_all(p, { cover = 'song' })
  assert(#figs == 1 and figs[1].label == 'whole song')
  assert(#layout_freq_time.build_all(p) == #p.sections, 'default is one figure per section')
  -- The panel passes its saved From/To even for Each section; each figure must still
  -- cover only its own section.
  figs = layout_freq_time.build_all(p, { cover = 'sections', from = 1, to = 2 })
  assert(#figs == #p.sections and figs[3].doc.title:find('Over Time: Verse 2, mm. ', 1, true), figs[3].doc.title)
end)

-- ---------------------------------------------------------------- holistic environment (pure)

local layout_holistic = dofile(bundle .. 'layout_holistic.lua')

-- "Fire" with stereo positions and distances, loosely after the Waxahatchee sound stage.
local function space_project(timebase)
  local p = fire_project(timebase)
  local values = {
    ['String Synth'] = { pan_l = -40, pan_r = 40, distance = 5 },
    ['Bass'] = { pan_l = -8, pan_r = 8, distance = 5 },       -- in front of the synth's span: its own lane
    ['Keys'] = { pan_l = -20, pan_r = 25, distance = 4 },
    ['Hi-hat'] = { pan_l = -6, pan_r = -3, distance = 4 },    -- name wider than its box
    ['Toms'] = { pan_l = -40, pan_r = 40, distance = 3 },
    ['Guitar 1'] = { pan_l = -40, pan_r = -30, distance = 3 },
    ['Guitar 2'] = { pan_l = 30, pan_r = 40, distance = 3 },  -- shares Guitar 1's lane
    ['Kick'] = { pan_l = -2, pan_r = 2, distance = 2 },
    ['Snare'] = { pan_l = 3, pan_r = 6, distance = 2 },       -- names would collide with Kick's
    ['Vocals BG'] = { pan_l = -5, pan_r = 5, distance = 2 },
    ['Vocals DT'] = { pan_l = -15, pan_r = 15, distance = 1 },
    ['Vocals'] = { pan_l = -6, pan_r = 6, distance = 1 },
    ['Low Synth'] = {},                                       -- plays, but nothing set yet
  }
  for _, src in ipairs(p.sources) do
    for _, s in ipairs(src.states) do s.attrs, s.unset = attrs.normalize(values[src.name] or {}) end
  end
  return p
end

-- Rough bounding box of a text shape, using the same width estimate the layouts use.
local function text_box(t)
  local w = shapes.block_width(t.text, t.size)
  local x = t.anchor == 'middle' and t.x - w / 2 or (t.anchor == 'end' and t.x - w or t.x)
  local shift = ({ middle = 0.35, top = 0.8, bottom = -0.22 })[t.baseline or 'alphabetic'] or 0
  local block = select(2, t.text:gsub('\n', '')) * t.size * 1.2
  local base = t.y + shift * t.size - (t.baseline == 'middle' and block / 2 or 0)
  return { x = x, y = base - 0.75 * t.size, w = w, h = t.size + block }
end

local function overlaps(a, b, eps)
  eps = eps or 0.5
  return a.x < b.x + b.w - eps and b.x < a.x + a.w - eps and a.y < b.y + b.h - eps and b.y < a.y + a.h - eps
end

-- The stage's walls: {back, front, left, right} lines, found by their solid ink stroke.
local function stage_walls(doc)
  local walls = find_all(doc, function(s) return s.kind == 'line' and s.stroke == palette.INK and not s.dash end)
  local out, flat = {}, {}
  for _, l in ipairs(walls) do
    if l.y1 == l.y2 and math.abs(l.x2 - l.x1) > 100 then flat[#flat + 1] = l -- not the listener's arms
    elseif l.x1 ~= l.x2 and l.y1 ~= l.y2 then
      if l.x1 < doc.width / 2 then out.left = l else out.right = l end
    end
  end
  table.sort(flat, function(a, b) return a.y1 < b.y1 end)
  out.back, out.front = flat[1], flat[2]
  return out
end

local function wall_x(l, y) return l.x1 + (l.x2 - l.x1) * (y - l.y1) / (l.y2 - l.y1) end

test('holistic stage places sources by distance and stereo position', function()
  local doc = layout_holistic.build(space_project(), { section = 3 })
  assert(shapes.validate(doc))
  assert(doc.title == 'Holistic Environment: Verse 2 (1:02-1:31)', doc.title)
  local b = boxes_of(doc)
  for _, n in ipairs({ 'String Synth', 'Bass', 'Keys', 'Hi-hat', 'Guitar 1', 'Guitar 2', 'Kick', 'Snare', 'Vocals' }) do
    assert(b[n], 'no box for ' .. n)
    assert(has_text(doc, n), 'no label for ' .. n)
  end
  assert(not b['Toms'] and not b['Vocals DT'] and not b['Vocals BG'] and not b['Low Synth'], 'only what plays in Verse 2')
  -- Back (5) at the top, front (1) at the bottom.
  assert(b['String Synth'].y < b['Keys'].y and b['Keys'].y < b['Guitar 1'].y and b['Guitar 1'].y < b['Kick'].y
    and b['Kick'].y < b['Vocals'].y, 'rows run from far at the top to near at the bottom')
  -- Overlapping images at one distance stack; images that clear each other share a lane.
  assert(b['Bass'].y ~= b['String Synth'].y and b['Hi-hat'].y ~= b['Keys'].y, 'overlaps stack')
  assert(b['Guitar 1'].y == b['Guitar 2'].y, 'the two guitars share a lane')
  assert(b['Kick'].y ~= b['Snare'].y, 'Kick and Snare names would collide, so they stack')
  -- Mirror-image pans sit symmetrically about the center line.
  local cx = doc.width / 2
  assert(math.abs((cx - b['Guitar 1'].x) - (b['Guitar 2'].x + b['Guitar 2'].w - cx)) < 0.01, 'guitars mirror')
  assert(b['String Synth'].w > b['Keys'].w and b['Keys'].w > b['Bass'].w, 'wider images make wider boxes')
  assert(b['Hi-hat'].w >= layout_holistic.DEFAULTS.min_box_w - 1e-6)
  -- Nothing overlaps: no two boxes, no label over another source's box or another label.
  local rects, names = {}, {}
  for n, r in pairs(b) do rects[#rects + 1] = { name = n, r = r } end
  for _, t in ipairs(find_all(doc, function(s) return s.kind == 'text' and b[s.text] end)) do
    names[#names + 1] = { name = t.text, r = text_box(t), t = t }
  end
  for i, a in ipairs(rects) do
    for j = i + 1, #rects do assert(not overlaps(a.r, rects[j].r), a.name .. ' overlaps ' .. rects[j].name) end
    for _, l in ipairs(names) do
      if l.name ~= a.name then assert(not overlaps(a.r, l.r), l.name .. ' label covers ' .. a.name) end
    end
  end
  for i, a in ipairs(names) do
    for j = i + 1, #names do assert(not overlaps(a.r, names[j].r), a.name .. ' label hits ' .. names[j].name) end
    -- A name that fits stays in its box with no halo; one beside it gets the floor's color.
    local r = b[a.name]
    local inside = a.r.w + 8 <= r.w + 1e-6 -- the layout keeps 4 px either side
    assert(inside == (a.t.halo == nil), a.name .. ': halo only on names outside their box')
    if not inside then assert(not overlaps(a.r, r), a.name .. ' is set beside its box, not over it') end
  end
  -- Names beside a box go away from the center line; a box across the center puts it right.
  local function label_of(n) return find_all(doc, function(s) return s.kind == 'text' and s.text == n end)[1] end
  assert(label_of('Hi-hat').anchor == 'end' and label_of('Hi-hat').x <= b['Hi-hat'].x, 'Hi-hat name left of its box')
  assert(label_of('Kick').anchor == 'start' and label_of('Kick').x >= b['Kick'].x + b['Kick'].w, 'Kick name right')
  assert(label_of('Vocals').anchor == 'middle' and label_of('Vocals').halo == nil, 'a fitting name stays inside')
  -- Labels come after every box and line.
  local last_shape, first_label = 0, math.huge
  for i, s in ipairs(doc.shapes) do
    if s.kind ~= 'text' then last_shape = i end
    if s.kind == 'text' and b[s.text] then first_label = math.min(first_label, i) end
  end
  assert(first_label > last_shape, 'source names are drawn last')
  -- Listener dot below the stage, centered, with the dotted center line running from it.
  local head = find_all(doc, function(s) return s.id == 'listener' end)[1]
  local walls = stage_walls(doc)
  assert(head and head.kind == 'circle' and math.abs(head.cx - cx) < 0.01 and head.cy > walls.front.y1, 'listener')
  assert(has_text(doc, 'Listener'))
  local center = find_all(doc, function(s) return s.kind == 'line' and s.dash and s.x1 == cx and s.x2 == cx end)
  assert(#center == 1 and center[1].y1 == head.cy and center[1].y2 == walls.back.y1, 'center line: listener to back wall')
  -- Speaker guides run from the 30-degree points of the front edge to those of the back wall.
  local guides = find_all(doc, function(s) return s.kind == 'line' and s.stroke == palette.GUIDE end)
  assert(#guides == 2, 'two speaker guides')
  for _, g in ipairs(guides) do
    local function u(x, l) return (x - cx) / ((l.x2 - l.x1) / 2) end
    assert(math.abs(math.abs(u(g.x1, walls.front)) - 30 / 45) < 1e-6 and math.abs(math.abs(u(g.x2, walls.back)) - 30 / 45) < 1e-6)
    assert(g.y1 == walls.front.y1 and g.y2 == walls.back.y1)
  end
  assert(walls.back.x2 - walls.back.x1 > walls.front.x2 - walls.front.x1, 'stage widens toward the back')
  for _, d in ipairs({ '1 Close', '3 Middle', '5 Far', '45° L', '30° L', '30° R', '45° R' }) do assert(has_text(doc, d), d) end
  -- The floor is banded by distance; a row with stacked lanes is a taller band.
  local band = {}
  for _, s in ipairs(find_all(doc, function(s) return s.kind == 'polygon' end)) do band[s.id] = s.points[6] - s.points[2] end
  assert(band['distance:1'] and band['distance:3'] and band['distance:5'] and not band['distance:2'], 'odd rows banded')
  assert(band['distance:5'] > band['distance:3'], 'two lanes make a taller band')
  -- Low Synth plays here with nothing set: listed under both notes, not drawn.
  assert(#doc.missing == 1 and doc.missing[1] == 'Low Synth')
  assert(has_text(doc, 'No stereo position set for: Low Synth') and has_text(doc, 'No distance set for: Low Synth'))
  write_svg(doc, 'holistic-verse2.svg')
  write_file('holistic-verse2.drawio', drawio.render(doc))
end)

test('holistic stage scales stereo position by the stage width at each depth', function()
  local function src(name, d)
    local values, unset = attrs.normalize({ pan_l = -45, pan_r = 45, distance = d })
    return { name = name, states = { { start = 0, finish = 10, attrs = values, unset = unset } } }
  end
  local doc = layout_holistic.build({ sources = { src('Far', 5), src('Middle', 3), src('Near', 1) } })
  assert(shapes.validate(doc))
  assert(doc.title == 'Holistic Environment: Whole song', 'no sections: the whole song')
  local b, walls = boxes_of(doc), stage_walls(doc)
  assert(walls.left and walls.right and walls.back and walls.front, 'four walls')
  for _, n in ipairs({ 'Far', 'Middle', 'Near' }) do
    local r = b[n]
    local y = r.y + r.h
    assert(math.abs(r.x - wall_x(walls.left, y)) < 0.01 and math.abs(r.x + r.w - wall_x(walls.right, y)) < 0.01,
      n .. ': a +/-45 image meets both walls at its bottom edge')
    assert(r.x >= wall_x(walls.left, r.y) - 0.01, n .. ': and stays inside the stage at its top edge')
  end
  assert(b['Far'].w > b['Middle'].w and b['Middle'].w > b['Near'].w, 'the stage widens toward the back')
  assert(#doc.missing == 0 and not has_text(doc, 'No distance set for: '))
end)

test('holistic stage notes sources missing only one value, and builds one figure per section', function()
  local p = space_project('measures')
  for _, s in ipairs(p.sources) do
    if s.name == 'Vocals' then s.states[1].attrs, s.states[1].unset = attrs.normalize({ pan_l = -6, pan_r = 6 }) end
    if s.name == 'Kick' then s.states[1].attrs, s.states[1].unset = attrs.normalize({ distance = 2 }) end
  end
  local doc = layout_holistic.build(p, { section = 3 })
  assert(doc.title == 'Holistic Environment: Verse 2, mm. 32-45 (1:02-1:31)', doc.title)
  local b = boxes_of(doc)
  assert(not b['Vocals'] and not b['Kick'] and b['Snare'])
  assert(#doc.missing == 3 and doc.missing[1] == 'Low Synth' and doc.missing[2] == 'Vocals' and doc.missing[3] == 'Kick',
    'missing in folder order: ' .. table.concat(doc.missing, ', '))
  assert(has_text(doc, 'No stereo position set for: Low Synth, Kick'))
  assert(has_text(doc, 'No distance set for: Low Synth, Vocals'))

  local figs = layout_holistic.build_all(space_project())
  assert(#figs == #p.sections and figs[5].section.name == 'Verse 4')
  local v4 = boxes_of(figs[5].doc)
  assert(v4['Toms'] and v4['Vocals DT'] and v4['Guitar 1'] and v4['Toms'].y ~= v4['Guitar 1'].y, 'Verse 4 adds toms')
  for _, f in ipairs(figs) do assert(shapes.validate(f.doc), f.section.name) end
  write_svg(figs[5].doc, 'holistic-verse4.svg')
  write_svg(figs[6].doc, 'holistic-outro.svg')

  local empty = layout_holistic.build({ sources = {} })
  assert(shapes.validate(empty) and #empty.missing == 0 and has_text(empty, 'Add sections and sources to draw the sound stage.'))
  local quiet = layout_holistic.build({ sections = { { name = 'Gap', start = 500, finish = 510 } }, sources = space_project().sources })
  assert(has_text(quiet, 'No source plays in this section yet. Mark spans on the Space tab.'))
end)

test('holistic stage keeps long names by their boxes, wrapped or cut with the full name below', function()
  local function src(name, l, r, d)
    local values, unset = attrs.normalize({ pan_l = l, pan_r = r, distance = d or 1 })
    return { name = name, states = { { start = 0, finish = 5, attrs = values, unset = unset } } }
  end
  local short = 'Open High hat'
  local two = 'Backing vocals, double tracked and wide'
  local wide = 'A very long name for the string pad that fills the whole stage'
  local pad = 'A very long source name that goes on and on and on about the synthesizer pad in the back'
  local lead = pad:gsub('back$', 'front')
  local word = ('Supercalifragilistic'):rep(4)
  local doc = layout_holistic.build({ sources = { src(short, -6, -3), src(two, 3, 6), src(wide, -45, 45, 5),
    src(pad, 40, 44), src(lead, -44, -40), src(word, -2, 2, 3) } })
  assert(shapes.validate(doc))
  -- Names on the stage have an anchor; the full names listed under it don't.
  local function label(start)
    return find_all(doc, function(s) return s.kind == 'text' and s.anchor and s.text:sub(1, #start) == start end)[1]
  end
  local function lines(t) return select(2, t.text:gsub('\n', '')) + 1 end
  local max = layout_holistic.DEFAULTS.max_label_w
  -- A short name is as it always was: one line at 12 px, beside its narrow box.
  local t = label('Open High hat')
  assert(t.text == short and t.size == 12 and t.anchor == 'end', 'short name changed')
  -- A longer one takes two lines, whole, no wider than the cap.
  t = label('Backing')
  assert(lines(t) == 2 and t.text:gsub('\n', ' ') == two and shapes.block_width(t.text, t.size) <= max, t.text)
  -- A wide box holds its long name as before.
  t = label('A very long name for')
  assert(t.text == wide and t.size == 12 and not t.halo, 'the wide box lost its one-line name')
  -- Too long for two lines: cut, numbered, and given in full under the stage. Names that
  -- are cut to the same words are told apart by the numbers.
  local cut = find_all(doc, function(s) return s.kind == 'text' and s.text:find('…', 1, true) end)
  assert(#cut == 3, #cut .. ' labels cut')
  for i, c in ipairs(cut) do
    assert(lines(c) == 2 and c.text:sub(-4) == (' [%d]'):format(i), c.text)
    assert(shapes.block_width(c.text, c.size) <= max, c.text .. ' is too wide')
  end
  local below = {}
  for _, s in ipairs(doc.shapes) do
    if s.kind == 'text' and s.size == 11 and not s.anchor then below[#below + 1] = s.text end
  end
  local notes = table.concat(below)
  for i, name in ipairs({ pad, lead, word }) do
    local want = (('[%d] %s'):format(i, name):gsub(' ', ''))
    assert(notes:gsub(' ', ''):find(want, 1, true), 'no full name for ' .. name .. ': ' .. notes)
  end
  -- Nothing covers a neighbor, and every name is on the page.
  local boxes, names = boxes_of(doc), {}
  for _, s in ipairs(doc.shapes) do
    for name in pairs(boxes) do
      if s.kind == 'text' and s.anchor and name:sub(1, 5) == s.text:sub(1, 5) then
        names[#names + 1] = { r = text_box(s), text = s.text }
        break
      end
    end
  end
  assert(#names >= 6, 'only ' .. #names .. ' names found')
  for _, n in ipairs(names) do
    assert(n.r.x >= 0 and n.r.x + n.r.w <= doc.width, n.text .. ' runs off the page')
  end
  for i, s in ipairs(cut) do
    local r = text_box(s)
    for name, b in pairs(boxes) do
      if name:sub(1, 5) ~= s.text:sub(1, 5) then assert(not overlaps(r, b), s.text .. ' covers ' .. name) end
    end
    for j = i + 1, #cut do assert(not overlaps(r, text_box(cut[j])), 'cut names overlap') end
  end
  write_svg(doc, 'holistic-long-names.svg')
  write_file('holistic-long-names.drawio', drawio.render(doc))
  -- In draw.io a two-line name inside its box is that box's text, on two lines.
  local inside = layout_holistic.build({ sources = { src(two, -20, 20) } })
  local held = find_all(inside, function(s) return s.kind == 'text' and s.text:find('Backing', 1, true) end)[1]
  if held.text:find('\n', 1, true) then
    assert(drawio.render(inside):find('value="Backing vocals, double tracked&lt;br&gt;', 1, true))
  end
  -- In draw.io a fitting name becomes its box's text; one beside it stays its own cell.
  local xml = drawio.render(layout_holistic.build(space_project(), { section = 3 }))
  assert(xml:find('value="String Synth"', 1, true) and xml:find('id="c', 1, true))
  local cells = 0
  for _ in xml:gmatch('value="Hi%-hat" style="text;') do cells = cells + 1 end
  assert(cells == 1, 'Hi-hat sits beside its narrow box, so it stays a text cell')
end)

-- ---------------------------------------------------------------- draw.io (pure)

test('drawio merges a centered label into its box and draws dashed lines', function()
  local out = drawio.render({ width = 200, height = 100, title = 'T & "x"', background = '#ffffff', shapes = {
    { kind = 'rect', x = 10, y = 10, w = 80, h = 30, fill = '#f8cecc', stroke = '#b85450', id = 'source:Vocals',
      pattern = 'dots', fill_opacity = 0.5 },
    { kind = 'text', x = 50, y = 25, text = 'Vocals', size = 12, anchor = 'middle', baseline = 'middle', halo = '#ffffff' },
    { kind = 'line', x1 = 0, y1 = 50, x2 = 200, y2 = 50, dash = { 3, 3 }, stroke = '#999999' },
  } })
  -- Patterned: drawn in the outline color, so the dots don't vanish into a pastel fill.
  local box = '<mxCell id="c2" value="Vocals" style="rounded=0;whiteSpace=wrap;html=1;fillColor=#b85450;fillOpacity=50;'
    .. 'fillStyle=dots;strokeColor=#b85450;align=center;verticalAlign=middle;fontFamily=Helvetica;fontSize=12;'
    .. 'fontColor=#000000;labelBackgroundColor=#ffffff;" vertex="1" parent="1">\n'
    .. '          <mxGeometry x="10" y="10" width="80" height="30" as="geometry" />\n        </mxCell>'
  assert(out:find(box, 1, true), out)
  local line = '<mxCell id="c3" value="" style="endArrow=none;html=1;rounded=0;strokeColor=#999999;dashed=1;dashPattern=3 3;fixDash=1;" edge="1" parent="1">\n'
    .. '          <mxGeometry relative="1" as="geometry">\n'
    .. '            <mxPoint x="0" y="50" as="sourcePoint" />\n'
    .. '            <mxPoint x="200" y="50" as="targetPoint" />\n'
    .. '          </mxGeometry>\n        </mxCell>'
  assert(out:find(line, 1, true), out)
  assert(not out:find('id="c4"', 1, true), 'the label should not also be its own cell')
  assert(out:find('<diagram id="mus109" name="T &amp; &quot;x&quot;">', 1, true))
  assert(out:find('pageWidth="200" pageHeight="100" background="#ffffff"', 1, true))
end)

test('drawio keeps dash lengths the same at every stroke width, as the SVG does', function()
  for _, w in ipairs({ 1, 1.5, 3.5 }) do
    local doc = { width = 100, height = 100, shapes = {
      { kind = 'line', x1 = 0, y1 = 5, x2 = 90, y2 = 5, dash = { 8, 4 }, stroke_width = w },
      { kind = 'polyline', points = { 0, 0, 10, 10, 20, 0 }, dash = { 8, 4 }, stroke_width = w },
      { kind = 'rect', x = 0, y = 0, w = 9, h = 9, stroke = '#000000', dash = { 8, 4 }, stroke_width = w, pattern = 'hatch' },
      { kind = 'polygon', points = { 0, 0, 9, 0, 9, 9 }, stroke = '#000000', dash = { 8, 4 }, stroke_width = w },
    } }
    local _, fixed = drawio.render(doc):gsub('dashPattern=8 4;fixDash=1;', '')
    assert(fixed == 4, ('%g px: %d of 4 shapes have fixed dashes'):format(w, fixed))
    local _, same = svg.render(doc):gsub('stroke%-dasharray="8[ ,]4"', '')
    assert(same >= 4, 'the SVG writes the same lengths, got ' .. same)
  end
  local solid = drawio.render({ width = 10, height = 10, shapes = { { kind = 'line', x1 = 0, y1 = 0, x2 = 9, y2 = 9 } } })
  assert(not solid:find('fixDash', 1, true), 'solid lines need no dash style')
end)

test('drawio escapes text, joins lines with <br>, and draws polygons and polylines', function()
  local out = drawio.render({ width = 100, height = 100, shapes = {
    { kind = 'text', x = 10, y = 20, text = 'A & B\n<C>', anchor = 'end', weight = 'bold', italic = true },
    { kind = 'polygon', points = { 0, 0, 40, 0, 20, 20 }, fill = '#dae8fc' },
    { kind = 'polyline', points = { 0, 0, 10, 10, 20, 0, 30, 10 } },
    { kind = 'circle', cx = 50, cy = 50, r = 5, fill = '#000000' },
  } })
  assert(out:find('value="A &amp;amp; B&lt;br&gt;&amp;lt;C&amp;gt;"', 1, true), 'text escaping')
  assert(out:find('align=right;', 1, true) and out:find('fontStyle=3;', 1, true))
  assert(out:find('shape=mxgraph.basic.polygon;polyCoords=[[0,0],[1,0],[0.5,1]];', 1, true), 'polygon coords')
  assert(out:find('<Array as="points">\n              <mxPoint x="10" y="10" />\n              <mxPoint x="20" y="0" />', 1, true))
  assert(out:find('ellipse;', 1, true) and out:find('x="45" y="45" width="10" height="10"', 1, true))
  local ok, err = pcall(drawio.render, { width = 10, height = 10, shapes = { { kind = 'blob' } } })
  assert(not ok and tostring(err):find('drawio.render: shape 1'))
end)

test('drawio form chart keeps row labels separate and merges section names', function()
  local out = drawio.render(layout_form.build(fire_project()))
  assert(out:find('value="Intro" style="rounded=0', 1, true), 'section name should be the section box text')
  assert(out:find('value="Keys" style="text;', 1, true), 'row label should stay a text cell')
  write_file('form.drawio', out)
  write_file('freq-verse2.drawio', drawio.render(layout_freq.build(freq_project(), { section = 3 })))
end)

-- ---------------------------------------------------------------- stereo location over time (pure)

local layout_stereo_time = dofile(bundle .. 'layout_stereo_time.lua')
local figure = dofile(bundle .. 'figure.lua')

-- "Fire" with stereo locations (degrees, negative = left) and barlines every 2 s.
local function stereo_project(timebase)
  local p = fire_project(timebase)
  local values = {
    ['Keys'] = { { pan_l = -45, pan_r = -20 }, { pan_l = -45, pan_r = -20 } }, -- split, same place
    ['String Synth'] = { { pan_l = -40, pan_r = 40 } },
    ['Low Synth'] = { {} }, -- plays, but no stereo location set yet
    ['Guitar 1'] = { { pan_l = -32, pan_r = -24 } },
    ['Guitar 2'] = { { pan_l = 24, pan_r = 32 } },
    ['Vocals DT'] = { { pan_l = -8, pan_r = 8 } },
    ['Vocals BG'] = { { pan_l = -20, pan_r = 20 } },
    ['Bass'] = { { pan_l = 0, pan_r = 0 } }, -- a point source
    ['Kick'] = { { pan_l = -2, pan_r = 2 } },
    ['Snare'] = { { pan_l = -6, pan_r = 4 } },
    ['Hi-hat'] = { { pan_l = 10, pan_r = 20 }, { pan_l = 10, pan_r = 20 } },
    ['Toms'] = { { pan_l = -25, pan_r = 25 } },
  }
  for _, src in ipairs(p.sources) do
    if src.name == 'Vocals' then
      -- The vocal widens partway through Verse 2.
      src.states = { st(62, 75, { pan_l = -3, pan_r = 3 }), st(75, 165, { pan_l = -8, pan_r = 8 }) }
    else
      for i, state in ipairs(src.states) do
        state.attrs, state.unset = attrs.normalize((values[src.name] or {})[i] or {})
      end
    end
  end
  for _, s in ipairs(p.sections) do
    s.barlines = {}
    for m = s.start_measure, s.end_measure + 1 do
      local t = (m - 1) * 2
      if t >= s.start and t <= s.finish then s.barlines[#s.barlines + 1] = { measure = m, time = t } end
    end
  end
  return p
end

-- A shape's bounding box and area (rects and polygons).
local function bbox(s)
  if s.kind == 'rect' then return s.x, s.y, s.w, s.h, s.w * s.h end
  local x0, y0, x1, y1, area = math.huge, math.huge, -math.huge, -math.huge, 0
  local pts = s.points
  for i = 1, #pts, 2 do
    x0, x1, y0, y1 = math.min(x0, pts[i]), math.max(x1, pts[i]), math.min(y0, pts[i + 1]), math.max(y1, pts[i + 1])
    local j = i + 2 > #pts and 1 or i + 2
    area = area + pts[i] * pts[j + 1] - pts[j] * pts[i + 1]
  end
  return x0, y0, x1 - x0, y1 - y0, math.abs(area) / 2
end

-- Each source's band shapes of one kind ('rect' or 'polygon'), left to right.
local function source_shapes(doc, kind)
  local out = {}
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') and s.kind == kind then
      local n = s.id:sub(8)
      out[n] = out[n] or {}
      table.insert(out[n], s)
    end
  end
  for _, list in pairs(out) do table.sort(list, function(a, b) return bbox(a) < bbox(b) end) end
  return out
end

local function source_rects(doc)
  local rects = {}
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') and s.kind == 'rect' then
      local n = s.id:sub(8)
      rects[n] = rects[n] or {}
      table.insert(rects[n], s)
    end
  end
  for _, list in pairs(rects) do table.sort(list, function(a, b) return a.x < b.x end) end
  return rects
end

local function look_key(s) return tostring(s.pattern) .. '/' .. tostring(s.dash and table.concat(s.dash, ' ')) end

-- Box labels (the haloed texts) sit inside a box they name, or just above or below it
-- when the band had no room inside, and never overlap each other.
local function box_labels_ok(doc)
  local labels = {}
  for _, s in ipairs(doc.shapes) do if s.kind == 'text' and s.halo then labels[#labels + 1] = s end end
  for i, a in ipairs(labels) do
    local named = {}
    for name in (a.text .. ', '):gmatch('(.-), ') do named['source:' .. name] = true end
    local w, attached = shapes.text_width(a.text, a.size), false
    for _, s in ipairs(doc.shapes) do
      if named[s.id or ''] then
        local x, y, bw, bh = bbox(s)
        local across = a.x < x + bw and x < a.x + w
        if a.x >= x and a.x + w <= x + bw and a.y >= y and a.y + a.size <= y + bh then
          attached = true -- inside its own band
        elseif across and a.y + a.size <= y and y - (a.y + a.size) <= 4 then
          attached = true -- just above its own band
        elseif across and a.y >= y + bh and a.y - (y + bh) <= 4 then
          attached = true -- just below its own band
        end
      end
    end
    if not attached then return false, 'label not on or just beside its box: ' .. a.text end
    for j = i + 1, #labels do
      local b = labels[j]
      local wa, wb = shapes.text_width(a.text, a.size), shapes.text_width(b.text, b.size)
      if a.x < b.x + wb and b.x < a.x + wa and a.y < b.y + b.size + 1 and b.y < a.y + a.size + 1 then
        return false, ('labels overlap: %s / %s'):format(a.text, b.text)
      end
    end
  end
  return true, #labels
end

-- Is a point inside a drawn source shape (rect or polygon)?
local function covers_point(s, px, py)
  if s.kind == 'rect' then return px > s.x and px < s.x + s.w and py > s.y and py < s.y + s.h end
  local inside, pts, n = false, s.points, #s.points
  for i = 1, n, 2 do
    local j = i + 2 > n and 1 or i + 2
    local xa, ya, xb, yb = pts[i], pts[i + 1], pts[j], pts[j + 1]
    if (ya > py) ~= (yb > py) and px < xa + (py - ya) / (yb - ya) * (xb - xa) then inside = not inside end
  end
  return inside
end

-- Is the whole text box of a label inside a band (a parallelogram between its top and
-- bottom edges, a_top/z_top and a_bot/z_bot)?
local function label_in_band(b, l)
  local w = shapes.text_width(l.text, l.size)
  local function edge(x, a, z) return a + (z - a) * (x - b.x0) / (b.x1 - b.x0) end
  if l.x < b.x0 - 0.01 or l.x + w > b.x1 + 0.01 then return false end
  for _, x in ipairs({ l.x, l.x + w }) do
    if l.y < edge(x, b.a_top, b.z_top) - 0.01 then return false end
    if l.y + l.size > edge(x, b.a_bot, b.z_bot) + 0.01 then return false end
  end
  return true
end

-- No box label touches another source's shape (one drawn on top of its own box, or any
-- shape it doesn't name). A name set just outside its band sits on blank space, which is
-- what it should do. Returns ok, message or count.
local function labels_on_own_box(doc)
  local drawn, count = {}, 0
  for _, s in ipairs(doc.shapes) do if (s.id or ''):match('^source:') then drawn[#drawn + 1] = s end end
  for _, l in ipairs(doc.shapes) do
    if l.kind == 'text' and l.halo then
      count = count + 1
      local named = {}
      for name in (l.text .. ', '):gmatch('(.-), ') do named['source:' .. name] = true end
      local w = shapes.text_width(l.text, l.size)
      for dx = 0, w, w / 20 do
        for dy = 0, l.size, l.size / 10 do
          local top
          for _, s in ipairs(drawn) do if covers_point(s, l.x + dx, l.y + dy) then top = s end end
          if top and not named[top.id] then
            return false, ('%s: "%s" is written on %s'):format(doc.title, l.text, top.id)
          end
        end
      end
    end
  end
  return true, count
end

local function halo_text(doc, text)
  return find_all(doc, function(s) return s.kind == 'text' and s.halo and s.text == text end)[1]
end

test('box labels never sit on a smaller box drawn on top', function()
  -- The case from mix-6fr.12: String Synth's name was written on Guitar 1's band.
  local tiers = layout_stereo_time.build(stereo_project('measures'), { section = 4, panels = 'tiers' })
  for _, name in ipairs({ 'Keys', 'Guitar 1', 'String Synth', 'Vocals, Vocals DT', 'Guitar 2', 'Hi-hat' }) do
    assert(halo_text(tiers, name), 'no band label for ' .. name)
  end
  -- Snare's band is covered by Kick, but the Drums panel has room just above it, so the
  -- name goes there. Kick's own band is too thin to hold a name and Snare covers it on
  -- both sides, so the key still has to name Kick.
  assert(halo_text(tiers, 'Snare'))
  assert(not halo_text(tiers, 'Kick') and has_text(tiers, 'Kick'))

  local moving = stereo_project()
  table.insert(moving.sources, 1, { name = 'Piano', states = {
    st(62, 80, { pan_l = 20, pan_r = 40, pan_l_end = -40, pan_r_end = -10 }), st(80, 91, { pan_l = -40, pan_r = -10 }) } })
  local n = 0
  local function check(layout, project, opts)
    for _, fig in ipairs(layout.build_all(project, opts)) do
      local ok, info = labels_on_own_box(fig.doc)
      assert(ok, info)
      ok, info = box_labels_ok(fig.doc)
      assert(ok, info)
      n = n + info
    end
  end
  for _, cover in ipairs({ 'sections', 'song', 'range' }) do
    for _, panels in ipairs({ 'single', 'tiers' }) do
      local opts = { cover = cover, from = 2, to = 4, panels = panels }
      check(layout_stereo_time, stereo_project(), opts)
      check(layout_stereo_time, moving, opts)
      check(layout_freq_time, freq_time_project(), opts)
    end
  end
  assert(n > 100, 'expected many labels, got ' .. n)
end)

test('box labels look for open space and are left off when there is none', function()
  local function entry(name, x, y, w, h, order)
    local box = { x = x, y = y, w = w, h = h }
    return { name = name, order = order, bands = { figure.rect_band(box) }, label_box = box }
  end
  local function labels(drawn)
    local out = {}
    for _, l in ipairs(figure.box_labels(drawn, 10)) do out[l.text] = l end
    return out
  end
  -- Below a box across the top, then to the right of one filling the left side.
  local got = labels({ entry('Big', 0, 0, 200, 60, 1), entry('Small', 0, 0, 200, 20, 2) })
  assert(got.Small.y == 3 and got.Big.x == 5 and got.Big.y == 23)
  got = labels({ entry('Big', 0, 0, 200, 60, 1), entry('Small', 0, 0, 80, 60, 2) })
  assert(got.Small.x == 5 and got.Big.x == 85 and got.Big.y == 3)
  -- Covered all over: no label. Draw order decides, so the same box underneath is fine.
  local big, lid = entry('Big', 0, 0, 100, 40, 1), entry('Lid', 0, 2, 100, 36, 2)
  assert(not labels({ big, lid }).Big and labels({ lid, big }).Big)
  -- A thin band still gets its own name, centered; one thinner than the text doesn't.
  got = labels({ entry('Thin', 0, 0, 100, 13, 1), entry('Thinner', 0, 50, 100, 9, 2) })
  assert(got.Thin.y == 1.5 and not got.Thinner)
  -- A slanted band only blocks where it is: the name fits in the corner above its low end.
  local slant = { name = 'Slant', order = 2, bands = { { x0 = 0, x1 = 200, a_top = 40, a_bot = 60, z_top = 0, z_bot = 20 } } }
  got = labels({ entry('Big', 0, 0, 200, 60, 1), slant })
  assert(got.Big.x == 5 and got.Big.y == 3)
  -- The slanted band gets its own name inside it, even without a still label box.
  assert(got.Slant and label_in_band(slant.bands[1], got.Slant), 'a slanted band should hold its own name')
  -- Boxes in the same place share one label, in folder order.
  assert(labels({ entry('B', 0, 0, 100, 40, 2), entry('A', 0, 0, 100, 40, 1) })['A, B'])
  -- A band tall enough for its name but covered across the middle (spill) is named just
  -- above it, clear of the band on top; with no room above or below it stays unnamed.
  local wide = { name = 'Wide', order = 1, spill = true, bands = { figure.rect_band({ x = 0, y = 100, w = 100, h = 30 }) },
                 label_box = { x = 0, y = 100, w = 100, h = 30 } }
  local lid = entry('Lid', 0, 107, 100, 16, 2)
  got = labels({ wide, lid })
  assert(got.Wide and got.Lid and got.Wide.y + got.Wide.size <= 100 and got.Lid.y >= 107)
  local ceiling = { name = 'Ceiling', order = 0, bands = { figure.rect_band({ x = 0, y = 70, w = 100, h = 30 }) },
                    label_box = { x = 0, y = 70, w = 100, h = 30 } }
  local floor = { name = 'Floor', order = 0, bands = { figure.rect_band({ x = 0, y = 130, w = 100, h = 20 }) },
                  label_box = { x = 0, y = 130, w = 100, h = 20 } }
  assert(not labels({ wide, lid, ceiling, floor }).Wide, 'no room beside the band: key only')
end)

-- Stereo location graphs built from a few synthetic sources, for the label cases below.
local function stereo_from(sources)
  local list = {}
  for _, s in ipairs(sources) do
    local states = {}
    for _, state in ipairs(s[2]) do
      local values, unset = attrs.normalize(state[3] or {})
      states[#states + 1] = { start = state[1], finish = state[2], attrs = values, unset = unset }
    end
    list[#list + 1] = { name = s[1], states = states }
  end
  return { timebase = 'time', tiers = {}, sections = { { name = 'Verse', start = 0, finish = 60 } }, sources = list }
end

-- The SVG of the figure the Space tab previews and of the one the export writes.
local function stereo_preview_and_export(project)
  local preview = dofile(bundle .. 'ui_preview.lua')
  local preview_doc = preview.build(preview.FIGURES.space[2], project, { section = 1 })
  local exported = layout_stereo_time.build_all(project, { cover = 'sections' })[1].doc
  return svg.render(preview_doc), svg.render(exported)
end

test('stereo location names a wider band whose middle is covered by a narrower one', function()
  -- mix-s0u: Kick (-2..2) is drawn on top of Vocals (-4..4), leaving no room inside Vocals.
  local p = stereo_from({
    { 'Vocals', { { 0, 60, { pan_l = -4, pan_r = 4 } } } },
    { 'Kick', { { 0, 60, { pan_l = -2, pan_r = 2 } } } },
  })
  local doc = layout_stereo_time.build(p, { section = 1 })
  assert(shapes.validate(doc))
  local ok, info = labels_on_own_box(doc)
  assert(ok, info)
  ok, info = box_labels_ok(doc)
  assert(ok, info)
  local label = halo_text(doc, 'Vocals')
  assert(label, 'Vocals must be named on the figure, not only in the key')
  local vocal = find_all(doc, function(s) return s.id == 'source:Vocals' end)[1]
  local kick = find_all(doc, function(s) return s.id == 'source:Kick' end)[1]
  assert(vocal and kick)
  -- The name sits just above the Vocals band, off the Kick drawn over it.
  local text = { x = label.x, y = label.y, w = shapes.text_width(label.text, label.size), h = label.size }
  assert(label.y + label.size <= vocal.y + 1e-6 and vocal.y - (label.y + label.size) <= 4,
    'Vocals should be named just above its band')
  assert(label.x >= vocal.x and label.x < vocal.x + vocal.w, 'the name should start over its own band')
  assert(not overlaps(text, { x = kick.x, y = kick.y, w = kick.w, h = kick.h }), 'the Vocals name landed on the Kick')
  assert(has_text(doc, 'Kick'), 'Kick stays named in the key')
  local preview, exported = stereo_preview_and_export(p)
  assert(preview == exported, 'the Space tab preview and the export disagree')
  write_svg(doc, 'stereo-covered-wide.svg')
end)

test('stereo location names a band that only moves across its whole span', function()
  -- mix-0y6: 18 L-6 R moving to 4 R-30 R has no still part to write the name in.
  local p = stereo_from({
    { 'Voice', { { 0, 60, { pan_l = -18, pan_r = 6, pan_l_end = 4, pan_r_end = 30 } } } },
  })
  -- The outline gives it no usable label box: every moment overlaps the next only in a sliver.
  local blocks = layout_stereo_time.blocks(p.sources[1].states, 0, 60)
  local run = layout_stereo_time.runs(blocks, function(t) return t * 10 end,
    function(deg) return 100 + (deg + 45) * 3 end)[1]
  local shape, label_box = layout_stereo_time.outline(run)
  assert(shape.kind == 'polygon' and (label_box == nil or label_box.h < 11), 'the moving band has no still label box')
  local doc = layout_stereo_time.build(p, { section = 1 })
  assert(shapes.validate(doc))
  local ok, info = labels_on_own_box(doc)
  assert(ok, info)
  ok, info = box_labels_ok(doc)
  assert(ok, info)
  local label = halo_text(doc, 'Voice')
  assert(label, 'Voice must be named on the figure, not only in the key')
  local band = find_all(doc, function(s) return s.id == 'source:Voice' end)[1]
  assert(band and band.kind == 'polygon')
  -- The name sits inside the slanted band itself, at each corner of the text.
  local w = shapes.text_width(label.text, label.size)
  for _, corner in ipairs({ { label.x, label.y }, { label.x + w, label.y },
                            { label.x, label.y + label.size }, { label.x + w, label.y + label.size } }) do
    assert(covers_point(band, corner[1], corner[2]), 'the Voice name should sit inside its band')
  end
  local preview, exported = stereo_preview_and_export(p)
  assert(preview == exported, 'the Space tab preview and the export disagree')
  write_svg(doc, 'stereo-moving-only.svg')
end)

test('shared figure parts: section shading keeps song position, notes wrap, figures cover runs', function()
  local p = fire_project()
  local bar = timeline.section_bar({ sections = { p.sections[2], p.sections[3] } },
    { x_of = function(t) return t end, y = 0, first_index = 2 })
  local fills = {}
  for _, s in ipairs(bar) do if s.kind == 'rect' then fills[#fills + 1] = s.fill end end
  assert(fills[1] == palette.for_section(p.sections[2], 2) and fills[2] == palette.for_section(p.sections[3], 3))
  local out = {}
  local y = figure.missing_note(function(s) out[#out + 1] = s end, 'Not set for: ',
    { 'Alpha', 'Bravo', 'Charlie', 'Delta', 'Echo' }, 0, 10, 120)
  assert(#out >= 2 and y == 10 + 15 * #out and out[1].text:find('^Not set for: '), 'note should wrap')
  assert(figure.missing_note(function() error('nothing to add') end, 'x', {}, 0, 7, 100) == 7)
  local t0, t1, secs, heading = timeline.span(p, { from = 2, to = 3 })
  assert(t0 == 20 and t1 == 91 and #secs == 2 and secs[1].index == 2 and heading == 'Verse 1 to Verse 2 (0:20-1:31)')
  assert(select(4, layout_freq_time.span(p, { from = 2, to = 3 })) == heading, 'old name still works')
  assert(layout_freq.section_heading(p, p.sections[3]) == timeline.section_heading(p, p.sections[3]))
end)

test('stereo over time merges touching spans in the same place and clips to the window', function()
  local states = { st(0, 10, { pan_l = -10, pan_r = 0 }), st(10, 20, { pan_l = -10, pan_r = 0 }),
                   st(20, 30, { pan_l = -10, pan_r = 15 }), st(30, 40, { freq_lo = 100 }) }
  local b, sounds = layout_stereo_time.blocks(states, 5, 35)
  assert(sounds and #b == 2, 'blocks: ' .. #b)
  assert(b[1].start == 5 and b[1].finish == 20 and b[1].l == -10 and b[1].r == 0 and b[2].start == 20 and b[2].r == 15)
  b, sounds = layout_stereo_time.blocks(states, 50, 60)
  assert(#b == 0 and not sounds)
  b, sounds = layout_stereo_time.blocks(states, 31, 35)
  assert(#b == 0 and sounds, 'a span with no stereo location still counts as sounding')
end)

test('stereo over time puts left at the top and labels L / C / R and degrees', function()
  local y_of = layout_stereo_time.y_mapper(100, 280)
  assert(y_of(-45) == 100 + layout_stereo_time.PAD and y_of(45) == 280 - layout_stereo_time.PAD)
  assert(y_of(0) == 190 and y_of(-30) < y_of(0) and y_of(60) == y_of(45))
  assert(layout_stereo_time.tick_label(-30) == 'L' and layout_stereo_time.tick_label(0) == 'C'
    and layout_stereo_time.tick_label(30) == 'R' and layout_stereo_time.tick_label(-20) == '20°')
end)

test('stereo over time draws bands across the section with a key, section bar and missing note', function()
  local doc = layout_stereo_time.build(stereo_project(), { section = 3 })
  assert(shapes.validate(doc))
  assert(doc.title == 'Stereo Location: Verse 2 (1:02-1:31)', doc.title)
  local rects = source_rects(doc)
  -- The vocal widens at 1:15: one outline whose edges step out there, with no seam.
  local vocal = source_shapes(doc, 'polygon')['Vocals']
  assert(vocal and #vocal == 1 and not rects['Vocals'], 'the widening vocal should be one shape')
  local pts, x75 = vocal[1].points, nil
  assert(#pts == 16, 'a step on each edge: ' .. #pts / 2 .. ' points')
  x75 = pts[3]
  assert(pts[5] == x75 and pts[6] < pts[4] and pts[11] == x75 and pts[12] > pts[14], 'both edges step outward at 1:15')
  assert(math.abs((pts[2] + pts[16]) - (pts[8] + pts[10])) < 0.01, 'wider, still centered')
  assert(#rects['Keys'] == 1 and not rects['Toms'] and not rects['Low Synth'] and not rects['Vocals BG'])
  assert(rects['Guitar 1'][1].y + rects['Guitar 1'][1].h < rects['Guitar 2'][1].y, 'left guitar above right guitar')
  assert(rects['Bass'][1].h >= 5 - 1e-6, 'a point source still shows')
  local keys = rects['Keys'][1]
  for _, list in pairs(rects) do
    for _, r in ipairs(list) do
      assert(r.x >= keys.x - 0.01 and r.x + r.w <= keys.x + keys.w + 0.01, 'band outside the section')
      assert(r.fill_opacity and r.fill_opacity < 1, 'bands are see-through')
    end
  end
  local last_area = math.huge
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then
      local area = select(5, bbox(s))
      assert(area <= last_area + 1e-6, 'bands should be drawn biggest first')
      last_area = area
    end
  end
  for _, name in ipairs({ 'L', 'C', 'R', '45°', '20°', '10°', 'Key', 'Vocals', 'Keys', 'Time', '1:05', 'Sections', '1:02' }) do
    assert(has_text(doc, name), 'missing text ' .. name)
  end
  -- The section bar sits under the plot, as wide as the section.
  local bar = find_all(doc, function(s) return s.id == 'section:Verse 2' end)[1]
  assert(bar and bar.y > keys.y + keys.h and math.abs(bar.x - keys.x) < 0.01 and math.abs(bar.w - keys.w) < 0.01)
  assert(section_labels_fit(doc))
  assert(#doc.missing == 1 and doc.missing[1] == 'Low Synth' and has_text(doc, 'No stereo location set for: Low Synth'))
  assert(box_labels_ok(doc))
  write_svg(doc, 'stereo-verse2.svg')
  write_file('stereo-verse2.drawio', drawio.render(doc))

  local m = layout_stereo_time.build(stereo_project('measures'), { section = 3 })
  assert(has_text(m, 'Measures') and has_text(m, '32') and has_text(m, 'm. 32') and m.title:find('mm. 32-45', 1, true))
  write_svg(m, 'stereo-measures.svg')
  assert(#layout_stereo_time.build_all(stereo_project()) == 6)
  assert(shapes.validate(layout_stereo_time.build({ sections = {}, sources = {}, tiers = {} })))
  local quiet = layout_stereo_time.build({ sections = { { name = 'Intro', start = 0, finish = 10 } }, sources = {}, tiers = {} })
  assert(shapes.validate(quiet) and #quiet.missing == 0)
end)

test('stereo over time tells sources apart without color and labels bands without collisions', function()
  local doc = layout_stereo_time.build(stereo_project(), { section = 4 })
  local look_of = {}
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then
      local name = s.id:sub(8)
      assert(look_of[name] == nil or look_of[name] == look_key(s), name .. ' bands disagree on their look')
      look_of[name] = look_key(s)
    end
  end
  local swatches = 0
  for i, s in ipairs(doc.shapes) do
    local prev = doc.shapes[i - 1]
    if s.kind == 'text' and look_of[s.text] and prev and prev.kind == 'rect' and not prev.id and prev.w == 24 then
      assert(look_key(prev) == look_of[s.text], 'key swatch for ' .. s.text .. ' does not match its bands')
      swatches = swatches + 1
    end
  end
  assert(swatches >= 8, 'key swatches: ' .. swatches)
  local ok, n = box_labels_ok(doc)
  assert(ok, n)
  assert(n >= 4, 'expected several band labels, got ' .. tostring(n))
  assert(has_text(doc, 'Vocals, Vocals DT'), 'identical vocal bands should share one label')
  write_svg(doc, 'stereo-verse3.svg')

  local p = stereo_project()
  for _, s in ipairs(p.sources) do
    if s.name ~= 'Vocals' and s.name ~= 'Bass' then s.hide_stereo_time = true end
  end
  local picked = layout_stereo_time.build(p, { section = 3 })
  local drawn = {}
  for _, s in ipairs(picked.shapes) do if (s.id or ''):match('^source:') then drawn[s.id:sub(8)] = true end end
  assert(drawn.Vocals and drawn.Bass and not drawn.Keys and not has_text(picked, 'Keys') and #picked.missing == 0)
end)

test('stereo over time can stack one panel per tier', function()
  local p = stereo_project('measures')
  local doc = layout_stereo_time.build(p, { section = 4, panels = 'tiers' })
  assert(shapes.validate(doc))
  assert(has_text(doc, 'Drums') and has_text(doc, 'Other sources'), 'tier headings')
  assert(#find_all(doc, function(s) return s.kind == 'text' and s.text == 'L' end) == 2, 'an L / C / R axis per tier')
  local rects = source_rects(doc)
  local lowest_untiered = 0
  for name, list in pairs(rects) do
    if name ~= 'Kick' and name ~= 'Snare' and name ~= 'Hi-hat' and name ~= 'Toms' then
      for _, r in ipairs(list) do lowest_untiered = math.max(lowest_untiered, r.y + r.h) end
    end
  end
  for _, name in ipairs({ 'Kick', 'Snare', 'Hi-hat' }) do
    assert(rects[name][1].y > lowest_untiered, name .. ' should sit in the Drums panel below')
  end
  local single = layout_stereo_time.build(p, { section = 4 })
  assert(doc.height > single.height and not has_text(single, 'Drums'))
  write_svg(doc, 'stereo-tiers.svg')
  write_file('stereo-tiers.drawio', drawio.render(doc))
  -- No tier folders: one panel, no headings.
  p.tiers = {}
  for _, s in ipairs(p.sources) do s.tier = nil end
  assert(not has_text(layout_stereo_time.build(p, { section = 4, panels = 'tiers' }), 'Other sources'))
end)

test('stereo over time covers a run of sections or the whole song', function()
  local p = stereo_project('measures')
  local function sections_and_dividers(doc)
    local strip, dashed = {}, 0
    for _, s in ipairs(doc.shapes) do
      if (s.id or ''):match('^section:') then strip[#strip + 1] = s.id:sub(9) end
      if s.kind == 'line' and s.dash and s.x1 == s.x2 then dashed = dashed + 1 end
    end
    return strip, dashed
  end
  local one = layout_stereo_time.build(p, { section = 3 })
  local strip, base_dashed = sections_and_dividers(one)
  assert(#strip == 1 and strip[1] == 'Verse 2' and base_dashed == 0)

  local run = layout_stereo_time.build(p, { from = 2, to = 3 })
  assert(shapes.validate(run))
  local first = p.sections[2]
  assert(run.title:find('Stereo Location: ' .. first.name .. ' to Verse 2, mm. ', 1, true), run.title)
  local dashed
  strip, dashed = sections_and_dividers(run)
  assert(#strip == 2 and strip[1] == first.name and strip[2] == 'Verse 2', table.concat(strip, ', '))
  assert(dashed == 1, 'one dashed line at the section boundary')
  assert(#source_rects(run)['Keys'] == 1, 'the split Keys item stays one band across the boundary')
  assert(section_labels_fit(run))

  local song = layout_stereo_time.build(p, { whole = true })
  assert(shapes.validate(song))
  assert(song.title == 'Stereo Location: Whole song', song.title)
  strip = sections_and_dividers(song)
  assert(#strip == #p.sections and song.width > run.width, 'whole song: every section, wider figure')
  assert(#source_rects(song)['Hi-hat'] == 2, 'the Hi-hat gap shows')
  assert(box_labels_ok(song))
  -- The Time / Measures caption ends before the first time label, even one on the axis.
  for _, d in ipairs({ song, layout_stereo_time.build(stereo_project('time'), { whole = true }) }) do
    local cap = find_all(d, function(t) return t.kind == 'text' and (t.text == 'Time' or t.text == 'Measures') end)[1]
    local first_label
    for _, t in ipairs(d.shapes) do
      if t.kind == 'text' and t.anchor == 'middle' and t.baseline == 'top' and math.abs(t.y - cap.y) < 0.01 then
        if not first_label or t.x < first_label.x then first_label = t end
      end
    end
    assert(first_label and cap.x <= first_label.x - shapes.text_width(first_label.text, 10) / 2 - 2,
      ('%s caption runs into the first label %s'):format(cap.text, first_label and first_label.text or '?'))
    assert(cap.x - shapes.text_width(cap.text, 10) >= 0, 'the caption stays on the page')
  end
  write_svg(song, 'stereo-whole-song.svg')
  write_svg(run, 'stereo-run.svg')
  write_file('stereo-whole-song.drawio', drawio.render(song))

  local figs = layout_stereo_time.build_all(p, { cover = 'range', from = 2, to = 3 })
  assert(#figs == 1 and figs[1].label == first.name .. ' to Verse 2' and not figs[1].section)
  figs = layout_stereo_time.build_all(p, { cover = 'range', from = 3, to = 3 })
  assert(#figs == 1 and figs[1].label == 'Verse 2' and figs[1].doc.title:find('Location: Verse 2, mm. ', 1, true))
  figs = layout_stereo_time.build_all(p, { cover = 'song', panels = 'tiers' })
  assert(#figs == 1 and figs[1].label == 'whole song' and has_text(figs[1].doc, 'Drums'))
  write_svg(figs[1].doc, 'stereo-whole-song-tiers.svg')
  figs = layout_stereo_time.build_all(p)
  assert(#figs == #p.sections and figs[2].section == p.sections[2], 'default is one figure per section')
  figs = layout_stereo_time.build_all(p, { cover = 'sections', from = 1, to = 2 })
  assert(figs[3].doc.title:find('Location: Verse 2, mm. ', 1, true) and figs[1].doc.title ~= figs[3].doc.title,
    'each section gets its own figure even with a saved From/To')
end)

test('stereo over time slants a band where the image moves', function()
  -- Like the piano in Fig 8.5: comes in on the right, sweeps left, then stays there.
  local piano = { st(62, 70, { pan_l = 20, pan_r = 40 }),
                  st(70, 80, { pan_l = 20, pan_r = 40, pan_l_end = -40, pan_r_end = -10 }),
                  st(80, 91, { pan_l = -40, pan_r = -10 }) }
  local b = layout_stereo_time.blocks(piano, 62, 91)
  assert(#b == 3 and b[2].l == 20 and b[2].l2 == -40 and b[2].r2 == -10 and b[3].l == b[3].l2)
  -- A window that cuts the move halfway cuts it where the image is at that moment.
  b = layout_stereo_time.blocks(piano, 75, 91)
  assert(b[1].start == 75 and b[1].l == -10 and b[1].r == 15 and b[1].l2 == -40, 'clipped move')

  local p = stereo_project()
  table.insert(p.sources, 1, { name = 'Piano', states = piano })
  local doc = layout_stereo_time.build(p, { section = 3 })
  assert(shapes.validate(doc))
  local polys = find_all(doc, function(s) return s.id == 'source:Piano' end)
  assert(#polys == 1 and polys[1].kind == 'polygon', 'in, sweep and settle: one shape')
  local pts = polys[1].points
  -- Top edge: still on the right, slanting up (leftward) for the move, then still again.
  assert(#pts == 16 and pts[2] == pts[4] and pts[6] < pts[4] and pts[6] == pts[8], 'top edge: flat, slant, flat')
  assert(pts[3] < pts[5] and pts[16] == pts[14] and pts[12] < pts[14], 'bottom edge slants too')
  local x, _, w = bbox(polys[1])
  assert(math.abs(w - source_rects(doc)['Keys'][1].w) < 0.01 and x == source_rects(doc)['Keys'][1].x, 'spans the section')

  -- A jump across the stereo field stays two shapes, like Fig 8.5's separate voice blocks.
  table.insert(p.sources, 2, { name = 'Shaker', states = { st(62, 70, { pan_l = -40, pan_r = -30 }),
                                                          st(70, 91, { pan_l = 20, pan_r = 30 }) } })
  local jump = layout_stereo_time.build(p, { section = 3 })
  assert(#source_rects(jump)['Shaker'] == 2 and not source_shapes(jump, 'polygon')['Shaker'])
  assert(select(1, box_labels_ok(jump)))
  table.remove(p.sources, 2)
  local out = drawio.render(doc)
  assert(out:find('mxgraph.basic.polygon', 1, true), 'draw.io draws the slanted band as a polygon')
  write_svg(doc, 'stereo-moving.svg')
  write_file('stereo-moving.drawio', out)
end)

-- ---------------------------------------------------------------- live preview (pure)

dofile(testdir .. 'preview_tests.lua')(test, bundle, { space_project = space_project,
  stereo_project = stereo_project, freq_time_project = freq_time_project })

-- ---------------------------------------------------------------- dynamic contour (pure)

local contour = dofile(bundle .. 'contour.lua')
local layout_contour = dofile(bundle .. 'layout_dynamic_contour.lua')

-- Linear unless given, as new points on the contour lane are.
local function pt(time, value, shape) return { time = time, value = value, shape = shape or 0, tension = 0 } end

test('contour scale names levels and reads its envelope out of a track chunk', function()
  assert(contour.level_name(0) == 'pp' and contour.level_name(6) == 'mf' and contour.level_name(10) == 'ff')
  assert(contour.level_name(5) == 'between mp and mf' and contour.level_name(4.6) == 'between mp and mf')
  assert(contour.coerce('12') == 10 and contour.coerce(-1) == 0 and contour.coerce('loud') == nil)
  -- The JSFX's slider must list the same names in the same order.
  local jsfx = assert(io.open(bundle .. contour.FX_FILE)):read('a')
  assert(jsfx:find('<0,10,1{' .. table.concat(contour.LEVELS, ',') .. '}>', 1, true), 'JSFX slider names differ')
  -- Another FX's envelope 0 and our envelope 1 are not the contour.
  local chunk = table.concat({
    '<TRACK', 'NAME "DYNAMIC CONTOUR"', '<FXCHAIN', 'BYPASS 0 0 0',
    '<JS utility/volume ""', '0 0 - - -', '>',
    '<PARMENV 0 -150 24 0', 'ACT 1 -1', 'PT 0 -3 0', '>',
    'FXID {A}', 'BYPASS 0 0 0',
    '<JS MUS109/mus109_dynamic_contour.jsfx ""', '6 - - -', '>',
    '<PARMENV 0 0.000000 10.000000 5.000000', 'EGUID {B}', 'ACT 1 -1', 'VIS 1 1 1', 'DEFSHAPE 1 -1 -1',
    'PT 12.5 8 1', 'PT 0 2 0 0 1', 'PT 20 5.5 5 0.3', '>',
    '<PARMENV 1 0 1 0', 'PT 3 1 0', '>',
    'FXID {C}', '>', '>' }, '\n')
  local pts = contour.parse_chunk(chunk)
  assert(pts and #pts == 3, 'three points, got ' .. tostring(pts and #pts))
  assert(pts[1].time == 0 and pts[1].value == 2 and pts[1].shape == 0, 'sorted by time')
  assert(pts[2].time == 12.5 and pts[2].shape == 1 and pts[3].shape == 5 and pts[3].tension == 0.3)
  assert(contour.parse_chunk('<TRACK\nNAME x\n>') == nil, 'no contour FX: nil')
  local empty = contour.parse_chunk('<FXCHAIN\n<JS MUS109/mus109_dynamic_contour.jsfx ""\n>\n>')
  assert(empty and #empty == 0, 'FX without an envelope: no points')
end)

test('contour line steps at square points, ramps at linear ones and holds past the ends', function()
  local pts = { pt(0, 2, 1), pt(10, 8, 0), pt(20, 5.5, 1) }
  local function same(path, want)
    local got = {}
    for _, p in ipairs(path) do got[#got + 1] = ('%g:%g'):format(p.t, p.v) end
    assert(table.concat(got, ' ') == want, 'got ' .. table.concat(got, ' '))
  end
  same(contour.path(pts, -5, 25), '-5:2 0:2 10:2 10:8 20:5.5 25:5.5')
  assert(contour.value_at(pts, -1) == 2 and contour.value_at(pts, 5) == 2 and contour.value_at(pts, 15) == 6.75)
  assert(contour.value_at(pts, 30) == 5.5 and contour.value_at({}, 3) == nil)
  same(contour.path(pts, 5, 15), '5:2 10:2 10:8 15:6.75')
  -- A jump right at the window's start begins the line after the jump.
  same(contour.path(pts, 10, 15), '10:8 15:6.75')
  same(contour.path({ pt(4, 6) }, 0, 8), '0:6 4:6 8:6')
  assert(#contour.path({}, 0, 8) == 0)
  -- A curve gets corners along the way, rising throughout.
  local curve = contour.path({ pt(0, 0, 2), pt(10, 10, 1) }, 0, 10)
  assert(#curve > 10, 'curve corners')
  for i = 2, #curve do assert(curve[i].v >= curve[i - 1].v and curve[i].t >= curve[i - 1].t, 'curve rises') end
end)

-- "Fire" with a contour like the Waxahatchee loudness graph and barlines every 2 s.
local function contour_project(timebase, rdl)
  local p = fire_project(timebase)
  for _, s in ipairs(p.sections) do
    s.barlines = {}
    for t = s.start, s.finish, 2 do s.barlines[#s.barlines + 1] = { measure = math.floor(t / 2) + 1, time = t } end
  end
  -- Like Moylan Fig 9.2: the level drifts within a section, climbs steeply where one
  -- starts (two points close together), and fades out on a slant.
  p.contour = { fx = 'ok', points = { pt(0, 1.5), pt(8, 2), pt(19, 2.6), pt(20.5, 4.2), pt(40, 4.6), pt(61, 5),
                                       pt(62.5, 5.8), pt(90, 6.3), pt(91.5, 7.2), pt(111, 7.5), pt(112.5, 8.2),
                                       pt(139, 8), pt(140.5, 6.4), pt(160, 6.2), pt(170, 3) } }
  p.rdl = rdl
  return p
end

local function contour_line(doc) return find_all(doc, function(s) return s.id == 'contour' end)[1] end

test('dynamic contour figure draws the line on a pp-ff axis with a dashed RDL and the sections', function()
  local p = contour_project('time', 5)
  local doc = layout_contour.build(p, { whole = true })
  assert(shapes.validate(doc))
  assert(doc.title == 'Dynamic Contour: Whole song' and not doc.no_rdl)
  for _, l in ipairs({ 'pp', 'p', 'mp', 'mf', 'f', 'ff', 'RDL', 'Intro', 'Outro', 'Sections', 'Time', 'Fire' }) do
    assert(has_text(doc, l), 'missing label ' .. l)
  end
  local line = contour_line(doc)
  assert(line and line.kind == 'polyline' and line.stroke_width == 2)
  -- Levels: ff at the top. The line starts at the axis and ends at the right edge.
  local function text_y(t) return find_all(doc, function(s) return s.kind == 'text' and s.text == t end)[1].y end
  local y_pp, y_mp, y_mf, y_ff = text_y('pp'), text_y('mp'), text_y('mf'), text_y('ff')
  assert(y_ff < y_mf and y_mf < y_mp and y_mp < y_pp, 'ff at the top')
  local axis = find_all(doc, function(s) return s.kind == 'line' and s.x1 == s.x2 end)[1]
  local pts = line.points
  assert(pts[1] == axis.x1, 'line starts at the axis')
  -- Linear points: one corner per point, joined by slopes.
  assert(#pts == 2 * #p.contour.points, 'one corner per point, got ' .. #pts / 2)
  local function slope(i) return (pts[2 * i + 2] - pts[2 * i]) / (pts[2 * i + 1] - pts[2 * i - 1]) end
  assert(slope(1) < 0 and math.abs(slope(1)) < 0.5, 'the intro drifts up gently')
  assert(slope(3) < -3, 'Verse 1 starts with a steep climb')
  assert(slope(14) > 0 and pts[30] > pts[28], 'it fades out on a slant')
  local rdl = find_all(doc, function(s) return s.id == 'rdl' end)[1]
  assert(rdl and rdl.dash and math.abs(rdl.y1 - (y_mp + y_mf) / 2) < 0.01, 'RDL halfway between mp and mf')
  -- Between two levels the dashes run from the RDL box across the label column.
  local box = find_all(doc, function(s) return s.id == 'rdl_label' end)[1]
  assert(box and math.abs(box.y + box.h / 2 - rdl.y1) < 0.01)
  assert(#find_all(doc, function(s) return s.kind == 'line' and s.dash and s.x1 == box.x + box.w end) == 1, 'connector')
  assert(section_labels_fit(doc))
  write_svg(doc, 'dynamic-contour.svg')
  local out = drawio.render(doc)
  assert(out:find('>RDL<', 1, true) or out:find('value="RDL"', 1, true), 'draw.io RDL label')
  write_file('dynamic-contour.drawio', out)

  -- At a level, the box sits beside that level's name with no dashes through it.
  p.rdl = 6
  doc = layout_contour.build(p, { whole = true })
  box = find_all(doc, function(s) return s.id == 'rdl_label' end)[1]
  assert(math.abs(box.y + box.h / 2 - text_y('mf')) < 0.01, 'RDL box level with mf')
  assert(#find_all(doc, function(s) return s.kind == 'line' and s.dash and s.x1 == box.x + box.w end) == 0)
  -- No RDL: no dashed line, and the doc says so for the export message.
  p.rdl = nil
  doc = layout_contour.build(p, { whole = true })
  assert(doc.no_rdl and #find_all(doc, function(s) return s.dash end) == 0 and not has_text(doc, 'RDL'))
end)

test('dynamic contour figure covers a section or a run and labels measures', function()
  local p = contour_project('measures', 7)
  local doc = layout_contour.build(p, { section = 2 })
  assert(doc.title == 'Dynamic Contour: Verse 1, mm. 11-31 (0:20-1:02)', doc.title)
  assert(has_text(doc, 'Measures') and has_text(doc, '11') and not has_text(doc, 'Intro'))
  -- Inside Verse 1 the contour runs from mp (4 at 20 s) toward mf.
  local pts = contour_line(doc).points
  local axis_x = find_all(doc, function(s) return s.kind == 'line' and s.x1 == s.x2 end)[1].x1
  assert(pts[1] == axis_x and pts[#pts - 1] > pts[1])
  local figs = layout_contour.build_all(p, { cover = 'song' })
  assert(#figs == 1 and figs[1].label == 'whole song')
  figs = layout_contour.build_all(p, { cover = 'sections' })
  assert(#figs == 6 and figs[6].section.name == 'Outro')
  figs = layout_contour.build_all(p, { cover = 'range', from = 2, to = 4 })
  assert(#figs == 1 and figs[1].label == 'Verse 1 to Verse 3' and has_text(figs[1].doc, 'Verse 2'))
  write_svg(figs[1].doc, 'dynamic-contour-range.svg')
end)

test('dynamic contour figure says what is missing', function()
  local p = contour_project()
  p.contour = nil
  local doc = layout_contour.build(p, { whole = true })
  assert(#find_all(doc, function(s) return s.kind == 'text' and s.text:find('Create the dynamic contour track', 1, true) end) == 1)
  p.contour = { fx = 'ok', points = {} }
  doc = layout_contour.build(p, { whole = true })
  assert(#find_all(doc, function(s) return s.kind == 'text' and s.text:find('Draw the contour', 1, true) end) == 1)
  -- Without sections or spans the contour's own points set the time span.
  doc = layout_contour.build({ sections = {}, sources = {}, tiers = {},
    contour = { fx = 'ok', points = { pt(5, 2), pt(25, 8) } } }, {})
  assert(shapes.validate(doc) and contour_line(doc) and not has_text(doc, 'Sections'))
end)

-- ---------------------------------------------------------------- measured loudness (pure)

local loudness = dofile(bundle .. 'loudness.lua')

test('measured loudness turns REAPER\'s gain into LUFS, with no reading for silence', function()
  local function near(a, b) return a and math.abs(a - b) < 1e-6 end
  assert(near(loudness.to_lufs(-23, 10 ^ (-5 / 20)), -18) and near(loudness.to_lufs(-23, 10), -43))
  assert(near(loudness.to_lufs(-14, 10 ^ (4 / 20)), -18), 'the target cancels out')
  for _, gain in ipairs({ 1, 1.0, 0, -2, 0 / 0, math.huge, 'x' }) do
    assert(loudness.to_lufs(-23, gain) == nil, tostring(gain) .. ' is no reading')
  end
  assert(loudness.to_lufs(-23, nil) == nil)
  assert(near(loudness.combine({ -20, -20 }), -20 + 10 * math.log(2, 10)) and near(loudness.combine({ -18 }), -18))
  assert(loudness.combine({}) == nil and loudness.combine({ -75 }) == nil, 'under the floor is silence')
end)

test('measured loudness places 3 s windows on the song and in the file', function()
  local w = loudness.windows(1, 11.5)
  assert(#w == 3 and w[1].start == 1 and w[3].finish == 10, 'full windows only')
  assert(#loudness.windows(0, 2.9) == 0 and #loudness.windows(0, 9) == 3)
  local item = { start = 1, finish = 11, offset = 5, rate = 1, length = 14, key = 'a' }
  assert(loudness.source_start(item, w[1]) == 5 and loudness.source_start(item, w[2]) == 8)
  assert(loudness.source_start(item, w[3]) == 11, 'up to the end of the file')
  assert(not loudness.source_start({ start = 1, finish = 11, offset = 6, rate = 1, length = 14 }, w[3]), 'past the file')
  assert(not loudness.source_start({ start = 2, finish = 11, offset = 0, rate = 1, length = 14 }, w[1]), 'a partly covered window')
  -- At double speed a window plays 6 s of the file: the middle 3 s stand for it.
  assert(loudness.source_start({ start = 1, finish = 11, offset = 0, rate = 2, length = 30 }, w[1]) == 1.5)
  assert(not loudness.source_start({ start = 0, finish = 3, offset = 0, rate = 2, length = 5 }, { start = 0, finish = 3 }),
    'a sped-up window that plays past the file has no reading')
  -- A split item is one piece again; a moved piece or another file is not.
  local a, b = { start = 0, finish = 4, offset = 2, rate = 1, key = 'a' }, { start = 4, finish = 9, offset = 6, rate = 1, key = 'a' }
  local merged = loudness.merge({ b, a })
  assert(#merged == 1 and merged[1].start == 0 and merged[1].finish == 9 and a.finish == 4, 'joined on copies')
  merged = loudness.merge({ a, { start = 1, finish = 2, offset = 0, rate = 1, key = 'other' }, b })
  assert(#merged == 2 and merged[1].finish == 9, 'joined across another file\'s item')
  b.offset = 7
  assert(#loudness.merge({ a, b }) == 2)
  b.offset, b.key = 6, 'b'
  assert(#loudness.merge({ a, b }) == 2)
  -- A split reversed section runs down from 10 to 4 in the file.
  a = { start = 0, finish = 2, offset = 10, rate = -1, low = 4, high = 10, key = 'a' }
  b = { start = 2, finish = 9, offset = 8, rate = -1, low = 4, high = 10, key = 'a' }
  merged = loudness.merge({ a, b })
  w = loudness.windows(0, 9)
  assert(#merged == 1 and loudness.source_start(merged[1], w[1]) == 7)
  assert(loudness.source_start(merged[1], w[2]) == 4 and not loudness.source_start(merged[1], w[3]))
  b.low = 1
  assert(#loudness.merge({ a, b }) == 2, 'different section limits')
end)

test('measured loudness steps are cut at a section\'s edges and break at gaps', function()
  local readings = { { start = 0, finish = 3, lufs = -30 }, { start = 3, finish = 6, lufs = -20 }, { start = 9, finish = 12, lufs = -10 } }
  local function text(t0, t1)
    local out = {}
    for _, line in ipairs(loudness.steps(readings, t0, t1)) do
      local c = {}
      for _, p in ipairs(line) do c[#c + 1] = ('%g:%g'):format(p[1], p[2]) end
      out[#out + 1] = table.concat(c, ' ')
    end
    return table.concat(out, ' | ')
  end
  assert(text(0, 12) == '0:-30 3:-30 3:-20 6:-20 | 9:-10 12:-10', text(0, 12))
  assert(text(1, 10) == '1:-30 3:-30 3:-20 6:-20 | 9:-10 10:-10', text(1, 10))
  assert(text(3, 9) == '3:-20 6:-20' and text(6, 9) == '')
  local lo, hi, step = loudness.range({ -30, -20, -10 })
  assert(lo == -35 and hi == -5 and step == 5, lo .. ' ' .. hi)
  lo, hi = loudness.range({ -14, -14.2 })
  assert(hi - lo == loudness.MIN_SPAN and lo < -14.2 and hi > -14)
  assert(select(3, loudness.range({ -65, -10 })) == 10)
end)

test('dynamic contour figure adds measured loudness without moving anything else', function()
  local p = contour_project('time', 5)
  local off = svg.render(layout_contour.build(p, { whole = true }))
  p.measured = {}
  for i = 0, 50 do -- louder through the song, with silence from 60 to 66 s
    if i ~= 20 and i ~= 21 then
      p.measured[#p.measured + 1] = { start = 3 * i, finish = 3 * i + 3, lufs = -28 + 0.3 * i + 2 * math.sin(i) }
    end
  end
  local plain = layout_contour.build(p, { whole = true, measured = false })
  assert(svg.render(plain) == off and not plain.no_measured, 'the figure without the overlay is unchanged')
  local doc = layout_contour.build(p, { whole = true })
  assert(shapes.validate(doc) and not doc.no_measured)
  local lines = find_all(doc, function(s) return s.id == 'measured' end)
  assert(#lines == 2, 'silence breaks the line, got ' .. #lines)
  for _, id in ipairs({ 'contour', 'rdl', 'rdl_label' }) do
    local a = find_all(plain, function(s) return s.id == id end)[1]
    local b = find_all(doc, function(s) return s.id == id end)[1]
    for k, v in pairs(a) do
      if type(v) ~= 'table' then assert(b[k] == v, id .. ' moved') end
    end
    if a.points then assert(table.concat(a.points, ' ') == table.concat(b.points, ' '), id .. ' moved') end
  end
  local order = {}
  for i, s in ipairs(doc.shapes) do if s.id then order[s.id] = i end end
  assert(order.measured < order.rdl and order.measured < order.contour, 'drawn under the contour and RDL')
  local rdl = find_all(doc, function(s) return s.id == 'rdl' end)[1]
  assert(lines[1].dash[1] ~= rdl.dash[1] and lines[1].stroke ~= contour_line(doc).stroke, 'its own line style')
  assert(has_text(doc, 'LUFS') and has_text(doc, 'Key') and has_text(doc, 'RDL'))
  for _, s in ipairs(doc.shapes) do
    if s.kind == 'text' and (s.anchor or 'start') == 'start' then
      assert(s.x + shapes.text_width(s.text, s.size, s.weight) <= doc.width, s.text .. ' runs off the figure')
    end
  end
  write_svg(doc, 'dynamic-contour-measured.svg')
  write_file('dynamic-contour-measured.drawio', drawio.render(doc))

  -- One section: only its windows, cut at its edges, on the whole song's LUFS axis.
  local verse = layout_contour.build(p, { section = 2 }) -- 20 to 62 s
  local part = find_all(verse, function(s) return s.id == 'measured' end)
  local line = contour_line(verse).points
  assert(#part == 1 and math.abs(part[1].points[1] - line[1]) < 0.01, 'starts at the section\'s start')
  assert(part[1].points[#part[1].points - 1] < line[#line - 1], 'stops where the silence starts')
  assert(#find_all(verse, function(s) return s.kind == 'text' and s.text:match('^%-%d+$') end)
    == #find_all(doc, function(s) return s.kind == 'text' and s.text:match('^%-%d+$') end), 'the same axis')

  -- Nothing measured, in the song or in this section: the figure says so.
  p.measured = { { start = 0, finish = 3, lufs = -20 } }
  verse = layout_contour.build(p, { section = 2 })
  assert(shapes.validate(verse) and verse.no_measured and contour_line(verse) and not has_text(verse, 'LUFS'))
  assert(svg.render(verse):find('No measured loudness here', 1, true))
  p.measured = {}
  assert(layout_contour.build(p, { whole = true }).no_measured)
end)

-- ---------------------------------------------------------------- loudness balance (pure)

local layout_loudness = dofile(bundle .. 'layout_loudness_balance.lua')

-- "Fire" with dynamic levels: the vocal grows from mf to f, the guitars push up in Verse 4.
local function loudness_project(timebase)
  local p = stereo_project(timebase)
  local values = {
    ['Keys'] = { { dynamic = 'mp' }, { dynamic = 'mf' } },
    ['String Synth'] = { { dynamic = 'p' } },
    ['Low Synth'] = { { pan_l = -20, pan_r = 20 } }, -- plays, but no dynamic level set yet
    ['Guitar 1'] = { { dynamic = 'mf' } },
    ['Guitar 2'] = { { dynamic = 'mf' } },
    ['Vocals DT'] = { { dynamic = 'mf' } },
    ['Vocals BG'] = { { dynamic = 'mp' } },
    ['Bass'] = { { dynamic = 'mp' } },
    ['Kick'] = { { dynamic = 'f' } },
    ['Snare'] = { { dynamic = 'mf' } },
    ['Hi-hat'] = { { dynamic = 'mp' }, { dynamic = 'mp' } },
    ['Toms'] = { { dynamic = 'mf' } },
  }
  for _, src in ipairs(p.sources) do
    if src.name == 'Vocals' then
      src.states = { st(62, 75, { dynamic = 'mf' }), st(75, 140, { dynamic = 'f' }), st(140, 165, { dynamic = 'f' }) }
    else
      for i, state in ipairs(src.states) do
        state.attrs, state.unset = attrs.normalize((values[src.name] or {})[i] or {})
      end
    end
  end
  return p
end

-- Each source's lines, left to right.
local function source_lines(doc)
  local out = {}
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then
      assert(s.kind == 'polyline', 'sources are drawn as lines, got ' .. s.kind)
      local n = s.id:sub(8)
      out[n] = out[n] or {}
      table.insert(out[n], s)
    end
  end
  for _, list in pairs(out) do table.sort(list, function(a, b) return a.points[1] < b.points[1] end) end
  return out
end

-- The y of a source's line at time x (its flat stretch covering x), or nil.
local function line_y_at(line, x)
  local p = line.points
  for i = 1, #p - 2, 2 do
    if p[i + 1] == p[i + 3] and p[i] <= x and x <= p[i + 2] then return p[i + 1] end
  end
end

test('loudness balance merges touching spans at the same level and clips to the window', function()
  local states = { st(0, 10, { dynamic = 'mp' }), st(10, 20, { dynamic = 'mp', freq_lo = 100 }),
                   st(20, 30, { dynamic = 'f' }), st(30, 40, { freq_lo = 100 }), st(45, 50, { dynamic = 'f' }) }
  local b, sounds = layout_loudness.blocks(states, 5, 47)
  assert(sounds and #b == 3, 'blocks: ' .. #b)
  assert(b[1].start == 5 and b[1].finish == 20 and b[1].level == 3 and b[2].level == 5 and b[3].start == 45
    and b[3].finish == 47)
  local runs = layout_loudness.runs(b)
  assert(#runs == 2 and #runs[1] == 2 and #runs[2] == 1, 'an unset span breaks the line')
  b, sounds = layout_loudness.blocks(states, 60, 70)
  assert(#b == 0 and not sounds)
  b, sounds = layout_loudness.blocks(states, 31, 35)
  assert(#b == 0 and sounds, 'a span with no dynamic level still counts as sounding')
  -- Lanes: every band has a lane per source, in the same order, ff at the top.
  local band_h, band_top, lane_y = layout_loudness.bands(100, 4, 7, 30)
  assert(band_h == 35 and band_top(6) == 100 and band_top(1) == 100 + 5 * 35)
  assert(lane_y(3, 1) < lane_y(3, 4) and lane_y(3, 4) < band_top(2) and lane_y(3, 1) > band_top(3))
  assert(lane_y(4, 2) - band_top(4) == lane_y(1, 2) - band_top(1))
end)

test('loudness balance draws a line per source on a shared pp-ff axis with a key and section bar', function()
  local p = loudness_project()
  local doc = layout_loudness.build(p, { whole = true })
  assert(shapes.validate(doc))
  assert(doc.title == 'Loudness Balance: Whole song', doc.title)
  for _, name in ipairs({ 'pp', 'p', 'mp', 'mf', 'f', 'ff', 'Key', 'Time', 'Sections', 'Intro', 'Outro', 'Fire' }) do
    assert(has_text(doc, name), 'missing text ' .. name)
  end
  local lines = source_lines(doc)
  assert(not lines['Low Synth'] and #doc.missing == 1 and doc.missing[1] == 'Low Synth'
    and has_text(doc, 'No dynamic level set for: Low Synth'))
  -- The vocal steps up from mf to f partway through Verse 2: one line with a rise.
  local vocal = lines['Vocals']
  assert(#vocal == 1, 'the vocal is one unbroken line')
  local vp = vocal[1].points
  assert(#vp == 8 and vp[3] == vp[5] and vp[6] < vp[4], 'flat, straight up, flat: ' .. #vp / 2 .. ' points')
  -- Louder is higher, and sources at the same level keep their own lanes.
  local x = (vp[5] + vp[7]) / 2 -- during the vocal's f
  local y = {}
  for _, name in ipairs({ 'Vocals', 'Kick', 'Keys', 'Guitar 1', 'Guitar 2', 'Bass', 'String Synth' }) do
    y[name] = line_y_at(lines[name][1], x)
    assert(y[name], name .. ' should play at the vocal\'s f')
  end
  assert(y.Vocals < y.Keys and y.Kick < y.Keys and y.Keys < y.Bass and y.Bass < y['String Synth'])
  assert(y.Keys ~= y['Guitar 1'] and y['Guitar 1'] ~= y['Guitar 2'] and y.Vocals ~= y.Kick, 'same level, own lanes')
  assert(math.abs(y['Guitar 1'] - y['Guitar 2']) < math.abs(y.Keys - y.Bass), 'lanes sit closer than levels')
  -- A split at the same level doesn't break or step the line; a gap does.
  assert(#lines['Hi-hat'] == 2, 'the Hi-hat gap shows')
  assert(#lines['Keys'] == 1 and #lines['Keys'][1].points == 8, 'Keys steps once (mp to mf)')
  -- Lines stay inside the plot, above the section bar.
  local bar = find_all(doc, function(s) return s.id == 'section:Intro' end)[1]
  for _, list in pairs(lines) do
    for _, l in ipairs(list) do
      for i = 1, #l.points, 2 do
        assert(l.points[i] >= bar.x - 0.01 and l.points[i + 1] < bar.y, 'line outside the plot')
      end
    end
  end
  assert(section_labels_fit(doc))
  write_svg(doc, 'loudness-whole-song.svg')
  write_file('loudness-whole-song.drawio', drawio.render(doc))
  local one = layout_loudness.build(p, { section = 3 })
  assert(shapes.validate(one) and one.title == 'Loudness Balance: Verse 2 (1:02-1:31)', one.title)
  write_svg(one, 'loudness-verse2.svg')
  local m = layout_loudness.build(loudness_project('measures'), { section = 3 })
  assert(has_text(m, 'Measures') and has_text(m, 'm. 32') and m.title:find('mm. 32-45', 1, true))
  assert(shapes.validate(layout_loudness.build({ sections = {}, sources = {}, tiers = {} })))
  local quiet = layout_loudness.build({ sections = { { name = 'Intro', start = 0, finish = 10 } }, sources = {}, tiers = {} })
  assert(shapes.validate(quiet) and #quiet.missing == 0 and has_text(quiet, 'No source plays in this section yet. Mark spans on the Loudness tab.'))
end)

test('loudness balance tells sources apart without color and names lines without collisions', function()
  local doc = layout_loudness.build(loudness_project(), { whole = true })
  local look_of, looks = {}, {}
  for _, s in ipairs(doc.shapes) do
    if (s.id or ''):match('^source:') then
      local name = s.id:sub(8)
      local look = s.stroke_width .. '/' .. tostring(s.dash and table.concat(s.dash, ' '))
      assert(look_of[name] == nil or look_of[name] == look, name .. ' lines disagree on their look')
      look_of[name] = look
    end
  end
  local swatches = 0
  for i, s in ipairs(doc.shapes) do
    local prev = doc.shapes[i - 1]
    if s.kind == 'text' and look_of[s.text] and prev and prev.kind == 'line' and prev.x2 - prev.x1 == 24 then
      assert(prev.stroke_width .. '/' .. tostring(prev.dash and table.concat(prev.dash, ' ')) == look_of[s.text],
        'key sample for ' .. s.text .. ' does not match its line')
      swatches = swatches + 1
      looks[look_of[s.text]] = (looks[look_of[s.text]] or 0) + 1
    end
  end
  assert(swatches == 12, 'key samples: ' .. swatches)
  local distinct = 0
  for _ in pairs(looks) do distinct = distinct + 1 end
  assert(distinct == #layout_loudness.LINE_LOOKS, 'looks used: ' .. distinct)
  -- Names sit on their own line and never overlap each other.
  local lines = source_lines(doc)
  local labels = find_all(doc, function(s) return s.kind == 'text' and s.halo end)
  assert(#labels >= 8, 'expected most lines named, got ' .. #labels)
  for i, a in ipairs(labels) do
    local on = false
    for _, l in ipairs(lines[a.text] or {}) do
      local ly = line_y_at(l, a.x)
      local ry = line_y_at(l, a.x + shapes.text_width(a.text, a.size))
      if ly and ry and math.abs(ly - a.y) < 0.01 and math.abs(ry - a.y) < 0.01 then on = true end
    end
    assert(on, a.text .. ' label is not on its line')
    for j = i + 1, #labels do
      local b = labels[j]
      local wa, wb = shapes.text_width(a.text, a.size), shapes.text_width(b.text, b.size)
      assert(not (a.x < b.x + wb and b.x < a.x + wa and math.abs(a.y - b.y) < a.size + 2),
        ('labels overlap: %s / %s'):format(a.text, b.text))
    end
  end

  local p = loudness_project()
  for _, s in ipairs(p.sources) do
    if s.name ~= 'Vocals' and s.name ~= 'Bass' then s.hide_loudness = true end
  end
  local picked = layout_loudness.build(p, { whole = true })
  lines = source_lines(picked)
  assert(lines.Vocals and lines.Bass and not lines.Keys and not has_text(picked, 'Keys') and #picked.missing == 0)
  assert(picked.height < doc.height, 'fewer sources, narrower level bands')
end)

test('loudness balance can stack one panel per tier and covers sections like the other figures', function()
  local p = loudness_project('measures')
  local doc = layout_loudness.build(p, { whole = true, panels = 'tiers' })
  assert(shapes.validate(doc))
  assert(has_text(doc, 'Drums') and has_text(doc, 'Other sources'), 'tier headings')
  assert(#find_all(doc, function(s) return s.kind == 'text' and s.text == 'ff' end) == 2, 'a pp-ff axis per tier')
  local lines = source_lines(doc)
  local lowest = 0
  for name, list in pairs(lines) do
    if name ~= 'Kick' and name ~= 'Snare' and name ~= 'Hi-hat' and name ~= 'Toms' then
      for _, l in ipairs(list) do for i = 2, #l.points, 2 do lowest = math.max(lowest, l.points[i]) end end
    end
  end
  for _, name in ipairs({ 'Kick', 'Snare', 'Hi-hat', 'Toms' }) do
    assert(lines[name][1].points[2] > lowest, name .. ' should sit in the Drums panel below')
  end
  write_svg(doc, 'loudness-tiers.svg')
  write_file('loudness-tiers.drawio', drawio.render(doc))

  local figs = layout_loudness.build_all(p, { cover = 'song' })
  assert(#figs == 1 and figs[1].label == 'whole song')
  figs = layout_loudness.build_all(p, { cover = 'range', from = 2, to = 3 })
  assert(#figs == 1 and figs[1].label == 'Verse 1 to Verse 2' and figs[1].doc.title:find('Verse 1 to Verse 2, mm. ', 1, true))
  write_svg(figs[1].doc, 'loudness-run.svg')
  figs = layout_loudness.build_all(p, { cover = 'sections', from = 1, to = 2 })
  assert(#figs == #p.sections and figs[3].doc.title:find('Balance: Verse 2, mm. ', 1, true))
end)

test('the two loudness figures share one pp-ff axis', function()
  local axis = dofile(bundle .. 'dynamic_axis.lua')
  assert(#contour.NAMED == #attrs.DYNAMICS)
  for i, l in ipairs(contour.NAMED) do
    assert(l[1] == attrs.DYNAMICS[i] and l[2] == 2 * (i - 1), 'the two scales name the same levels: ' .. l[1])
  end
  local y_of, band_h = axis.y_mapper(100, 400)
  assert(band_h == 50 and y_of(10) == 125 and y_of(0) == 375 and y_of(9) == 150, 'a halfway step is a band edge')
  assert(y_of(12) == y_of(10) and y_of(-1) == y_of(0), 'clamped to pp..ff')

  -- Names and ticks, as offsets from the axis and fractions of its height: the same in both
  -- figures, and in each tier panel of the loudness balance.
  local function axes(doc)
    local out = {}
    for _, a in ipairs(find_all(doc, function(s) return s.kind == 'line' and s.x1 == s.x2 and not s.dash
                                                        and s.stroke == palette.INK end)) do
      local marks, h = {}, a.y2 - a.y1
      for _, s in ipairs(doc.shapes) do
        if s.kind == 'line' and s.y1 == s.y2 and s.x2 == a.x1 and s.x1 < a.x1 and not s.dash
          and s.y1 > a.y1 and s.y1 < a.y2 then
          marks[#marks + 1] = ('tick %g %s %.3f'):format(s.x1 - a.x1, s.stroke, (s.y1 - a.y1) / h)
        elseif s.kind == 'text' and attrs.dynamic_index(s.text) and s.y > a.y1 and s.y < a.y2 then
          marks[#marks + 1] = ('%s %g %g %s %s %.3f'):format(s.text, s.x - a.x1, s.size, s.weight, tostring(s.italic),
            (s.y - a.y1) / h)
        end
      end
      assert(#marks == 17, '11 ticks and 6 names, got ' .. #marks)
      out[#out + 1] = table.concat(marks, '\n')
    end
    return out
  end
  local c = axes(layout_contour.build(contour_project('time', 5), { whole = true }))
  local b = axes(layout_loudness.build(loudness_project(), { whole = true, panels = 'tiers' }))
  assert(#c == 1 and #b == 2, ('axes: %d and %d'):format(#c, #b))
  assert(c[1] == b[1] and c[1] == b[2], 'the axes differ:\n' .. c[1] .. '\n--\n' .. b[1])

  -- The lines use it too: the contour's mf and a balance line's mf band sit at the same
  -- fraction of the height.
  local band, band_top = layout_loudness.bands(100, 4, 7, 50)
  assert(band == 50 and band_top(4) + band / 2 == y_of(6), 'mf band is centered on the mf step')
end)

-- Ten sources that can all be drawn in every figure that uses looks. The first is silent
-- in section 2.
local function looks_project()
  local p = { title = 'Looks', timebase = 'time', tiers = { 'Drums' }, sources = {}, sections = {
    { name = 'Verse', start = 0, finish = 20 }, { name = 'Chorus', start = 20, finish = 40 } } }
  for i = 1, 10 do
    local function values()
      return { pan_l = -45 + 8 * i, pan_r = -40 + 8 * i, freq_lo = 50 * i, freq_hi = 400 * i,
               dynamic = attrs.DYNAMICS[(i - 1) % 6 + 1] }
    end
    p.sources[i] = { name = 'S' .. i, tier = i > 6 and 'Drums' or nil,
                     states = { st(0, 20, values()), i > 1 and st(20, 40, values()) or nil } }
  end
  return p
end

local LOOK_FIGURES = {
  { name = 'frequency over time', layout = layout_freq_time, hide = 'hide_freq_time', unset = { 'freq_lo', 'freq_hi' } },
  { name = 'stereo location', layout = layout_stereo_time, hide = 'hide_stereo_time', unset = { 'pan_l', 'pan_r' } },
  { name = 'loudness balance', layout = layout_loudness, hide = 'hide_loudness', unset = { 'dynamic' }, line = true },
}

-- Each source's look and stroke color as drawn, after checking its key swatch matches.
local function drawn_looks(doc, line)
  local function key(s)
    return (line and s.stroke_width .. '/' or '') .. look_key(s) .. '/' .. s.stroke
  end
  local out, swatches = {}, 0
  for _, s in ipairs(find_all(doc, function(s) return (s.id or ''):match('^source:') end)) do
    local n = s.id:sub(8)
    assert(out[n] == nil or out[n] == key(s), n .. ' is drawn two ways in one figure')
    out[n] = key(s)
  end
  local drawn = 0
  for _ in pairs(out) do drawn = drawn + 1 end
  for i, t in ipairs(doc.shapes) do
    local sw = doc.shapes[i - 1]
    if t.kind == 'text' and t.baseline == 'middle' and out[t.text] and not t.halo and not sw.id then
      assert(key(sw) == out[t.text], 'key swatch differs for ' .. t.text)
      swatches = swatches + 1
    end
  end
  assert(swatches == drawn, ('%d swatches for %d sources'):format(swatches, drawn))
  return out, drawn
end

test('a source keeps its look when others are silent, hidden or unset, and in every section and panel', function()
  for _, f in ipairs(LOOK_FIGURES) do
    local full, count = drawn_looks(f.layout.build(looks_project(), { section = 1 }), f.line)
    assert(count == 10, f.name .. ' draws all ten sources')
    for i = 1, 10 do
      local look = f.layout.look(i)
      local want = (f.line and look.width .. '/' or '') .. look_key(look)
      assert(full['S' .. i]:sub(1, #want + 1) == want .. '/', ('%s: S%d should have look %d'):format(f.name, i, i))
    end
    local function same(what, project, opts, n)
      local doc = f.layout.build(project, opts)
      assert(shapes.validate(doc))
      local looks, drawn = drawn_looks(doc, f.line)
      assert(drawn == n, ('%s, %s: drew %d sources'):format(f.name, what, drawn))
      for name, l in pairs(looks) do
        assert(l == full[name], ('%s, %s: %s changed from %s to %s'):format(f.name, what, name, full[name], l))
      end
    end
    same('first source silent', looks_project(), { section = 2 }, 9)
    same('whole song', looks_project(), { whole = true }, 10)
    same('tier panels', looks_project(), { section = 2, panels = 'tiers' }, 9)
    local p = looks_project()
    p.sources[2][f.hide] = true
    same('a hidden source', p, { section = 1 }, 9)
    p = looks_project()
    for _, state in ipairs(p.sources[3].states) do
      state.attrs, state.unset = attrs.normalize({})
    end
    same('a source without values', p, { section = 1 }, 9)
  end
end)

test('a source has the same pattern, outline and color in frequency over time and stereo location', function()
  local p = looks_project()
  p.sources[2].hide_freq_time = true    -- left out of one figure only
  p.sources[4].hide_stereo_time = true
  local freq = drawn_looks(layout_freq_time.build(p, { section = 1 }))
  local stereo = drawn_looks(layout_stereo_time.build(p, { section = 2 }))
  local shared = 0
  for name, l in pairs(freq) do
    if stereo[name] then
      shared = shared + 1
      assert(stereo[name] == l, ('%s is %s in one figure and %s in the other'):format(name, l, stereo[name]))
    end
  end
  assert(shared == 7, 'sources in both figures: ' .. shared)
end)

test('sources without a track color keep one fallback color in every figure', function()
  local p = looks_project()
  p.sources[2].hide_freq_time = true
  p.sources[3].hide_freq_snapshot = true
  p.sources[4].hide_holistic = true
  local want = {}
  for i, src in ipairs(p.sources) do
    for _, state in ipairs(src.states) do state.attrs.distance, state.unset.distance = 3, nil end
    local fill, stroke = palette.for_source(src, i)
    want[src.name] = { fill = fill, stroke = stroke }
  end
  for name, layout in pairs({ form = layout_form, spectrum = layout_freq, holistic = layout_holistic,
                              over_time = layout_freq_time, stereo = layout_stereo_time, loudness = layout_loudness }) do
    local n = 0
    for _, s in ipairs(find_all(layout.build(p, { section = 2 }), function(s) return (s.id or ''):match('^source:') end)) do
      local w = want[s.id:sub(8)]
      assert(s.stroke == w.stroke, name .. ': outline of ' .. s.id)
      assert(s.kind == 'polyline' or s.fill == w.fill, name .. ': fill of ' .. s.id)
      n = n + 1
    end
    assert(n >= 8, name .. ' draws the sources, got ' .. n)
  end
end)

-- ---------------------------------------------------------------- carry into the next section (pure)

local carry = dofile(bundle .. 'carry.lua')

test('carry finds the section around the cursor and the one after it', function()
  local secs = { { name = 'Intro', start = 0, finish = 10 }, { name = 'Verse', start = 10, finish = 20 },
                 { name = 'Outro', start = 25, finish = 30 } }
  local function at(t)
    local a, b = carry.sections_at(secs, t)
    return (a and a.name or '-') .. '>' .. (b and b.name or '-')
  end
  assert(at(0) == 'Intro>Verse' and at(9.9) == 'Intro>Verse', at(0))
  assert(at(10) == 'Verse>Outro', 'a cursor on a boundary is in the later section: ' .. at(10))
  assert(at(22) == '->-' and at(30) == '->-' and at(-1) == '->-', 'a gap or past the end is in no section')
  assert(at(27) == 'Outro>-', 'the last section has nowhere to go')
  assert(carry.sections_at({}, 0) == nil)
  -- A region inside another one: the inner one is current, and the next one after both.
  table.insert(secs, 2, { name = 'Pickup', start = 8, finish = 10 })
  assert(at(9) == 'Pickup>Verse', 'the region that started last wins: ' .. at(9))
end)

test('carry plans a span for each source sounding at the end, and never where one exists', function()
  local v1, v2 = { name = 'Verse 1', start = 10, finish = 20 }, { name = 'Verse 2', start = 20, finish = 40 }
  local function src(name, ...)
    local states = {}
    for _, s in ipairs({ ... }) do states[#states + 1] = { start = s[1], finish = s[2], id = s[3] } end
    return { name = name, states = states }
  end
  local project = { sources = {
    src('Vocals', { 10, 14, 'a' }, { 14, 20, 'b' }),
    src('Crosses', { 12, 30 }),
    src('Enters later', { 10, 20 }, { 25, 35 }),
    src('Only next', { 22, 30 }),
    src('Stopped', { 10, 16 }),
    src('Before', { 0, 8 }),
    src('Silent'),
    src('Short', { 12, 19.98 }),
    src('Over', { 12, 20.03 }),
    src('Stacked', { 10, 20, 'under' }, { 15, 20, 'over' }),
    src('Third', { 10, 20 }, { 39.97, 50 }),
  } }
  local plan = carry.plan(project, v1, v2)
  local got = {}
  for _, c in ipairs(plan.copies) do
    got[c.source.name] = ('%s %.2f-%.2f'):format(c.state.id or '?', c.start, c.finish)
  end
  assert(got['Vocals'] == 'b 20.00-40.00', tostring(got['Vocals']))
  assert(got['Short'] == '? 20.00-40.00', 'a hair short of the boundary still counts: ' .. tostring(got['Short']))
  assert(got['Over'] == '? 20.03-40.00', 'a hair over is butted up to, not overlapped: ' .. tostring(got['Over']))
  assert(got['Stacked'] == 'over 20.00-40.00', tostring(got['Stacked']))
  assert(got['Third'] == '? 20.00-39.97', 'stops where the following span starts: ' .. tostring(got['Third']))
  assert(#plan.copies == 5, 'copies: ' .. #plan.copies)
  assert(table.concat(plan.kept, ',') == 'Crosses,Enters later', 'kept: ' .. table.concat(plan.kept, ','))
  assert(table.concat(plan.stopped, ',') == 'Stopped', 'stopped: ' .. table.concat(plan.stopped, ','))
end)

-- ---------------------------------------------------------------- export (pure parts)

test('export makes file names safe on Windows and macOS', function()
  assert(export.safe_name('Verse 1') == 'Verse 1')
  assert(export.safe_name('Pre-Chorus: "big"?') == 'Pre-Chorus big', export.safe_name('Pre-Chorus: "big"?'))
  assert(export.safe_name('a/b\\c|d*e<f>g') == 'a b c d e f g')
  assert(export.safe_name('CON') == 'CON_' and export.safe_name('lpt1') == 'lpt1_' and export.safe_name('Console') == 'Console')
  assert(export.safe_name(' ...') == 'untitled' and export.safe_name(nil) == 'untitled')
  assert(export.safe_name('Intro.') == 'Intro', 'no trailing dot')
  local long = export.safe_name(string.rep('Café ', 30))
  assert(utf8.len(long) and utf8.len(long) <= export.MAX_NAME, 'cut on a character boundary')
end)

test('export recognizes its own files by name and contents', function()
  local name, body = 'Form chart.svg', '<svg>\n</svg>\n'
  local signed = export.sign(name, body)
  assert(signed:sub(1, #body) == body and signed:match('\n<!%-%- MUS 109 Mix Diagrams %x+ %-%->\n$'), signed)
  assert(export.is_own(name, signed))
  assert(not export.is_own('Form chart edited.svg', signed), 'a renamed copy')
  assert(not export.is_own(name, (signed:gsub('<svg>', '<svg >'))), 'an edited file')
  assert(not export.is_own(name, (signed:gsub('\n', '\r\n'))) and not export.is_own(name, signed .. '\n'), 'saved by another app')
  assert(not export.is_own(name, body) and not export.is_own(name, ''), 'an unsigned file')
end)

test('export asks for a saved project first', function()
  local unsaved = {}
  local fake = setmetatable({ EnumProjects = function(i) if i == 0 then return unsaved, '' end end },
    { __index = real })
  assert(export.project_dir(fake, unsaved) == nil)
  local dir, msg = export.diagram_dir(fake, unsaved)
  assert(dir == nil and msg:find('Save the project first', 1, true))
end)

-- ---------------------------------------------------------------- report page (pure)

local function base64_decode(s)
  local alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
  local out, buffer, bits = {}, 0, 0
  for c in s:gsub('=', ''):gmatch('.') do
    buffer, bits = ((buffer << 6) | (alphabet:find(c, 1, true) - 1)) & 0xFFFFFF, bits + 6
    if bits >= 8 then
      bits = bits - 8
      out[#out + 1] = string.char((buffer >> bits) & 255)
    end
  end
  return table.concat(out)
end

local function count(s, plain)
  local n, at = 0, 1
  while true do
    local i = s:find(plain, at, true)
    if not i then return n end
    n, at = n + 1, i + #plain
  end
end

test('report encodes base64 with padding and any bytes', function()
  for plain, coded in pairs({ [''] = '', f = 'Zg==', fo = 'Zm8=', foo = 'Zm9v', foobar = 'Zm9vYmFy' }) do
    assert(report.base64(plain) == coded, plain .. ' -> ' .. report.base64(plain))
  end
  local bytes = {}
  for i = 0, 255 do bytes[#bytes + 1] = string.char(i) end
  local all = table.concat(bytes) .. 'é'
  assert(base64_decode(report.base64(all)) == all)
end)

test('report reads a figure\'s heading and size from its SVG', function()
  local doc = layout_form.build(fire_project())
  doc.title = 'Form: "Fire" & <Rain>'
  local info = report.info(svg.render(doc))
  assert(info.title == doc.title, info.title)
  assert(info.width == tonumber(svg.num(doc.width)) and info.height == tonumber(svg.num(doc.height)))
  local bare = report.info('<svg xmlns="http://www.w3.org/2000/svg"><rect stroke-width="3"/></svg>')
  assert(bare.title == nil and bare.width == nil and bare.height == nil)
end)

test('report shows every figure in course order, embedded, with a download button', function()
  local project = freq_project()
  local form = svg.render(layout_form.build(project))
  local snap = svg.render(layout_freq.build_all(project)[1].doc)
  local mine = '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"></svg>'
  local page = report.render({
    { name = 'My "own" <figure> & co', svg = mine },
    { name = 'Stereo location 01 Intro', svg = mine },
    { name = 'Frequency spectrum 02 Verse', svg = snap },
    { name = 'Frequency spectrum 01 Intro', svg = snap },
    { name = 'Form chart', svg = form },
  }, { title = 'Fire & <Ice>' })
  assert(page:sub(1, 15) == '<!DOCTYPE html>' and page:find('<meta charset="utf-8">', 1, true))
  assert(page:find('<h1>Mix diagrams: Fire &amp; &lt;Ice&gt;</h1>', 1, true), 'song title, escaped')
  local at = 0
  for _, text in ipairs({ 'data-name="Form chart"', 'data-name="Frequency spectrum 01 Intro"',
                          'data-name="Frequency spectrum 02 Verse"', 'data-name="Stereo location 01 Intro"',
                          'data-name="My &quot;own&quot; &lt;figure&gt; &amp; co"' }) do
    local i = page:find(text, 1, true)
    assert(i and i > at, 'missing or out of order: ' .. text)
    at = i
  end
  assert(count(page, '>Download PNG</button>') == 5 and count(page, '<figure>') == 5)
  assert(count(page, '<h2>') == 4 and page:find('<h2>Other figures</h2>', 1, true))
  assert(page:find('<span class="caption">Form: Fire</span>', 1, true), 'the diagram heading is the caption')
  assert(page:find('<span class="caption">My &quot;own&quot; &lt;figure&gt; &amp; co</span>', 1, true),
    'a figure with no heading is captioned with its file name')
  local embedded = page:match('src="data:image/svg%+xml;base64,([%w%+/=]+)"')
  assert(base64_decode(embedded) == form, 'the whole SVG is inside the page')
  assert(page:find('const SCALE = 2;', 1, true) and page:find('toBlob', 1, true))
  -- Opened from disk with no network: nothing may be loaded from anywhere else.
  for _, outside in ipairs({ '<script src', '<link', '@import', 'url(http', 'src="http', 'href="', 'fetch(' }) do
    assert(not page:find(outside, 1, true), 'the page refers outside itself: ' .. outside)
  end
  write_file('report.html', page)
end)

test('report says so when there are no figures', function()
  local page = report.render({}, { title = '' })
  assert(page:find('No figures yet', 1, true) and page:find('<h1>Mix diagrams</h1>', 1, true))
  assert(not page:find('<figure>', 1, true))
end)

test('report orders every kind of figure the panel exports', function()
  local known = {}
  for _, kind in ipairs(report.KINDS) do known[kind] = true end
  for _, name in ipairs({ actions.FORM_FILE, actions.FREQ_PREFIX, actions.FREQ_TIME_PREFIX,
                          actions.HOLISTIC_PREFIX, actions.STEREO_PREFIX, actions.LOUDNESS_PREFIX,
                          actions.CONTOUR_PREFIX }) do
    assert(known[name], 'report.KINDS is missing ' .. name)
  end
end)

-- ---------------------------------------------------------------- span editor geometry (pure)

local function near(a, b, eps) return math.abs(a - b) < (eps or 1e-6) end

test('editor arc maps angles both ways', function()
  local x, y = geom.arc_point(100, 100, 50, 0)
  assert(near(x, 100) and near(y, 50), 'straight ahead should be up')
  x, y = geom.arc_point(100, 100, 50, 30)
  assert(x > 100 and y < 100, '30 degrees should be up and right')
  assert(near(geom.angle_at(100, 100, 100, 40), 0))
  assert(near(geom.angle_at(100, 100, 60, 60), -45) and near(geom.angle_at(100, 100, 130, 70), 45))
  assert(geom.angle_at(100, 100, 0, 150) == -45 and geom.angle_at(100, 100, 300, 101) == 45, 'below the listener clamps to the edges')
  assert(near(geom.imgui_angle(0), -math.pi / 2))
end)

test('editor stereo ranges snap and keep a minimum width', function()
  local lo, hi = geom.pan_range(10.4, -20.2)
  assert(lo == -20 and hi == 10, ('%s %s'):format(lo, hi))
  lo, hi = geom.pan_range(5, 5)
  assert(lo == 4 and hi == 6)
  lo, hi = geom.pan_range(45, 45)
  assert(lo == 43 and hi == 45)
  assert(geom.fmt_angle(-20) == '20° L' and geom.fmt_angle(0) == 'C' and geom.fmt_angle(12.6) == '13° R')
  assert(geom.fmt_pan(-30, 30) == '30° L to 30° R (60° wide)' and geom.fmt_pan(4, 6) == 'point image at 5° R')
end)

test('editor frequency axis is logarithmic and snaps to round numbers', function()
  assert(near(geom.freq_x(20, 0, 300), 0) and near(geom.freq_x(20000, 0, 300), 300))
  assert(near(geom.freq_x(math.sqrt(20 * 20000), 0, 300), 150), 'geometric middle should sit at the center')
  assert(near(geom.freq_at(geom.freq_x(440, 10, 390), 10, 390), 440, 1e-6))
  assert(geom.nice_freq(187) == 190 and geom.nice_freq(1234) == 1200 and geom.nice_freq(47.3) == 47)
  assert(geom.nice_freq(5) == 20 and geom.nice_freq(25000) == 20000)
  local lo, hi = geom.freq_range(5000, 100)
  assert(lo == 100 and hi == 5000)
  lo, hi = geom.freq_range(1000, 1000)
  assert(lo == 890 and hi == 1100, ('click range %s-%s'):format(lo, hi))
  assert(geom.fmt_freq(1300) == '1.3 kHz' and geom.fmt_freq(20000) == '20 kHz' and geom.fmt_freq(190) == '190 Hz')
  assert(geom.band_span(150, 4000) == 'Low to High' and geom.band_span(300, 1000) == 'Mid')
  assert(geom.rgba('#b85450', 1) == 0xb85450ff and geom.rgba('#000000', 0) == 0)
end)

-- ---------------------------------------------------------------- model (scratch project tab)

-- Scratch projects are opened from a fresh file in tests/tmp, in a new tab. Having a
-- file path lets Main_SaveProject save in place, which clears the unsaved state, so
-- closing the tab never prompts. (Main_SaveProjectEx writes a copy and leaves the
-- project marked unsaved.) The project that was open before is left untouched.
local scratch_count = 0
local function open_scratch(label)
  scratch_count = scratch_count + 1
  local path = ('%sscratch-%02d-%s.rpp'):format(tmpdir, scratch_count, label)
  local f = assert(io.open(path, 'w'))
  f:write('<REAPER_PROJECT 0.1 "7.0" 0\n>\n')
  f:close()
  local before = real.EnumProjects(-1)
  real.Main_OnCommand(40859, 0) -- New project tab
  real.Main_openProject('noprompt:' .. path)
  local proj = real.EnumProjects(-1)
  assert(proj ~= before, 'could not open a scratch project tab')
  return proj, before
end

-- Never raises. Leaves the tab open (and says so) rather than risk a save prompt.
local function close_scratch(proj, before)
  if not real.ValidatePtr(proj, 'ReaProject*') then return 'scratch project was closed by something else' end
  real.SelectProjectInstance(proj)
  real.Main_SaveProject(proj, false)
  if real.IsProjectDirty(proj) ~= 0 then return 'scratch project still unsaved after save; tab left open' end
  real.Main_OnCommand(40860, 0) -- Close current project tab
  if real.ValidatePtr(before, 'ReaProject*') then real.SelectProjectInstance(before) end
  return nil
end

local function in_scratch_project(name, fn)
  test(name, function()
    local proj, before = open_scratch('model')
    local ok, err = pcall(fn, proj)
    local close_err = close_scratch(proj, before)
    if not ok then error(err, 0) end
    if close_err then error(close_err, 0) end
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
  local full = { pan_l = -12.5, pan_r = 8, pan_l_end = -5, pan_r_end = 20, distance = 1, freq_lo = 180, freq_hi = 4200,
                 density = 4, dynamic = 'f' }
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
  model.add_section(r, proj, 'Bridge', r.TimeMap2_beatsToTime(proj, 0, 8), r.TimeMap2_beatsToTime(proj, 0, 12))
  local bridge = model.read(r, proj).sections[3]
  assert(bridge.name == 'Bridge' and bridge.start_measure == 9 and bridge.end_measure == 12,
    ('bridge measures %s-%s'):format(bridge.start_measure, bridge.end_measure))
  -- Barlines of measures 9-12 plus the closing one at 13, in time order.
  assert(#bridge.barlines == 5 and bridge.barlines[1].measure == 9 and bridge.barlines[5].measure == 13,
    'barlines: ' .. #bridge.barlines)
  assert(math.abs(bridge.barlines[1].time - bridge.start) < 1e-6 and math.abs(bridge.barlines[5].time - bridge.finish) < 1e-6)
  for i = 2, #bridge.barlines do assert(bridge.barlines[i].time > bridge.barlines[i - 1].time) end
  local fallback = model.read(r, proj).title
  assert(fallback and fallback:match('^scratch%-%d+%-model$'), 'title should fall back to the file name, got ' .. tostring(fallback))
  model.set_setting(r, proj, 'title', 'Fire')
  assert(model.read(r, proj).title == 'Fire')
  local t = r.TimeMap2_beatsToTime(proj, 0, 3) -- start of the 4th measure
  local measure, beat = model.measure_at(r, proj, t)
  assert(measure == 4 and math.abs(beat - 1) < 1e-6, ('measure %s beat %s'):format(measure, beat))
  assert(model.read(r, proj).timebase == 'time')
  model.set_setting(r, proj, 'timebase', 'measures')
  assert(model.read(r, proj).timebase == 'measures')
end)

-- ---------------------------------------------------------------- actions (scratch project tab)

local function names(proj)
  local out = {}
  for _, s in ipairs(model.read(real, proj).sources) do out[#out + 1] = s.name .. '/' .. (s.tier or '-') end
  return table.concat(out, ',')
end

local function source_named(proj, name)
  for _, s in ipairs(model.read(real, proj).sources) do if s.name == name then return s end end
end

in_scratch_project('actions add sources as single undo steps', function(proj)
  local r = real
  local ok, msg = actions.add_source(r, proj, '   ')
  assert(not ok and msg:find('name'), 'blank name should be refused')
  assert(actions.create_root(r, proj))
  assert(actions.add_source(r, proj, ' Vocals ', { color = '#b85450' }))
  assert(names(proj) == 'Vocals/-', names(proj))
  local undo_label = r.Undo_CanUndo2(proj)
  assert(undo_label == 'MUS 109: Add source', 'undo label: ' .. tostring(undo_label))
  r.Undo_DoUndo2(proj)
  assert(names(proj) == '', 'undo should remove the source, got ' .. names(proj))
  r.Undo_DoRedo2(proj)
  assert(names(proj) == 'Vocals/-')
end)

in_scratch_project('actions rename, recolor, move between tiers and remove sources', function(proj)
  local r = real
  assert(actions.add_source(r, proj, 'Kick', { tier = 'Drums' }))
  assert(actions.add_source(r, proj, 'Snare', { tier = 'Drums' }))
  assert(actions.add_source(r, proj, 'Guitar'))
  assert(actions.add_tier(r, proj, 'Keys'))
  local guitar = source_named(proj, 'Guitar')
  model.add_state(r, guitar.track, 4, 9, { pan_l = -30, pan_r = -20, freq_lo = 150, freq_hi = 5000, dynamic = 'f' })
  model.add_state(r, guitar.track, 12, 20, { distance = 2 })
  assert(actions.rename_source(r, proj, guitar.track, 'Guitar 1'))
  assert(actions.set_source_color(r, proj, guitar.track, '#6c8ebf'))
  local ok, _, moved = actions.set_source_tier(r, proj, guitar.track, 'Keys')
  assert(ok and moved, 'move failed')
  assert(names(proj) == 'Kick/Drums,Snare/Drums,Guitar 1/Keys', names(proj))
  local g = source_named(proj, 'Guitar 1')
  assert(g.color == '#6c8ebf' and #g.states == 2, 'color or spans lost in the move')
  assert(g.states[1].attrs.pan_l == -30 and g.states[1].attrs.dynamic == 'f' and g.states[2].attrs.distance == 2,
    'attributes lost in the move')
  assert(depth_sum(proj) == 0, 'depths unbalanced after move: ' .. depth_sum(proj))
  -- Moving the only source out of a tier removes the empty tier.
  assert(actions.set_source_tier(r, proj, g.track, nil))
  assert(names(proj) == 'Kick/Drums,Snare/Drums,Guitar 1/-', names(proj))
  local tiers = model.read(r, proj).tiers
  assert(#tiers == 1 and tiers[1] == 'Drums', 'empty Keys tier should be gone: ' .. table.concat(tiers, ','))
  assert(actions.remove_source(r, proj, source_named(proj, 'Kick').track, 'Kick'))
  assert(actions.remove_source(r, proj, source_named(proj, 'Snare').track, 'Snare'))
  assert(names(proj) == 'Guitar 1/-' and #model.read(r, proj).tiers == 0, names(proj))
  assert(depth_sum(proj) == 0, 'depths unbalanced after removals: ' .. depth_sum(proj))
  r.Undo_DoUndo2(proj)
  assert(names(proj) == 'Snare/Drums,Guitar 1/-', 'undo remove: ' .. names(proj))
end)

in_scratch_project('actions add, edit and delete sections', function(proj)
  local r = real
  r.GetSet_LoopTimeRange2(proj, true, false, 0, 0, false)
  local ok, msg = actions.add_section_from_selection(r, proj, 'Intro')
  assert(not ok and msg:find('select'), 'no time selection should be refused')
  r.GetSet_LoopTimeRange2(proj, true, false, 0, 12, false)
  assert(not (actions.add_section_from_selection(r, proj, '')))
  assert(actions.add_section_from_selection(r, proj, 'Intro'))
  r.GetSet_LoopTimeRange2(proj, true, false, 12, 40, false)
  assert(actions.add_section_from_selection(r, proj, 'Verse 1', '#3366cc'))
  local s = model.read(r, proj).sections
  assert(#s == 2 and s[2].name == 'Verse 1' and s[2].start == 12 and s[2].finish == 40 and s[2].color == '#3366cc')
  -- s[1] is deliberately reused after the rename: a stale copy must not undo the edit.
  assert(actions.rename_section(r, proj, s[1], 'Introduction'))
  assert(actions.set_section_color(r, proj, s[1], '#d6b656'))
  r.GetSet_LoopTimeRange2(proj, true, false, 2, 12, false)
  assert(actions.set_section_to_selection(r, proj, model.read(r, proj).sections[1]))
  s = model.read(r, proj).sections
  assert(s[1].name == 'Introduction' and s[1].color == '#d6b656' and s[1].start == 2 and s[1].finish == 12,
    ('section 1: %s %s %s-%s'):format(s[1].name, tostring(s[1].color), s[1].start, s[1].finish))
  actions.select_section(r, proj, s[2])
  local a, b = r.GetSet_LoopTimeRange2(proj, false, false, 0, 0, false)
  assert(a == 12 and b == 40 and r.GetCursorPositionEx(proj) == 12)
  assert(actions.delete_section(r, proj, s[1]))
  assert(#model.read(r, proj).sections == 1)
  assert(actions.set_title(r, proj, 'Fire') and model.read(r, proj).title == 'Fire')
  assert(actions.set_timebase(r, proj, 'measures') and model.read(r, proj).timebase == 'measures')
end)

in_scratch_project('undo restores the song title and timebase without creating tracks', function(proj)
  local r = real
  assert(r.CountTracks(proj) == 0)
  local initial_count = r.GetProjectStateChangeCount(proj)
  assert(actions.set_title(r, proj, 'Fire'))
  assert(model.get_setting(r, proj, 'title', '') == 'Fire')
  local changed_count = r.GetProjectStateChangeCount(proj)
  assert(changed_count ~= initial_count, 'the panel would not re-read a title change')
  r.Undo_DoUndo2(proj)
  local undone_title = model.get_setting(r, proj, 'title', '')
  assert(r.GetProjectStateChangeCount(proj) ~= changed_count, 'the panel would not re-read an undone title')
  r.Undo_DoRedo2(proj)
  assert(model.get_setting(r, proj, 'title', '') == 'Fire', 'redo did not restore the title')
  r.Undo_DoUndo2(proj)
  assert(actions.set_timebase(r, proj, 'measures'))
  assert(model.get_setting(r, proj, 'timebase', 'time') == 'measures')
  r.Undo_DoUndo2(proj)
  local undone_timebase = model.get_setting(r, proj, 'timebase', 'time')
  assert(undone_title == '' and undone_timebase == 'time',
    ('undo left title=%q and timebase=%q'):format(undone_title, undone_timebase))
  assert(r.CountTracks(proj) == 0, 'changing settings must not create tracks')
end)

in_scratch_project('unlabeled figure options stay independent of a title undo', function(proj)
  local r = real
  assert(actions.set_title(r, proj, 'Fire'))
  model.set_setting(r, proj, 'freq_panels', 'tiers')
  assert(actions.saved_panels(r, proj, 'freq_panels') == 'tiers')
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Set song title',
    'a figure option created an undo step: ' .. tostring(r.Undo_CanUndo2(proj)))
  r.Undo_DoUndo2(proj)
  assert(model.get_setting(r, proj, 'title', '') == '')
  assert(actions.saved_panels(r, proj, 'freq_panels') == 'tiers', 'title undo also changed a figure option')
end)

in_scratch_project('old project settings survive and the first edit undoes to their values', function(proj)
  local r = real
  model.add_section(r, proj, 'Intro', 0, 20)
  model.add_section(r, proj, 'Verse', 20, 40)
  local sections = model.read(r, proj).sections
  local old = { title = 'Old song', timebase = 'measures', freq_panels = 'tiers',
                stereo_panels = 'tiers', loudness_panels = 'tiers' }
  for _, key in ipairs({ 'freq_time', 'stereo_time', 'loudness', 'contour' }) do
    old[key .. '_cover'] = 'range'
    old[key .. '_from'] = tostring(sections[1].number)
    old[key .. '_to'] = tostring(sections[2].number)
  end
  for key, value in pairs(old) do r.SetProjExtState(proj, model.EXT_SECTION, key, value) end
  assert(model.read(r, proj).title == 'Old song' and model.read(r, proj).timebase == 'measures')
  for _, key in ipairs({ 'freq_panels', 'stereo_panels', 'loudness_panels' }) do
    assert(actions.saved_panels(r, proj, key) == 'tiers', key .. ' was lost')
  end
  for _, key in ipairs({ 'freq_time', 'stereo_time', 'loudness', 'contour' }) do
    local cover, from, to = actions.saved_cover(r, proj, sections, key)
    assert(cover == 'range' and from == 1 and to == 2, key .. ' cover was lost')
  end

  assert(actions.set_title(r, proj, 'New song'))
  r.Undo_DoUndo2(proj)
  assert(model.get_setting(r, proj, 'title', '') == 'Old song', 'undo did not restore the legacy title')
  assert(actions.set_title(r, proj, '  '))
  assert(model.get_setting(r, proj, 'title', '') == '', 'a cleared title must not fall back to the legacy title')
  r.Undo_DoUndo2(proj)
  assert(model.get_setting(r, proj, 'title', '') == 'Old song', 'undo of a clear did not restore the legacy title')
  assert(actions.set_timebase(r, proj, 'time'))
  r.Undo_DoUndo2(proj)
  assert(model.get_setting(r, proj, 'timebase', 'time') == 'measures', 'undo did not restore the legacy timebase')
end)

in_scratch_project('actions mark, split and set values on spans', function(proj)
  local r = real
  assert(actions.add_source(r, proj, 'Vocals'))
  assert(actions.add_source(r, proj, 'Keys'))
  local vocals, keys = source_named(proj, 'Vocals'), source_named(proj, 'Keys')
  r.GetSet_LoopTimeRange2(proj, true, false, 0, 0, false)
  assert(not actions.mark_span(r, proj, vocals.track, 'Vocals'), 'no time selection should be refused')
  r.GetSet_LoopTimeRange2(proj, true, false, 10, 30, false)
  local ok, _, item = actions.mark_span(r, proj, vocals.track, 'Vocals')
  assert(ok and item and r.CountSelectedMediaItems(proj) == 1 and r.GetSelectedMediaItem(proj, 0) == item)
  local st = model.read_state(r, item)
  assert(st.start == 10 and st.finish == 30 and st.unset.pan_l and st.unset.dynamic, 'a new span starts with nothing set')
  r.GetSet_LoopTimeRange2(proj, true, false, 5, 25, false)
  local _, _, keys_item = actions.mark_span(r, proj, keys.track, 'Keys')
  assert(actions.set_span_values(r, proj, { item, keys_item }, { pan_l = -20, pan_r = 10, dynamic = 'f' }))
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Set span values')
  for _, it in ipairs({ item, keys_item }) do
    local s = model.read_state(r, it)
    assert(s.attrs.pan_l == -20 and s.attrs.pan_r == 10 and s.attrs.dynamic == 'f' and s.unset.freq_lo)
  end
  assert(actions.set_span_values(r, proj, { item }, { freq_lo = 200, freq_hi = 5000, density = 4 }))
  assert(not actions.split_span(r, proj, item, 40), 'cursor outside the span should be refused')
  local split_ok, _, right = actions.split_span(r, proj, item, 18)
  assert(split_ok and right, 'split failed')
  local left_state, right_state = model.read_state(r, item), model.read_state(r, right)
  assert(left_state.finish == 18 and right_state.start == 18 and right_state.finish == 30)
  for _, k in ipairs({ 'pan_l', 'pan_r', 'dynamic', 'freq_lo', 'freq_hi', 'density' }) do
    assert(right_state.attrs[k] == left_state.attrs[k] and not right_state.unset[k], 'split lost ' .. k)
  end
  assert(right_state.unset.distance, 'values that were unset should stay unset')
  assert(r.CountSelectedMediaItems(proj) == 1 and r.GetSelectedMediaItem(proj, 0) == right, 'right part should be selected')
  assert(actions.set_span_values(r, proj, { right }, { dynamic = false }))
  assert(model.read_state(r, right).unset.dynamic and model.read_state(r, item).attrs.dynamic == 'f')
  assert(#source_named(proj, 'Vocals').states == 2)

  -- Splitting a gradual pan cuts it where the image is at the cursor.
  assert(actions.set_span_values(r, proj, { right }, { pan_l = -20, pan_r = 0, pan_l_end = 10, pan_r_end = 30 }))
  local _, _, last = actions.split_span(r, proj, right, 21) -- 3 s into a 12 s move: a quarter of the way
  local a, b = model.read_state(r, right), model.read_state(r, last)
  assert(a.attrs.pan_l == -20 and a.attrs.pan_l_end == -12.5 and a.attrs.pan_r_end == 7.5, 'left part ends where the cut is')
  assert(b.attrs.pan_l == -12.5 and b.attrs.pan_r == 7.5 and b.attrs.pan_l_end == 10 and b.attrs.pan_r_end == 30,
    'right part starts there and keeps the end')
  assert(actions.set_span_values(r, proj, { last }, { pan_l_end = false, pan_r_end = false }))
  local still = model.read_state(r, last)
  assert(not attrs.moves(still.attrs, still.unset), 'clearing the end position stops the move')
end)

in_scratch_project('actions choose sources per figure, undoably, and keep the choices across tier moves', function(proj)
  local r = real
  assert(actions.add_source(r, proj, 'Vocals'))
  assert(actions.add_source(r, proj, 'Pad'))
  local pad = source_named(proj, 'Pad')
  assert(not pad.hide_freq_time, 'sources start out included')
  assert(actions.set_in_freq_time(r, proj, { pad.track }, false))
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Choose over-time sources')
  assert(source_named(proj, 'Pad').hide_freq_time and not source_named(proj, 'Vocals').hide_freq_time)
  assert(actions.set_source_tier(r, proj, source_named(proj, 'Pad').track, 'Keys'))
  assert(source_named(proj, 'Pad').hide_freq_time, 'the choice should survive a tier move')
  r.Undo_DoUndo2(proj) -- undo the tier move
  r.Undo_DoUndo2(proj) -- undo hiding
  assert(not source_named(proj, 'Pad').hide_freq_time)
  local all = { source_named(proj, 'Vocals').track, source_named(proj, 'Pad').track }
  assert(actions.set_in_freq_time(r, proj, all, false))
  assert(source_named(proj, 'Vocals').hide_freq_time and source_named(proj, 'Pad').hide_freq_time)
  assert(actions.set_in_freq_time(r, proj, all, true))
  assert(not source_named(proj, 'Vocals').hide_freq_time and not source_named(proj, 'Pad').hide_freq_time)
  -- Stereo location keeps its own choice.
  assert(actions.set_in_stereo_time(r, proj, { source_named(proj, 'Pad').track }, false))
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Choose stereo location sources')
  assert(source_named(proj, 'Pad').hide_stereo_time and not source_named(proj, 'Pad').hide_freq_time,
    'hiding from stereo location leaves frequency over time alone')
  assert(actions.set_in_freq_time(r, proj, all, false))
  assert(not source_named(proj, 'Vocals').hide_stereo_time, 'and the other way round')
  assert(actions.set_in_stereo_time(r, proj, all, true))
  assert(not source_named(proj, 'Pad').hide_stereo_time)
  -- Loudness balance keeps its own choice too, and every choice survives a tier move.
  assert(actions.set_in_loudness(r, proj, { source_named(proj, 'Pad').track }, false))
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Choose loudness balance sources')
  assert(source_named(proj, 'Pad').hide_loudness and not source_named(proj, 'Pad').hide_stereo_time
    and not source_named(proj, 'Vocals').hide_loudness)
  assert(actions.set_in_stereo_time(r, proj, { source_named(proj, 'Pad').track }, false))
  pad = source_named(proj, 'Pad')
  assert(not pad.hide_freq_snapshot and not pad.hide_holistic, 'the per-section figures still include Pad')
  assert(actions.set_in_freq_snapshot(r, proj, { pad.track }, false))
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Choose frequency spectrum sources')
  assert(not source_named(proj, 'Pad').hide_holistic)
  assert(actions.set_in_holistic(r, proj, { pad.track }, false))
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Choose holistic environment sources')
  assert(actions.set_source_tier(r, proj, source_named(proj, 'Pad').track, 'Synths'))
  local moved = source_named(proj, 'Pad')
  assert(moved.tier == 'Synths' and moved.hide_loudness and moved.hide_stereo_time and moved.hide_freq_time
    and moved.hide_freq_snapshot and moved.hide_holistic,
    'every figure\'s choice should survive a tier move')
  assert(actions.set_in_freq_snapshot(r, proj, { moved.track }, true))
  moved = source_named(proj, 'Pad')
  assert(not moved.hide_freq_snapshot and moved.hide_holistic and moved.hide_freq_time)
  assert(actions.set_in_holistic(r, proj, { moved.track }, true))
  moved = source_named(proj, 'Pad')
  assert(not moved.hide_holistic and moved.hide_stereo_time and moved.hide_loudness)
  r.Undo_DoUndo2(proj)
  assert(source_named(proj, 'Pad').hide_holistic)
  r.Undo_DoUndo2(proj)
  assert(source_named(proj, 'Pad').hide_freq_snapshot)
end)

in_scratch_project('actions carry states into the next section as one undo step', function(proj)
  local r = real
  for _, n in ipairs({ 'Vocals', 'Keys', 'Bass', 'Toms', 'Pad' }) do assert(actions.add_source(r, proj, n)) end
  local function track(n) return source_named(proj, n).track end
  local ok, msg = actions.carry_states(r, proj, 12)
  assert(not ok and msg:find('Sections tab'), 'no sections: ' .. msg)
  model.add_section(r, proj, 'Verse 1', 10, 20)
  model.add_section(r, proj, 'Verse 2', 20, 40)
  model.add_section(r, proj, 'Outro', 40, 50)
  ok, msg = actions.carry_states(r, proj, 5)
  assert(not ok and msg:find('edit cursor'), 'outside every section: ' .. msg)
  ok, msg = actions.carry_states(r, proj, 45)
  assert(not ok and msg:find('last section'), msg)
  ok, msg = actions.carry_states(r, proj, 12)
  assert(not ok and msg:find('Nothing plays at the end of Verse 1'), msg)

  model.add_state(r, track('Vocals'), 10, 14, { distance = 5, dynamic = 'p' })
  model.add_state(r, track('Vocals'), 14, 20, { freq_lo = 200, freq_hi = 5000, distance = 1, dynamic = 'f' })
  local keys = model.add_state(r, track('Keys'), 12, 26, { distance = 3 }) -- already crosses into Verse 2
  model.add_state(r, track('Bass'), 10, 20, { distance = 4 })
  local bass_later = model.add_state(r, track('Bass'), 30, 35, { distance = 2 })
  model.add_state(r, track('Toms'), 10, 16, { distance = 2 })               -- stops early
  model.add_state(r, track('Pad'), 15, 20, { pan_l = -20, pan_r = 0, pan_l_end = 10, pan_r_end = 30 })
  r.Undo_OnStateChange2(proj, 'test setup') -- so undo returns here, not to before these spans
  local function total()
    return r.CountMediaItems(proj)
  end
  local before = total()
  ok, msg = actions.carry_states(r, proj, 12, track('Vocals'))
  assert(ok, msg)
  assert(msg == 'Carried Vocals and Pad from Verse 1 into Verse 2. Change only what is different there.'
    .. ' Already marked in Verse 2, so left alone: Keys and Bass. Stopped before Verse 1 ends, so not carried: Toms.', msg)
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Carry states into next section', tostring(r.Undo_CanUndo2(proj)))
  assert(total() == before + 2, 'items added: ' .. (total() - before))

  local vocals = source_named(proj, 'Vocals').states
  local new = vocals[3]
  assert(#vocals == 3 and new.start == 20 and new.finish == 40, 'the new span covers Verse 2')
  assert(new.attrs.freq_lo == 200 and new.attrs.freq_hi == 5000 and new.attrs.distance == 1 and new.attrs.dynamic == 'f',
    'values come from the span at the end of Verse 1')
  assert(new.unset.pan_l and new.unset.density, 'unset values stay unset')
  local shown = timeline.merge_spans(vocals)
  assert(#shown == 1 and shown[1].start == 10 and shown[1].finish == 40, 'no gap where the sections meet')
  local pad = source_named(proj, 'Pad').states[2]
  assert(pad.attrs.pan_l == 10 and pad.attrs.pan_r == 30, 'a moving image starts where it ended up')
  assert(not attrs.moves(pad.attrs, pad.unset) and pad.unset.pan_l_end and pad.unset.pan_r_end, 'and stays there')
  assert(r.CountSelectedMediaItems(proj) == 1 and r.GetSelectedMediaItem(proj, 0) == new.item,
    'only the carried span of the source being worked on is selected')

  -- What was already there is untouched.
  local k, b = model.read_state(r, keys), model.read_state(r, bass_later)
  assert(k.start == 12 and k.finish == 26 and k.attrs.distance == 3, 'Keys changed')
  assert(b.start == 30 and b.finish == 35 and b.attrs.distance == 2, 'Bass changed')
  assert(#source_named(proj, 'Keys').states == 1 and #source_named(proj, 'Bass').states == 2)

  r.Undo_DoUndo2(proj)
  assert(total() == before, 'one undo removes every carried span')
  r.Undo_DoRedo2(proj)
  assert(total() == before + 2)
  local again = source_named(proj, 'Vocals').states[3]
  assert(again.attrs.dynamic == 'f' and not again.unset.dynamic, 'redo keeps the values')

  -- Pressing it again adds nothing and records no undo step.
  assert(actions.set_span_values(r, proj, { again.item }, { dynamic = 'ff' }))
  ok, msg = actions.carry_states(r, proj, 12)
  assert(not ok and msg:find('Nothing to carry: Verse 2 already has spans for'), msg)
  assert(total() == before + 2 and r.Undo_CanUndo2(proj) == 'MUS 109: Set span values')
  assert(model.read_state(r, again.item).attrs.dynamic == 'ff')

  -- On the boundary the cursor is in Verse 2, so this goes on into the Outro. Nothing is
  -- selected when the source being worked on isn't carried.
  ok, msg = actions.carry_states(r, proj, 20, track('Toms'))
  assert(ok and msg:find('from Verse 2 into Outro'), msg)
  local out = source_named(proj, 'Vocals').states[4]
  assert(out.start == 40 and out.finish == 50 and out.attrs.dynamic == 'ff', 'carries the edited value on')
  assert(r.CountSelectedMediaItems(proj) == 0)
end)

local function file_text(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local t = f:read('a')
  f:close()
  return t
end

in_scratch_project('actions export the form chart, frequency, stereo location, holistic and loudness balance figures', function(proj)
  local r = real
  local dir = export.project_dir(r, proj) .. export.sep(r) .. export.FOLDER
  r.RecursiveCreateDirectory(dir, 0)
  -- Files the tool didn't write must survive a re-export.
  for _, name in ipairs({ 'notes.txt', 'My own figure.svg' }) do
    local f = assert(io.open(dir .. export.sep(r) .. name, 'w')); f:write('keep'); f:close()
  end
  local vocals = model.add_source(r, proj, 'Vocals')
  local bass = model.add_source(r, proj, 'Bass')
  local pad = model.add_source(r, proj, 'Pad')
  model.add_state(r, vocals, 0, 40, { freq_lo = 250, freq_hi = 5000 })
  model.add_state(r, bass, 10, 40, { freq_lo = 40, freq_hi = 200 })
  model.add_state(r, pad, 20, 40) -- plays in Verse 1 with no range
  model.add_section(r, proj, 'Intro', 0, 20)
  model.add_section(r, proj, 'Verse 1: big', 20, 40)

  local ok, msg, info = actions.export_form(r, proj)
  assert(ok, msg)
  assert(#info.files == #export.FORMATS and info.files[1]:sub(-14) == 'Form chart.svg', info.files[1])
  assert((file_text(info.files[1]) or ''):sub(1, 5) == '<?xml', 'form chart file missing or not SVG')
  assert((file_text(info.files[2]) or ''):sub(1, 7) == '<mxfile' and info.files[2]:sub(-17) == 'Form chart.drawio',
    'form chart .drawio missing')

  ok, msg, info = actions.export_frequency(r, proj, { panels = 'single' })
  assert(ok, msg)
  assert(#info.files == 2 * #export.FORMATS, 'expected 2 figures in each format, got ' .. #info.files .. ' files')
  local sep = export.sep(r)
  local first, second = dir .. sep .. 'Frequency spectrum 01 Intro.svg', dir .. sep .. 'Frequency spectrum 02 Verse 1 big.svg'
  assert(file_text(first) and file_text(second), 'figure files not where expected')
  assert(file_text(second):find('>Bass<', 1, true) and file_text(second):find('Pad', 1, true), 'Verse 1 figure content')
  assert(#info.missing == 1 and info.missing[1] == 'Pad' and msg:find('Pad (Verse 1: big)', 1, true), msg)

  -- Rename a section and re-export: the stale figure goes, others' files stay.
  model.update_section(r, proj, model.read(r, proj).sections[2], { name = 'Chorus' })
  assert(actions.export_frequency(r, proj, { panels = 'tiers' }))
  assert(not file_text(second), 'stale figure for the old section name should be removed')
  assert(not file_text((second:gsub('%.svg$', '.drawio'))), 'stale .drawio for the old section name should be removed')
  assert(file_text(dir .. sep .. 'Frequency spectrum 02 Chorus.drawio'))
  assert(file_text(dir .. sep .. 'Frequency spectrum 02 Chorus.svg'))
  assert(file_text(dir .. sep .. 'notes.txt') == 'keep' and file_text(dir .. sep .. 'My own figure.svg') == 'keep')

  -- Frequency over time: its own files, and the two kinds don't clean up each other.
  ok, msg, info = actions.export_frequency_time(r, proj)
  assert(ok, msg)
  assert(#info.files == 2 * #export.FORMATS and msg:find('frequency over time figures', 1, true), msg)
  assert(file_text(dir .. sep .. 'Frequency over time 01 Intro.svg') and file_text(dir .. sep .. 'Frequency over time 02 Chorus.drawio'))
  assert(file_text(dir .. sep .. 'Frequency spectrum 02 Chorus.svg'), 'snapshots must survive an over-time export')
  assert(actions.export_frequency(r, proj, { panels = 'single' }))
  assert(file_text(dir .. sep .. 'Frequency over time 02 Chorus.svg'), 'over-time figures must survive a snapshot export')

  -- Whole song and a run of sections: one figure each, named for what it covers, and
  -- neither kind clears the other or the per-section figures.
  ok, msg, info = actions.export_frequency_time(r, proj, { cover = 'song' })
  assert(ok and #info.files == #export.FORMATS and msg:find('Saved 1 frequency over time figure', 1, true), msg)
  assert(file_text(dir .. sep .. 'Frequency over time - whole song.svg'), 'whole-song figure')
  ok, msg = actions.export_frequency_time(r, proj, { cover = 'range', from = 1, to = 2 })
  assert(ok, msg)
  assert(file_text(dir .. sep .. 'Frequency over time - Intro to Chorus.drawio'), 'chosen-sections figure')
  assert(file_text(dir .. sep .. 'Frequency over time - whole song.svg'), 'a range export keeps the whole-song figure')
  assert(file_text(dir .. sep .. 'Frequency over time 01 Intro.svg'), 'per-section figures survive')
  assert(actions.export_frequency_time(r, proj))
  assert(file_text(dir .. sep .. 'Frequency over time - Intro to Chorus.svg'), 'a per-section export keeps chosen-sections figures')

  -- Stereo location: Vocals and Bass have no position yet, so the message names them.
  ok, msg, info = actions.export_stereo(r, proj)
  assert(ok and #info.files == 2 * #export.FORMATS and msg:find('Saved 2 stereo location figures', 1, true), msg)
  assert(msg:find('No stereo location set yet for: Vocals (Intro, Chorus); Bass (Intro, Chorus); Pad (Chorus)', 1, true), msg)
  for _, s in ipairs(model.read(r, proj).sources) do
    if s.name == 'Vocals' then model.write_attrs(r, s.states[1].item, { pan_l = -5, pan_r = 5 }) end
  end
  ok, msg, info = actions.export_stereo(r, proj, { cover = 'song', panels = 'tiers' })
  assert(ok and #info.files == #export.FORMATS and msg:find('Saved 1 stereo location figure', 1, true), msg)
  local song = file_text(dir .. sep .. 'Stereo location - whole song.svg') or ''
  assert(song:find('Stereo Location', 1, true) and song:find('>Vocals<', 1, true), 'whole-song stereo figure')
  assert(file_text(dir .. sep .. 'Stereo location 02 Chorus.svg'), 'per-section stereo figures stay')
  assert(file_text(dir .. sep .. 'Frequency over time 01 Intro.svg'), 'a stereo export leaves the frequency figures')
  ok, msg = actions.export_stereo(r, proj, { cover = 'range', from = 2, to = 2 })
  assert(ok and file_text(dir .. sep .. 'Stereo location - Chorus.drawio'), msg)

  -- Loudness balance: nobody has a dynamic level yet, so the message names them all.
  ok, msg, info = actions.export_loudness(r, proj, { cover = 'song' })
  assert(ok and #info.files == #export.FORMATS and msg:find('Saved 1 loudness balance figure', 1, true), msg)
  assert(msg:find('No dynamic level set yet for: Vocals (whole song); Bass (whole song); Pad (whole song)', 1, true), msg)
  for _, s in ipairs(model.read(r, proj).sources) do
    if s.name == 'Vocals' then model.write_attrs(r, s.states[1].item, { dynamic = 'f' }) end
  end
  ok, msg, info = actions.export_loudness(r, proj, { panels = 'tiers' })
  assert(ok and #info.files == 2 * #export.FORMATS and msg:find('Saved 2 loudness balance figures', 1, true), msg)
  local chorus = file_text(dir .. sep .. 'Loudness balance 02 Chorus.svg') or ''
  assert(chorus:find('Loudness Balance', 1, true) and chorus:find('>Vocals<', 1, true) and chorus:find('>ff<', 1, true),
    'per-section loudness figure')
  assert(file_text(dir .. sep .. 'Loudness balance - whole song.drawio'), 'the whole-song figure stays')
  assert(file_text(dir .. sep .. 'Stereo location 02 Chorus.svg'), 'a loudness export leaves the stereo figures')

  -- Holistic environment: one sound stage per section. Nothing has a distance yet.
  ok, msg, info = actions.export_holistic(r, proj)
  assert(ok, msg)
  assert(#info.files == 2 * #export.FORMATS and msg:find('Saved 2 holistic environment figures', 1, true), msg)
  assert(msg:find('No stereo position or distance set yet for: Vocals (Intro, Chorus); Bass (Intro, Chorus); Pad (Chorus)',
    1, true), msg)
  local stage = dir .. sep .. 'Holistic environment 02 Chorus'
  assert((file_text(stage .. '.svg') or ''):find('Holistic Environment: Chorus', 1, true), 'sound stage SVG')
  assert((file_text(stage .. '.drawio') or ''):sub(1, 7) == '<mxfile', 'sound stage .drawio')
  assert(file_text(dir .. sep .. 'Holistic environment 01 Intro.svg'))

  -- Place Vocals and Bass, rename a section and re-export: the stale figures go, the
  -- message only names what is still unplaced, and every other figure stays.
  for _, s in ipairs(model.read(r, proj).sources) do
    if s.name ~= 'Pad' then model.write_attrs(r, s.states[1].item, { pan_l = -5, pan_r = 5, distance = 2 }) end
  end
  model.update_section(r, proj, model.read(r, proj).sections[2], { name = 'Outro' })
  ok, msg, info = actions.export_holistic(r, proj)
  assert(ok, msg)
  assert(#info.missing == 1 and info.missing[1] == 'Pad' and msg:find('for: Pad (Outro).', 1, true), msg)
  assert(not file_text(stage .. '.svg') and not file_text(stage .. '.drawio'), 'stale sound stage should be removed')
  assert((file_text(dir .. sep .. 'Holistic environment 02 Outro.svg') or ''):find('>Vocals<', 1, true))
  assert(file_text(dir .. sep .. 'Stereo location 02 Chorus.svg') and file_text(dir .. sep .. 'Frequency spectrum 02 Chorus.svg')
    and file_text(dir .. sep .. 'Form chart.svg'), 'a holistic export leaves the other figures')
  assert(file_text(dir .. sep .. 'notes.txt') == 'keep' and file_text(dir .. sep .. 'My own figure.svg') == 'keep')
  assert(actions.export_stereo(r, proj))
  assert(file_text(dir .. sep .. 'Holistic environment 02 Outro.drawio'), 'a stereo export leaves the sound stages')
end)

in_scratch_project('actions export one holistic figure for a project without sections', function(proj)
  local r = real
  local vocals = model.add_source(r, proj, 'Vocals')
  model.add_state(r, vocals, 0, 30, { pan_l = -5, pan_r = 5, distance = 1 })
  local whole = export.project_dir(r, proj) .. export.sep(r) .. export.FOLDER .. export.sep(r)
    .. 'Holistic environment - whole song.svg'
  os.remove(whole) -- tests/tmp/Diagrams outlives a run
  local ok, msg, info = actions.export_holistic(r, proj)
  assert(ok and msg == 'Saved 1 holistic environment figure to the Diagrams folder.', msg)
  assert(#info.files == #export.FORMATS and #info.missing == 0)
  assert((file_text(whole) or ''):find('Holistic Environment: Whole song', 1, true), 'whole-song sound stage')
end)

in_scratch_project('each export rebuilds the report from every SVG in the folder', function(proj)
  local r = real
  -- Scratch projects share tests/tmp, so start without the previous test's figures.
  local sep = export.sep(r)
  local dir = assert(export.diagram_dir(r, proj))
  for _, fig in ipairs(export.read_figures(r, dir)) do os.remove(dir .. sep .. fig.name .. '.svg') end
  os.remove(dir .. sep .. 'index.html')

  local opened = {}
  local spy = fake({ ExecProcess = function(cmd) opened[#opened + 1] = cmd end })
  local ok, msg = actions.open_report(spy, proj)
  assert(not ok and msg:find('Export a diagram first', 1, true) and #opened == 0, msg)

  local vocals = model.add_source(r, proj, 'Vocals')
  model.add_state(r, vocals, 0, 40, { freq_lo = 250, freq_hi = 5000, pan_l = -5, pan_r = 5 })
  model.add_section(r, proj, 'Intro', 0, 20)
  model.add_section(r, proj, 'Verse', 20, 40)
  model.set_setting(r, proj, 'title', 'Fire')
  local function page() return file_text(dir .. sep .. 'index.html') or '' end
  local function shows(name) return page():find('data-name="' .. name .. '"', 1, true) ~= nil end

  ok, msg = actions.export_form(r, proj)
  assert(ok and not msg:find('report', 1, true), msg)
  assert(shows('Form chart') and page():find('<h1>Mix diagrams: Fire</h1>', 1, true))
  -- Figures from earlier exports stay on the page.
  assert(actions.export_frequency(r, proj))
  assert(shows('Form chart') and shows('Frequency spectrum 01 Intro') and shows('Frequency spectrum 02 Verse'))
  -- A file added since the last listing is picked up; hidden and non-SVG files are not.
  local mine = '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"></svg>'
  for _, name in ipairs({ 'My sketch.SVG', '._Form chart.svg', 'sketch notes.txt' }) do
    local f = assert(io.open(dir .. sep .. name, 'w')); f:write(mine); f:close()
  end
  assert(actions.export_stereo(r, proj))
  assert(shows('My sketch') and shows('Stereo location 01 Intro') and shows('Frequency spectrum 01 Intro'))
  local n = count(page(), '<figure>')
  assert(not shows('._Form chart') and not shows('sketch notes') and n == 6, n .. ' figures')
  -- A renamed section leaves no stale figure on the page.
  model.update_section(r, proj, model.read(r, proj).sections[2], { name = 'Chorus' })
  assert(actions.export_frequency(r, proj))
  assert(shows('Frequency spectrum 02 Chorus') and not shows('Frequency spectrum 02 Verse'))

  -- Open report rebuilds the page first, then opens it.
  os.remove(dir .. sep .. 'My sketch.SVG')
  ok, msg = actions.open_report(spy, proj)
  assert(ok and msg == '' and #opened == 1 and opened[1]:find('index.html"', 1, true), tostring(opened[1] or msg))
  assert(not shows('My sketch'))
  os.remove(dir .. sep .. '._Form chart.svg')
  os.remove(dir .. sep .. 'sketch notes.txt')
end)

test('open report asks for a saved project first', function()
  local unsaved = {}
  local ok, msg = actions.open_report(fake({ EnumProjects = function(i) if i == 0 then return unsaved, '' end end,
    ExecProcess = function() error('nothing to open') end }), unsaved)
  assert(not ok and msg:find('Save the project first', 1, true), msg)
end)

-- ---------------------------------------------------------------- dynamic contour (scratch project tab)
-- Making the contour track installs mus109_dynamic_contour.jsfx into REAPER's Effects
-- folder (only when it is missing or different), as the panel does.

local function add_points(env, list)
  for _, p in ipairs(list) do real.InsertEnvelopePoint(env, p[1], p[2], p[3] or 1, 0, false, true) end
  real.Envelope_SortPoints(env)
end

in_scratch_project('model makes the dynamic contour track and reads its points and the RDL', function(proj)
  local r = real
  assert(model.read(r, proj).contour == nil, 'no contour track yet')
  model.add_source(r, proj, 'Vocals')
  local tr, env = model.ensure_contour(r, proj)
  assert(tr and env, 'contour track and envelope')
  local _, name = r.GetSetMediaTrackInfo_String(tr, 'P_NAME', '', false)
  assert(name == 'DYNAMIC CONTOUR' and depth_sum(proj) == 0)
  local fx = model.contour_fx(r, tr)
  local _, env_name = r.GetEnvelopeName(env)
  assert(fx and env_name:find('Dynamic level', 1, true), env_name)
  local _, vis = r.GetSetEnvelopeInfo_String(env, 'VISIBLE', '', false)
  assert(vis == '1', 'lane showing')
  local shown = r.Envelope_FormatValue(env, 5, '')
  assert(shown == 'between mp and mf', 'the lane reads levels by name, got ' .. tostring(shown))
  -- A new contour starts on mf at 0:00, for the student to drag.
  local start = model.read_contour(r, proj).points
  assert(#start == 1 and start[1].time == 0 and start[1].value == 6 and start[1].shape == 0,
    ('one linear point on mf, got %d: %s'):format(#start, table.concat((function()
      local t = {} for _, q in ipairs(start) do t[#t + 1] = ('%g/%g/%g'):format(q.time, q.value, q.shape) end return t end)(), ' ')))
  local _, env_chunk = r.GetEnvelopeStateChunk(env, '', false)
  assert(env_chunk:find('\nDEFSHAPE 0', 1, true), 'new points on the lane are linear')
  r.SetEnvelopePoint(env, 0, 0, 2, 1, 0, false, true)
  add_points(env, { { 10, 8, 0 }, { 20, 5.5 } })
  local p = model.read(r, proj)
  assert(#p.sources == 1 and p.sources[1].name == 'Vocals', 'the contour track is not a source')
  assert(p.contour.fx == 'ok' and #p.contour.points == 3)
  local q = p.contour.points[2]
  assert(q.time == 10 and q.value == 8 and q.shape == 0, 'point read in slider units with its shape')
  -- Making it again finds the same track and effect.
  local tr2 = model.ensure_contour(r, proj)
  assert(tr2 == tr and r.TrackFX_GetCount(tr) == 1 and r.CountTracks(proj) == 3, 'no duplicates')
  -- With the effect offline (as when REAPER can't load it), the points come from the chunk.
  r.TrackFX_SetOffline(tr, fx, true)
  local off = model.read_contour(r, proj)
  assert(off.fx == 'offline' and #off.points == 3 and off.points[3].value == 5.5, 'chunk fallback')
  model.ensure_contour(r, proj)
  assert(model.read_contour(r, proj).fx == 'ok', 'making it again loads the effect')
  -- RDL.
  assert(p.rdl == nil)
  model.set_rdl(r, proj, 5)
  assert(model.read(r, proj).rdl == 5)
  model.set_rdl(r, proj, nil)
  assert(model.get_rdl(r, proj) == nil)
end)

test('installed contour effect is kept when the script folder has no JSFX', function()
  local dir = tmpdir .. 'fx_fallback/'
  real.RecursiveCreateDirectory(dir, 0)
  for _, name in ipairs({ 'model.lua', 'attrs.lua', 'contour.lua', 'loudness.lua' }) do
    put_file(dir .. name, assert(read_file(bundle .. name)))
  end
  local res = tmpdir .. 'fx_fallback_resource'
  real.RecursiveCreateDirectory(res, 0)
  local m = assert(loadfile(dir .. 'model.lua'))()
  local r = fake({ GetResourcePath = function() return res end, GetOS = function() return real.GetOS() end })
  local path, fxdir = m.contour_fx_path(r)
  local jsfx = assert(read_file(bundle .. 'mus109_dynamic_contour.jsfx'))
  -- A copy left by an earlier run would count as installed.
  os.remove(path)
  os.remove(dir .. 'mus109_dynamic_contour.jsfx')

  -- No JSFX anywhere: say which file is missing.
  local ok, err = m.install_contour_fx(r)
  assert(not ok and tostring(err):find('missing from the script folder', 1, true), tostring(err))
  -- Effect already installed, scripts copied without the JSFX: keep the installed copy.
  real.RecursiveCreateDirectory(fxdir, 0)
  put_file(path, jsfx)
  assert(m.install_contour_fx(r) == true and read_file(path) == jsfx, 'installed copy kept')
  -- An empty installed copy is not usable.
  put_file(path, '')
  ok, err = m.install_contour_fx(r)
  assert(not ok and tostring(err):find('installed copy is empty', 1, true), tostring(err))
  -- With the JSFX next to the scripts, a different installed copy is replaced.
  put_file(dir .. 'mus109_dynamic_contour.jsfx', jsfx)
  ok, err = m.install_contour_fx(r)
  assert(ok and read_file(path) == jsfx, tostring(err))
  os.remove(dir .. 'mus109_dynamic_contour.jsfx')
  os.remove(path)
  for _, name in ipairs({ 'model.lua', 'attrs.lua', 'contour.lua', 'loudness.lua' }) do os.remove(dir .. name) end
end)

in_scratch_project('actions make the contour track, set the RDL and export the contour', function(proj)
  local r = real
  local ok, msg = actions.export_contour(r, proj)
  assert(not ok and msg:find('Create the dynamic contour track', 1, true), msg)
  ok, msg = actions.set_rdl(r, proj, 5)
  assert(not ok and msg:find('Create the dynamic contour track', 1, true), 'the RDL lives on the contour track')
  ok, msg = actions.create_contour(r, proj)
  assert(ok and msg:find('Created', 1, true), msg)
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Create dynamic contour track', r.Undo_CanUndo2(proj))
  r.Undo_DoUndo2(proj)
  assert(model.contour_track(r, proj) == nil, 'undo removes the track')
  r.Undo_DoRedo2(proj)
  local tr = model.contour_track(r, proj)
  assert(tr and model.contour_fx(r, tr), 'redo brings it back')
  ok, msg = actions.create_contour(r, proj)
  assert(ok and msg:find('selected', 1, true) and r.CountTracks(proj) == 1, 'a second click shows it')
  -- The starting point REAPER puts on a new envelope; with none left there is nothing to draw.
  local env = r.GetFXEnvelope(tr, model.contour_fx(r, tr), 0, false)
  local first = model.read_contour(r, proj).points
  assert(#first == 1 and first[1].shape == 0, 'starts with one linear point')
  local _, env_chunk = r.GetEnvelopeStateChunk(env, '', false)
  assert(env_chunk:find('\nDEFSHAPE 0', 1, true), 'linear by default after undo and redo')
  for i = r.CountEnvelopePoints(env) - 1, 0, -1 do r.DeleteEnvelopePointEx(env, -1, i) end
  assert(r.CountEnvelopePoints(env) == 0, 'points deleted')
  ok, msg = actions.export_contour(r, proj)
  assert(not ok and msg:find('Draw the contour first', 1, true), msg)

  add_points(env, { { 0, 4 }, { 30, 8, 0 }, { 50, 6 } })
  model.add_section(r, proj, 'Verse', 0, 30)
  model.add_section(r, proj, 'Chorus', 30, 60)
  ok, msg = actions.set_rdl(r, proj, 5)
  assert(ok and msg == 'RDL set to between mp and mf.', msg)
  assert(r.Undo_CanUndo2(proj) == 'MUS 109: Set reference dynamic level')
  r.Undo_DoUndo2(proj)
  assert(model.get_rdl(r, proj) == nil, 'undo clears the RDL')
  r.Undo_DoRedo2(proj)
  assert(model.get_rdl(r, proj) == 5)

  local info
  ok, msg, info = actions.export_contour(r, proj, { cover = 'song' })
  assert(ok and msg == 'Saved 1 dynamic contour figure to the Diagrams folder.', msg)
  local sep = export.sep(r)
  local dir = export.project_dir(r, proj) .. sep .. export.FOLDER
  local text = file_text(dir .. sep .. 'Dynamic contour - whole song.svg')
  assert(text and text:find('Dynamic Contour: Whole song', 1, true) and text:find('>RDL<', 1, true), 'whole-song figure')
  assert(#info.files == #export.FORMATS)
  ok, msg = actions.export_contour(r, proj, { cover = 'sections' })
  assert(ok and file_text(dir .. sep .. 'Dynamic contour 02 Chorus.drawio'), msg)
  assert(actions.set_rdl(r, proj, nil))
  ok, msg = actions.export_contour(r, proj, { cover = 'song' })
  assert(ok and msg:find("The RDL isn't set yet", 1, true), msg)
end)

local function write_bytes(path, text)
  local f = assert(io.open(path, 'wb'))
  f:write(text)
  f:close()
end

-- A 48 kHz stereo 16-bit WAV of a 1 kHz sine; level(second) gives each second's dBFS, or
-- nil for silence.
local function write_tone(path, seconds, level)
  local parts = {}
  for sec = 0, seconds - 1 do
    local db = level(sec)
    if db then
      local cycle = {}
      for i = 0, 47 do
        local v = math.floor(10 ^ (db / 20) * 32767 * math.sin(2 * math.pi * i / 48) + 0.5)
        cycle[#cycle + 1] = string.pack('<i2i2', v, v)
      end
      parts[#parts + 1] = table.concat(cycle):rep(1000)
    else
      parts[#parts + 1] = ('\0'):rep(48000 * 4)
    end
  end
  local data = table.concat(parts)
  local f = assert(io.open(path, 'wb'))
  f:write('RIFF', string.pack('<I4', 36 + #data), 'WAVEfmt ', string.pack('<I4I2I2I4I4I2I2', 16, 1, 2, 48000, 192000, 4, 16),
    'data', string.pack('<I4', #data), data)
  f:close()
end

in_scratch_project('measured loudness reads the song outside ANALYSIS, and its preview matches its export', function(proj)
  local r = real
  local wav = ('%stone-%d.wav'):format(tmpdir, os.time())
  -- -20 dBFS to 9 s, silence to 18 s, -10 dBFS to 30 s. A 0 dBFS stereo sine is 0 LUFS.
  write_tone(wav, 30, function(s) if s < 9 then return -20 elseif s >= 18 then return -10 end end)
  local function put(tr, at)
    local item = r.AddMediaItemToTrack(tr)
    local take = r.AddTakeToMediaItem(item)
    r.SetMediaItemTake_Source(take, r.PCM_Source_CreateFromFile(wav))
    r.SetMediaItemInfo_Value(item, 'D_POSITION', at)
    r.SetMediaItemInfo_Value(item, 'D_LENGTH', 30)
    return item
  end
  r.InsertTrackAtIndex(0, true)
  local song = r.GetTrack(proj, 0)
  local item = put(song, 0)
  put(model.add_source(r, proj, 'Vocals'), 0) -- audio on a source is not the song
  assert(actions.create_contour(r, proj))
  local env = r.GetFXEnvelope(model.contour_track(r, proj), model.contour_fx(r, model.contour_track(r, proj)), 0, false)
  add_points(env, { { 10, 3 }, { 25, 8 } })
  for i, s in ipairs({ 'Intro', 'Break', 'Verse' }) do model.add_section(r, proj, s, ({ 0, 10, 17 })[i], ({ 10, 17, 30 })[i]) end

  -- Off unless chosen, and choosing it is not an undo step.
  assert(model.read(r, proj).measured == nil)
  local dir = tmpdir .. 'measured-' .. os.time()
  local sep = export.sep(r)
  local ok, msg = actions.export_all(r, proj, { dir = dir })
  assert(ok, msg)
  local plain = file_text(dir .. sep .. 'Dynamic contour - whole song.svg')
  assert(plain and not plain:find('LUFS', 1, true))
  local undo = r.Undo_CanUndo2(proj)
  model.set_setting(r, proj, 'contour_measured', 'on')
  assert(r.Undo_CanUndo2(proj) == undo)

  local function readings()
    local out = {}
    for _, m in ipairs(model.read(r, proj).measured) do out[#out + 1] = ('%g:%.1f'):format(m.start, m.lufs) end
    return table.concat(out, ' ')
  end
  local want = '0:-20.0 3:-20.0 6:-20.0 18:-10.0 21:-10.0 24:-10.0 27:-10.0'
  assert(readings() == want, readings())
  r.SplitMediaItem(item, 4)
  assert(readings() == want, 'splitting the song changed its readings: ' .. readings())
  r.InsertTrackAtIndex(1, true)
  put(r.GetTrack(proj, 1), 0)
  r.SetMediaTrackInfo_Value(r.GetTrack(proj, 1), 'B_MUTE', 1)
  assert(readings() == want, 'a muted track was measured: ' .. readings())

  -- The same doc in the preview, its own export and Export all, for each Covers choice.
  local preview = dofile(bundle .. 'ui_preview.lua')
  local fig = preview.FIGURES.contour[1]
  local project = model.read(r, proj)
  for _, c in ipairs({ { 'song', 1, 'Dynamic contour - whole song' }, { 'sections', 1, 'Dynamic contour 01 Intro' },
                       { 'sections', 2, 'Dynamic contour 02 Break' }, { 'sections', 3, 'Dynamic contour 03 Verse' } }) do
    model.set_setting(r, proj, 'contour_cover', c[1])
    local doc = preview.build(fig, project, (preview.figure_opts(fig, project, c[2], { cover = c[1] })))
    assert((doc.no_measured or false) == (c[3]:find('Break') ~= nil), c[3])
    assert(actions.export_all(r, proj, { dir = dir }))
    local saved, message, info = actions.export_contour(r, proj, { cover = c[1] })
    assert(saved, message)
    assert((message:find('1 of the 3 figures have no audio', 1, true) ~= nil) == (c[1] == 'sections'), message)
    for _, format in ipairs(export.FORMATS) do
      local name = c[3] .. '.' .. format.ext
      local expected = export.sign(name, format.render(doc))
      assert(file_text(dir .. sep .. name) == expected, name .. ' in Export all differs from the preview')
      assert(file_text(info.dir .. sep .. name) == expected, name .. ' differs from the preview')
    end
  end
  -- The instructor's batch has no audio to read, so it leaves the overlay out.
  model.set_setting(r, proj, 'contour_cover', 'song')
  assert(actions.export_all(r, proj, { dir = dir, measured = false }))
  assert(file_text(dir .. sep .. 'Dynamic contour - whole song.svg') == plain)
  -- The same through the batch itself, which also tells the grader about it. The copy keeps
  -- the project's file name, because the figure's title falls back to it.
  local batch = dofile(bundle .. 'batch_export.lua')
  local root = tmpdir .. 'measured-batch-' .. os.time()
  r.RecursiveCreateDirectory(root, 0)
  r.Main_SaveProjectEx(proj, root .. sep .. r.GetProjectName(proj, ''), 0)
  local function batch_notes()
    local report = batch.run(r, root)
    assert(#report.projects == 1 and report.projects[1].ok, batch.report_text(report))
    assert(file_text(root .. sep .. 'Diagrams' .. sep .. 'Dynamic contour - whole song.svg') == plain,
      'the batch\'s contour differs from the project\'s own without the overlay')
    return file_text(report.summary)
  end
  assert(batch_notes():find('Note: The student turned on measured loudness (LUFS)', 1, true))
  model.set_setting(r, proj, 'contour_measured', 'off')
  r.Main_SaveProjectEx(proj, root .. sep .. r.GetProjectName(proj, ''), 0)
  assert(not batch_notes():find('measured loudness', 1, true), 'a note about an overlay that is off')
  model.set_setting(r, proj, 'contour_measured', 'on')

  -- No audio at all still exports, and says so.
  r.SetMediaTrackInfo_Value(song, 'B_MUTE', 1)
  local saved, message, info = actions.export_contour(r, proj, { cover = 'song' })
  assert(saved and info.figures == 1 and message:find('no audio to measure', 1, true), message)
  assert(#model.read_measured(fake({}, { '^CalculateNormalization$' }), proj) == 0, 'a REAPER without the function')
end)

in_scratch_project('measured loudness follows sections and reversals when their file is replaced', function(proj)
  local r = real
  local wav = testdir .. 'tmp' .. export.sep(r) .. 'sections.wav'
  local function song(path, change)
    write_tone(path, 12, function(s) return -30 + 6 * (s // 3) + change end)
  end
  song(wav, 0)
  r.InsertTrackAtIndex(0, true)
  local track = r.GetTrack(proj, 0)
  local item = r.AddMediaItemToTrack(track)
  local function section_source(mode, start, length)
    return table.concat({
      '<SOURCE SECTION', 'LENGTH ' .. length, 'STARTPOS ' .. start, 'OVERLAP 0', 'MODE ' .. mode,
      '<SOURCE WAVE', 'FILE "' .. wav .. '"', '>', '>', ''
    }, '\n')
  end
  local function section(target, at, mode, start, length, second_take)
    -- Leave the item longer than the 6 s section. Only the first pass has readings.
    local first = second_take and section_source(2, 0, 12) .. 'TAKE SEL\n' or ''
    local chunk = '<ITEM\nPOSITION ' .. at .. '\nLENGTH 12\n' .. first .. section_source(mode, start, length) .. '>\n'
    assert(r.SetItemStateChunk(target, chunk, false))
    local source = r.GetMediaItemTake_Source(r.GetActiveTake(target))
    assert(r.GetMediaSourceType(source) == 'SECTION')
    if second_take then assert(r.GetActiveTake(target) == r.GetTake(target, 1), 'expected second take') end
  end
  model.set_setting(r, proj, 'contour_measured', 'on')
  local calls = 0
  local counting = fake({ CalculateNormalization = function(...)
    calls = calls + 1
    return r.CalculateNormalization(...)
  end })
  local function check(want)
    local p = model.read(counting, proj)
    local out = {}
    for _, m in ipairs(p.measured) do out[#out + 1] = ('%g:%.0f'):format(m.start, m.lufs) end
    local got = table.concat(out, ' ')
    assert(got == want, 'expected ' .. want .. ', got ' .. got)
    return p
  end
  section(item, 0, 0, 3, 6) -- forward section
  check('0:-24 3:-18')
  section(item, 0, 2, 3, 6) -- reverse section
  check('0:-18 3:-24')
  section(item, 0, 3, 0, 12) -- Toggle take reverse
  local shown = check('0:-12 3:-18 6:-24 9:-30')
  assert(calls == 4, 'expected one reading per file window, got ' .. calls)

  local windows = r.GetOS():match('^Win')
  song(wav .. '.new', 4)
  if windows then
    r.Main_OnCommand(40100, 0) -- Offline releases the open file on Windows.
    assert(os.remove(wav))
  end
  assert(os.rename(wav .. '.new', wav))
  local seen = {}
  assert(not model.measured_changed(shown, seen) and model.measured_changed(shown, seen), 'file was not watched')
  check('0:-8 3:-14 6:-20 9:-26')
  if windows then r.Main_OnCommand(40101, 0) end
  section(item, 0, 2, 3, 6)
  check('0:-14 3:-20')
  assert(calls == 8, 'replacement readings were not cached')

  -- A whole-file reversal follows the new end. A fixed 12 s reverse section
  -- still starts at 12 s, so its first two windows now fall outside the file.
  section(item, 0, 3, 0, 12, true)
  section(r.AddMediaItemToTrack(track), 12, 2, 0, 12)
  write_tone(wav .. '.new', 6, function(s) return s < 3 and -16 or -10 end)
  if windows then
    r.Main_OnCommand(40100, 0)
    assert(os.remove(wav))
  end
  assert(os.rename(wav .. '.new', wav))
  check('0:-10 3:-16 18:-10 21:-16')
end)

in_scratch_project('measured loudness reads a song replaced in place, and retries a failed call', function(proj)
  local r = real
  local wav = ('%sreplaced-%d.wav'):format(tmpdir, os.time())
  local function level(db) return function() return db end end
  -- Windows won't let anyone replace a file REAPER has open, so there it can only happen
  -- while the media is offline. Its os.rename also never replaces a file.
  local windows, offline = r.GetOS():match('^Win') ~= nil, false
  local function set_offline(on)
    r.Main_OnCommand(on and 40100 or 40101, 0)
    offline = on
  end
  local function replace(fn)
    local held = windows and not offline
    if held then set_offline(true) end
    fn()
    if held then set_offline(false) end
  end
  -- The two ways a file gets replaced: written over, or a new file renamed onto it.
  local function write_over(db) replace(function() write_tone(wav, 12, level(db)) end) end
  local function rename_over(db)
    write_tone(wav .. '.new', 12, level(db))
    replace(function()
      if windows then assert(os.remove(wav)) end
      assert(os.rename(wav .. '.new', wav))
    end)
  end
  write_tone(wav, 12, level(-20))
  r.InsertTrackAtIndex(0, true)
  local item = r.AddMediaItemToTrack(r.GetTrack(proj, 0))
  r.SetMediaItemTake_Source(r.AddTakeToMediaItem(item), r.PCM_Source_CreateFromFile(wav))
  r.SetMediaItemInfo_Value(item, 'D_LENGTH', 12)
  model.set_setting(r, proj, 'contour_measured', 'on')

  local calls, fail = 0, nil
  local counting = fake({ CalculateNormalization = function(...)
    calls = calls + 1
    if fail then return fail() end
    return real.CalculateNormalization(...)
  end })
  local function text(project)
    local out = {}
    for _, m in ipairs(project.measured) do out[#out + 1] = ('%g:%.0f'):format(m.start, m.lufs) end
    return table.concat(out, ' ')
  end
  local function readings() return text(model.read(counting, proj)) end
  local function all(db) return ('0:%d 3:%d 6:%d 9:%d'):format(db, db, db, db) end

  assert(readings() == all(-20) and calls == 4, readings() .. ' after ' .. calls .. ' calls')
  assert(readings() == all(-20) and calls == 4, 'an unchanged file was measured again')
  rename_over(-10)
  assert(readings() == all(-10) and calls == 8, 'renamed over: ' .. readings())
  write_over(-14)
  assert(readings() == all(-14) and calls == 12, 'written over: ' .. readings())

  -- A call that fails is asked again; an error and a gain that means nothing both count.
  for i, broken in ipairs({ function() error('boom') end, function() return 0 end }) do
    rename_over(-20 - i)
    fail = broken
    assert(readings() == '', readings())
    fail = nil
    assert(readings() == all(-20 - i), 'a failed call stuck as no reading: ' .. readings())
  end

  -- Offline media (REAPER can do this when it isn't the front app) still reads its file.
  set_offline(true)
  assert(readings() == all(-22), 'offline: ' .. readings())
  rename_over(-12)
  assert(readings() == all(-12), 'replaced while offline: ' .. readings())
  if not windows then set_offline(false) end

  -- The panel notices by itself: replacing a file changes nothing in the project. (On
  -- Windows the media stays offline, since going offline and back could count as a change.)
  local now = 100
  local panel = dofile(bundle .. 'ui.lua').new(fake({ time_precise = function() return now end }), {}, nil, {})
  local function later() now = now + 3 return panel.project() end
  local shown = panel.project()
  assert(text(shown) == all(-12), text(shown))
  assert(later() == shown and later() == shown, 'the panel re-read an unchanged file')
  local count = r.GetProjectStateChangeCount(proj)
  rename_over(-6)
  assert(panel.project() == shown, 'looked again before its time')
  assert(later() == shown, 'read a file before it had stopped changing')
  local fresh = later()
  assert(r.GetProjectStateChangeCount(proj) == count, 'the project changed by itself')
  assert(text(fresh) == all(-6), 'the panel still shows ' .. text(fresh))
  assert(later() == fresh, 'the panel re-read it twice')
end)

dofile(testdir .. 'listen_tests.lua')(test, bundle, { tmpdir = tmpdir, in_scratch_project = in_scratch_project,
  note = function(line) result[#result + 1] = 'INFO ' .. line end })

-- ---------------------------------------------------------------- instructor batch export

local function open_tabs()
  local n = 0
  while real.EnumProjects(n) do n = n + 1 end
  return n
end

test('export all lists every export action', function()
  local listed = {}
  for _, e in ipairs(actions.EXPORTS) do
    assert(type(actions[e.action]) == 'function', 'no action ' .. tostring(e.action))
    listed[e.action] = true
  end
  for name in pairs(actions) do
    if name:match('^export_') and name ~= 'export_all' then assert(listed[name], name .. ' is missing from actions.EXPORTS') end
  end
end)

in_scratch_project('spectrum and holistic previews, individual exports and Export all use independent choices', function(proj)
  local r = real
  local preview = dofile(bundle .. 'ui_preview.lua')
  local vocals = model.add_source(r, proj, 'Vocals')
  local bass = model.add_source(r, proj, 'Bass', { tier = 'Band' })
  local pad = model.add_source(r, proj, 'Pad')
  local keys = model.add_source(r, proj, 'Keys')
  for _, track in ipairs({ vocals, bass }) do
    model.add_state(r, track, 0, 20, { freq_lo = 150, freq_hi = 900, pan_l = -15, pan_r = 15, distance = 2 })
  end
  model.add_state(r, pad, 0, 20)
  model.add_state(r, keys, 0, 20)
  model.add_section(r, proj, 'Verse', 0, 20)
  model.set_setting(r, proj, 'freq_panels', 'tiers')
  local form = svg.render(layout_form.build(model.read(r, proj)))
  assert(actions.set_in_freq_snapshot(r, proj, { vocals, pad }, false))
  assert(actions.set_in_holistic(r, proj, { bass, keys }, false))
  local project = model.read(r, proj)
  assert(svg.render(layout_form.build(project)) == form, 'the form chart must keep every source')

  local dir = tmpdir .. 'chosen-' .. os.time()
  local ok, msg = actions.export_all(r, proj, { dir = dir })
  assert(ok, msg)
  local function check(kind, action, set_in, shown, hidden, missing, omitted)
    local fig = preview.FIGURES[kind][1]
    local opts = preview.figure_opts(fig, project, 1, { panels = 'tiers' })
    local doc = preview.build(fig, project, opts)
    local text = svg.render(doc)
    assert(text:find(shown, 1, true) and not text:find(hidden, 1, true), fig.name)
    assert(#doc.missing == 1 and doc.missing[1] == missing and text:find(missing, 1, true)
      and not text:find(omitted, 1, true), fig.name .. ' missing note')
    local saved, message, single = action(r, proj, opts)
    assert(saved and #single.missing == 1 and single.where[missing] and not message:find(omitted, 1, true), message)
    for i, format in ipairs(export.FORMATS) do
      local name = fig.name .. ' 01 Verse.' .. format.ext
      local want = export.sign(name, format.render(doc))
      assert(file_text(single.files[i]) == want, name .. ' differs from preview')
      assert(file_text(dir .. export.sep(r) .. name) == want, name .. ' differs in Export all')
    end

    -- None stops this export only and leaves the previous files intact.
    local all = { vocals, bass, pad, keys }
    assert(set_in(r, proj, all, false))
    local empty = preview.build(fig, model.read(r, proj), opts)
    assert(svg.render(empty):find('Every source is left out', 1, true), fig.name)
    local previous = file_text(single.files[1])
    local wrote, reason = action(r, proj, opts)
    assert(not wrote and reason:find('Every source is left out', 1, true), reason)
    assert(file_text(single.files[1]) == previous, fig.name .. ' was replaced')
    local ran, summary, info = actions.export_all(r, proj, { dir = dir })
    assert(ran and info.figures == 5, summary)
    for _, result in ipairs(info.results) do
      if result.name == fig.name then assert(result.skipped, fig.name .. ' should be skipped') end
    end
    assert(set_in(r, proj, all, true))
  end
  check('frequency', actions.export_frequency, actions.set_in_freq_snapshot, 'Bass', 'Vocals', 'Keys', 'Pad')
  check('space', actions.export_holistic, actions.set_in_holistic, 'Vocals', 'Bass', 'Pad', 'Keys')
end)

in_scratch_project('actions export all follows the saved choices and survives a failing export', function(proj)
  local r = real
  local dir = tmpdir .. 'export-all-' .. os.time()
  local ok, msg = actions.export_all(r, proj, { dir = dir })
  assert(not ok and msg:find('Nothing to export', 1, true), msg)

  local vocals = model.add_source(r, proj, 'Vocals')
  local kick = model.add_source(r, proj, 'Kick', { tier = 'Drums' })
  model.add_state(r, vocals, 0, 40, { freq_lo = 250, freq_hi = 5000, pan_l = -5, pan_r = 5 })
  model.add_state(r, kick, 20, 40, { pan_l = 0, pan_r = 0 })
  model.add_section(r, proj, 'Intro', 0, 20)
  model.add_section(r, proj, 'Verse', 20, 40)
  local verse = model.read(r, proj).sections[2]
  model.set_setting(r, proj, 'freq_time_cover', 'range')
  model.set_setting(r, proj, 'freq_time_from', verse.number)
  model.set_setting(r, proj, 'freq_time_to', verse.number)
  model.set_setting(r, proj, 'stereo_time_cover', 'song')

  local info
  ok, msg, info = actions.export_all(r, proj, { dir = dir })
  assert(ok, msg)
  local sep = export.sep(r)
  -- Form chart, 2 snapshots, the saved run of sections, the saved whole song, 2 holistic
  -- sound stages and the loudness balance (whole song until chosen). The contour is left
  -- out: this project has no DYNAMIC CONTOUR track.
  assert(info.figures == 8 and #info.files == 8 * #export.FORMATS, msg)
  assert(info.results[#info.results].skipped == 'no dynamic contour track', tostring(info.results[#info.results].skipped))
  assert(info.dir == dir and #info.results == #actions.EXPORTS, info.dir)
  for _, name in ipairs({ 'Form chart.svg', 'Frequency spectrum 01 Intro.svg', 'Frequency spectrum 02 Verse.drawio',
                          'Frequency over time - Verse.svg', 'Stereo location - whole song.drawio' }) do
    assert(file_text(dir .. sep .. name), 'missing ' .. name)
  end
  assert(#info.missing == 2 and info.missing[1] == 'Kick' and info.missing[2] == 'Vocals'
    and msg:find('not set for: Kick, Vocals', 1, true), msg)

  -- The panel disables an export when every source is left out of it; so does this.
  local tracks = {}
  for _, s in ipairs(model.read(r, proj).sources) do tracks[#tracks + 1] = s.track end
  actions.set_in_freq_time(r, proj, tracks, false)
  ok, msg, info = actions.export_all(r, proj, { dir = dir })
  assert(ok and info.figures == 7 and info.results[3].skipped, msg)

  local form = actions.export_form
  actions.export_form = function() error('boom') end
  local ran, a, b, c = pcall(actions.export_all, r, proj, { dir = dir })
  actions.export_form = form
  assert(ran, tostring(a))
  assert(a == false and b:find('Form chart: Something went wrong', 1, true) and c.figures == 6, tostring(b))
end)

-- Exporting again removes the tool's own out-of-date figures and nothing else (mix-7go.19,
-- mix-t3y). Every diagram goes through export_all into a folder of its own, the way the
-- instructor's batch export runs them. fn gets a table of helpers.
local function with_exported_figures(name, fn)
  in_scratch_project(name, function(proj)
    local r, sep = real, export.sep(real)
    local dir = ('%scleanup-%s-%d'):format(tmpdir, name:gsub('%W+', '-'):sub(1, 40), os.time())
    local x = { dir = dir, kinds = {} }
    for _, e in ipairs(actions.EXPORTS) do
      if e.name ~= 'Form chart' then x.kinds[#x.kinds + 1] = e.name end
    end
    local vocals = model.add_source(r, proj, 'Vocals')
    model.add_state(r, vocals, 0, 60, { freq_lo = 250, freq_hi = 5000, pan_l = -5, pan_r = 5, distance = 2, dynamic = 'f' })
    for i, s in ipairs({ 'Intro', 'Verse', 'Outro' }) do model.add_section(r, proj, s, (i - 1) * 20, i * 20) end
    assert(actions.create_contour(r, proj))
    function x.path(file) return dir .. sep .. file end
    function x.read(file) return file_text(x.path(file)) end
    function x.write(file, text) write_bytes(x.path(file), text) end
    function x.cover(cover)
      for _, key in ipairs({ 'freq_time', 'stereo_time', 'loudness', 'contour' }) do
        model.set_setting(r, proj, key .. '_cover', cover)
      end
    end
    function x.export()
      local ok, msg, info = actions.export_all(r, proj, { dir = dir })
      assert(ok, msg)
      for _, res in ipairs(info.results) do assert(not res.skipped, res.name .. ' was skipped') end
      return info.results
    end
    -- Each kind's numbered figures are exactly these ('01 Intro', ...), in both formats.
    function x.numbered(...)
      local want = table.concat({ ... }, ', ')
      for _, kind in ipairs(x.kinds) do
        for _, f in ipairs(export.FORMATS) do
          local got = {}
          r.EnumerateFiles(dir, -1)
          for i = 0, math.huge do
            local file = r.EnumerateFiles(dir, i)
            if not file then break end
            local rest = file:sub(1, #kind) == kind and file:sub(#kind + 1):match('^ (%d.*)%.' .. f.ext .. '$')
            if rest then got[#got + 1] = rest end
          end
          table.sort(got)
          assert(table.concat(got, ', ') == want,
            ('%s .%s: expected "%s", got "%s"'):format(kind, f.ext, want, table.concat(got, ', ')))
        end
      end
    end
    x.cover('sections')
    x.export()
    x.numbered('01 Intro', '02 Verse', '03 Outro')
    fn(x, proj, r)
  end)
end

with_exported_figures('re-export preserves edits and unsigned files in both formats', function(x)
  local bases = { 'Form chart', 'Frequency spectrum 01 Intro' }
  for _, base in ipairs(bases) do
    for _, f in ipairs(export.FORMATS) do
      local name = base .. '.' .. f.ext
      x.write(name, x.read(name) .. 'edited')
      x.write(base .. ' (edited).' .. f.ext, 'older')
    end
  end
  local results = x.export()
  for i, base in ipairs(bases) do
    for _, f in ipairs(export.FORMATS) do
      local name = base .. '.' .. f.ext
      local copy = base .. ' (edited 2).' .. f.ext
      assert(results[i].message:find(copy, 1, true), results[i].message)
      assert(x.read(copy) == x.read(name) .. 'edited')
      x.write(name, 'unsigned')
    end
  end
  x.export()
  local again = x.export()
  for i, base in ipairs(bases) do
    assert(not again[i].message:find('Kept'), again[i].message)
    for _, f in ipairs(export.FORMATS) do
      local name = base .. '.' .. f.ext
      assert(export.is_own(name, x.read(name)))
      assert(x.read(base .. ' (edited).' .. f.ext) == 'older')
      assert(x.read(base .. ' (edited 2).' .. f.ext) == x.read(name) .. 'edited')
      assert(x.read(base .. ' (edited 3).' .. f.ext) == 'unsigned')
      assert(not x.read(base .. ' (edited 4).' .. f.ext))
    end
  end
end)

with_exported_figures('a new section name collides with a renamed copy', function(x, proj, r)
  local original = x.read('Frequency spectrum 01 Intro.drawio')
  x.write('Frequency spectrum 01 Intro edited.drawio', original)
  model.update_section(r, proj, model.read(r, proj).sections[1], { name = 'Intro edited' })
  x.export()
  assert(x.read('Frequency spectrum 01 Intro edited (edited).drawio') == original)
  local name = 'Frequency spectrum 01 Intro edited.drawio'
  assert(export.is_own(name, x.read(name)))
end)

test('an unreadable figure is never opened for writing', function()
  local open, attempted = io.open, false
  io.open = function(path, mode)
    if mode == 'wb' then attempted = true end
    return nil, 'access denied', 13
  end
  local ran, files, err = pcall(export.write_doc, real, tmpdir, 'Unreadable', layout_form.build(fire_project()))
  io.open = open
  assert(ran and not files and err:find('access denied', 1, true) and not attempted, err)
end)

with_exported_figures('a competing export cannot overwrite an edit or clear numbered figures', function(x, proj, r)
  x.write('Form chart.svg', 'student edit')
  x.write('index.html', 'previous report')
  model.update_section(r, proj, model.read(r, proj).sections[2], { name = 'Chorus' })
  local ran, err = pcall(export.with_lock, r, x.dir, function()
    -- actions loads its own copy of export.lua, just as another instance would.
    local ok, msg = actions.export_all(r, proj, { dir = x.dir })
    assert(not ok and msg:find('Could not lock', 1, true), msg)
    assert(x.read('Form chart.svg') == 'student edit' and not x.read('Form chart (edited).svg'))
    assert(x.read('index.html') == 'previous report')
    x.numbered('01 Intro', '02 Verse', '03 Outro')
    error('interrupted export')
  end)
  assert(not ran and tostring(err):find('interrupted export', 1, true), err)
  x.export() -- an exception must release the lock
  x.numbered('01 Intro', '02 Chorus', '03 Outro')
  assert(x.read('Form chart (edited).svg') == 'student edit')
end)

-- A folder with one figure, for the export lock tests. Returns dir and a reader.
local function lock_folder(name)
  local dir = ('%slock-%s-%d'):format(tmpdir, name, os.time())
  real.RecursiveCreateDirectory(dir, 0)
  local figure = dir .. export.sep(real) .. 'Form chart.svg'
  write_bytes(figure, 'student figure')
  return dir, function() return file_text(figure) end
end

in_scratch_project('a lock from an earlier REAPER session is cleared only with its token', function(proj)
  local dir, figure = lock_folder('earlier')
  model.add_state(real, model.add_source(real, proj, 'Vocals'), 0, 20, { dynamic = 'f' })
  model.add_section(real, proj, 'Intro', 0, 20)
  -- A second copy of export.lua, as another script in this REAPER would load, shares the session.
  assert(dofile(bundle .. 'export.lua').session(real) == export.session(real))
  local made = os.time() - 3600
  assert(export.claim(real, dir, { session = 'an-earlier-session', time = made })) -- never released: a crash
  local ok, msg, info = export.with_lock(real, dir, function() error('must not run') end)
  assert(not ok and msg:find('REAPER may have quit during an export', 1, true)
    and msg:find(os.date('%Y-%m-%d %H:%M', made), 1, true) and msg:find('Clear the export lock', 1, true), msg)
  local lock = info.lock
  assert(info.dir == dir and lock and not lock.mine and not lock.running and not lock.stale and lock.time == made)
  -- Every export action passes the lock on, so the panel can offer to clear it.
  local _, amsg, ainfo = actions.export_all(real, proj, { dir = dir })
  assert(ainfo and ainfo.lock and ainfo.lock.token == lock.token, amsg)
  local _, fails = amsg:gsub('REAPER may have quit', '')
  assert(fails == 1, 'the lock is explained more than once: ' .. amsg)
  local cleared, why = export.clear_lock(real, dir, 'some other token')
  assert(not cleared and why:find('changed', 1, true) and export.lock_info(real, dir), why)
  cleared, why = export.clear_lock(real, dir, lock.token)
  assert(cleared and not export.lock_info(real, dir), why)
  assert(figure() == 'student figure', 'clearing touched a figure')
  -- Nothing else of the lock is left in the folder.
  real.EnumerateSubdirectories(dir, -1)
  real.EnumerateFiles(dir, -1)
  assert(not real.EnumerateSubdirectories(dir, 0), 'a folder was left: ' .. tostring(real.EnumerateSubdirectories(dir, 0)))
  assert(real.EnumerateFiles(dir, 0) == 'Form chart.svg' and not real.EnumerateFiles(dir, 1))
  assert(export.with_lock(real, dir, function() return true end))
  cleared, why = export.clear_lock(real, dir, lock.token)
  assert(cleared and why:find('already gone', 1, true), why)
end)

test('a lock left by this REAPER session with no export running is certainly stale', function()
  local dir, figure = lock_folder('mine')
  assert(export.claim(real, dir))
  local ok, msg, info = export.with_lock(real, dir, function() error('must not run') end)
  assert(not ok and info.lock.mine and info.lock.stale and msg:find('safe to clear', 1, true), msg)
  assert(export.clear_lock(real, dir, info.lock.token))
  assert(figure() == 'student figure' and export.with_lock(real, dir, function() return true end))
end)

test('a lock from a version that recorded nothing can still be cleared', function()
  local dir = lock_folder('unsigned')
  assert(export.claim(real, dir))
  local lock = export.lock_info(real, dir)
  write_bytes(export.is_windows(real) and lock.path or lock.path .. '/busy', '')
  local _, msg, info = export.with_lock(real, dir, function() error('must not run') end)
  assert(info.lock.token == nil and not info.lock.stale and not info.lock.when, msg)
  assert(msg:find('another export holds its lock. ', 1, true), msg)
  assert(export.clear_lock(real, dir, nil) and not export.lock_info(real, dir))
end)

test('the lock of a running export is never cleared', function()
  local dir, figure = lock_folder('running')
  local ran, err = pcall(export.with_lock, real, dir, function()
    local lock = export.lock_info(real, dir)
    assert(lock.mine and lock.running and not lock.stale)
    local ok, msg, info = dofile(bundle .. 'export.lua').with_lock(real, dir, function() error('must not run') end)
    assert(not ok and msg:find('running right now', 1, true) and info.lock.running, msg)
    -- Even with the right token: the confirmation can't be offered for a running export.
    local cleared, why = export.clear_lock(real, dir, lock.token)
    assert(not cleared and why:find('running right now', 1, true) and export.lock_info(real, dir), why)
    return true
  end)
  assert(ran, err)
  assert(not export.lock_info(real, dir) and figure() == 'student figure', 'the lock was not released')
end)

with_exported_figures('failed preservation leaves the original and reports earlier moves', function(x, proj, r)
  x.write('Form chart.svg', 'first edit')
  x.write('Form chart.drawio', 'second edit')
  local rename = os.rename
  os.rename = function(from, to)
    if from == x.path('Form chart.drawio') then return nil, 'move denied' end
    return rename(from, to)
  end
  local ran, ok, msg = pcall(actions.export_all, r, proj, { dir = x.dir })
  os.rename = rename
  assert(ran and not ok and msg:find('move denied', 1, true) and msg:find('Form chart (edited).svg', 1, true), msg)
  assert(x.read('Form chart (edited).svg') == 'first edit')
  assert(x.read('Form chart.drawio') == 'second edit')
end)

with_exported_figures('exporting again keeps renamed copies of every figure', function(x, proj, r)
  x.cover('song')
  x.export() -- holistic and spectrum have no whole-song figure; their numbered ones are rewritten
  local originals = { 'Form chart' }
  for _, kind in ipairs(x.kinds) do
    originals[#originals + 1] = kind .. ' 01 Intro'
    if x.read(kind .. ' - whole song.svg') then originals[#originals + 1] = kind .. ' - whole song' end
  end
  assert(#originals == 1 + 6 + 4, 'figures to copy: ' .. #originals)
  local kept = {}
  local function keep(file, text) x.write(file, text); kept[file] = text end
  for _, base in ipairs(originals) do
    for _, f in ipairs(export.FORMATS) do
      local text = assert(x.read(base .. '.' .. f.ext), base)
      keep(base .. ' copy.' .. f.ext, text) -- duplicated, not changed yet
      keep(base .. ' edited.' .. f.ext, (text:gsub('Vocals', 'Lead vocal')))
    end
  end
  -- A copy that looks just like a numbered figure: only what is inside tells them apart.
  for _, kind in ipairs(x.kinds) do keep(kind .. ' 09 Bridge.drawio', x.read(kind .. ' 01 Intro.drawio')) end
  local function check(when)
    for file, text in pairs(kept) do assert(x.read(file) == text, file .. ' was lost ' .. when) end
  end
  x.export()
  check('by a whole-song export')
  x.cover('sections')
  x.export()
  check('by a per-section export')
  for _, s in ipairs({ 3, 2, 1 }) do model.delete_section(r, proj, model.read(r, proj).sections[s]) end
  x.export()
  check('after the sections were deleted')
end)

with_exported_figures('exporting again removes out-of-date numbered figures', function(x, proj, r)
  local function section(i) return model.read(r, proj).sections[i] end
  x.cover('song')
  x.export()
  x.cover('range')
  x.export()
  x.cover('sections')
  model.update_section(r, proj, section(2), { name = 'Chorus' })
  x.export()
  x.numbered('01 Intro', '02 Chorus', '03 Outro')
  -- Swapping two names is what reordering does to the files.
  model.update_section(r, proj, section(1), { name = 'Chorus' })
  model.update_section(r, proj, section(2), { name = 'Intro' })
  x.export()
  x.numbered('01 Chorus', '02 Intro', '03 Outro')
  model.delete_section(r, proj, section(1))
  x.export()
  x.numbered('01 Intro', '02 Outro')
  model.delete_section(r, proj, section(2))
  model.delete_section(r, proj, section(1))
  x.export()
  x.numbered()
  for _, kind in ipairs(x.kinds) do assert(x.read(kind .. ' - whole song.svg'), kind .. ': whole-song figure') end
  for _, kind in ipairs({ 'Frequency over time', 'Stereo location', 'Loudness balance', 'Dynamic contour' }) do
    assert(x.read(kind .. ' - Intro to Outro.drawio'), kind .. ': the chosen-sections figure stays')
  end
end)

with_exported_figures('exporting again keeps figures it cannot be sure it wrote', function(x, proj, r)
  -- Edited under its own name, then its section is renamed.
  local edited = x.read('Frequency spectrum 02 Verse.drawio'):gsub('Vocals', 'Lead vocal')
  x.write('Frequency spectrum 02 Verse.drawio', edited)
  -- A figure from before files were signed, whose section has since been renamed.
  local old = x.read('Holistic environment 01 Intro.svg'):gsub('<!%-%-.-%-%->\n', '')
  x.write('Holistic environment 04 Old name.svg', old)
  model.update_section(r, proj, model.read(r, proj).sections[2], { name = 'Chorus' })
  x.export()
  assert(x.read('Frequency spectrum 02 Verse.drawio') == edited, 'the edited figure was lost')
  assert(not x.read('Frequency spectrum 02 Verse.svg'), 'its untouched .svg is still out of date')
  assert(x.read('Holistic environment 04 Old name.svg') == old, 'the unsigned figure was lost')
end)

local batch = dofile(bundle .. 'batch_export.lua')

test('batch export strips audio and FX from the copy it opens', function()
  local rpp = table.concat({ '<REAPER_PROJECT 0.1 "7.0" 0', '  <TRACK', '    NAME Mix', '    <FXCHAIN',
    '      <VST "VST: x" x.dll', '        AAAA', '      >', '    >', '    <ITEM', '      POSITION 0',
    '      <SOURCE SECTION', '        <SOURCE WAVE', '          FILE "song.wav"', '        >', '      >',
    '      <EXT', '        mus109_pan_l -5', '      >', '    >', '  >', '>', '' }, '\r\n')
  local out, whole, chains = batch.strip(rpp)
  assert(whole and not out:find('SOURCE') and not out:find('FXCHAIN') and not out:find('VST') and not out:find('song.wav'), out)
  assert(out:find('mus109_pan_l -5\r\n', 1, true) and out:find('NAME Mix', 1, true) and out:find('<ITEM', 1, true), out)
  assert(#chains == 1 and chains[1]:match('^%s*<FXCHAIN\r\n.*AAAA.*>\r\n$') and not chains[1]:find('ITEM', 1, true), 'the FX chain taken out')
  local _, opens = out:gsub('\n%s*<', '')
  local _, closes = out:gsub('\n%s*>\r', '')
  assert(closes == opens + 1, 'chunks left unbalanced')
  assert(not select(2, batch.strip(rpp:sub(1, 60))), 'a truncated file is reported')
end)

-- A student's project as REAPER saves it, plus the things a submission tends to lack:
-- the mix's audio file and a plugin this computer doesn't have. reference: a folder for
-- the figures made from the project itself, titled as Fire.rpp, to compare against.
local function student_rpp(reference)
  local proj, before = open_scratch('student')
  local _, path = real.EnumProjects(-1)
  local ok, err = pcall(function()
    local vocals = model.add_source(real, proj, 'Vocals')
    local pad = model.add_source(real, proj, 'Pad')
    model.add_source(real, proj, 'Unused')
    -- A tempo, a timebase and a saved cover, so the figures depend on all of them.
    real.SetTempoTimeSigMarker(proj, -1, 0, -1, -1, 90, 3, 4, false)
    model.set_setting(real, proj, 'title', 'Fire (Waxahatchee)')
    model.set_setting(real, proj, 'timebase', 'measures')
    model.set_setting(real, proj, 'freq_time_cover', 'song')
    model.set_in_freq_snapshot(real, vocals, false)
    model.set_in_holistic(real, pad, false)
    model.add_state(real, vocals, 0, 40, { freq_lo = 250, freq_hi = 5000, pan_l = -5, pan_r = 5 })
    model.add_state(real, pad, 20, 40, { pan_l = -30, pan_r = 30 })
    model.add_section(real, proj, 'Intro', 0, 20)
    model.add_section(real, proj, 'Verse', 20, 40)
    local named = fake({ GetProjectName = function() return 'Fire.rpp' end })
    local ok, msg = actions.export_all(named, proj, { dir = reference })
    assert(ok, msg)
  end)
  local close_err = close_scratch(proj, before)
  assert(ok, err)
  assert(not close_err, close_err)
  local text, n = file_text(path):gsub('\n>%s*$', function()
    return table.concat({ '', '  <TRACK', '    NAME Mix', '    <FXCHAIN', '      BYPASS 0 0 0',
      '      <VST "VST3: Not Installed (Nobody)" NotInstalled.vst3 0 "" 1234 ""', '        AAAA', '      >', '    >',
      '    <ITEM', '      POSITION 0', '      LENGTH 40', '      <SOURCE WAVE', '        FILE "missing mix.wav"',
      '      >', '    >', '  >', '>', '' }, '\n')
  end)
  assert(n == 1, 'could not add the audio track')
  return text
end

test('batch export regenerates every submission without touching the students\' files', function()
  local sep = export.sep(real)
  local root = tmpdir .. 'batch-' .. os.time()
  local function at(path) return root .. sep .. path:gsub('/', sep) end
  local originals = {}
  local function add(path, text)
    real.RecursiveCreateDirectory(at(path):match('^(.*)[/\\]'), 0)
    write_bytes(at(path), text)
    originals[path] = text
  end
  local rpp = student_rpp(at('reference'))
  add('Alice/Fire.rpp', rpp)
  add('Bob/Bob final/Song.rpp', (rpp:gsub('\r?\n', '\r\n')))
  add('Bob/Bob final/Diagrams/Form chart.svg', 'Bob drew this')
  add('Cara/v1.rpp', rpp)
  add('Cara/v2.RPP', rpp)
  add('Dan/broken.rpp', 'not a project')
  add('Eve/empty.rpp', '<REAPER_PROJECT 0.1 "7.0" 0\n>\n')
  add('Alice/Backups/old.rpp', rpp)
  add('Alice/Fire-bak.rpp', rpp)
  add('Alice/Fire.rpp-bak', rpp)
  add('__MACOSX/Alice/._Fire.rpp', 'junk')
  add('Frank.zip', 'PK')

  local found = batch.find_projects(real, root .. sep)
  local rels = {}
  for _, p in ipairs(found.projects) do rels[#rels + 1] = (p.rel:gsub('\\', '/')) end
  assert(table.concat(rels, ',') == 'Alice/Fire.rpp,Bob/Bob final/Song.rpp,Cara/v1.rpp,Cara/v2.RPP,Dan/broken.rpp,Eve/empty.rpp',
    table.concat(rels, ','))
  assert(#found.zips == 1 and #found.backups == 3, #found.backups .. ' backups')

  local function run_script(r)
    local report, done
    MIX_DIAGRAMS_BATCH = { r = r, done = function(rep) report, done = rep, true end }
    local ok, err = pcall(dofile, bundle .. 'MUS109_Export_All_Projects.lua')
    MIX_DIAGRAMS_BATCH = nil
    assert(ok, err)
    assert(done, 'the script did not finish')
    return report
  end

  -- Without a folder chooser: pick a project, go up a folder, accept, then cancel. Each
  -- chooser is announced first, because macOS shows no title on it.
  local asked, answers = {}, { 1, 7, 6, 2 }
  local report = run_script(fake({
    GetUserFileNameForRead = function()
      asked[#asked + 1] = 'file chooser'
      return true, at('Alice/Fire.rpp')
    end,
    MB = function(text) asked[#asked + 1] = text; return table.remove(answers, 1) end,
  }, { '^JS_Dialog' }))
  assert(report == nil and #asked == 5, 'cancel should export nothing')
  assert(asked[1]:find('pick any REAPER project (.rpp)', 1, true) and asked[2] == 'file chooser', asked[1])
  assert(asked[4]:find(root, 1, true) and not asked[4]:find(sep .. 'Alice', 1, true), asked[4])
  assert(asked[5]:find('Found 6 projects', 1, true), asked[5])
  assert(not file_text(at(batch.SUMMARY_NAME)))

  -- With the folder chooser, and cancelling the message before it.
  asked = {}
  report = run_script(fake({
    JS_Dialog_BrowseForFolder = function() asked[#asked + 1] = 'folder chooser'; return 1, root end,
    MB = function(text) asked[#asked + 1] = text; return 2 end,
  }))
  assert(report == nil and #asked == 1, 'cancelling the message should open no chooser')
  assert(asked[1]:find('choose the folder', 1, true), asked[1])

  local tabs, current = open_tabs(), real.EnumProjects(-1)
  local said = {}
  local chooser = fake({
    JS_Dialog_BrowseForFolder = function()
      assert(said[#said] and said[#said]:find('choose the folder', 1, true), 'the chooser opened unannounced')
      return 1, root
    end,
    MB = function(text) said[#said + 1] = text; return 1 end,
  })
  report = run_script(chooser)
  assert(open_tabs() == tabs and real.EnumProjects(-1) == current, 'tabs not restored')
  assert(#report.projects == 6 and not report.stopped, report.stopped)
  local summary = file_text(at(batch.SUMMARY_NAME))
  for i, want in ipairs({ true, true, true, true, false, false }) do
    assert(report.projects[i].ok == want, report.projects[i].rel .. '\n' .. summary)
  end
  for path, text in pairs(originals) do assert(file_text(at(path)) == text, path .. ' was changed') end
  assert(not file_text(at('Cara/v1.rpp-bak')) and not file_text(at('Bob/Bob final/Song.rpp-bak')), 'a backup was written')
  local tmp = real.GetResourcePath() .. sep .. batch.TMP_NAME
  assert(not file_text(tmp .. sep .. 'Fire.rpp') and not file_text(tmp .. sep .. 'v1.rpp'), 'temporary copy left behind')

  local alice = file_text(at('Alice/Diagrams/Form chart.svg')) or ''
  assert(alice:find('Form: Fire (Waxahatchee)', 1, true) and alice:find('>Vocals<', 1, true),
    'the stripped project lost its saved title')
  assert(file_text(at('Alice/Diagrams/Frequency over time - whole song.drawio')) and file_text(at('Alice/Diagrams/' .. batch.MARKER)))
  assert(report.projects[1].figures == 9, summary)
  -- The copy loses nothing the diagrams use: identical to the student's own export.
  for _, name in ipairs({ 'Form chart', 'Frequency spectrum 01 Intro', 'Frequency spectrum 02 Verse',
                          'Holistic environment 01 Intro', 'Holistic environment 02 Verse',
                          'Frequency over time - whole song', 'Stereo location 01 Intro', 'Stereo location 02 Verse' }) do
    local want = file_text(at('reference/' .. name .. '.svg'))
    assert(want and file_text(at('Alice/Diagrams/' .. name .. '.svg')) == want, name .. ' differs from the project\'s own export')
  end
  local ini = file_text(real.get_ini_file()) or ''
  assert(not ini:find(batch.TMP_NAME, 1, true), 'a temporary copy is in Recent projects')
  assert(file_text(at('Bob/Bob final/Diagrams/Form chart.svg')) == 'Bob drew this')
  assert(file_text(at('Bob/Bob final/Diagrams (regenerated)/Form chart.svg')), summary)
  assert(file_text(at('Cara/Diagrams - v1/Form chart.svg')) and file_text(at('Cara/Diagrams - v2/Form chart.svg')), summary)
  assert(not file_text(at('Eve/Diagrams/' .. batch.MARKER)))
  for _, want in ipairs({ '6 projects found: 4 exported, 2 with errors', 'Figures written: 9', 'Dynamic contour: skipped, no dynamic contour track',
      'no frequency range for Pad (Verse)', 'Sources with no spans marked: Unused.', 'left alone',
      'this is not a REAPER project file', 'Nothing to export', 'Frank.zip', 'Alice' .. sep .. 'Backups', 'Fire-bak.rpp' }) do
    assert(summary:find(want, 1, true), 'summary lacks ' .. want .. '\n' .. summary)
  end
  assert(said[#said]:find('Exported 4 of 6 projects (36 figures)', 1, true), said[#said])
  write_file('batch-summary.txt', summary)

  -- Running again writes into the same folders instead of making more, and keeps a copy the
  -- instructor marked up there.
  write_bytes(at('Alice/Diagrams/Form chart graded.drawio'), 'graded')
  write_bytes(at('Alice/Diagrams/Stereo location 01 Intro graded.svg'), 'graded')
  report = run_script(chooser)
  assert(file_text(at('Alice/Diagrams/Form chart graded.drawio')) == 'graded'
    and file_text(at('Alice/Diagrams/Stereo location 01 Intro graded.svg')) == 'graded', 'a marked-up copy was lost')
  assert(report.projects[1].diagrams:gsub('\\', '/') == 'Alice/Diagrams', report.projects[1].diagrams)
  assert(report.projects[2].diagrams:gsub('\\', '/') == 'Bob/Bob final/Diagrams (regenerated)', report.projects[2].diagrams)
  assert(not file_text(at('Bob/Bob final/Diagrams (regenerated 2)/Form chart.svg')))

  -- If a copy gets marked as changed, closing its tab still asks nothing. (A save prompt
  -- would stop the whole test run.)
  local marked = 0
  local dirtying = fake({
    Main_openProject = function(name)
      real.Main_openProject(name)
      if not name:find('MUS109 empty', 1, true) then
        local proj = real.EnumProjects(-1)
        real.MarkProjectDirty(proj)
        if real.IsProjectDirty(proj) ~= 0 then marked = marked + 1 end
      end
    end,
  })
  tabs = open_tabs()
  report = batch.run(dirtying, at('Cara'))
  assert(marked == 2, 'the copies were not marked as changed: ' .. marked)
  assert(not report.stopped and report.projects[1].ok and report.projects[2].ok, report.stopped)
  assert(open_tabs() == tabs and real.EnumProjects(-1) == current, 'tabs not restored after changed copies')
end)

-- The batch takes every effect out of the copy it opens, the contour's too, and reads the
-- drawn points from the student's file.
test('batch export draws the dynamic contour, with or without its effect installed', function()
  local sep = export.sep(real)
  local root = tmpdir .. 'batch-contour-' .. os.time()
  local proj, before = open_scratch('contour-student')
  local _, path = real.EnumProjects(-1)
  local ok, err = pcall(function()
    model.add_source(real, proj, 'Vocals')
    model.add_section(real, proj, 'Intro', 0, 20)
    model.add_section(real, proj, 'Verse', 20, 40)
    assert(actions.create_contour(real, proj))
    local tr = model.contour_track(real, proj)
    local env = real.GetFXEnvelope(tr, model.contour_fx(real, tr), 0, false)
    add_points(env, { { 7.123456, 3.3 }, { 15, 8, contour.SHAPE.square }, { 25, 5, contour.SHAPE.bezier }, { 38, 10 } })
    assert(actions.set_rdl(real, proj, 5))
    -- A second copy of the effect on the track isn't the contour.
    local extra = real.TrackFX_AddByName(tr, contour.FX_NAME, false, -1)
    add_points(real.GetFXEnvelope(tr, extra, 0, true), { { 30, 1 } })
    model.set_setting(real, proj, 'title', 'Fire')
    local done, msg = actions.export_all(real, proj, { dir = root .. sep .. 'reference' })
    assert(done, msg)
  end)
  local close_err = close_scratch(proj, before)
  assert(ok, err)
  assert(not close_err, close_err)
  local rpp = file_text(path)
  local want = file_text(root .. sep .. 'reference' .. sep .. 'Dynamic contour - whole song.svg')
  assert(want, 'no reference figure')

  local students = {
    Ana = rpp,
    -- This computer has no effect by that name, so opening it would stop at a dialog.
    Ben = (rpp:gsub('MUS109/mus109_dynamic_contour', 'MUS109/not-installed/mus109_dynamic_contour')),
    Cy = (rpp:gsub('\r?\n', '\r\n')),
  }
  assert(students.Ben ~= rpp, 'the effect\'s path was not found in the project')
  for name, text in pairs(students) do
    real.RecursiveCreateDirectory(root .. sep .. 'class' .. sep .. name, 0)
    write_bytes(root .. sep .. 'class' .. sep .. name .. sep .. 'Fire.rpp', text)
  end
  local opened = 0
  local report = batch.run(fake({ Main_openProject = function(name)
    local text = file_text((name:gsub('^noprompt:template:', ''))) or ''
    if text:find('<TRACK', 1, true) then
      opened = opened + 1
      for _, chunk in ipairs({ '<FXCHAIN', '<JS', '<VST', '<SOURCE' }) do
        assert(not text:find(chunk, 1, true), 'the copy REAPER opens still has ' .. chunk)
      end
    end
    real.Main_openProject(name)
  end }), root .. sep .. 'class')
  local summary = file_text(report.summary) or ''
  assert(opened == 3 and #report.projects == 3 and not report.stopped, summary)
  for name, text in pairs(students) do
    local folder = root .. sep .. 'class' .. sep .. name .. sep
    assert(file_text(folder .. 'Diagrams' .. sep .. 'Dynamic contour - whole song.svg') == want,
      name .. ': the contour is missing or differs from the project\'s own export\n' .. summary)
    assert(file_text(folder .. 'Fire.rpp') == text, name .. '\'s project was changed')
  end
  assert(select(2, summary:gsub('Dynamic contour: 1\n', '')) == 3, summary)
end)

test('batch export reports a locked Diagrams folder once and leaves the lock', function()
  local sep = export.sep(real)
  local root = tmpdir .. 'batch-lock-' .. os.time()
  local diagrams = root .. sep .. 'Gia' .. sep .. 'Diagrams'
  real.RecursiveCreateDirectory(diagrams, 0)
  write_bytes(root .. sep .. 'Gia' .. sep .. 'Fire.rpp', student_rpp(root .. sep .. 'reference'))
  write_bytes(diagrams .. sep .. batch.MARKER, 'from an earlier run')
  write_bytes(diagrams .. sep .. 'Form chart.svg', 'earlier figure')
  local made = os.time() - 86400
  assert(export.claim(real, diagrams, { session = 'a-student-session', time = made }))
  local report = batch.run(real, root)
  local summary = file_text(root .. sep .. batch.SUMMARY_NAME) or ''
  local gia
  for _, p in ipairs(report.projects) do if p.rel:find('Gia', 1, true) then gia = p end end
  assert(gia and not gia.ok and not report.stopped, summary)
  local _, n = summary:gsub('is locked', '')
  assert(n == 1, 'the lock should be reported once:\n' .. summary)
  for _, want in ipairs({ '"Diagrams" is locked (lock made ' .. os.date('%Y-%m-%d %H:%M', made),
      'REAPER quit during an export', 'Form chart, Frequency spectrum', 'The lock was left in place',
      'Clear the export lock', export.LOCK_NAME }) do
    assert(summary:find(want, 1, true), 'summary lacks ' .. want .. '\n' .. summary)
  end
  local lock = export.lock_info(real, diagrams)
  assert(lock and lock.session == 'a-student-session', 'the batch cleared the lock')
  assert(file_text(diagrams .. sep .. 'Form chart.svg') == 'earlier figure')
  assert(export.clear_lock(real, diagrams, lock.token))
end)

test('batch export keeps long names apart and says what it did not export', function()
  local sep = export.sep(real)
  local root = tmpdir .. 'batch-messy-' .. os.time()
  local function at(path) return root .. sep .. path:gsub('/', sep) end
  local function add(path, text)
    real.RecursiveCreateDirectory(at(path):match('^(.*)[/\\]'), 0)
    write_bytes(at(path), text)
  end
  local rpp = student_rpp(root .. '-reference')
  -- Their Diagrams folder names are cut to the same 60 characters.
  local long = 'Final analysis of the song for the mixing assignment, MUS 109, '
  add('Ann/' .. long .. 'draft 1.rpp', rpp)
  add('Ann/' .. long .. 'DRAFT 2.rpp', rpp)
  add('Ben/essay.docx', 'PK')
  add('Ben/Ben.rar', 'Rar!')
  add('Cy/Cy.7z', '7z')
  add('Cy/a/b/c/d/e/f/Deep.rpp', rpp)
  real.RecursiveCreateDirectory(at('Dee/Diagrams'), 0)
  -- A contour track nobody drew on.
  local proj, before = open_scratch('undrawn')
  local _, path = real.EnumProjects(-1)
  local ok, err = pcall(function()
    model.add_source(real, proj, 'Vocals')
    assert(actions.create_contour(real, proj))
  end)
  local close_err = close_scratch(proj, before)
  assert(ok and not close_err, err or close_err)
  add('Eli/Undrawn.rpp', file_text(path))

  local found = batch.find_projects(real, root)
  assert(table.concat(found.empty, ',') == 'Ben' .. sep .. ',Dee' .. sep, table.concat(found.empty, ','))
  assert(#found.deep == 1 and #found.zips == 2, #found.deep .. ' deep, ' .. #found.zips .. ' zips')

  -- One of them is open, with a change that isn't saved.
  local tab, previous = open_scratch('open-student')
  local _, open_path = real.EnumProjects(-1)
  real.MarkProjectDirty(tab)
  add('Fay/Fay.rpp', rpp)
  local report = batch.run(fake({ EnumProjects = function(i)
    local p, name = real.EnumProjects(i)
    if p == tab and i >= 0 then name = at('Fay/Fay.rpp') end
    return p, name
  end }), root)
  real.Main_SaveProject(tab, false)
  assert(not close_scratch(tab, previous))
  local summary = file_text(report.summary) or ''

  local folders = {}
  for _, p in ipairs(report.projects) do
    if p.rel:find('^Ann') then folders[#folders + 1] = p.diagrams; assert(p.ok, summary) end
  end
  assert(#folders == 2 and folders[1]:lower() ~= folders[2]:lower(), 'one folder for both:\n' .. summary)
  for _, folder in ipairs(folders) do assert(file_text(at(folder .. '/Form chart.svg')), folder) end
  for _, want in ipairs({ 'Folders with no REAPER project in them:', 'Folders too deeply nested', 'Ben.rar', 'Cy.7z',
      'it is a flat line that may never have been drawn', 'open in REAPER with unsaved changes' }) do
    assert(summary:find(want, 1, true), 'summary lacks ' .. want .. '\n' .. summary)
  end
  assert(select(2, summary:gsub('unsaved changes', '')) == 1, summary)
end)

-- The path of a folder below `from` whose whole path is n bytes long, in folder names of at
-- most 120.
local function deep_folder(from, n)
  local sep, path = export.sep(real), from
  while #path < n do
    local room = n - #path - 1
    path = path .. (room > 0 and sep .. ('d'):rep(math.min(room, 120)) or 'd')
  end
  assert(#path == n, ('%d, not %d; the checkout is too deep for this test'):format(#path, n))
  return path
end

-- REAPER on Windows creates no folder whose path is 248 to 255 characters, though files in
-- one are fine (mix-7sr), so the lengths here run through that gap and past 260.
test('export and batch export write every figure into very long paths', function()
  local sep = export.sep(real)
  -- Not in the job folder on Windows: run_windows.sh can't zip paths this long back out.
  local base = export.is_windows(real) and os.getenv('TEMP') .. sep or tmpdir
  local root = (base .. 'batch-long-' .. os.time()):gsub('[/\\]+', sep)
  local function deep(name, n) return deep_folder(root .. sep .. name, n) end
  local rpp = student_rpp(root .. '-reference')
  local students = {} -- {folder, file}
  local function add(folder, file)
    assert(export.make_dir(real, folder), 'could not make a folder ' .. #folder .. ' long')
    write_bytes(folder .. sep .. file, rpp)
    students[#students + 1] = { folder = folder, file = file }
  end
  -- "\Diagrams" adds 9: these put Diagrams at 247 (the last REAPER makes), 248, 255 and 256.
  for _, n in ipairs({ 238, 239, 246, 247 }) do add(deep('a' .. n, n), 'Fire.rpp') end
  -- The project's own folder in the gap, then one below it, then paths past 260.
  for _, n in ipairs({ 248, 255, 270, 420 }) do add(deep('b' .. n, n), 'Fire.rpp') end
  add(deep('c', 251) .. sep .. 'Zoë Canción d’été', 'Canción.rpp')
  add(root .. sep .. 'e', ('n'):rep(246) .. '.rpp')

  local report = batch.run(real, root)
  local summary = file_text(report.summary) or ''
  assert(#report.projects == #students and not report.stopped, summary:sub(1, 2000))
  local by = {}
  for _, p in ipairs(report.projects) do by[root .. sep .. p.rel] = p end
  local long = 0
  for _, s in ipairs(students) do
    local p = by[s.folder .. sep .. s.file]
    local where = #s.folder .. ': '
    assert(p and p.ok and #p.errors == 0, where .. tostring(p and p.errors[1]))
    assert(file_text(s.folder .. sep .. s.file) == rpp, where .. 'the project was changed')
    local dir = root .. sep .. p.diagrams
    for _, name in ipairs({ 'Form chart.svg', 'Form chart.drawio', 'Frequency over time - whole song.drawio',
                            'Stereo location 02 Verse.svg', 'index.html', batch.MARKER }) do
      assert(file_text(dir .. sep .. name), where .. 'no ' .. name)
    end
    -- Windows alone: say which figures its own programs can't open.
    local warned = table.concat(p.notes, ' '):find('longer than 259', 1, true) ~= nil
    local longest = utf8.len(dir .. sep .. 'Frequency over time - whole song.drawio')
    if export.is_windows(real) and longest > 259 then long = long + 1; assert(warned, where .. 'no note about the long path') end
    if not export.is_windows(real) then assert(not warned, where .. 'a Windows note on this system') end
  end
  assert(long > 0 or not export.is_windows(real), 'no case was long enough to warn about')
end)

test('Windows paths over 259 characters are not handed to File Explorer', function()
  local ran
  local function on(os_name)
    return fake({ GetOS = function() return os_name end, ExecProcess = function(cmd) ran = cmd end })
  end
  local function open(os_name, path)
    ran = nil
    local ok, msg = export.open_path(on(os_name), path, 'the Diagrams folder')
    assert(ok == (ran ~= nil), 'ran and ok disagree')
    return ok, msg
  end
  local function path(n) return 'C:\\' .. ('d'):rep(n - 3) end
  assert(open('Win64', path(259)) and ran == 'explorer "' .. path(259) .. '"', ran)
  local ok, msg = open('Win64', path(260))
  assert(not ok)
  for _, want in ipairs({ "can't open the Diagrams folder", '260 characters', '259 at most',
      'move the project folder', 'shorter names' }) do
    assert(msg:find(want, 1, true), 'no "' .. want .. '" in: ' .. msg)
  end
  -- Characters, not bytes, and one outside the BMP is two UTF-16 units.
  assert(open('Win64', path(258) .. 'é'))
  assert(not open('Win64', path(259) .. 'é'))
  assert(open('Win64', path(257) .. '🎵'))
  assert(not open('Win64', path(258) .. '🎵'))
  for _, os_name in ipairs({ 'macOS-arm64', 'OSX64' }) do
    assert(open(os_name, '/' .. ('d'):rep(600)))
  end
end)

-- The panel's two footer buttons on projects whose Diagrams folder is <project folder> + 9
-- characters and report page + 20, so each crosses 259 at a different depth. Real folders:
-- on Windows the refusal is real, elsewhere both always open.
in_scratch_project('open folder and open report say why a Windows path is too long to open', function(proj)
  local sep = export.sep(real)
  local windows = export.is_windows(real)
  -- Not in the job folder on Windows: run_windows.sh can't zip paths this long back out.
  local root = ((windows and os.getenv('TEMP') .. sep or tmpdir) .. 'open-long-' .. os.time()):gsub('[/\\]+', sep)
  for _, case in ipairs({
    { n = 239, folder = true, report = true },  -- 248 and 259
    { n = 240, folder = true, report = false }, -- 249 and 260
    { n = 250, folder = true, report = false }, -- 259 and 270
    { n = 251, folder = false, report = false }, -- 260 and 271
  }) do
    local dir = deep_folder(root .. sep .. 'p' .. case.n, case.n)
    assert(export.make_dir(real, dir .. sep .. export.FOLDER))
    write_bytes(dir .. sep .. export.FOLDER .. sep .. 'Form chart.svg',
      '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"></svg>')
    local ran = {}
    local r = fake({
      EnumProjects = function(i) if i == 0 then return proj, dir .. sep .. 'Fire.rpp' end end,
      ExecProcess = function(cmd) ran[#ran + 1] = cmd end,
    })
    local where = case.n .. ': '

    local ok, msg = actions.open_folder(r, proj)
    if case.folder or not windows then
      assert(ok and msg == '' and #ran == 1 and ran[1]:find(export.FOLDER .. '"', 1, true), where .. tostring(msg))
    else
      assert(not ok and #ran == 0 and msg:find("can't open the Diagrams folder", 1, true), where .. tostring(msg))
    end

    ran = {}
    ok, msg = actions.open_report(r, proj)
    if case.report or not windows then
      assert(ok and msg == '' and #ran == 1 and ran[1]:find('index.html"', 1, true), where .. tostring(msg))
    else
      assert(not ok and #ran == 0 and msg:find("can't open the report", 1, true), where .. tostring(msg))
    end
    -- The page is rebuilt either way.
    assert(file_text(dir .. sep .. export.FOLDER .. sep .. 'index.html'), where .. 'no report page')
  end
end)

test('a Diagrams folder that cannot be made is reported', function()
  local sep = export.sep(real)
  local file = (tmpdir .. 'a-file-' .. os.time()):gsub('[/\\]+', sep)
  write_bytes(file, 'not a folder')
  assert(not export.make_dir(real, file .. sep .. 'Diagrams'))
  local before = export.out_dir
  export.out_dir = file .. sep .. 'Diagrams'
  local ran, dir, msg = pcall(export.diagram_dir, real, nil)
  export.out_dir = before
  assert(ran, dir)
  assert(not dir and msg:find('Could not make the folder', 1, true) and msg:find('shorter path', 1, true), tostring(msg))
end)

local function finish()
  local f = assert(io.open(testdir .. 'results.txt', 'w'))
  f:write(('REAPER %s, ReaImGui %s, %s\n'):format(real.GetAppVersion(),
    setup.reaimgui_version(real) or 'none', os.date('%Y-%m-%d %H:%M')))
  f:write(table.concat(result, '\n'), '\n')
  f:close()
  real.ShowConsoleMsg(table.concat(result, '\n') .. '\n')
  if os.getenv('MIX_TEST_QUIT') == '1' then
    -- Quitting with an unsaved project would stop at a save prompt; stay open instead.
    local i, dirty = 0, false
    while real.EnumProjects(i) do
      if real.IsProjectDirty(real.EnumProjects(i)) ~= 0 then dirty = true end
      i = i + 1
    end
    if dirty then
      real.ShowConsoleMsg('Not quitting: a project has unsaved changes.\n')
    else
      real.Main_OnCommand(40004, 0) -- File: Quit REAPER
    end
  end
end

-- Window smoke test: draws the real panel against a populated scratch project across
-- deferred frames, so results are written when it ends. MIX_TEST_HOLD=<seconds> keeps
-- the window up longer (for screenshots).
local smoke_proj, before = open_scratch('panel')
model.set_setting(real, smoke_proj, 'title', 'Fire')
for _, spec in ipairs({ { 'Vocals', nil, '#b85450' }, { 'Keys', nil, '#d6b656' }, { 'Guitar 1', nil, '#6c8ebf' },
                        { 'Kick', 'Drums', nil }, { 'Snare', 'Drums', nil }, { 'Hi-hat', 'Drums', nil } }) do
  local tr = model.add_source(real, smoke_proj, spec[1], { tier = spec[2], color = spec[3] })
  -- Varied positions, distances and ranges, so the Space and Frequency previews have
  -- something to draw.
  local i = #model.read(real, smoke_proj).sources
  local item = model.add_state(real, tr, 20, 60, { pan_l = -46 + 12 * i, pan_r = -38 + 12 * i, distance = i % 5 + 1,
                                                   freq_lo = 50 * i, freq_hi = 900 * i, density = i % 5 + 1 })
  if spec[1] == 'Vocals' then
    -- The Space, Frequency and Loudness tabs draw their controls for the selection: a
    -- part-set span shows both set values (stereo, frequency, dynamic) and 'not set'
    -- ones (distance, density). Its stereo image moves, so the move controls draw too.
    model.write_attrs(real, item, { pan_l = -18, pan_r = 6, pan_l_end = 4, pan_r_end = 30, freq_lo = 180,
                                    freq_hi = 4200, dynamic = 'mf', distance = false, density = false })
    real.SelectAllMediaItems(smoke_proj, false)
    real.SetMediaItemSelected(item, true)
  end
end
for i, s in ipairs({ { 'Intro', 0, 20 }, { 'Verse 1', 20, 62 }, { 'Verse 2', 62, 91 } }) do
  model.add_section(real, smoke_proj, s[1], s[2], s[3], i == 2 and '#3366cc' or nil)
end
-- The Loudness tab's Whole track part draws its preview from a drawn contour and RDL.
do
  local ok_contour, tr, env = pcall(model.ensure_contour, real, smoke_proj)
  if ok_contour and env then
    real.SetEnvelopePoint(env, 0, 0, 2, 1, 0, false, true) -- the starting point
    for _, p in ipairs({ { 20, 5, 0 }, { 40, 7 }, { 75, 6 } }) do
      real.InsertEnvelopePoint(env, p[1], p[2], p[3] or 1, 0, false, true)
    end
    real.Envelope_SortPoints(env)
    model.set_rdl(real, smoke_proj, 5)
  else
    result[#result + 1] = 'FAIL panel test contour track: ' .. tostring(tr)
  end
end
real.SetEditCurPos2(smoke_proj, 30, false, false) -- in Verse 1, so the previews show the spans

-- Never raise here: an error in a deferred callback opens a blocking dialog in REAPER.
local function close_smoke_project()
  local err = close_scratch(smoke_proj, before)
  if err then result[#result + 1] = 'FAIL panel test cleanup: ' .. err end
end

local hold = tonumber(os.getenv('MIX_TEST_HOLD') or '') or 0
-- 96: 16 frames a tab. With 8, a tab that is drawn one frame late (as in the test VM) leaves the
-- Space tab no steady frame before its rows go, and nothing to compare.
local total_frames = math.max(96, math.floor(hold * 30))
local tabs_drawn = {}
local PANEL_TABS = { 'Sections', 'Sources', 'Space', 'Frequency', 'Loudness/Each source', 'Loudness/Whole track' }
local smoke_previews = {} -- figure key -> ops drawn, or the preview's error
local smoke_places = {}   -- each frame's figure position in the side column, and where the steps ended
local smoke_layouts = {}  -- 'beside' / 'below' -> true once a preview was drawn that way
local smoke_lock = {}     -- {dir, offer = ui.lock_offer(), cleared}
local listen = dofile(bundle .. 'listen.lua')
local smoke_listen = {}   -- what the footer said while filtering, and after
local removed_at         -- the frame whose start removes the rows beside the Space preview
-- MIX_TEST_WIDTH=<px> holds one window width for screenshots; otherwise it alternates
-- between a wide window (preview beside the steps) and a narrow one (preview below).
-- MIX_TEST_HEIGHT=<px> picks another height (the VM's screen is 768 px tall).
local fixed_width = tonumber(os.getenv('MIX_TEST_WIDTH') or '') or (hold > 0 and 1200) or nil
local smoke_size = { fixed_width or 1200, tonumber(os.getenv('MIX_TEST_HEIGHT') or '') or 780 }
MIX_DIAGRAMS_SMOKE = { frames = total_frames, previews = smoke_previews, layouts = smoke_layouts, places = smoke_places, size = smoke_size,
  -- An equal share of the run on each tab, so every tab's drawing code runs.
  on_frame = function(n, ui)
    if n > 1 and ui.drawn_tab() then tabs_drawn[ui.drawn_tab()] = true end
    -- MIX_TEST_TAB=<name> (screenshot mode): visit every tab in the first frames, then
    -- stay on the named tab for the rest of the hold.
    local stay = os.getenv('MIX_TEST_TAB')
    local plan = {}
    for i, name in ipairs(PANEL_TABS) do
      local at = stay and (2 * i - 1) or math.max(1, math.floor((i - 1) * total_frames / #PANEL_TABS))
      plan[at] = name
    end
    if stay then plan[2 * #PANEL_TABS + 1] = stay end
    if plan[n] then ui.select_tab(plan[n]) end
    MIX_DIAGRAMS_SMOKE.frame = n
    -- In the test VM, a held panel asks the host for one screenshot halfway (reaper-vm's
    -- shots/NAME.want). No assert: an error in a deferred callback opens a blocking dialog.
    local vm_job = os.getenv('REAPER_VM_JOB')
    if vm_job and hold > 0 and n == total_frames // 2 then
      real.RecursiveCreateDirectory(vm_job .. '/shots', 0)
      local want = io.open(vm_job .. '/shots/panel.want', 'w')
      if want then want:close() end
    end
    -- Each tab's preview alternates between its figures; MIX_TEST_PREVIEW=2 holds the second.
    MIX_DIAGRAMS_SMOKE.preview_figure = tonumber(os.getenv('MIX_TEST_PREVIEW') or '') or (n % 2 + 1)
    -- Halfway through the Space tab, Vocals stops moving, which removes a row of controls.
    if not stay then removed_at = math.floor(2.5 * total_frames / #PANEL_TABS) end
    if not stay and n == removed_at then
      actions.set_span_values(real, smoke_proj, { real.GetSelectedMediaItem(smoke_proj, 0) },
        { pan_l_end = false, pan_r_end = false })
    end
    if not fixed_width then smoke_size[1] = n % 4 < 2 and 1200 or 680 end
    -- Listen in parts filtering: the footer says so, until it is back to normal.
    -- MIX_TEST_LISTEN=1 keeps it filtering for screenshots. Without its window, which
    -- would cover the panel.
    if n == 10 then
      local fx, master = listen.add(real)
      if fx then
        real.TrackFX_SetParam(master, fx, listen.BAND_PARAM, 5)
        real.TrackFX_SetParam(master, fx, listen.SIGNAL_PARAM, 2)
      end
    elseif n == 14 then
      smoke_listen.on = ui.heard()
      if not os.getenv('MIX_TEST_LISTEN') then listen.normal(real) end
    elseif n == 17 then
      smoke_listen.off = ui.heard() == nil
    end
    -- An export finds a lock left by a crash: the status line offers to clear it, and the
    -- button draws for a few frames. MIX_TEST_LOCK=1 keeps it for screenshots.
    if n == 3 then
      local dir = export.diagram_dir(real, smoke_proj)
      smoke_lock.dir = dir
      if dir and export.claim(real, dir, { session = 'an-earlier-session', time = os.time() - 600 }) then
        ui.report(actions.export_form(real, smoke_proj))
        smoke_lock.offer = ui.lock_offer()
      end
    elseif n == 8 and smoke_lock.offer and not os.getenv('MIX_TEST_LOCK') then
      ui.report(export.clear_lock(real, smoke_lock.dir, smoke_lock.offer.lock.token))
      smoke_lock.cleared = not export.lock_info(real, smoke_lock.dir) and not ui.lock_offer()
    end
  end,
  done = function(rep)
  MIX_DIAGRAMS_SMOKE = nil
  local heard_ok = smoke_listen.on == '500 Hz band, side only'
    and (smoke_listen.off or os.getenv('MIX_TEST_LISTEN') ~= nil)
  result[#result + 1] = (heard_ok and 'PASS ' or 'FAIL ') .. 'panel says when Listen in parts is filtering'
    .. (heard_ok and '' or (' (' .. tostring(smoke_listen.on) .. ', ' .. tostring(smoke_listen.off) .. ')'))
  pcall(function()
    for _, fx in ipairs(listen.instances(real)) do real.TrackFX_Delete(real.GetMasterTrack(0), fx) end
  end)
  local offered = smoke_lock.offer and smoke_lock.offer.lock and not smoke_lock.offer.lock.mine
  local lock_ok = offered and (smoke_lock.cleared or os.getenv('MIX_TEST_LOCK') ~= nil)
  if smoke_lock.dir then
    pcall(function()
      local left = export.lock_info(real, smoke_lock.dir)
      if left then export.clear_lock(real, smoke_lock.dir, left.token) end
    end)
  end
  result[#result + 1] = (lock_ok and 'PASS ' or 'FAIL ') .. 'panel offers to clear a lock left by a crash'
  if rep.ui and rep.ui.drawn_tab() then tabs_drawn[rep.ui.drawn_tab()] = true end
  local shown = rep.ui and rep.ui.project()
  close_smoke_project()
  local ok = rep.shown == 'window' and rep.drawn > 0
  result[#result + 1] = (ok and 'PASS ' or 'FAIL ') .. 'panel draws a populated project'
    .. (ok and (' (' .. rep.drawn .. ' frames)') or (': ' .. tostring(rep.error or rep.shown)))
  local missing = {}
  for _, t in ipairs(PANEL_TABS) do if not tabs_drawn[t] then missing[#missing + 1] = t end end
  result[#result + 1] = (#missing == 0 and 'PASS ' or 'FAIL ') .. 'panel draws every tab ('
    .. table.concat(PANEL_TABS, ', ') .. ')' .. (#missing == 0 and '' or (': never drew ' .. table.concat(missing, ', ')))
  local sees = shown and #shown.sources == 6 and #shown.sections == 3 and shown.tiers[1] == 'Drums'
  result[#result + 1] = (sees and 'PASS ' or 'FAIL ') .. 'panel reads the project it shows'
  result[#result + 1] = (rep.dockable and 'PASS ' or 'FAIL ') .. 'window docking is enabled'
  local bad = {}
  for _, key in ipairs({ 'holistic', 'stereo', 'spectrum', 'over_time', 'balance', 'contour' }) do
    local v = smoke_previews[key]
    if os.getenv('MIX_TEST_PREVIEW') then v = v or 1 end -- held on one figure for screenshots
    if type(v) ~= 'number' or v == 0 then bad[#bad + 1] = key .. ': ' .. tostring(v) end
  end
  result[#result + 1] = (#bad == 0 and 'PASS ' or 'FAIL ') .. 'panel previews every figure'
    .. (#bad == 0 and '' or (' (' .. table.concat(bad, '; ') .. ')'))
  if not fixed_width then
    local both = smoke_layouts.beside and smoke_layouts.below
    result[#result + 1] = (both and 'PASS ' or 'FAIL ') .. 'panel draws previews beside and below the steps'
    local shown, spots, seen, first_frame = {}, {}, {}, nil
    -- The steps child gets its scrollbar from its second frame on (ImGui sizes it from the
    -- previous frame's content), so its first frame wraps wider and ends higher than the
    -- steady frames beside it do. Only the steady frames show whether the rows went: every
    -- one after Vocals stops moving must end above where the ones before it ended.
    for _, p in ipairs(smoke_places) do
      if p.kind == 'space' then
        local spot = ('%g,%g'):format(p.x, p.y)
        if not seen[spot] then seen[spot] = true; spots[#spots + 1] = spot end
        first_frame = first_frame or p.frame
        if p.frame ~= first_frame then shown[#shown + 1] = p end
      end
    end
    local low, high, before, after = math.huge, -math.huge, 0, 0
    for _, p in ipairs(shown) do
      if p.frame >= removed_at then after, low = after + 1, math.min(low, p.steps_end)
      else before, high = before + 1, math.max(high, p.steps_end) end
    end
    local shrank = before > 0 and after > 0 and low < high
    local traced = {}
    for _, p in ipairs(smoke_places) do
      if p.kind == 'space' then
        traced[#traced + 1] = ('%d:%g'):format(p.frame, p.steps_end) .. (p.frame == first_frame and ' (first frame)' or '')
      end
    end
    result[#result + 1] = (shrank and #spots == 1 and 'PASS ' or 'FAIL ') .. 'preview stays put when rows beside it go away ('
      .. table.concat(spots, ' ') .. '; steps ended at ' .. table.concat(traced, ' ') .. ')'
  end
  finish()
end }
local ok, err = pcall(dofile, bundle .. 'MUS109_Mix_Diagrams.lua')
if not ok then
  MIX_DIAGRAMS_SMOKE = nil
  close_smoke_project()
  result[#result + 1] = 'FAIL panel draws a populated project: ' .. tostring(err)
  finish()
end
