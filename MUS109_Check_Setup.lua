-- MUS 109 Check Setup 0.0.5. Load this file through Actions > New action > Load ReaScript.
-- Students run it in week 1: it reports whether this computer is ready for MUS 109 Mix
-- Diagrams and how to fix what isn't. It doesn't use ReaImGui, because a missing ReaImGui
-- is one of the things it looks for. It loads only setup_check.lua, and reports that file
-- too if it is missing, so it works on a partly unzipped download.
--
-- Tests set MIX_CHECK_SETUP = {reaper = fake, dir = folder, tmp = folder} and use the
-- returned report. The fake's MB and ShowConsoleMsg keep the test from opening windows.
local opts = MIX_CHECK_SETUP or {}
local r = opts.reaper or reaper
local TITLE = 'MUS 109 Check Setup'
local VERSION = '0.0.5'
local MAIN = 'MUS109_Mix_Diagrams.lua'
-- Bundled files that no dofile line names: the effects behind the dynamic contour track
-- and "Listen in parts".
local OTHER_FILES = { 'mus109_dynamic_contour.jsfx', 'mus109_listen_in_parts.jsfx' }
local dir = opts.dir or debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')

local loaded, setup = pcall(dofile, dir .. 'setup_check.lua')
if not loaded or type(setup) ~= 'table' then setup = nil end

local os_name = r.GetOS() or '?'
local windows = os_name:match('^Win') ~= nil
local sep = windows and '\\' or '/'
local app_version = r.GetAppVersion and r.GetAppVersion() or '?'

