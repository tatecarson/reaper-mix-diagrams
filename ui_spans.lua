-- The Space, Frequency and Loudness tabs. Each is laid out as numbered steps:
-- 1. mark when a source plays, 2. describe the selected span, 3. export. Step 2 shows only
-- the values one kind of diagram needs:
--   Space:     stereo position and width (drag on an arc) + distance
--   Frequency: frequency range (drag on a log axis) + density
--   Loudness:  dynamic level
-- Edits apply to every selected span as one undo step; drags save on mouse release.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. 'model.lua')
local actions = dofile(here .. 'actions.lua')
local carry = dofile(here .. 'carry.lua')
local palette = dofile(here .. 'palette.lua')
local attrs = dofile(here .. 'attrs.lua')
local geom = dofile(here .. 'editor_geom.lua')
local ui_preview = dofile(here .. 'ui_preview.lua')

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
  local pan_target = 'start' -- which position the arc sets on a moving span: 'start' | 'end'
  local number_edits = {}
  local mark_guid       -- the source chosen in the Mark span picker
  local mark_sel_key    -- the selection mark_guid was chosen under
  local proj, items, first, color
  local THUMB_W, THUMB_H = 64, 48
  local thumbnail      -- defined below; draws an export's thumbnail
  local preview = ui_preview.new(r, ImGui, ctx) -- the live figure beside the steps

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

  -- A small white page sketching what an export produces, in the figures' own pastel
  -- colors, so students can tell the figures apart before reading the labels.
  -- Shapes are {x0, y0, x1, y1} as fractions of the plot area (y = 0 is the top: high Hz,
  -- or left on the stereo graph), or {x0, top0, bottom0, x1, top1, bottom1} for a band
  -- that slants (a gradual pan). The sound stage is seen from above instead: left to right
  -- across, far (top) to near (bottom), inside its trapezoid walls.
  local SKETCHES = {
    stage = { { 0.16, 0.08, 0.84, 0.28 }, { 0.14, 0.40, 0.36, 0.62 }, { 0.64, 0.40, 0.86, 0.62 }, { 0.36, 0.72, 0.64, 0.94 } },
    spectrum = { { 0.04, 0.62, 0.20, 0.96 }, { 0.28, 0.22, 0.44, 0.74 }, { 0.52, 0.04, 0.68, 0.44 }, { 0.76, 0.40, 0.92, 0.70 } },
    over_time = { { 0.00, 0.70, 0.92, 0.94 }, { 0.30, 0.30, 1.00, 0.66 }, { 0.06, 0.08, 0.62, 0.40 } },
    stereo = { { 0.00, 0.40, 1.00, 0.60 }, { 0.04, 0.04, 0.56, 0.24 }, { 0.40, 0.08, 0.26, 1.00, 0.74, 0.96 } },
  }
  -- The loudness balance graph's step lines: {x, y, x, y, ...} in the same fractions.
  local LOUDNESS_LINES = {
    { 0.00, 0.62, 0.30, 0.62, 0.30, 0.22, 1.00, 0.22 },
    { 0.10, 0.80, 0.55, 0.80, 0.55, 0.46, 0.88, 0.46 },
    { 0.36, 0.30, 0.70, 0.30, 0.70, 0.62, 1.00, 0.62 },
  }
  local SKETCH_COLORS = { 3, 1, 2, 4 }   -- red, yellow, blue, purple from palette.DEFAULTS
  function thumbnail(kind)
    local x, y = ImGui.GetCursorScreenPos(ctx)
    ImGui.InvisibleButton(ctx, '##thumb_' .. kind, THUMB_W, THUMB_H)
    local dl = ImGui.GetWindowDrawList(ctx)
    ImGui.DrawList_AddRectFilled(dl, x, y, x + THUMB_W, y + THUMB_H, 0xFFFFFFFF, 3)
    local guide = geom.rgba(palette.GUIDE, 1)
    local px0, py0, px1, py1 = x + 11, y + 6, x + THUMB_W - 6, y + THUMB_H - 8
    if kind == 'stage' then
      -- Wider at the back, with the listener below the front edge.
      px0, py0, px1, py1 = x + 5, y + 5, x + THUMB_W - 5, y + THUMB_H - 11
      local wall, inset = geom.rgba(palette.MUTED, 1), 7
      ImGui.DrawList_AddQuad(dl, px0, py0, px1, py0, px1 - inset, py1, px0 + inset, py1, wall, 1)
      ImGui.DrawList_AddCircleFilled(dl, x + THUMB_W / 2, y + THUMB_H - 5, 2.5, geom.rgba(palette.INK, 1))
    else
      ImGui.DrawList_AddLine(dl, px0 - 4, py0, px0 - 4, py1, guide, 1)          -- frequency or L/C/R axis
    end
    if kind == 'over_time' or kind == 'stereo' or kind == 'loudness' then
      ImGui.DrawList_AddLine(dl, px0 - 4, py1 + 3, px1, py1 + 3, guide, 1)      -- time axis
    end
    if kind == 'stereo' then
      local cy = (py0 + py1) / 2
      ImGui.DrawList_AddLine(dl, px0, cy, px1, cy, geom.rgba(palette.GUIDE, 0.5), 1) -- center
    end
    local function at(fx, fy) return px0 + fx * (px1 - px0), py0 + fy * (py1 - py0) end
    if kind == 'loudness' then
      -- Striped level bands behind each source's step line.
      for i = 1, 5, 2 do
        local _, sy0 = at(0, (i - 1) / 6)
        local _, sy1 = at(0, i / 6)
        ImGui.DrawList_AddRectFilled(dl, px0, sy0, px1, sy1, geom.rgba('#ececec', 1))
      end
      for i, line in ipairs(LOUDNESS_LINES) do
        local stroke = geom.rgba(palette.DEFAULTS[SKETCH_COLORS[i + 1]].stroke, 1)
        for j = 1, #line - 2, 2 do
          local ax, ay = at(line[j], line[j + 1])
          local bx, by = at(line[j + 2], line[j + 3])
          ImGui.DrawList_AddLine(dl, ax, ay, bx, by, stroke, 2)
        end
      end
      return
    end
    local alpha = (kind == 'spectrum' or kind == 'stage') and 1 or 0.8
    for i, b in ipairs(SKETCHES[kind]) do
      local pair = palette.DEFAULTS[SKETCH_COLORS[i]]
      local fill, stroke = geom.rgba(pair.fill, alpha), geom.rgba(pair.stroke, 1)
      if #b == 6 then
        local ax, at_ = at(b[1], b[2])
        local _, ab = at(b[1], b[3])
        local zx, zt = at(b[4], b[5])
        local _, zb = at(b[4], b[6])
        ImGui.DrawList_AddQuadFilled(dl, ax, at_, zx, zt, zx, zb, ax, ab, fill)
        ImGui.DrawList_AddQuad(dl, ax, at_, zx, zt, zx, zb, ax, ab, stroke, 1)
      else
        local bx0, by0 = at(b[1], b[2])
        local bx1, by1 = at(b[3], b[4])
        ImGui.DrawList_AddRectFilled(dl, bx0, by0, bx1, by1, fill)
        ImGui.DrawList_AddRect(dl, bx0, by0, bx1, by1, stroke, 0, 0, 1)
      end
    end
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

    -- A moving span (a gradual pan) shows its start on the outer arc and its end on the
    -- inner one; the one the drag sets is drawn full strength.
    local a = first.attrs
    local unset = first.unset.pan_l and first.unset.pan_r
    local moving = attrs.moves(a, first.unset)
    local target = moving and pan_target or 'start'
    local arcs = { start = { lo = a.pan_l, hi = a.pan_r, radius = R } }
    if moving then arcs['end'] = { lo = a.pan_l_end, hi = a.pan_r_end, radius = R - 20 } end
    if drag and drag.kind == 'pan' then
      arcs[target].lo, arcs[target].hi = geom.pan_range(drag.v0, drag.v1)
      unset = false
    end
    for _, name in ipairs(target == 'end' and { 'start', 'end' } or { 'end', 'start' }) do
      local arc = arcs[name]
      if arc then
        local faded = moving and name ~= target
        ImGui.DrawList_PathArcTo(dl, cx, cy, arc.radius, geom.imgui_angle(arc.lo), geom.imgui_angle(arc.hi), 32)
        ImGui.DrawList_PathStroke(dl, unset and UNSET or (faded and ((color & ~0xFF) | 0x60) or color),
          ImGui.DrawFlags_None, faded and 7 or 12)
      end
    end

    if hovered or active then
      local px, py = geom.arc_point(cx, cy, arcs[target].radius, mouse_deg)
      ImGui.DrawList_AddCircle(dl, px, py, 8, TEXT, 0, 1.5)
      ImGui.DrawList_AddText(dl, x + 8, y + 6, TEXT, geom.fmt_angle(mouse_deg))
    end
    -- Hints go in the empty bottom-left corner: the top holds the degree labels and the
    -- angle readout under the mouse.
    local function hint(a_line, b_line)
      local lh = ImGui.GetTextLineHeight(ctx)
      ImGui.DrawList_AddText(dl, x + 8, y + H - 8 - 2 * lh, TEXT_FAINT, a_line)
      ImGui.DrawList_AddText(dl, x + 8, y + H - 8 - lh, TEXT_FAINT, b_line)
    end
    if unset and not (drag and drag.kind == 'pan') then
      hint('Drag across the arc', 'to mark where you hear it')
    elseif moving then
      hint('Dragging sets where it', target == 'end' and 'ends (inner arc)' or 'starts (outer arc)')
    end

    if ImGui.IsItemActivated(ctx) then drag = { kind = 'pan', v0 = mouse_deg, v1 = mouse_deg } end
    if drag and drag.kind == 'pan' then
      if active then drag.v1 = mouse_deg end
      if ImGui.IsItemDeactivated(ctx) then
        local l, h = geom.pan_range(drag.v0, drag.v1)
        drag = nil
        if target == 'end' then commit({ pan_l_end = l, pan_r_end = h }) else commit({ pan_l = l, pan_r = h }) end
      end
    end
  end

  local function stereo_row()
    stereo_canvas()
    local a = first.attrs
    local unset = first.unset.pan_l and first.unset.pan_r
    local moving = attrs.moves(a, first.unset)
    if unset then
      ImGui.TextDisabled(ctx, 'Position not set yet.')
    elseif moving then
      ImGui.Text(ctx, ('Starts at %s, ends at %s'):format(geom.fmt_pan(a.pan_l, a.pan_r), geom.fmt_pan(a.pan_l_end, a.pan_r_end)))
    else
      ImGui.Text(ctx, geom.fmt_pan(a.pan_l, a.pan_r))
    end
    local tip = 'Degrees from center: minus is left, plus is right. The speakers sit at 30.'
    local function edges(caption, l_name, r_name)
      ImGui.TextDisabled(ctx, caption .. 'Left edge')
      ImGui.SameLine(ctx)
      number_field('##' .. l_name, a[l_name], 52, function(v) commit({ [l_name] = v, [r_name] = math.max(v, a[r_name]) }) end)
      ImGui.SetItemTooltip(ctx, tip)
      ImGui.SameLine(ctx)
      ImGui.TextDisabled(ctx, 'Right edge')
      ImGui.SameLine(ctx)
      number_field('##' .. r_name, a[r_name], 52, function(v) commit({ [r_name] = v, [l_name] = math.min(v, a[l_name]) }) end)
      ImGui.SetItemTooltip(ctx, tip)
    end
    edges(moving and 'Start: ' or '', 'pan_l', 'pan_r')
    clear_or_unset('pan', unset, { 'pan_l', 'pan_r', 'pan_l_end', 'pan_r_end' })

    -- A gradual pan: the stereo location graph slants this span from start to end.
    ImGui.BeginDisabled(ctx, unset == true) -- unset is nil once set, and nil means disabled
    local changed, v = ImGui.Checkbox(ctx, 'Moves during this span', moving)
    ImGui.EndDisabled(ctx)
    ImGui.SetItemTooltip(ctx, 'For a gradual pan. Set where the sound starts and where it ends up; the stereo '
      .. 'location graph slants between them. To change direction partway, split the span.')
    if changed then
      if v then
        pan_target = 'end'
        commit({ pan_l_end = a.pan_l, pan_r_end = a.pan_r })
      else
        pan_target = 'start'
        commit({ pan_l_end = false, pan_r_end = false })
      end
    end
    if moving then
      ImGui.SameLine(ctx)
      ImGui.TextDisabled(ctx, '  Drag sets:')
      ImGui.SameLine(ctx)
      if ImGui.RadioButton(ctx, 'Start##pan_target', pan_target == 'start') then pan_target = 'start' end
      ImGui.SameLine(ctx)
      if ImGui.RadioButton(ctx, 'End##pan_target', pan_target == 'end') then pan_target = 'end' end
      edges('End:   ', 'pan_l_end', 'pan_r_end')
    end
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

  -- ------------------------------------------------------------ export options

  -- "Put each tier in its own panel", shown only when the project has tiers. setting:
  -- the project setting that stores it ('freq_panels'). Returns 'single' or 'tiers'.
  local function panels_option(project, setting)
    local tiers = actions.saved_panels(r, proj, setting) == 'tiers'
    if #project.tiers > 0 then
      local changed, v = ImGui.Checkbox(ctx, ('Put each tier in its own panel (%s)##%s'):format(
        table.concat(project.tiers, ', '), setting), tiers)
      if changed then tiers = v; model.set_setting(r, proj, setting, v and 'tiers' or 'single') end
    end
    return tiers and 'tiers' or 'single'
  end

  -- What an over-time figure covers: each section on its own, the whole song, or a run of
  -- sections. key names the settings (<key>_cover, <key>_from, <key>_to); the run is
  -- stored by region number so it survives renames. default: the cover before the student
  -- chooses ('sections' unless given). Returns cover, from, to (indices).
  local function cover_option(project, key, default)
    local secs = project.sections
    if #secs == 0 then return 'sections', 1, 0 end
    local cover, from_i, to_i = actions.saved_cover(r, proj, secs, key, default)
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.Text(ctx, 'Covers')
    for _, c in ipairs({ { 'sections', 'Each section' }, { 'song', 'Whole song' }, { 'range', 'Some sections' } }) do
      ImGui.SameLine(ctx)
      if ImGui.RadioButton(ctx, c[2] .. '##cover_' .. key, cover == c[1]) then
        cover = c[1]
        model.set_setting(r, proj, key .. '_cover', cover)
      end
    end
    if cover == 'range' then
      local function pick(id, current, first_allowed, on_pick)
        ImGui.SetNextItemWidth(ctx, 120)
        if ImGui.BeginCombo(ctx, id, secs[current].name) then
          for i = first_allowed, #secs do
            if ImGui.Selectable(ctx, secs[i].name .. '##' .. i, i == current) then on_pick(i) end
          end
          ImGui.EndCombo(ctx)
        end
      end
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.Text(ctx, 'From')
      ImGui.SameLine(ctx)
      pick('##from_' .. key, from_i, 1, function(i)
        from_i = i
        model.set_setting(r, proj, key .. '_from', secs[i].number)
        if to_i < i then to_i = i; model.set_setting(r, proj, key .. '_to', secs[i].number) end
      end)
      ImGui.SameLine(ctx)
      ImGui.Text(ctx, 'to')
      ImGui.SameLine(ctx)
      pick('##to_' .. key, to_i, from_i, function(i)
        to_i = i
        model.set_setting(r, proj, key .. '_to', secs[i].number)
      end)
    end
    return cover, from_i, to_i
  end

  -- The export button's wording, matching the status message's count.
  local function cover_button(project, cover)
    local count = cover == 'sections' and math.max(#project.sections, 1) or 1
    return #project.sections == 0 and 'Export whole song'
      or ('Export %d figure%s'):format(count, count == 1 and '' or 's')
  end

  -- "Includes N of M sources  Choose…": a busy section reads better with only the sources
  -- the analysis is about. hidden: the source field ('hide_freq_time'); set_in: the action
  -- that stores the choice; figure: the figure's name. Returns how many are included.
  local function sources_option(project, hidden, set_in, figure)
    local shown = 0
    for _, s in ipairs(project.sources) do if not s[hidden] then shown = shown + 1 end end
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.Text(ctx, ('Includes %d of %d sources'):format(shown, #project.sources))
    ImGui.SameLine(ctx)
    if ImGui.Button(ctx, 'Choose…##' .. hidden) then ImGui.OpenPopup(ctx, 'sources_' .. hidden) end
    if ImGui.BeginPopup(ctx, 'sources_' .. hidden) then
      ImGui.Text(ctx, ('Include in %s:'):format(figure))
      local all = {}
      for _, s in ipairs(project.sources) do all[#all + 1] = s.track end
      if ImGui.SmallButton(ctx, 'All') then env.report(set_in(r, proj, all, true)) end
      ImGui.SameLine(ctx)
      if ImGui.SmallButton(ctx, 'None') then env.report(set_in(r, proj, all, false)) end
      for _, s in ipairs(project.sources) do
        local changed, v = ImGui.Checkbox(ctx, s.name .. '##' .. hidden .. s.guid, not s[hidden])
        if changed then env.report(set_in(r, proj, { s.track }, v)) end
      end
      ImGui.EndPopup(ctx)
    end
    return shown
  end

  -- Starts the step 3 table: one row per figure with a thumbnail, its name and options,
  -- and its export button.
  local function begin_exports(id)
    if not ImGui.BeginTable(ctx, id, 3, ImGui.TableFlags_SizingFixedFit) then return false end
    ImGui.TableSetupColumn(ctx, 'thumb', ImGui.TableColumnFlags_WidthFixed, THUMB_W)
    ImGui.TableSetupColumn(ctx, 'about', ImGui.TableColumnFlags_WidthStretch, 1)
    ImGui.TableSetupColumn(ctx, 'go', ImGui.TableColumnFlags_WidthFixed, 0)
    return true
  end

  local function end_exports()
    ImGui.EndTable(ctx)
    ImGui.TextDisabled(ctx, 'Each figure is saved twice: an SVG for Word and a .drawio file to edit in draw.io.')
  end

  -- ------------------------------------------------------------ mark / split / carry

  -- "Carry Verse 1 into Verse 2", from the section the edit cursor is in. source: the one
  -- picked in "Mark when", whose new span gets selected.
  local function carry_button(project, source)
    local current, nxt = carry.sections_at(project.sections, r.GetCursorPositionEx(proj))
    ImGui.BeginDisabled(ctx, not nxt)
    local label = nxt and ('Carry %s into %s'):format(current.name, nxt.name) or 'Carry into the next section'
    if ImGui.Button(ctx, label .. '##carry') then
      env.report(actions.carry_states(r, proj, r.GetCursorPositionEx(proj), source.track))
    end
    ImGui.EndDisabled(ctx)
    local tip
    if nxt then
      tip = ('Copies every source still playing at the end of %s into %s, with its values, so you only change '
        .. 'what is different. Sources already marked in %s are left alone.'):format(current.name, nxt.name, nxt.name)
    elseif #project.sections == 0 then
      tip = 'Add sections on the Sections tab first.'
    elseif current then
      tip = current.name .. ' is the last section.'
    else
      tip = 'Put the edit cursor inside the section you want to copy from.'
    end
    ImGui.SetItemTooltip(ctx, tip)
  end

  local function draw_mark(project, spans)
    -- A source picked from the list holds only until the selection changes; then the list
    -- follows the selected span (or track) again.
    local sel_key = tostring(spans[1] and spans[1].item) .. tostring(r.GetSelectedTrack(proj, 0))
    if sel_key ~= mark_sel_key then mark_sel_key, mark_guid = sel_key, nil end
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
    carry_button(project, chosen)
  end

  -- ------------------------------------------------------------ tabs

  -- One tab per kind of diagram, each with at most the two values that diagram uses.
  local KINDS = {
    space = {
      used_in = 'Used in the holistic environment and stereo location diagrams.',
      export = function(project)
        if not begin_exports('space_exports') then return end

        -- Holistic environment (sound stage).
        ImGui.TableNextRow(ctx)
        ImGui.TableNextColumn(ctx)
        thumbnail('stage')
        ImGui.SetItemTooltip(ctx, 'Like Figure 2 in the Waxahatchee "Fire" analysis.')
        ImGui.TableNextColumn(ctx)
        ImGui.Text(ctx, 'Holistic environment')
        ImGui.TextDisabled(ctx, 'Where each source sits on the sound stage, one figure per section.')
        local stage_shown = sources_option(project, 'hide_holistic', actions.set_in_holistic, 'Holistic environment')
        ImGui.TableNextColumn(ctx)
        ImGui.BeginDisabled(ctx, stage_shown == 0)
        env.export_row(cover_button(project, 'sections') .. '##holistic',
          'Saves to the Diagrams folder as "Holistic environment 01 …".',
          function() return actions.export_holistic(r, proj) end)
        ImGui.EndDisabled(ctx)

        -- Stereo location over time.
        ImGui.TableNextRow(ctx)
        ImGui.TableNextColumn(ctx)
        ImGui.Dummy(ctx, 0, 4)
        thumbnail('stereo')
        ImGui.SetItemTooltip(ctx, 'Like Moylan\'s stereo location graphs (Figures 8.4 and 8.5).')
        ImGui.TableNextColumn(ctx)
        ImGui.Dummy(ctx, 0, 4)
        ImGui.Text(ctx, 'Stereo location')
        ImGui.TextDisabled(ctx, 'Where each source sits between the speakers as the song goes on, with a key.')
        local cover, from_i, to_i = cover_option(project, 'stereo_time')
        local panels = panels_option(project, 'stereo_panels')
        local shown = sources_option(project, 'hide_stereo_time', actions.set_in_stereo_time, 'Stereo location')
        ImGui.TableNextColumn(ctx)
        ImGui.Dummy(ctx, 0, 4)
        ImGui.BeginDisabled(ctx, shown == 0)
        env.export_row(cover_button(project, cover) .. '##stereo', cover == 'sections'
            and 'Saves to the Diagrams folder as "Stereo location 01 …", one file per section.'
            or 'Saves to the Diagrams folder as "Stereo location - …", named for what it covers.',
          function()
            return actions.export_stereo(r, proj, { cover = cover, from = from_i, to = to_i, panels = panels })
          end)
        ImGui.EndDisabled(ctx)
        end_exports()
      end,
      rows = function()
        label('Stereo', 'Where the sound sits between the speakers, and how wide its image is.')
        stereo_row()
        label('Distance', 'How far back the sound seems in the sound stage, from closest to the listener to farthest.')
        choice_row('distance', geom.DISTANCE, { 1, 2, 3, 4, 5 })
      end,
    },
    frequency = {
      used_in = 'Used in the frequency spectrum diagrams.',
      -- One row per figure: a thumbnail of the figure, its name (the same as its file
      -- name), what it shows, the option that changes it, and its export button.
      export = function(project)
        local n = math.max(#project.sections, 1)
        local button = n == 1 and #project.sections == 0 and 'Export whole song'
          or ('Export %d figure%s'):format(n, n == 1 and '' or 's')
        if not begin_exports('freq_exports') then return end

        -- Frequency spectrum (snapshot).
        ImGui.TableNextRow(ctx)
        ImGui.TableNextColumn(ctx)
        thumbnail('spectrum')
        ImGui.SetItemTooltip(ctx, 'Like Figure 3 in the Waxahatchee "Fire" analysis.')
        ImGui.TableNextColumn(ctx)
        ImGui.Text(ctx, 'Frequency spectrum')
        ImGui.TextDisabled(ctx, 'Each source\'s range side by side, one figure per section.')
        local panels = panels_option(project, 'freq_panels')
        local spectrum_shown = sources_option(project, 'hide_freq_snapshot', actions.set_in_freq_snapshot, 'Frequency spectrum')
        ImGui.TableNextColumn(ctx)
        ImGui.BeginDisabled(ctx, spectrum_shown == 0)
        env.export_row(button .. '##spectrum', 'Saves to the Diagrams folder as "Frequency spectrum 01 …".',
          function() return actions.export_frequency(r, proj, { panels = panels }) end)
        ImGui.EndDisabled(ctx)

        -- Frequency over time.
        ImGui.TableNextRow(ctx)
        ImGui.TableNextColumn(ctx)
        ImGui.Dummy(ctx, 0, 4)
        thumbnail('over_time')
        ImGui.SetItemTooltip(ctx, 'Like the "In Your Eyes" frequency figure.')
        ImGui.TableNextColumn(ctx)
        ImGui.Dummy(ctx, 0, 4)
        ImGui.Text(ctx, 'Frequency over time')
        ImGui.TextDisabled(ctx, 'When each source plays and where its range sits, with a key.')
        local cover, from_i, to_i = cover_option(project, 'freq_time')
        local shown = sources_option(project, 'hide_freq_time', actions.set_in_freq_time, 'Frequency over time')
        ImGui.TableNextColumn(ctx)
        ImGui.Dummy(ctx, 0, 4)
        ImGui.BeginDisabled(ctx, shown == 0)
        env.export_row(cover_button(project, cover) .. '##over_time', cover == 'sections'
            and 'Saves to the Diagrams folder as "Frequency over time 01 …", one file per section.'
            or 'Saves to the Diagrams folder as "Frequency over time - …", named for what it covers.',
          function() return actions.export_frequency_time(r, proj, { cover = cover, from = from_i, to = to_i }) end)
        ImGui.EndDisabled(ctx)
        end_exports()
      end,
      rows = function()
        label('Frequency', 'The range where most of the sound\'s energy sits.')
        freq_row()
        label('Density', 'How packed the sound is within its range (Moylan\'s pitch-area density).')
        choice_row('density', geom.DENSITY, { 1, 2, 3, 4, 5 }, geom.DENSITY_LONG)
      end,
    },
    loudness = {
      used_in = 'Used in the loudness balance graph: how loud each source seems next to the others.',
      export = function(project)
        if not begin_exports('loudness_exports') then return end
        -- Loudness balance over time. It shows how the balance changes from section to
        -- section, so it covers the whole song until the student picks otherwise.
        ImGui.TableNextRow(ctx)
        ImGui.TableNextColumn(ctx)
        thumbnail('loudness')
        ImGui.SetItemTooltip(ctx, 'Like Moylan\'s musical balance graph, and the loudness graph in the Waxahatchee "Fire" analysis.')
        ImGui.TableNextColumn(ctx)
        ImGui.Text(ctx, 'Loudness balance')
        ImGui.TextDisabled(ctx, 'Each source\'s dynamic level, pp to ff, as the song goes on, with a key.')
        local cover, from_i, to_i = cover_option(project, 'loudness', 'song')
        local panels = panels_option(project, 'loudness_panels')
        local shown = sources_option(project, 'hide_loudness', actions.set_in_loudness, 'Loudness balance')
        ImGui.TableNextColumn(ctx)
        ImGui.BeginDisabled(ctx, shown == 0)
        env.export_row(cover_button(project, cover) .. '##loudness', cover == 'sections'
            and 'Saves to the Diagrams folder as "Loudness balance 01 …", one file per section.'
            or 'Saves to the Diagrams folder as "Loudness balance - …", named for what it covers.',
          function()
            return actions.export_loudness(r, proj, { cover = cover, from = from_i, to = to_i, panels = panels })
          end)
        ImGui.EndDisabled(ctx)
        end_exports()
      end,
      rows = function()
        label('Dynamic', 'How loud the sound seems in the mix, from pp to ff.')
        choice_row('dynamic', attrs.DYNAMICS, attrs.DYNAMICS)
      end,
    },
  }
  tab.KINDS = { 'space', 'frequency', 'loudness' }

  -- Step 2: the selected spans' values, under a heading that names what is being edited.
  local function draw_describe(spec, spans)
    if #spans == 0 then
      drag = nil
      ImGui.SeparatorText(ctx, '2. Describe a span')
      ImGui.TextWrapped(ctx, 'Click a span (an item on a source track) to describe it, or mark a new one in step 1. '
        .. 'Select several spans to give them the same values.')
      return
    end
    items, first = {}, spans[1]
    for i, s in ipairs(spans) do items[i] = s.item end
    local _, stroke = palette.for_source(first.source, first.index)
    color = geom.rgba(stroke, 1)
    local fmt = function(t) return r.format_timestr_pos(t, '', -1) end
    if #spans == 1 then
      ImGui.SeparatorText(ctx, ('2. Describe %s, %s to %s'):format(first.source.name, fmt(first.start), fmt(first.finish)))
    else
      local names, seen = {}, {}
      for _, s in ipairs(spans) do
        if not seen[s.source.name] then seen[s.source.name] = true; names[#names + 1] = s.source.name end
      end
      ImGui.SeparatorText(ctx, ('2. Describe %d spans: %s'):format(#spans, table.concat(names, ', ')))
      ImGui.TextDisabled(ctx, 'Changes apply to all of them. Values shown are from the first.')
    end

    if not ImGui.BeginTable(ctx, 'values', 2, ImGui.TableFlags_SizingFixedFit) then return end
    ImGui.TableSetupColumn(ctx, 'label', ImGui.TableColumnFlags_WidthFixed, 82)
    ImGui.TableSetupColumn(ctx, 'control', ImGui.TableColumnFlags_WidthStretch, 1)
    spec.rows()
    ImGui.EndTable(ctx)
  end

  -- Each tab reads top to bottom in the order a student works: 1. mark when a source
  -- plays, 2. describe the selected span, 3. export (on tabs that have a figure to export).
  local function draw_steps(spec, project)
    ImGui.TextDisabled(ctx, spec.used_in)
    if #project.sources == 0 then
      ImGui.TextWrapped(ctx, 'Add sources on the Sources tab first. Then mark when each one plays and describe what you hear.')
      return
    end
    local spans = selected_spans(project)
    ImGui.SeparatorText(ctx, '1. Mark when a source plays')
    draw_mark(project, spans)
    ImGui.Spacing(ctx)
    draw_describe(spec, spans)
    if spec.export then
      ImGui.Spacing(ctx)
      ImGui.SeparatorText(ctx, '3. Export')
      spec.export(project)
    end
  end

  -- kind: 'space' | 'frequency' | 'loudness'. The steps, with the figure's preview beside them.
  function tab.draw(kind, current_proj, project)
    proj = current_proj
    preview.layout(kind, proj, project, function() draw_steps(KINDS[kind], project) end)
  end

  -- For ui_contour.lua: the same export-table pieces, so every figure's row matches.
  -- Each needs tab.draw's project handle, so call them while drawing a tab.
  function tab.export_helpers(current_proj)
    proj = current_proj
    return { cover_option = cover_option, cover_button = cover_button, begin_exports = begin_exports,
             end_exports = end_exports, THUMB_W = THUMB_W, THUMB_H = THUMB_H }
  end

  return tab
end

return M
