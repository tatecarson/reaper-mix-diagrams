-- The Space, Frequency and Loudness tabs. Each starts with "mark when a source plays"
-- and then shows only the values one kind of diagram needs:
--   Space:     stereo position and width (drag on an arc) + distance
--   Frequency: frequency range (drag on a log axis) + density
--   Loudness:  dynamic level
-- Edits apply to every selected span as one undo step; drags save on mouse release.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. 'model.lua')
local actions = dofile(here .. 'actions.lua')
local palette = dofile(here .. 'palette.lua')
local attrs = dofile(here .. 'attrs.lua')
local geom = dofile(here .. 'editor_geom.lua')

local M = {}

local GRID = 0xFFFFFF26
local GRID_FAINT = 0xFFFFFF12
local TEXT = 0xFFFFFFB0
local TEXT_FAINT = 0xFFFFFF70
local UNSET = 0x9A9A9A90

-- env: {report = function(ok, msg)}
function M.new(r, ImGui, ctx, env)
  local tab = {}
  local drag            -- {kind = 'pan' | 'freq', v0, v1} while a canvas is being dragged
  local number_edits = {}
  local mark_guid       -- the source chosen in the Mark span picker
  local proj, items, first, color

  local function commit(values) env.report(actions.set_span_values(r, proj, items, values)) end

  local function selected_spans(project)
    local by_track = {}
    for i, s in ipairs(project.sources) do by_track[s.track] = { source = s, index = i } end
    local out = {}
    for i = 0, r.CountSelectedMediaItems(proj) - 1 do
      local item = r.GetSelectedMediaItem(proj, i)
      local hit = by_track[r.GetMediaItem_Track(item)]
      if hit then
        local st = model.read_state(r, item)
        st.source, st.index = hit.source, hit.index
        out[#out + 1] = st
      end
    end
    table.sort(out, function(a, b) return a.start < b.start end)
    return out
  end

  local function text_center(dl, x, y, col, text)
    local w = ImGui.CalcTextSize(ctx, text)
    ImGui.DrawList_AddText(dl, x - w / 2, y, col, text)
  end

  -- A whole-number field that saves when the edit ends.
  local function number_field(id, current, width, on_commit)
    ImGui.SetNextItemWidth(ctx, width)
    local _, v = ImGui.InputInt(ctx, id, number_edits[id] or math.floor(current + 0.5), 0, 0)
    if v ~= math.floor(current + 0.5) then number_edits[id] = v else number_edits[id] = nil end
    if ImGui.IsItemDeactivatedAfterEdit(ctx) and number_edits[id] then
      local value = number_edits[id]
      number_edits[id] = nil
      on_commit(value)
    end
  end

  local function clear_or_unset(id, is_unset, names)
    ImGui.SameLine(ctx)
    if is_unset then
      ImGui.TextDisabled(ctx, 'not set')
    elseif ImGui.SmallButton(ctx, 'Clear##' .. id) then
      local values = {}
      for _, n in ipairs(names) do values[n] = false end
      commit(values)
    end
  end

  -- ------------------------------------------------------------ stereo arc

  local function stereo_canvas()
    local W, H = 380, 176
    local x, y = ImGui.GetCursorScreenPos(ctx)
    ImGui.InvisibleButton(ctx, '##stereo', W, H)
    local hovered, active = ImGui.IsItemHovered(ctx), ImGui.IsItemActive(ctx)
    local cx, cy, R = x + W / 2, y + H - 24, H - 62
    local dl = ImGui.GetWindowDrawList(ctx)
    local mx, my = ImGui.GetMousePos(ctx)
    local mouse_deg = geom.angle_at(cx, cy, mx, my)

    ImGui.DrawList_AddRectFilled(dl, x, y, x + W, y + H, 0x00000040, 6)
    for _, d in ipairs({ -45, -30, 0, 30, 45 }) do
      local px, py = geom.arc_point(cx, cy, R + 10, d)
      ImGui.DrawList_AddLine(dl, cx, cy, px, py, d == 0 and GRID or GRID_FAINT, 1)
    end
    ImGui.DrawList_PathArcTo(dl, cx, cy, R, geom.imgui_angle(-45), geom.imgui_angle(45), 64)
    ImGui.DrawList_PathStroke(dl, GRID, ImGui.DrawFlags_None, 12)
    for d = -45, 45, 15 do
      local ix, iy = geom.arc_point(cx, cy, R - 9, d)
      local ox, oy = geom.arc_point(cx, cy, R + 9, d)
      ImGui.DrawList_AddLine(dl, ix, iy, ox, oy, GRID, 1)
      local lx, ly = geom.arc_point(cx, cy, R + 22, d)
      text_center(dl, lx, ly - 7, TEXT_FAINT, d == 0 and 'C' or (math.abs(d) .. '°'))
    end
    for _, side in ipairs({ { -30, 'L' }, { 30, 'R' } }) do
      local sx, sy = geom.arc_point(cx, cy, R + 40, side[1])
      ImGui.DrawList_AddRectFilled(dl, sx - 7, sy - 6, sx + 7, sy + 6, 0xFFFFFF40, 2)
      text_center(dl, sx, sy - 7, 0x000000C0, side[2])
    end
    ImGui.DrawList_AddCircleFilled(dl, cx, cy, 7, TEXT_FAINT)
    text_center(dl, cx, cy + 8, TEXT_FAINT, 'listener')

    local lo, hi, unset = first.attrs.pan_l, first.attrs.pan_r, first.unset.pan_l and first.unset.pan_r
    if drag and drag.kind == 'pan' then
      lo, hi = geom.pan_range(drag.v0, drag.v1)
      unset = false
    end
    ImGui.DrawList_PathArcTo(dl, cx, cy, R, geom.imgui_angle(lo), geom.imgui_angle(hi), 32)
    ImGui.DrawList_PathStroke(dl, unset and UNSET or color, ImGui.DrawFlags_None, 12)

    if hovered or active then
      local px, py = geom.arc_point(cx, cy, R, mouse_deg)
      ImGui.DrawList_AddCircle(dl, px, py, 8, TEXT, 0, 1.5)
      ImGui.DrawList_AddText(dl, x + 8, y + 6, TEXT, geom.fmt_angle(mouse_deg))
    end
    if unset and not (drag and drag.kind == 'pan') then
      ImGui.DrawList_AddText(dl, x + 8, y + 6, TEXT_FAINT, 'Drag across the arc to mark where you hear it')
    end

    if ImGui.IsItemActivated(ctx) then drag = { kind = 'pan', v0 = mouse_deg, v1 = mouse_deg } end
    if drag and drag.kind == 'pan' then
      if active then drag.v1 = mouse_deg end
      if ImGui.IsItemDeactivated(ctx) then
        local l, h = geom.pan_range(drag.v0, drag.v1)
        drag = nil
        commit({ pan_l = l, pan_r = h })
      end
    end
  end

  local function stereo_row()
    stereo_canvas()
    local a = first.attrs
    if first.unset.pan_l and first.unset.pan_r then
      ImGui.TextDisabled(ctx, 'Position not set yet.')
    else
      ImGui.Text(ctx, geom.fmt_pan(a.pan_l, a.pan_r))
    end
    local tip = 'Degrees from center: minus is left, plus is right. The speakers sit at 30.'
    ImGui.TextDisabled(ctx, 'Left edge')
    ImGui.SameLine(ctx)
    number_field('##pan_l', a.pan_l, 52, function(v) commit({ pan_l = v, pan_r = math.max(v, a.pan_r) }) end)
    ImGui.SetItemTooltip(ctx, tip)
    ImGui.SameLine(ctx)
    ImGui.TextDisabled(ctx, 'Right edge')
    ImGui.SameLine(ctx)
    number_field('##pan_r', a.pan_r, 52, function(v) commit({ pan_r = v, pan_l = math.min(v, a.pan_l) }) end)
    ImGui.SetItemTooltip(ctx, tip)
    clear_or_unset('pan', first.unset.pan_l and first.unset.pan_r, { 'pan_l', 'pan_r' })
  end

  -- ------------------------------------------------------------ frequency axis

  local function freq_canvas()
    local W, H = 380, 74
    local x, y = ImGui.GetCursorScreenPos(ctx)
    ImGui.InvisibleButton(ctx, '##freq', W, H)
    local hovered, active = ImGui.IsItemHovered(ctx), ImGui.IsItemActive(ctx)
    local x0, x1 = x + 10, x + W - 10
    local top, bottom = y + 18, y + H - 20
    local dl = ImGui.GetWindowDrawList(ctx)
    local mx = ImGui.GetMousePos(ctx)
    local mouse_f = geom.freq_at(mx, x0, x1)

    ImGui.DrawList_AddRectFilled(dl, x, y, x + W, y + H, 0x00000040, 6)
    for i, b in ipairs(geom.BANDS) do
      local bx0, bx1 = geom.freq_x(b.lo, x0, x1), geom.freq_x(b.hi, x0, x1)
      ImGui.DrawList_AddRectFilled(dl, bx0, top, bx1, bottom, i % 2 == 1 and 0xFFFFFF0A or 0xFFFFFF16)
      text_center(dl, (bx0 + bx1) / 2, y + 2, TEXT_FAINT, b.name)
    end
    for _, f in ipairs(geom.FREQ_TICKS) do
      local tx = geom.freq_x(f, x0, x1)
      ImGui.DrawList_AddLine(dl, tx, bottom, tx, bottom + 4, GRID, 1)
      text_center(dl, tx, bottom + 4, TEXT_FAINT, geom.tick_label(f))
    end

    local lo, hi, unset = first.attrs.freq_lo, first.attrs.freq_hi, first.unset.freq_lo and first.unset.freq_hi
    if drag and drag.kind == 'freq' then
      lo, hi = geom.freq_range(drag.v0, drag.v1)
      unset = false
    end
    local vx0, vx1 = geom.freq_x(lo, x0, x1), geom.freq_x(hi, x0, x1)
    ImGui.DrawList_AddRectFilled(dl, vx0, top + 4, vx1, bottom - 4, unset and UNSET or ((color & ~0xFF) | 0x90), 3)
    ImGui.DrawList_AddRect(dl, vx0, top + 4, vx1, bottom - 4, unset and UNSET or color, 3, 0, 1.5)

    if hovered or active then
      ImGui.DrawList_AddLine(dl, mx, top, mx, bottom, TEXT, 1)
      ImGui.SetTooltip(ctx, geom.fmt_freq(geom.nice_freq(mouse_f)))
    end

    if ImGui.IsItemActivated(ctx) then drag = { kind = 'freq', v0 = mouse_f, v1 = mouse_f } end
    if drag and drag.kind == 'freq' then
      if active then drag.v1 = mouse_f end
      if ImGui.IsItemDeactivated(ctx) then
        local l, h = geom.freq_range(drag.v0, drag.v1)
        drag = nil
        commit({ freq_lo = l, freq_hi = h })
      end
    end
  end

  local function freq_row()
    freq_canvas()
    local a = first.attrs
    if first.unset.freq_lo and first.unset.freq_hi then
      ImGui.TextDisabled(ctx, 'Range not set yet. Drag across the bands where most of its energy sits.')
    else
      ImGui.Text(ctx, ('%s to %s  (%s)'):format(geom.fmt_freq(a.freq_lo), geom.fmt_freq(a.freq_hi),
        geom.band_span(a.freq_lo, a.freq_hi)))
    end
    ImGui.TextDisabled(ctx, 'Low')
    ImGui.SameLine(ctx)
    number_field('##freq_lo', a.freq_lo, 70, function(v) commit({ freq_lo = v, freq_hi = math.max(v, a.freq_hi) }) end)
    ImGui.SameLine(ctx)
    ImGui.TextDisabled(ctx, 'High')
    ImGui.SameLine(ctx)
    number_field('##freq_hi', a.freq_hi, 70, function(v) commit({ freq_hi = v, freq_lo = math.min(v, a.freq_lo) }) end)
    ImGui.SameLine(ctx)
    ImGui.TextDisabled(ctx, 'Hz')
    clear_or_unset('freq', first.unset.freq_lo and first.unset.freq_hi, { 'freq_lo', 'freq_hi' })
  end

  -- ------------------------------------------------------------ choice rows

  local function choice_row(name, labels, values, tooltips)
    local unset = first.unset[name]
    for i, label in ipairs(labels) do
      if i > 1 then ImGui.SameLine(ctx) end
      if ImGui.RadioButton(ctx, label .. '##' .. name, not unset and first.attrs[name] == values[i]) then
        commit({ [name] = values[i] })
      end
      if tooltips then ImGui.SetItemTooltip(ctx, tooltips[i]) end
    end
    clear_or_unset(name, unset, { name })
  end

  local function label(text, tip)
    ImGui.TableNextRow(ctx)
    ImGui.TableNextColumn(ctx)
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.Text(ctx, text)
    if tip then ImGui.SetItemTooltip(ctx, tip) end
    ImGui.TableNextColumn(ctx)
  end

  -- ------------------------------------------------------------ mark / split

  local function draw_mark(project, spans)
    local chosen
    for _, s in ipairs(project.sources) do if s.guid == mark_guid then chosen = s end end
    if not chosen and spans[1] then chosen = spans[1].source end
    if not chosen then
      local sel = r.GetSelectedTrack(proj, 0)
      for _, s in ipairs(project.sources) do if s.track == sel then chosen = s end end
    end
    chosen = chosen or project.sources[1]
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.Text(ctx, 'Mark when')
    ImGui.SameLine(ctx)
    ImGui.SetNextItemWidth(ctx, 150)
    if ImGui.BeginCombo(ctx, '##marksource', chosen.name) then
      for _, s in ipairs(project.sources) do
        if ImGui.Selectable(ctx, s.name, s == chosen) then mark_guid = s.guid end
      end
      ImGui.EndCombo(ctx)
    end
    ImGui.SameLine(ctx)
    local ts = actions.time_selection(r, proj)
    ImGui.BeginDisabled(ctx, not ts)
    if ImGui.Button(ctx, 'plays in the time selection') then
      mark_guid = chosen.guid
      env.report(actions.mark_span(r, proj, chosen.track, chosen.name))
    end
    ImGui.EndDisabled(ctx)
    ImGui.SetItemTooltip(ctx, ts and 'Creates a span on this source for the selected time.'
      or 'Drag across the timeline first to select when it plays.')
    if #spans == 1 then
      ImGui.SameLine(ctx)
      local cur = r.GetCursorPositionEx(proj)
      local inside = cur > spans[1].start and cur < spans[1].finish
      ImGui.BeginDisabled(ctx, not inside)
      if ImGui.Button(ctx, 'Split at edit cursor') then
        env.report(actions.split_span(r, proj, spans[1].item, cur))
      end
      ImGui.EndDisabled(ctx)
      ImGui.SetItemTooltip(ctx, 'Use when something changes partway through: the part after the cursor keeps these values for you to adjust.')
    end
  end

  -- ------------------------------------------------------------ tabs

  -- One tab per kind of diagram, each with at most the two values that diagram uses.
  local KINDS = {
    space = {
      used_in = 'Used in the holistic environment and stereo location diagrams.',
      rows = function()
        label('Stereo', 'Where the sound sits between the speakers, and how wide its image is.')
        stereo_row()
        label('Distance', 'How far back the sound seems in the sound stage, from closest to the listener to farthest.')
        choice_row('distance', geom.DISTANCE, { 1, 2, 3, 4, 5 })
      end,
    },
    frequency = {
      used_in = 'Used in the frequency spectrum diagrams.',
      export = function()
        local tiers = model.get_setting(r, proj, 'freq_panels', 'single') == 'tiers'
        env.export_row('Export frequency figures',
          'Saves one frequency spectrum per section as SVGs in a Diagrams folder next to this project.',
          function() return actions.export_frequency(r, proj, { panels = tiers and 'tiers' or 'single' }) end)
        ImGui.SameLine(ctx)
        local changed, v = ImGui.Checkbox(ctx, 'One panel per tier', tiers)
        if changed then model.set_setting(r, proj, 'freq_panels', v and 'tiers' or 'single') end
        ImGui.SetItemTooltip(ctx, 'Draw each tier (for example, Drums) in its own panel beside the other sources.')
      end,
      rows = function()
        label('Frequency', 'The range where most of the sound\'s energy sits.')
        freq_row()
        label('Density', 'How packed the sound is within its range (Moylan\'s pitch-area density).')
        choice_row('density', geom.DENSITY, { 1, 2, 3, 4, 5 }, geom.DENSITY_LONG)
      end,
    },
    loudness = {
      used_in = 'How loud each source seems compared with the others (loudness balance).',
      rows = function()
        label('Dynamic', 'How loud the sound seems in the mix, from pp to ff.')
        choice_row('dynamic', attrs.DYNAMICS, attrs.DYNAMICS)
      end,
    },
  }
  tab.KINDS = { 'space', 'frequency', 'loudness' }

  -- kind: 'space' | 'frequency' | 'loudness'.
  function tab.draw(kind, current_proj, project)
    proj = current_proj
    local spec = KINDS[kind]
    ImGui.TextDisabled(ctx, spec.used_in)
    if spec.export then
      spec.export()
      ImGui.Separator(ctx)
    end
    if #project.sources == 0 then
      ImGui.TextWrapped(ctx, 'Add sources on the Sources tab first. Then mark when each one plays and describe what you hear.')
      return
    end
    local spans = selected_spans(project)
    draw_mark(project, spans)
    ImGui.Separator(ctx)
    if #spans == 0 then
      drag = nil
      ImGui.TextWrapped(ctx, 'Select a span (an item on a source track) to describe it, or mark a new one above. '
        .. 'Select several spans to give them the same values.')
      return
    end
    items, first = {}, spans[1]
    for i, s in ipairs(spans) do items[i] = s.item end
    local _, stroke = palette.for_source(first.source, first.index)
    color = geom.rgba(stroke, 1)
    local fmt = function(t) return r.format_timestr_pos(t, '', -1) end
    if #spans == 1 then
      ImGui.Text(ctx, ('%s   %s to %s'):format(first.source.name, fmt(first.start), fmt(first.finish)))
    else
      local names, seen = {}, {}
      for _, s in ipairs(spans) do
        if not seen[s.source.name] then seen[s.source.name] = true; names[#names + 1] = s.source.name end
      end
      ImGui.Text(ctx, ('%d spans selected: %s'):format(#spans, table.concat(names, ', ')))
      ImGui.TextDisabled(ctx, 'Changes apply to all of them. Values shown are from the first.')
    end

    if not ImGui.BeginTable(ctx, 'values', 2, ImGui.TableFlags_SizingFixedFit) then return end
    ImGui.TableSetupColumn(ctx, 'label', ImGui.TableColumnFlags_WidthFixed, 82)
    ImGui.TableSetupColumn(ctx, 'control', ImGui.TableColumnFlags_WidthStretch, 1)
    spec.rows()
    ImGui.EndTable(ctx)
  end

  return tab
end

return M