-- Each check is {status = 'PASS'|'FAIL'|'SKIP', name, detail, fix, help}. help is a
-- heading in docs/INSTALL.md.
local checks = {}
local function add(status, name, detail, fix, help)
  checks[#checks + 1] = { status = status, name = name, detail = detail, fix = fix, help = help }
end

local UNZIP_FIX = 'Download the MUS 109 Mix Diagrams zip again, unzip all of it, and keep every file together '
  .. 'in one folder. Then load MUS109_Check_Setup.lua from that new folder and run it.'
local UNZIP_HELP = 'Step 5: load and run MUS 109 Mix Diagrams from the ZIP'
local REAPACK_FIX = 'In REAPER choose Extensions > ReaPack > Browse packages, type MUS109 in the Filter box, '
  .. 'right-click MUS 109 Mix Diagrams and choose Reinstall, then click Apply. '
  .. 'Then run MUS 109 Check Setup again.'
local REAPACK_HELP = 'Step 4: install MUS 109 Mix Diagrams with ReaPack'

-- True when ReaPack installed this script: ReaPack remembers its files and can put them
-- back, so tell the student to reinstall rather than download the zip. Older ReaPack
-- without the query API falls back to the zip instructions.
local function installed_by_reapack()
  if not r.ReaPack_GetOwner then return false end
  local ok, entry = pcall(r.ReaPack_GetOwner, dir .. MAIN)
  if not ok or not entry then return false end
  if r.ReaPack_FreeEntry then pcall(r.ReaPack_FreeEntry, entry) end
  return true
end

local function install_fix()
  if installed_by_reapack() then return REAPACK_FIX, REAPACK_HELP end
  return UNZIP_FIX, UNZIP_HELP
end

-- The main script's files: follow every dofile starting from the entry script, so this
-- list never falls behind the code, then look for OTHER_FILES. Returns how many files
-- there are, and the names of the missing and the damaged ones.
local function tool_files()
  local queue, seen, missing, damaged = { MAIN, 'setup_check.lua' }, {}, {}, {}
  for _, name in ipairs(queue) do seen[name] = true end
  local i = 1
  while queue[i] do
    local name = queue[i]
    local file = io.open(dir .. name, 'r')
    if not file then
      missing[#missing + 1] = name
    else
      local text = file:read('a') or ''
      file:close()
      if text == '' or not loadfile(dir .. name) then damaged[#damaged + 1] = name end
      for line in text:gmatch('[^\r\n]+') do
        if not line:match('^%s*%-%-') and line:find('dofile', 1, true) then
          for dep in line:gmatch("'([%w_%-]+%.lua)'") do
            if not seen[dep] then
              seen[dep] = true
              queue[#queue + 1] = dep
            end
          end
        end
      end
    end
    i = i + 1
  end
  for _, name in ipairs(OTHER_FILES) do
    local file = io.open(dir .. name, 'r')
    if not file then
      missing[#missing + 1] = name
    else
      if not file:read(1) then damaged[#damaged + 1] = name end
      file:close()
    end
  end
  return #queue + #OTHER_FILES, missing, damaged
end

local function check_reaper()
  if setup.at_least(app_version, setup.MIN_REAPER) then
    add('PASS', 'REAPER version', app_version)
  else
    add('FAIL', 'REAPER version', app_version .. ' is too old (needs ' .. setup.MIN_REAPER .. ' or newer)',
      'Download the current REAPER from reaper.fm and install it over your old copy. Your settings are kept.',
      'If you see a setup message')
  end
end

-- Returns true when ReaImGui is installed and new enough.
local function check_reaimgui()
  local version = setup.reaimgui_version(r)
  local problem = setup.reaimgui_problem(r, version)
  if not problem then
    add('PASS', 'ReaImGui', version)
    return true
  elseif problem == 'imgui_old' then
    add('FAIL', 'ReaImGui', (version or 'unknown version') .. ' is too old (needs ' .. setup.MIN_REAIMGUI .. ' or newer)',
      'In REAPER choose Extensions > ReaPack > Synchronize packages, then quit REAPER and open it again.',
      'If you see a setup message')
  elseif not r.ReaPack_BrowsePackages then
    add('FAIL', 'ReaImGui', 'not installed (ReaPack, which installs it, is not installed either)',
      'First install ReaPack, the free add-on that downloads ReaImGui. Then install ReaImGui with it, '
        .. 'quit REAPER and open it again.',
      'Step 1: install ReaPack')
  else
    add('FAIL', 'ReaImGui', 'not installed',
      'Choose Extensions > ReaPack > Browse packages, search for ReaImGui, right-click it, choose Install, '
        .. 'click Apply, then quit REAPER and open it again. Already did that? Then just restart REAPER; on a '
        .. 'Mac, also check that macOS did not block it.',
      'Step 2: install ReaImGui with ReaPack')
  end
  return false
end

-- Load imgui.lua the way the panel does: from ReaImGui's own folder, for the pinned API.
local function check_helper(reaimgui_ok)
  local name = 'ReaImGui helper file (imgui.lua)'
  if not reaimgui_ok then return add('SKIP', name, 'checked once ReaImGui passes') end
  local path = r.ImGui_GetBuiltinPath() .. '/imgui.lua'
  local file = io.open(path, 'r')
  if file then file:close() end
  local ok, err = pcall(function()
    local load_api = assert(loadfile(path))()
    assert(load_api(setup.IMGUI_API))
  end)
  if ok then return add('PASS', name, 'found and loads') end
  add('FAIL', name, (file and 'does not load: ' .. tostring(err) or 'not found at ' .. path),
    'Choose Extensions > ReaPack > Browse packages, search for ReaImGui, right-click it, choose Reinstall, '
      .. 'click Apply, then restart REAPER. If you installed ReaImGui by hand, copy imgui.lua into '
      .. 'Scripts/ReaTeam Extensions/API.',
    '3. Copy imgui.lua into Scripts/ReaTeam Extensions/API')
end

local function check_files()
  local name = 'Mix Diagrams files'
  local count, missing, damaged = tool_files()
  if #missing == 0 and #damaged == 0 then
    return add('PASS', name, 'all ' .. count .. ' are next to this script')
  end
  local detail = {}
  if #missing > 0 then detail[#detail + 1] = 'missing: ' .. table.concat(missing, ', ') end
  if #damaged > 0 then detail[#detail + 1] = 'damaged: ' .. table.concat(damaged, ', ') end
  local fix, help = install_fix()
  add('FAIL', name, table.concat(detail, '; ') .. ' (looked in ' .. dir .. ')', fix, help)
end

local function can_write(folder)
  local path = folder:gsub('[/\\]+$', '') .. sep .. 'MUS109_write_test.tmp'
  local file = io.open(path, 'w')
  if not file then return false end
  local wrote = file:write('test')
  local closed = file:close()
  os.remove(path)
  return (wrote and closed) and true or false
end

-- The panel saves diagrams next to the project, so test there once the project is saved;
-- before that, a temporary folder shows that REAPER is allowed to write files at all.
local function check_saving()
  local _, project = r.EnumProjects(-1)
  local folder = project and project ~= '' and project:match('^(.*)[/\\]')
  if folder then
    if can_write(folder) then return add('PASS', 'Saving files', 'can write in your project folder ' .. folder) end
    return add('FAIL', 'Saving files', 'cannot write in your project folder ' .. folder,
      'Use File > Save project as, and save the project in a new folder inside your Documents folder. '
        .. 'Then run this check again.', 'Check your setup')
  end
  local tmp = opts.tmp or os.getenv('TMPDIR') or os.getenv('TEMP') or os.getenv('TMP')
    or (windows and r.GetResourcePath() or '/tmp')
  if can_write(tmp) then
    return add('PASS', 'Saving files', 'can write files (project not saved yet, so tried a temporary folder)')
  end
  add('FAIL', 'Saving files', 'cannot write in the temporary folder ' .. tmp,
    'Check that your disk is not full and that your antivirus or privacy settings let REAPER save files. '
      .. 'Then save your project in your Documents folder and run this check again.', 'Check your setup')
end

if setup then
  check_reaper()
  check_helper(check_reaimgui())
else
  local fix, help = install_fix()
  add('FAIL', 'Version checks', 'setup_check.lua is missing or damaged, so REAPER and ReaImGui were not checked',
    fix, help)
end
check_files()
check_saving()

local failures = 0
for _, c in ipairs(checks) do if c.status == 'FAIL' then failures = failures + 1 end end

local result = failures == 0 and 'PASS: your computer is ready for MUS 109 Mix Diagrams.'
  or ('FAIL: %d %s to fix.'):format(failures, failures == 1 and 'thing' or 'things')
local system = windows and 'Windows' or ((os_name:match('OSX') or os_name:match('macOS')) and 'macOS' or 'other')

local function lines_for(list)
  local lines = {}
  for _, c in ipairs(list) do
    lines[#lines + 1] = ('%s  %s: %s'):format(c.status, c.name, c.detail)
    if c.fix then
      lines[#lines + 1] = '      Fix: ' .. c.fix
      lines[#lines + 1] = '      More help: docs/INSTALL.md, "' .. c.help .. '"'
    end
  end
  return table.concat(lines, '\n')
end

local text = table.concat({
  '===== MUS 109 Check Setup: copy from here =====',
  'Check Setup ' .. VERSION .. ', ' .. os.date('%Y-%m-%d %H:%M'),
  'Computer: ' .. system .. ' (' .. os_name .. ')',
  'REAPER: ' .. app_version,
  'ReaImGui: ' .. (setup and (setup.reaimgui_version(r) or 'not installed') or 'not checked'),
  '',
  'RESULT: ' .. result,
  '',
  lines_for(checks),
  '===== end of report =====',
}, '\n')

-- On Windows REAPER keeps Ctrl+A from the console (tried in 7.86), so select from its menu.
local copy_keys = windows and 'right-click inside that window, choose Select All, then press Ctrl+C'
  or 'click inside that window, press Cmd+A, then Cmd+C'
local box = result .. '\n\n' .. lines_for(checks)
  .. '\n\nNeed help? Send Tate the report in the "ReaScript console output" window: '
  .. copy_keys .. ', and paste it into your message.'

if r.ClearConsole then r.ClearConsole() end
r.ShowConsoleMsg(text .. '\n')
r.MB(box, TITLE, 0)

return { ok = failures == 0, failures = failures, checks = checks, text = text, box = box }
