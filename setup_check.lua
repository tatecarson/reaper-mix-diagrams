-- Startup checks for MUS 109 Mix Diagrams. Pure: takes the reaper table as an argument.
local M = {}

M.MIN_REAPER = '7.0'
M.MIN_REAIMGUI = '0.10'
M.IMGUI_API = '0.10'

-- '7.82/macOS-arm64' -> {7, 82}; '0.10.0.2' -> {0, 10, 0, 2}; nil if no leading number.
function M.parse_version(s)
  if type(s) ~= 'string' then return nil end
  local head = s:match('^%s*(%d+[%.%d]*)')
  if not head then return nil end
  local parts = {}
  for n in head:gmatch('%d+') do parts[#parts + 1] = tonumber(n) end
  return parts
end

-- True when version string a >= b. Missing trailing parts count as 0.
function M.at_least(a, b)
  local va, vb = M.parse_version(a), M.parse_version(b)
  if not va or not vb then return false end
  for i = 1, math.max(#va, #vb) do
    local x, y = va[i] or 0, vb[i] or 0
    if x ~= y then return x > y end
  end
  return true
end

function M.reaimgui_version(r)
  if not r.ImGui_GetVersion then return nil end
  local ok, _, _, version = pcall(r.ImGui_GetVersion)
  if ok and type(version) == 'string' then return version end
  return nil
end

-- What is wrong with ReaImGui, whatever REAPER's version: 'imgui_missing', 'imgui_old', or
-- nil. version is M.reaimgui_version(r).
function M.reaimgui_problem(r, version)
  if not (r.ImGui_GetBuiltinPath and r.ImGui_CreateContext) then
    -- ReaImGui before 0.9 lacks GetBuiltinPath; treat it like a missing install.
    return version and 'imgui_old' or 'imgui_missing'
  end
  if not (version and M.at_least(version, M.MIN_REAIMGUI)) then return 'imgui_old' end
  return nil
end

-- Returns {ok, reaper_version, imgui_version, problem}. problem is one of
-- 'reaper_old', 'imgui_missing', 'imgui_old', or nil.
function M.check(r)
  local status = { reaper_version = r.GetAppVersion and r.GetAppVersion() or '?' }
  status.imgui_version = M.reaimgui_version(r)
  if not M.at_least(status.reaper_version, M.MIN_REAPER) then
    status.problem = 'reaper_old'
  else
    status.problem = M.reaimgui_problem(r, status.imgui_version)
  end
  status.ok = status.problem == nil
  return status
end

local INSTALL_STEPS = [[
1. Install ReaPack (free) from reapack.com. In REAPER choose Options > Show REAPER resource path, put the downloaded file in the UserPlugins folder, then restart REAPER.
2. Choose Extensions > ReaPack > Browse packages. Search for ReaImGui, right-click it, choose Install, then click Apply.
3. Restart REAPER and run MUS 109 Mix Diagrams again.]]

local UPDATE_STEPS = [[
1. Choose Extensions > ReaPack > Synchronize packages.
2. If ReaImGui is still old, choose Extensions > ReaPack > Browse packages, find ReaImGui, right-click it and install the newest version, then click Apply.
3. Restart REAPER and run MUS 109 Mix Diagrams again.]]

function M.message(status)
  local found = ('Found: REAPER %s, ReaImGui %s.'):format(
    status.reaper_version or '?', status.imgui_version or 'not installed')
  if status.problem == 'reaper_old' then
    return ('MUS 109 Mix Diagrams needs REAPER %s or newer.\n\nDownload the current version from reaper.fm and install it over your existing copy. Your settings are kept.\n\n%s')
      :format(M.MIN_REAPER, found)
  elseif status.problem == 'imgui_missing' then
    return ('MUS 109 Mix Diagrams needs the free ReaImGui extension.\n\n%s\n\n%s'):format(INSTALL_STEPS, found)
  elseif status.problem == 'imgui_old' then
    return ('MUS 109 Mix Diagrams needs ReaImGui %s or newer.\n\n%s\n\n%s'):format(M.MIN_REAIMGUI, UPDATE_STEPS, found)
  end
  return found
end

return M
