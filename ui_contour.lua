-- The Loudness tab's "Whole track" part: the program dynamic contour (Moylan Fig 9.2).
-- Students draw one pp-ff line for the whole track as the Dynamic level envelope of a
-- DYNAMIC CONTOUR track, with REAPER's own envelope tools, and pick the reference dynamic
-- level (RDL) here. Laid out as numbered steps like the other tabs:
--   1. make the contour track, 2. draw the contour (a preview shows what was drawn),
--   3. set the RDL, 4. export.
-- Kept apart from ui_spans.lua, which draws the per-source steps ("Each source").
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. 'model.lua')
local actions = dofile(here .. 'actions.lua')
local contour = dofile(here .. 'contour.lua')
local timeline = dofile(here .. 'timeline.lua')
local palette = dofile(here .. 'palette.lua')
local geom = dofile(here .. 'editor_geom.lua')
local ui_preview = dofile(here .. 'ui_preview.lua')

local M = {}

local GRID = 0xFFFFFF26
local TEXT_FAINT = 0xFFFFFF70
local LINE = 0xFFFFFFE0
local RDL = 0xF2C14EFF
local CURSOR = 0xFF6B6BB0

-- env: {report = function(ok, msg), export_row = function(label, tooltip, run),
--       helpers = function(proj) -> ui_spans export helpers}
function M.new(r, ImGui, ctx, env)
  local ui = {}
  local proj
  local figure_preview = ui_preview.new(r, ImGui, ctx) -- the live figure beside the steps

  -- A computer that has the script but never made a contour track still needs the JSFX,
  -- or projects made elsewhere open with the effect missing. Installing is cheap and
  -- writes only when the file is missing or out of date.
  model.install_contour_fx(r)

  -- A dashed horizontal line (ImGui draw lists have no dash).
  local function dashed(dl, x0, x1, y, col)
    local x = x0
    while x < x1 do
      ImGui.DrawList_AddLine(dl, x, y, math.min(x + 6, x1), y, col, 1.5)
      x = x + 10
    end
  end

  -- What the student drew, as the figure will show it: the contour over the song, the
  -- RDL dashed, section boundaries and the edit cursor.
  local function preview(project, c)
    local W, H = 380, 112
    local x, y = ImGui.GetCursorScreenPos(ctx)
    ImGui.InvisibleButton(ctx, '##contour_preview', W, H)
    local dl = ImGui.GetWindowDrawList(ctx)
    ImGui.DrawList_AddRectFilled(dl, x, y, x + W, y + H, 0x00000040, 6)
    local px0, px1, top, bottom = x + 34, x + W - 8, y + 8, y + H - 10
    local function y_of(v) return bottom - v / contour.TOP * (bottom - top) end
    for _, l in ipairs(contour.NAMED) do
      local ly = y_of(l[2])
      ImGui.DrawList_AddLine(dl, px0, ly, px1, ly, GRID, 1)
      local w = ImGui.CalcTextSize(ctx, l[1])
      ImGui.DrawList_AddText(dl, px0 - 6 - w, ly - 7, TEXT_FAINT, l[1])
    end
    local t0, t1 = timeline.extent(project)
    local pts = c.points
    if #pts > 0 then
      t0 = math.min(t0 or pts[1].time, pts[1].time)
      t1 = math.max(t1 or pts[#pts].time, pts[#pts].time)
    end
    if not t0 or t1 <= t0 then
      ImGui.DrawList_AddText(dl, px0 + 8, y + H / 2 - 7, TEXT_FAINT, 'Nothing drawn yet')
      return
    end
    local x_of = timeline.scale(t0, t1, px0, px1)
    for i, s in ipairs(project.sections) do
      if i > 1 then ImGui.DrawList_AddLine(dl, x_of(s.start), top, x_of(s.start), bottom, GRID, 1) end
    end
    if project.rdl then dashed(dl, px0, px1, y_of(project.rdl), RDL) end
    local path = contour.path(pts, t0, t1)
    for i = 1, #path - 1 do
      ImGui.DrawList_AddLine(dl, x_of(path[i].t), y_of(path[i].v), x_of(path[i + 1].t), y_of(path[i + 1].v), LINE, 2)
    end
    local cur = r.GetCursorPositionEx(proj)
    if cur >= t0 and cur <= t1 then ImGui.DrawList_AddLine(dl, x_of(cur), top, x_of(cur), bottom, CURSOR, 1) end
    if ImGui.IsItemHovered(ctx) then
      local mx = ImGui.GetMousePos(ctx)
      local t = t0 + (mx - px0) / (px1 - px0) * (t1 - t0)
      local v = contour.value_at(pts, t)
      if v and t >= t0 and t <= t1 then
        ImGui.SetTooltip(ctx, ('%s: %s'):format(r.format_timestr_pos(t, '', -1), contour.level_name(v)))
      end
    end
  end

  -- Its row's thumbnail: a white page with a line sliding between levels and the
  -- dashed RDL.
  local function thumbnail(w, h)
    local x, y = ImGui.GetCursorScreenPos(ctx)
    ImGui.InvisibleButton(ctx, '##thumb_contour', w, h)
    local dl = ImGui.GetWindowDrawList(ctx)
    ImGui.DrawList_AddRectFilled(dl, x, y, x + w, y + h, 0xFFFFFFFF, 3)
    local guide = geom.rgba(palette.GUIDE, 1)
    local px0, py0, px1, py1 = x + 11, y + 6, x + w - 6, y + h - 8
    ImGui.DrawList_AddLine(dl, px0 - 4, py0, px0 - 4, py1, guide, 1)
    ImGui.DrawList_AddLine(dl, px0 - 4, py1 + 3, px1, py1 + 3, guide, 1)
    local rdl_y = py0 + 0.55 * (py1 - py0)
    local dx = px0
    while dx < px1 do
      ImGui.DrawList_AddLine(dl, dx, rdl_y, math.min(dx + 3, px1), rdl_y, guide, 1)
      dx = dx + 5
    end
    local ink = geom.rgba(palette.INK, 1)
    local points = { { 0, 0.85 }, { 0.15, 0.85 }, { 0.30, 0.50 }, { 0.50, 0.50 }, { 0.70, 0.15 }, { 0.82, 0.15 }, { 1, 0.55 } }
    for i = 1, #points - 1 do
      local ax, ay = px0 + points[i][1] * (px1 - px0), py0 + points[i][2] * (py1 - py0)
      local bx, by = px0 + points[i + 1][1] * (px1 - px0), py0 + points[i + 1][2] * (py1 - py0)
      ImGui.DrawList_AddLine(dl, ax, ay, bx, by, ink, 1.5)
    end
  end
  ui.thumbnail = thumbnail -- for tests

  local function step_track(c)
    ImGui.SeparatorText(ctx, '1. Make the contour track')
    if not c then
      ImGui.TextWrapped(ctx, 'The contour is drawn on its own track, DYNAMIC CONTOUR, as an envelope that runs from pp to ff.')
      if ImGui.Button(ctx, 'Create dynamic contour track') then env.report(actions.create_contour(r, proj)) end
      ImGui.SetItemTooltip(ctx, 'Adds the DYNAMIC CONTOUR track at the bottom of the track list. It doesn\'t change the sound.')
      return
    end
    ImGui.AlignTextToFramePadding(ctx)
    if c.fx == 'ok' then
      ImGui.Text(ctx, 'The DYNAMIC CONTOUR track is ready.')
    elseif c.fx == 'offline' then
      ImGui.TextColored(ctx, 0xE0A040FF, 'REAPER couldn\'t load the contour effect when it opened this project.')
    else
      ImGui.TextColored(ctx, 0xE0A040FF, 'The contour effect was removed from the DYNAMIC CONTOUR track.')
    end
    ImGui.SameLine(ctx)
    if ImGui.Button(ctx, c.fx == 'ok' and 'Show track' or 'Fix track') then env.report(actions.create_contour(r, proj)) end
    ImGui.SetItemTooltip(ctx, c.fx == 'ok' and 'Selects the track and opens its Dynamic level lane.'
      or 'Loads the contour effect again. The points you drew are kept.')
  end

  local function step_draw(project, c)
    ImGui.SeparatorText(ctx, '2. Draw the contour')
    if not c then
      ImGui.TextDisabled(ctx, 'Make the contour track first.')
      return
    end
    ImGui.TextWrapped(ctx, 'Listen to the whole track and draw how loud it feels on the Dynamic level lane under '
      .. 'DYNAMIC CONTOUR. Drag the first point to the level the track starts at. Then Shift-click on the lane '
      .. 'wherever the level changes and drag the new point up or down. pp is at the bottom, ff at the top; '
      .. 'hover over a point to see its level.')
    ImGui.TextDisabled(ctx, 'The level slides in a straight line from each point to the next. For a sudden')
    ImGui.TextDisabled(ctx, 'change, put two points close together. To draw freehand, Ctrl-drag (Cmd on a Mac).')
    preview(project, c)
    local pts = c.points
    if #pts == 0 then
      ImGui.TextDisabled(ctx, 'No points yet.')
    elseif #pts == 1 then
      ImGui.TextDisabled(ctx, ('1 point: the whole track stays at %s. Add a point where the level changes.'):format(
        contour.level_name(pts[1].value)))
    else
      local lo, hi = math.huge, -math.huge
      for _, p in ipairs(pts) do lo, hi = math.min(lo, p.value), math.max(hi, p.value) end
      ImGui.Text(ctx, ('%d point%s, from %s to %s'):format(#pts, #pts == 1 and '' or 's', contour.level_name(lo),
        contour.level_name(hi)))
    end
  end

  local function step_rdl(project, c)
    ImGui.SeparatorText(ctx, '3. Set the reference dynamic level (RDL)')
    if not c then
      ImGui.TextDisabled(ctx, 'Make the contour track first.')
      return
    end
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.Text(ctx, 'RDL')
    ImGui.SetItemTooltip(ctx, 'The track\'s home level: the overall intensity you feel across the whole track. '
      .. 'You judge how loud each part feels against it.')
    ImGui.SameLine(ctx)
    ImGui.SetNextItemWidth(ctx, 170)
    local current = project.rdl and math.floor(project.rdl + 0.5)
    if ImGui.BeginCombo(ctx, '##rdl', current and contour.level_name(current) or 'Not set') then
      for v = contour.TOP, 0, -1 do
        if ImGui.Selectable(ctx, contour.LEVELS[v + 1] .. '##rdl' .. v, v == current) then
          env.report(actions.set_rdl(r, proj, v))
        end
      end
      ImGui.EndCombo(ctx)
    end
    ImGui.SameLine(ctx)
    if not project.rdl then
      ImGui.TextDisabled(ctx, 'not set')
    elseif ImGui.SmallButton(ctx, 'Clear##rdl') then
      env.report(actions.set_rdl(r, proj, nil))
    end
  end

  local function step_export(project, c)
    ImGui.SeparatorText(ctx, '4. Export')
    local h = env.helpers(proj)
    if not h.begin_exports('contour_exports') then return end
    ImGui.TableNextRow(ctx)
    ImGui.TableNextColumn(ctx)
    thumbnail(h.THUMB_W, h.THUMB_H)
    ImGui.SetItemTooltip(ctx, 'Like Moylan\'s program dynamic contour (Figure 9.2) and the Waxahatchee "Fire" loudness graph.')
    ImGui.TableNextColumn(ctx)
    ImGui.Text(ctx, 'Dynamic contour')
    ImGui.TextDisabled(ctx, 'How loud the whole track feels over time, with the RDL as a dashed line.')
    local cover, from_i, to_i = h.cover_option(project, 'contour', 'song')
    local changed, on = ImGui.Checkbox(ctx, 'Show measured loudness (LUFS)##contour_measured', model.measured_on(r, proj))
    ImGui.SetItemTooltip(ctx, 'Adds a dotted line of the loudness REAPER measures in your audio file, every 3 seconds, to '
      .. 'compare with what you drew. Draw your contour by ear first. It reads the file itself, so volume, fades and FX '
      .. 'don\'t change it.')
    if changed then
      model.set_setting(r, proj, 'contour_measured', on and 'on' or 'off')
      -- Reporting re-reads the project, which is when the audio gets measured.
      env.report(true, on and 'The dynamic contour shows measured loudness.' or 'The dynamic contour leaves out measured loudness.')
    end
    ImGui.TableNextColumn(ctx)
    ImGui.BeginDisabled(ctx, not (c and #c.points > 0))
    env.export_row(h.cover_button(project, cover) .. '##contour', cover == 'sections'
        and 'Saves to the Diagrams folder as "Dynamic contour 01 …", one file per section.'
        or 'Saves to the Diagrams folder as "Dynamic contour - …", named for what it covers.',
      function() return actions.export_contour(r, proj, { cover = cover, from = from_i, to = to_i }) end)
    ImGui.EndDisabled(ctx)
    h.end_exports()
  end

  local function draw_steps(project)
    ImGui.TextDisabled(ctx, 'How loud the whole track feels as it goes on (the program dynamic contour).')
    local c = project.contour
    step_track(c)
    ImGui.Spacing(ctx)
    step_draw(project, c)
    ImGui.Spacing(ctx)
    step_rdl(project, c)
    ImGui.Spacing(ctx)
    step_export(project, c)
  end

  function ui.draw(current_proj, project)
    proj = current_proj
    figure_preview.layout('contour', proj, project, function() draw_steps(project) end)
  end

  return ui
end

return M
