-- MUS 109 Mix Diagrams 0.0.2. Load this file through Actions > New action > Load ReaScript.
-- Requires REAPER 7 and the ReaImGui extension (installed through ReaPack).
local r = reaper
local TITLE = 'MUS 109 Mix Diagrams'
local VERSION = '0.0.2'
local dir = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local setup = dofile(dir .. 'setup_check.lua')
-- Tests set MIX_DIAGRAMS_SMOKE = {frames = n, done = function(report) end} to run n frames and stop.
local smoke = MIX_DIAGRAMS_SMOKE

if r.set_action_options then r.set_action_options(1) end

local status = setup.check(r)
if not status.ok then
  r.MB(setup.message(status), TITLE, 0)
  if smoke and smoke.done then smoke.done({ shown = 'install_message', status = status }) end
  return
end

package.path = r.ImGui_GetBuiltinPath() .. '/?.lua;' .. package.path
local loaded, ImGui = pcall(function() return require 'imgui' (setup.IMGUI_API) end)
if not loaded then
  status.problem, status.ok = 'imgui_old', false
  r.MB(setup.message(status) .. '\n\nDetails: ' .. tostring(ImGui), TITLE, 0)
  if smoke and smoke.done then smoke.done({ shown = 'install_message', status = status }) end
  return
end

local ctx = ImGui.CreateContext(TITLE)
local ui = dofile(dir .. 'ui.lua').new(r, ImGui, ctx, { title = TITLE, version = VERSION, status = status,
  -- Tests use a fixed size so screenshots show whole tabs regardless of a remembered size.
  test_size = smoke and (smoke.size or { 1200, 780 }) or nil })
local frames, drawn = 0, 0

local function finish_smoke(err)
  local flags = ImGui.GetConfigVar(ctx, ImGui.ConfigVar_Flags)
  local dockable = (math.floor(flags) & ImGui.ConfigFlags_DockingEnable) ~= 0
  if smoke.done then
    local ok, cb_err = pcall(smoke.done, { shown = err and 'error' or 'window', error = err, frames = frames,
                                           drawn = drawn, dockable = dockable, status = status, ui = ui })
    if not ok then r.ShowConsoleMsg('Test callback failed: ' .. tostring(cb_err) .. '\n') end
  end
end

local function loop()
  frames = frames + 1
  local open = true
  if smoke then
    -- Tests catch drawing errors instead of letting REAPER show a blocking error dialog.
    local ok, result = pcall(function()
      if smoke.on_frame then smoke.on_frame(frames, ui) end
      return ui.frame()
    end)
    if not ok then return finish_smoke(tostring(result)) end
    open = result
  else
    open = ui.frame()
  end
  drawn = drawn + 1
  if smoke and frames >= smoke.frames then return finish_smoke(nil) end
  if open then r.defer(loop) end
end

r.defer(loop)
