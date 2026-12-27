-- MUS 109 Mix Diagrams: ReaPack trial install. Started only by tools/reapack_trial.sh,
-- in the test VM's REAPER, whose resource folder is a temp folder. It adds this
-- checkout as a ReaPack repository through ReaPack's ReaScript API, lets ReaPack install
-- the package, then checks what students depend on:
--   1. every file of the package lands together in Scripts/MUS109/Mix Diagrams/, byte for
--      byte as in the checkout, and ReaPack's registry owns it;
--   2. the JSFX lands next to the scripts and not under Effects/;
--   3. the three entry scripts are in the Action List;
--   4. MUS109_Check_Setup.lua passes when it runs from the installed folder;
--   5. making a contour track installs the effect into Effects/MUS109/ under the name
--      saved projects use (JS:MUS109/mus109_dynamic_contour.jsfx);
--   6. "Listen in parts" puts its effect into Monitoring FX from the installed folder;
--   7. the panel opens from the installed folder.
-- It writes PASS/FAIL/INFO lines to MIX_TRIAL_OUT, then MIX_TRIAL_DONE if set, and quits REAPER. Nothing here may
-- raise inside a deferred callback (REAPER would show a blocking error dialog), so every
-- step runs under pcall and a failure ends the trial.
--
-- Not exercised (it needs hands): Browse packages > right-click > Install > Apply, and
-- running the installed scripts from the Action List itself.
local r = reaper
local URL = assert(os.getenv('MIX_TRIAL_URL'), 'MIX_TRIAL_URL')
local OUT = assert(os.getenv('MIX_TRIAL_OUT'), 'MIX_TRIAL_OUT')
local REPO = assert(os.getenv('MIX_TRIAL_REPO'), 'MIX_TRIAL_REPO')
local RES = r.GetResourcePath()
local sep = (r.GetOS() or ''):match('^Win') and '\\' or '/'
local function join(...)
  local parts = { ... }
  for i = 2, #parts do parts[i] = parts[i]:gsub('[/\\]+$', '') end
  return table.concat(parts, sep)
end
local INSTALLED = join(RES, 'Scripts', 'MUS109', 'Mix Diagrams') .. sep
local lines, failures = {}, 0
local function flush() -- true when all of it was written
  local f = io.open(OUT, 'w')
  if not f then return false end
  local wrote = f:write(table.concat(lines, '\n'), '\n')
  return f:close() and wrote ~= nil
