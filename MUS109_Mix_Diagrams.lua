-- MUS 109 Mix Diagrams 0.0.1. Load this file through Actions > New action > Load ReaScript.
-- Requires REAPER 7 and the ReaImGui extension (installed through ReaPack).
local r = reaper
local TITLE = 'MUS 109 Mix Diagrams'
local VERSION = '0.0.1'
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
local frames, drawn = 0, 0

local function frame()
  ImGui.SetNextWindowSize(ctx, 520, 360, ImGui.Cond_FirstUseEver)
  local visible, open = ImGui.Begin(ctx, TITLE, true)
  if visible then
    drawn = drawn + 1
    ImGui.Text(ctx, TITLE .. ' ' .. VERSION)
    ImGui.TextDisabled(ctx, ('REAPER %s  |  ReaImGui %s'):format(status.reaper_version, status.imgui_version))
    ImGui.Separator(ctx)
    ImGui.TextWrapped(ctx, 'Setup check passed. Sources, sections and diagram export arrive in the next builds.')
    ImGui.TextWrapped(ctx, 'To dock this window, right-click its title bar and choose Dock.')
    ImGui.End(ctx)
  end
  return open
end

local function loop()
  frames = frames + 1
  local open = frame()
  if smoke and frames >= smoke.frames then
    local flags = ImGui.GetConfigVar(ctx, ImGui.ConfigVar_Flags)
    local dockable = (math.floor(flags) & ImGui.ConfigFlags_DockingEnable) ~= 0
    if smoke.done then
      smoke.done({ shown = 'window', frames = frames, drawn = drawn, dockable = dockable, status = status })
    end
    return
  end
  if open then r.defer(loop) end
end

r.defer(loop)
