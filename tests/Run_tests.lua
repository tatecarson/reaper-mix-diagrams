-- Run in REAPER (Actions > Load ReaScript, or pass this file to REAPER on the command line).
-- Writes tests/results.txt. If the environment variable MIX_TEST_QUIT=1 is set, REAPER quits afterward.
local testdir = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local bundle = testdir .. '../'
local setup = dofile(bundle .. 'setup_check.lua')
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