end
-- Written as it happens, so a REAPER that stalls or is killed still leaves a record.
local function say(s) lines[#lines + 1] = s flush() end
local function check(name, ok, detail)
  if not ok then failures = failures + 1 end
  local extra = detail ~= nil and detail ~= '' and (': ' .. tostring(detail)) or ''
  say((ok and 'PASS ' or 'FAIL ') .. name .. extra)
end

local function read(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local text = f:read('a')
  f:close()
  return text
end

local function files_in(dir)
  local names = {}
  r.EnumerateFiles(dir, -1)
  local i = 0
  while true do
    local name = r.EnumerateFiles(dir, i)
    if not name then break end
    names[#names + 1] = name
    i = i + 1
  end
  table.sort(names)
  return names
end

local function has(list, name)
  for _, n in ipairs(list) do if n == name then return true end end
  return false
end

-- The work happens in a scratch tab of our own, opened from a fresh file and saved
-- before quitting, so REAPER never asks to save (as tests/Run_tests.lua does).
local function open_scratch()
  local path = join(RES, 'reapack-trial-scratch.rpp')
  local f = assert(io.open(path, 'w'))
  f:write('<REAPER_PROJECT 0.1 "7.0" 0\n>\n')
  f:close()
  local before = r.EnumProjects(-1)
  r.Main_OnCommand(40859, 0) -- New project tab
  r.Main_openProject('noprompt:' .. path)
  local proj = r.EnumProjects(-1)
  if proj == before or not proj then error('could not open a scratch project tab') end
  return proj
end

local function finish()
  -- No marker after a failed write: the runner then reports a failed run, not a cut-off pass.
  local done = flush() and os.getenv('MIX_TRIAL_DONE') and io.open(os.getenv('MIX_TRIAL_DONE'), 'w')
  if done then done:close() end
  local i, dirty = 0, false
  while r.EnumProjects(i) do
    if r.IsProjectDirty(r.EnumProjects(i)) ~= 0 then dirty = true end
    i = i + 1
  end
  if dirty then say('INFO not quitting: a project tab has unsaved changes') flush() return end
  r.Main_OnCommand(40004, 0) -- File: Quit REAPER
end

-- Runs fn (which may raise; the error becomes a FAIL), saves every project tab, then
-- quits REAPER. Arguments (the panel test's report) are passed through.
local function end_trial(name, fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then check(name, false, tostring(err)) end
    local i = 0
    while r.EnumProjects(i) do
      local proj = r.EnumProjects(i)
      if r.IsProjectDirty(proj) ~= 0 and pcall(r.Main_SaveProject, proj, false) then
        say('INFO saved the scratch project')
      end
      i = i + 1
    end
    r.defer(finish)
  end
end

-- ---------------------------------------------------------------- after the install

local function verify()
  local api = {}
  for name in pairs(r) do if name:match('^ReaPack_') then api[#api + 1] = name:sub(10) end end
  table.sort(api)
  say('INFO REAPER ' .. r.GetAppVersion() .. ' (' .. r.GetOS() .. '), ReaPack ReaScript API: ' .. table.concat(api, ' '))
  say('INFO resource folder: ' .. RES)
  say('INFO installed from ' .. URL)

  -- 1. The files, together and unchanged. The package is every .lua file in the repo
  --    root plus the JSFX, which is what tools/make_index.sh lists.
  local names = {}
  for _, name in ipairs(files_in(REPO .. sep)) do
    if name:match('%.lua$') or name:match('%.jsfx$') then names[#names + 1] = name end
  end
  local missing, changed = {}, {}
  for _, name in ipairs(names) do
    local text = read(INSTALLED .. name)
    if not text then missing[#missing + 1] = name
    elseif text ~= read(join(REPO, name)) then changed[#changed + 1] = name end
  end
  check(('all %d package files are in Scripts/MUS109/Mix Diagrams/, as in the checkout'):format(#names),
    #missing == 0 and #changed == 0, ('missing: %s; different: %s'):format(table.concat(missing, ', '), table.concat(changed, ', ')))
  local extra = {}
  for _, name in ipairs(files_in(INSTALLED)) do if not has(names, name) then extra[#extra + 1] = name end end
  check('the installed folder holds nothing else', #extra == 0, table.concat(extra, ', '))
  say('INFO files: ' .. table.concat(names, ' '))

  -- 2. The JSFX is a plain file next to the scripts, not a ReaPack effect.
  local fx_file = join(RES, 'Effects', 'MUS109', 'mus109_dynamic_contour.jsfx')
  check('Effects/MUS109/ does not exist yet (the JSFX was not installed as a ReaPack effect)',
    read(fx_file) == nil)
  check('no copy of the JSFX anywhere else under Effects/', read(INSTALLED .. 'mus109_dynamic_contour.jsfx') ~= nil
    and read(join(RES, 'Effects', 'MUS109', 'Mix Diagrams', 'mus109_dynamic_contour.jsfx')) == nil)

  -- ReaPack's registry owns every installed file (scripts, modules and the JSFX).
  if r.ReaPack_GetOwner then
    local unowned = {}
    for _, name in ipairs(names) do
      local ok, entry = pcall(r.ReaPack_GetOwner, join(INSTALLED, name))
      if not ok or not entry then unowned[#unowned + 1] = name .. ' (' .. tostring(entry) .. ')'
      else pcall(r.ReaPack_FreeEntry, entry) end
    end
    check('ReaPack owns every installed file', #unowned == 0, table.concat(unowned, '; '))
  else
    say('INFO this ReaPack has no ReaPack_GetOwner API: ownership not checked')
  end

  -- 3. The Action List: the three entry scripts (ReaPack adds files with main="main"),
  --    and no module or JSFX of ours as an action.
  local all, ours, i = {}, {}, 0
  while true do
    local _, name = r.kbd_enumerateActions('', i)
    if not name or name == '' then break end
    for _, f in ipairs(names) do
      if name == 'Script: ' .. f or name:find('Mix Diagrams' .. sep .. f, 1, true) then ours[#ours + 1] = name end
    end
    i = i + 1
  end
  table.sort(ours)
  local want = { 'Script: MUS109_Check_Setup.lua', 'Script: MUS109_Export_All_Projects.lua', 'Script: MUS109_Mix_Diagrams.lua' }
  local absent = {}
  for _, w in ipairs(want) do if not has(ours, w) then absent[#absent + 1] = w end end
  check('the three entry scripts are in the Action List', #absent == 0,
    ('missing: %s; ours in the list: %s'):format(table.concat(absent, ', '), table.concat(ours, ' | ')))
  local extra_actions = {}
  for _, name in ipairs(ours) do if not has(want, name) then extra_actions[#extra_actions + 1] = name end end
  check('no module or the JSFX is in the Action List', #extra_actions == 0, table.concat(extra_actions, ', '))

  -- 4. Check Setup, run from the installed folder. Its message box and console output go
  --    to a table instead of windows, as in the tests.
  local fake = setmetatable({
    MB = function() return 1 end,
    ShowConsoleMsg = function() end,
    ClearConsole = function() end,
  }, { __index = r })
  MIX_CHECK_SETUP = { reaper = fake }
  local ok, report = pcall(dofile, INSTALLED .. 'MUS109_Check_Setup.lua')
  MIX_CHECK_SETUP = nil
  if type(report) ~= 'table' then
    check('MUS109_Check_Setup.lua passes from the installed folder', false, tostring(report))
  else
    local files
    for _, c in ipairs(report.checks) do if c.name == 'Mix Diagrams files' then files = c end end
    check('MUS109_Check_Setup.lua passes from the installed folder', report.ok, (report.text:gsub('\n', ' | ')))
    check('Check Setup finds every file next to the installed script', files ~= nil and files.status == 'PASS',
      files and files.detail)
    say('INFO Check Setup says: ' .. (files and (files.status .. ' ' .. files.name .. ': ' .. files.detail) or 'nothing about the files'))
  end

  -- 5. Making a contour track installs the effect where REAPER finds it.
  local proj = open_scratch()
  local actions = dofile(INSTALLED .. 'actions.lua')
  local model = dofile(INSTALLED .. 'model.lua')
  local okc, msg = actions.create_contour(r, proj)
  check('"Create dynamic contour track" runs from the installed folder', okc, msg)
  local installed_fx = read(fx_file)
  check('making a contour track copies the JSFX into Effects/MUS109/', installed_fx ~= nil)
  check('the copied JSFX matches the one in the package', installed_fx == read(join(REPO, 'mus109_dynamic_contour.jsfx')))
  local tr = model.contour_track(r, proj)
  local chunk = tr and select(2, r.GetTrackStateChunk(tr, '', false)) or ''
  check('the contour track saves the effect as JS:MUS109/mus109_dynamic_contour.jsfx',
    chunk:find('<JS MUS109/mus109_dynamic_contour.jsfx', 1, true) ~= nil)
  if tr and r.TrackFX_GetCount(tr) > 0 then
    local _, fxname = r.TrackFX_GetFXName(tr, 0, '')
    check('REAPER loaded the effect (not offline)', not r.TrackFX_GetOffline(tr, 0), fxname)
    say('INFO effect on the contour track: ' .. fxname)
  else
    check('REAPER loaded the effect (not offline)', false, 'no effect on the contour track')
  end

  -- 6. Listen in parts, as the panel's button does it, but without opening its window.
  local listen = dofile(INSTALLED .. 'listen.lua')
  local fx, master = listen.add(r)
  check('"Listen in parts" goes into Monitoring FX from the installed folder', fx and #listen.instances(r) == 1
    and not r.TrackFX_GetOffline(master, fx), fx and '' or tostring(master))
  check('the listen effect in Effects/MUS109/ matches the one in the package',
    read(join(RES, 'Effects', 'MUS109', listen.FX_FILE)) == read(join(REPO, listen.FX_FILE)))
  if fx then r.TrackFX_Delete(master, fx) end

  -- 7. The panel opens from the installed folder, for a few frames, as the window test
  --    does. When its frames are over, the script below ends the trial.
  MIX_DIAGRAMS_SMOKE = { frames = 20, done = end_trial('the trial after the panel test', function(report)
    say('INFO panel test: shown=' .. tostring(report.shown) .. ', frames=' .. tostring(report.frames)
      .. ', error=' .. tostring(report.error))
    check('the panel opens from the installed folder', report.shown == 'window' and report.status.ok,
      tostring(report.error or report.shown))
  end) }
  local okp, errp = pcall(dofile, INSTALLED .. 'MUS109_Mix_Diagrams.lua')
  if not okp then
    MIX_DIAGRAMS_SMOKE = nil
    check('the panel opens from the installed folder', false, tostring(errp))
    return end_trial('the trial after the panel test', function() end)()
  end
  say('INFO panel script loaded from the installed folder, waiting for its frames')
end

-- ---------------------------------------------------------------- the install

-- Waits for ReaPack to put the package in place, then runs the checks.
local function poll(started)
  return function()
    if read(INSTALLED .. 'MUS109_Mix_Diagrams.lua') then
      -- Give ReaPack a few frames to write its registry, then check.
      local settle = 0
      local function later()
        settle = settle + 1
        if settle < 15 then return r.defer(later) end
        -- verify starts the panel test, whose done callback ends the trial (after
        -- saving projects and quitting); it ends the trial itself only if it fails.
        local okv, errv = pcall(verify)
        if not okv then
          MIX_DIAGRAMS_SMOKE = nil
          check('the checks after the install', false, tostring(errv))
          end_trial('the trial after a failed check', function() end)()
        end
      end
      return r.defer(later)
    end
    if os.clock() - started > 90 then
      check('ReaPack installs the package from the local index', false, 'Scripts/MUS109/Mix Diagrams/ did not appear in 90 s')
      return end_trial('the trial after the timeout', function() end)()
    end
    r.defer(poll(started))
  end
end

local function begin()
  local ok, err = pcall(function()
    if not r.ReaPack_AddSetRepository then error('ReaPack is not loaded (no ReaPack_AddSetRepository)') end
    say('INFO resource folder: ' .. RES)
    -- What "Import repositories" does: add the repository, enabled, installing its new
    -- packages when it synchronizes (autoInstall = 1). Adding it starts a synchronize.
    local added, why = r.ReaPack_AddSetRepository('MUS109', URL, true, 1)
    if not added then error('ReaPack_AddSetRepository failed: ' .. tostring(why)) end
    say('INFO repository added: ' .. URL)
    -- AddSetRepository only queues the synchronize; ProcessQueue runs it and saves the
    -- configuration, as its documentation says.
    r.ReaPack_ProcessQueue(true)
  end)
  if not ok then
    check('the local repository is added to ReaPack', false, tostring(err))
    return end_trial('the trial after adding the repository', function() end)()
  end
  r.defer(poll(os.clock()))
end

-- A script given on the command line runs before REAPER finishes starting up; wait a few
-- frames, as tests/Run_tests.lua does.
local ticks = 0
local function wait()
  ticks = ticks + 1
  if ticks < 10 then return r.defer(wait) end
  begin()
end
r.defer(wait)
