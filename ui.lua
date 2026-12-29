-- The ReaImGui panel. Draws the project read through model.lua and calls actions.lua
-- for every edit. Text and color edits commit when the student finishes the edit (not
-- on every keystroke or drag), so each change is one undo step.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. 'model.lua')
local actions = dofile(here .. 'actions.lua')
local palette = dofile(here .. 'palette.lua')
local ui_spans = dofile(here .. 'ui_spans.lua')
local ui_contour = dofile(here .. 'ui_contour.lua')
local export = dofile(here .. 'export.lua')
local listen = dofile(here .. 'listen.lua')

local M = {}

local FILE_CHECK = 2 -- seconds between looks for a replaced audio file

local QUICK_SECTIONS = { 'Intro', 'Verse', 'Pre-Chorus', 'Chorus', 'Bridge', 'Solo', 'Outro' }
local NUMBERED = { Verse = true, Chorus = true, ['Pre-Chorus'] = true }

local function hex_to_int(hex) return hex and tonumber(hex:sub(2), 16) or nil end
local function int_to_hex(n) return string.format('#%06x', n & 0xFFFFFF) end

-- opts: {title, version, status} where status is the setup_check result.
function M.new(r, ImGui, ctx, opts)
  local ui = {}
  local proj, project, seen_count
  local status_text, status_ok = '', true
  local new_source, new_source_tier, new_tier, new_section = '', nil, '', ''
  local new_color = hex_to_int(palette.DEFAULTS[1].stroke)
  local name_edits, color_edits, section_edits, section_colors = {}, {}, {}, {}
  local title_edit
  local confirm_remove
  local held_lock

  local checked_at, seen_prints = nil, {}

  -- The measured loudness comes from files that can be replaced without the project
  -- changing, so look at them now and then while the overlay is on.
  local function files_replaced()
    if not (project and project.measured_files) then return false end
    local now = r.time_precise()
    if checked_at and now - checked_at < FILE_CHECK then return false end
    checked_at = now
    return model.measured_changed(project, seen_prints)
  end

  local function refresh(force)
    local current = r.EnumProjects(-1)
    local count = r.GetProjectStateChangeCount(current)
    if force or current ~= proj or count ~= seen_count or files_replaced() then
      if current ~= proj then name_edits, color_edits, section_edits, section_colors, title_edit = {}, {}, {}, {}, nil end
      proj, seen_count = current, count
      project = model.read(r, proj)
    end
  end

  -- info.lock: an export found the Diagrams folder locked (export.lock_info), so the
  -- status line offers to clear it.
  local function report(ok, msg, info)
    if msg and msg ~= '' then
      status_text, status_ok = msg, ok
      held_lock = type(info) == 'table' and info.lock and { dir = info.dir, lock = info.lock } or nil
    end
    refresh(true)
  end

  -- "Clear the export lock" under the status line, after an export found the lock taken.
  -- It always asks first, saying when the lock was made and whether it is certainly left
  -- over (export.lock_info). Clearing removes only the lock (export.clear_lock).
  local function draw_lock_button()
    if not held_lock then return end
    if ImGui.SmallButton(ctx, 'Clear the export lock…') then
      -- Describe the lock as it is now, not as the failed export saw it.
      local now = export.lock_info(r, held_lock.dir)
      if now then
        held_lock.lock = now
        ImGui.OpenPopup(ctx, 'Clear the export lock?')
      else
        report(true, 'The export lock is already gone. Export again.')
      end
    end
    ImGui.SetItemTooltip(ctx, 'Removes only the lock file, never your figures.')
    if not held_lock or not ImGui.BeginPopupModal(ctx, 'Clear the export lock?', nil, ImGui.WindowFlags_AlwaysAutoResize) then
      return
    end
    local lock = held_lock.lock
    local made = lock.when and ('The lock was made ' .. lock.when) or 'This lock doesn\'t say when it was made'
    ImGui.PushTextWrapPos(ctx, ImGui.GetFontSize(ctx) * 32)
    if lock.running then
      ImGui.TextWrapped(ctx, made .. ', by an export in this REAPER that is still running. Wait for it to finish.')
    elseif lock.stale then
      ImGui.TextWrapped(ctx, made .. ', by an export in this REAPER that stopped before it finished. '
        .. 'No export is running now, so it is safe to clear.')
    else
      ImGui.TextWrapped(ctx, made .. ', by another REAPER session: one that quit or crashed during an export, '
        .. 'or another REAPER that is exporting into this folder now.')
      ImGui.TextWrapped(ctx, 'Clear it only if no other export is running. If one is, clearing could let it '
        .. 'overwrite a figure you edited.')
    end
    ImGui.TextDisabled(ctx, 'Clearing removes only the lock, never your figures.')
    ImGui.PopTextWrapPos(ctx)
    if not lock.running and ImGui.Button(ctx, 'Clear the lock') then
      report(export.clear_lock(r, held_lock.dir, lock.token))
      ImGui.CloseCurrentPopup(ctx)
    end
    if not lock.running then ImGui.SameLine(ctx) end
    if ImGui.Button(ctx, 'Cancel') then ImGui.CloseCurrentPopup(ctx) end
    ImGui.EndPopup(ctx)
  end

  local function fmt(t) return r.format_timestr_pos(t, '', -1) end

  -- An export button. run() returns ok, message, info ({dir, files, missing}).
  -- Opening the folder and the report lives in the window footer, since both belong to
  -- the project.
  local function export_row(label, tooltip, run)
    if ImGui.Button(ctx, label) then report(run()) end
    if tooltip then ImGui.SetItemTooltip(ctx, tooltip) end
  end

  -- "Listen in parts", in its own row above the tabs, in a color of its own so it isn't
  -- missed. While it is filtering, the row says what is heard and has "Back to normal".
  -- The row is the same height either way, so nothing below it moves.
  local heard
  local function draw_listen()
    ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 14, 7)
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x7B4FB5FF)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0x9165CCFF)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonActive, 0x613A96FF)
    ImGui.PushStyleColor(ctx, ImGui.Col_Text, 0xFFFFFFFF)
    if ImGui.Button(ctx, 'Listen in parts') then report(listen.open(r)) end
    ImGui.PopStyleColor(ctx, 4)
    ImGui.SetItemTooltip(ctx, 'Hear one octave band, or the mid, side, left or right signal. It goes in '
      .. 'Monitoring FX, so it is never saved in your project or your renders.')
    ImGui.SameLine(ctx)
    heard = listen.filtering(r)
    if heard then
      if ImGui.Button(ctx, 'Back to normal') then report(listen.normal(r)) end
      ImGui.SameLine(ctx)
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.TextColored(ctx, 0xF29A4AFF, 'FILTERED: ' .. heard)
    else
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.TextDisabled(ctx, 'Hear one octave band, or mid, side, left or right.')
    end
    ImGui.PopStyleVar(ctx)
    ImGui.Spacing(ctx)
  end

  -- Footer: open the project's Diagrams folder or report page from any tab, creating them
  -- if needed, and the version numbers.
  local function draw_footer()
    if not export.project_dir(r, proj) then
      ImGui.TextDisabled(ctx, 'Save the project to export diagrams.')
    else
      if ImGui.SmallButton(ctx, 'Open Diagrams folder') then report(actions.open_folder(r, proj)) end
      ImGui.SetItemTooltip(ctx, 'Exported figures are saved here, next to the project file.')
      ImGui.SameLine(ctx)
      if ImGui.SmallButton(ctx, 'Open report') then report(actions.open_report(r, proj)) end
      ImGui.SetItemTooltip(ctx, 'A web page of your exported figures, with PNG downloads for Google Docs.')
      ImGui.SameLine(ctx)
    end
    ImGui.TextDisabled(ctx, ('v%s  |  REAPER %s  |  ReaImGui %s'):format(opts.version,
      opts.status.reaper_version, opts.status.imgui_version))
  end

  -- A color swatch that commits once the mouse is released.
  local function color_swatch(id, current_hex, fallback_hex, edits, key, commit)
    local shown = edits[key] or hex_to_int(current_hex or fallback_hex)
    local changed, v = ImGui.ColorEdit3(ctx, id, shown, ImGui.ColorEditFlags_NoInputs | ImGui.ColorEditFlags_NoLabel)
    if changed then edits[key] = v end
    if edits[key] and not ImGui.IsMouseDown(ctx, ImGui.MouseButton_Left) then
      local hex = int_to_hex(edits[key])
      edits[key] = nil
      if hex ~= current_hex then commit(hex) end
    end
  end

  -- A text field that commits when the student presses Enter or clicks away.
  local function text_field(id, current, edits, key, commit)
    local _, v = ImGui.InputText(ctx, id, edits[key] or current)
    if v ~= current then edits[key] = v else edits[key] = nil end
    if ImGui.IsItemDeactivatedAfterEdit(ctx) and edits[key] then
      local value = edits[key]
      edits[key] = nil
      commit(value)
    end
  end

  -- A text box for a new name. Returns the text and whether Enter was just pressed.
  -- Don't use InputTextFlags_EnterReturnsTrue here: with it, ImGui keeps the typed text
  -- inside the widget and only hands it back on Enter, so clicking a button next to the
  -- box would see an empty string.
  local function name_entry(id, hint, value, width)
    ImGui.SetNextItemWidth(ctx, width)
    local _, v = ImGui.InputTextWithHint(ctx, id, hint, value)
    local enter = ImGui.IsItemDeactivated(ctx)
      and (ImGui.IsKeyPressed(ctx, ImGui.Key_Enter) or ImGui.IsKeyPressed(ctx, ImGui.Key_KeypadEnter))
    return v, enter
  end

  -- ------------------------------------------------------------ sources tab

  local function tier_combo(id, current, on_pick)
    if ImGui.BeginCombo(ctx, id, current or 'No tier') then
      if ImGui.Selectable(ctx, 'No tier', current == nil) then on_pick(nil) end
      for _, t in ipairs(project.tiers) do
        if ImGui.Selectable(ctx, t, current == t) then on_pick(t) end
      end
      ImGui.EndCombo(ctx)
    end
  end

  local function draw_add_source()
    local enter
    new_source, enter = name_entry('##newsource', 'Source name, e.g. Lead vocal', new_source, 190)
    ImGui.SameLine(ctx)
    ImGui.SetNextItemWidth(ctx, 120)
    tier_combo('##newsourcetier', new_source_tier, function(t) new_source_tier = t end)
    ImGui.SameLine(ctx)
    local _, c = ImGui.ColorEdit3(ctx, '##newsourcecolor', new_color, ImGui.ColorEditFlags_NoInputs | ImGui.ColorEditFlags_NoLabel)
    new_color = c
    ImGui.SameLine(ctx)
    if ImGui.Button(ctx, 'Add source') or enter then
      local ok, msg = actions.add_source(r, proj, new_source, { tier = new_source_tier, color = int_to_hex(new_color) })
      report(ok, msg)
      if ok then
        new_source = ''
        local nxt = palette.DEFAULTS[(#project.sources % #palette.DEFAULTS) + 1]
        new_color = hex_to_int(nxt.stroke)
      end
    end
    ImGui.SetItemTooltip(ctx, 'Adds a track for this sound inside the ANALYSIS folder.')

    local tier_enter
    new_tier, tier_enter = name_entry('##newtier', 'Tier name, e.g. Drums', new_tier, 190)
    ImGui.SameLine(ctx)
    if ImGui.Button(ctx, 'Add tier') or tier_enter then
      local name = new_tier:match('^%s*(.-)%s*$')
      local ok, msg = actions.add_tier(r, proj, name)
      report(ok, msg)
      -- The next source added goes into the new tier unless the student picks another.
      if ok then new_source_tier, new_tier = name, '' end
    end
    ImGui.SetItemTooltip(ctx, 'A tier groups related sources, such as the parts of a drum kit.')
  end

  local function draw_source_table()
    local flags = ImGui.TableFlags_RowBg | ImGui.TableFlags_BordersInnerH | ImGui.TableFlags_SizingStretchProp
    if not ImGui.BeginTable(ctx, 'sources', 5, flags) then return end
    ImGui.TableSetupColumn(ctx, '', ImGui.TableColumnFlags_WidthFixed, 24)
    ImGui.TableSetupColumn(ctx, 'Source', ImGui.TableColumnFlags_WidthStretch, 1)
    ImGui.TableSetupColumn(ctx, 'Tier', ImGui.TableColumnFlags_WidthFixed, 120)
    ImGui.TableSetupColumn(ctx, 'Spans', ImGui.TableColumnFlags_WidthFixed, 44)
    ImGui.TableSetupColumn(ctx, '', ImGui.TableColumnFlags_WidthFixed, 112)
    ImGui.TableHeadersRow(ctx)
    for i, src in ipairs(project.sources) do
      ImGui.PushID(ctx, src.guid)
      ImGui.TableNextRow(ctx)
      ImGui.TableNextColumn(ctx)
      local _, default_stroke = palette.for_source({}, i)
      color_swatch('##color', src.color, default_stroke, color_edits, src.guid, function(hex)
        report(actions.set_source_color(r, proj, src.track, hex))
      end)
      ImGui.TableNextColumn(ctx)
      ImGui.SetNextItemWidth(ctx, -1)
      text_field('##name', src.name, name_edits, src.guid, function(v)
        report(actions.rename_source(r, proj, src.track, v))
      end)
      ImGui.TableNextColumn(ctx)
      ImGui.SetNextItemWidth(ctx, -1)
      tier_combo('##tier', src.tier, function(t)
        if t ~= src.tier then report(actions.set_source_tier(r, proj, src.track, t)) end
      end)
      ImGui.TableNextColumn(ctx)
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.Text(ctx, tostring(#src.states))
      ImGui.TableNextColumn(ctx)
      if ImGui.Button(ctx, 'Find') then actions.reveal_source(r, src.track) end
      ImGui.SetItemTooltip(ctx, 'Select this track in REAPER and scroll to it.')
      ImGui.SameLine(ctx)
      if ImGui.Button(ctx, 'Remove') then
        if #src.states == 0 then
          report(actions.remove_source(r, proj, src.track, src.name))
        else
          confirm_remove = { track = src.track, name = src.name, spans = #src.states, open = true }
        end
      end
      ImGui.PopID(ctx)
    end
    ImGui.EndTable(ctx)
  end

  local function draw_confirm_remove()
    if confirm_remove and confirm_remove.open then
      ImGui.OpenPopup(ctx, 'Remove source?')
      confirm_remove.open = false
    end
    if ImGui.BeginPopupModal(ctx, 'Remove source?', nil, ImGui.WindowFlags_AlwaysAutoResize) then
      ImGui.Text(ctx, ('Remove %s and the %d span(s) marked on it?'):format(confirm_remove.name, confirm_remove.spans))
      ImGui.TextDisabled(ctx, 'You can undo this with Edit > Undo.')
      if ImGui.Button(ctx, 'Remove') then
        report(actions.remove_source(r, proj, confirm_remove.track, confirm_remove.name))
        confirm_remove = nil
        ImGui.CloseCurrentPopup(ctx)
      end
      ImGui.SameLine(ctx)
      if ImGui.Button(ctx, 'Cancel') then
        confirm_remove = nil
        ImGui.CloseCurrentPopup(ctx)
      end
      ImGui.EndPopup(ctx)
    end
  end

  local function draw_sources_tab()
    if not model.root_index(r, proj) then
      ImGui.TextWrapped(ctx, 'Sources are the sounds you hear in the recording: voices, instruments, effects. '
        .. 'Each one gets its own track in an ANALYSIS folder.')
      ImGui.Spacing(ctx)
      if ImGui.Button(ctx, 'Create ANALYSIS folder') then report(actions.create_root(r, proj)) end
      return
    end
    draw_add_source()
    ImGui.Spacing(ctx)
    if #project.sources == 0 then
      ImGui.TextDisabled(ctx, 'No sources yet. Type a name above and click Add source.')
    else
      draw_source_table()
    end
    ImGui.Spacing(ctx)
    ImGui.TextWrapped(ctx, 'To mark when a source plays, use step 1, "Mark when a source plays", on the Space, Frequency or Loudness tab: drag a time selection, then click "plays in the time selection".')
    draw_confirm_remove()
  end

  -- ------------------------------------------------------------ sections tab

  local function next_name(base)
    if not NUMBERED[base] then return base end
    local n = 0
    for _, s in ipairs(project.sections) do
      if s.name == base or s.name:match('^' .. base:gsub('%-', '%%-') .. ' %d+$') then n = n + 1 end
    end
    return base .. ' ' .. (n + 1)
  end

  local function draw_song_settings()
    ImGui.SetNextItemWidth(ctx, 260)
    local current = model.get_setting(r, proj, 'title', '')
    local _, v = ImGui.InputTextWithHint(ctx, '##title', 'Song title, for diagram headings', title_edit or current)
    title_edit = v ~= current and v or nil
    if ImGui.IsItemDeactivatedAfterEdit(ctx) and title_edit then
      report(actions.set_title(r, proj, title_edit))
      title_edit = nil
    end
    ImGui.SameLine(ctx)
    ImGui.TextDisabled(ctx, 'Label diagrams by:')
    ImGui.SameLine(ctx)
    if ImGui.RadioButton(ctx, 'Time', project.timebase ~= 'measures') and project.timebase == 'measures' then
      report(actions.set_timebase(r, proj, 'time'))
    end
    ImGui.SameLine(ctx)
    if ImGui.RadioButton(ctx, 'Measures', project.timebase == 'measures') and project.timebase ~= 'measures' then
      report(actions.set_timebase(r, proj, 'measures'))
    end
    ImGui.SetItemTooltip(ctx, 'Uses the project tempo. Set the tempo to match the song first.')
  end

  local function draw_add_section()
    local s, e = actions.time_selection(r, proj)
    for i, base in ipairs(QUICK_SECTIONS) do
      if i > 1 then ImGui.SameLine(ctx) end
      if ImGui.SmallButton(ctx, base) then new_section = next_name(base) end
    end
    local enter
    new_section, enter = name_entry('##newsection', 'Section name, e.g. Verse 1', new_section, 190)
    ImGui.SameLine(ctx)
    ImGui.BeginDisabled(ctx, not s)
    if ImGui.Button(ctx, 'Add from time selection') or (enter and s) then
      local ok, msg = actions.add_section_from_selection(r, proj, new_section)
      report(ok, msg)
      if ok then new_section = '' end
    end
    ImGui.EndDisabled(ctx)
    ImGui.SameLine(ctx)
    if s then
      ImGui.TextDisabled(ctx, ('%s to %s'):format(fmt(s), fmt(e)))
    else
      ImGui.TextDisabled(ctx, 'Drag across the timeline to select a section.')
    end
  end

  local function draw_section_table()
    local flags = ImGui.TableFlags_RowBg | ImGui.TableFlags_BordersInnerH | ImGui.TableFlags_SizingStretchProp
    if not ImGui.BeginTable(ctx, 'sections', 5, flags) then return end
    ImGui.TableSetupColumn(ctx, '', ImGui.TableColumnFlags_WidthFixed, 24)
    ImGui.TableSetupColumn(ctx, 'Section', ImGui.TableColumnFlags_WidthStretch, 1)
    ImGui.TableSetupColumn(ctx, 'Start', ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableSetupColumn(ctx, 'Length', ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableSetupColumn(ctx, '', ImGui.TableColumnFlags_WidthFixed, 196)
    ImGui.TableHeadersRow(ctx)
    for _, sec in ipairs(project.sections) do
      local key = tostring(sec.number)
      ImGui.PushID(ctx, 'section' .. key)
      ImGui.TableNextRow(ctx)
      ImGui.TableNextColumn(ctx)
      color_swatch('##color', sec.color, '#cccccc', section_colors, key, function(hex)
        report(actions.set_section_color(r, proj, sec, hex))
      end)
      ImGui.TableNextColumn(ctx)
      ImGui.SetNextItemWidth(ctx, -1)
      text_field('##name', sec.name, section_edits, key, function(v)
        report(actions.rename_section(r, proj, sec, v))
      end)
      ImGui.TableNextColumn(ctx)
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.Text(ctx, fmt(sec.start))
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, r.format_timestr_len(sec.finish - sec.start, '', sec.start, -1))
      ImGui.TableNextColumn(ctx)
      if ImGui.Button(ctx, 'Select') then actions.select_section(r, proj, sec) end
      ImGui.SetItemTooltip(ctx, 'Select this section on the timeline.')
      ImGui.SameLine(ctx)
      if ImGui.Button(ctx, 'Use selection') then report(actions.set_section_to_selection(r, proj, sec)) end
      ImGui.SetItemTooltip(ctx, 'Change this section to match the current time selection.')
      ImGui.SameLine(ctx)
      if ImGui.Button(ctx, 'Delete') then report(actions.delete_section(r, proj, sec)) end
      ImGui.PopID(ctx)
    end
    ImGui.EndTable(ctx)
  end

  local function draw_sections_tab()
    draw_song_settings()
    export_row('Export form chart', 'Saves to the Diagrams folder as "Form chart …": an SVG for Word and a .drawio file for editing.',
      function() return actions.export_form(r, proj) end)
    ImGui.Separator(ctx)
    draw_add_section()
    ImGui.Spacing(ctx)
    if #project.sections == 0 then
      ImGui.TextDisabled(ctx, 'No sections yet. Select a range, name it, and click Add from time selection.')
    else
      draw_section_table()
    end
  end

  -- ------------------------------------------------------------ window

  local pending_tab, pending_sub, drawn_tab
  local spans_tab = ui_spans.new(r, ImGui, ctx, { report = report, export_row = export_row })
  local contour_tab = ui_contour.new(r, ImGui, ctx, { report = report, export_row = export_row,
                                                     helpers = spans_tab.export_helpers })

  -- Switch tabs from code (tests, and later "go to" links in the panel). A tab inside a
  -- tab is named 'Loudness/Whole track'.
  function ui.select_tab(name) pending_tab, pending_sub = name:match('^([^/]*)/?(.*)$') end
  function ui.drawn_tab() return drawn_tab end

  local function tab(label, draw)
    local flags = pending_tab == label and ImGui.TabItemFlags_SetSelected or ImGui.TabItemFlags_None
    if ImGui.BeginTabItem(ctx, label, nil, flags) then
      drawn_tab = label
      draw()
      ImGui.EndTabItem(ctx)
    end
  end

  -- A tab inside a tab; drawn_tab names both ('Loudness/Whole track').
  local function sub_tab(parent, label, draw)
    local flags = pending_sub == label and ImGui.TabItemFlags_SetSelected or ImGui.TabItemFlags_None
    if ImGui.BeginTabItem(ctx, label, nil, flags) then
      drawn_tab = parent .. '/' .. label
      draw()
      ImGui.EndTabItem(ctx)
    end
  end

  -- Loudness has two diagrams that use different data: each source's dynamic level on its
  -- spans, and one contour for the whole track. One inner tab each, so a student sees
  -- only what the diagram in hand needs.
  local function draw_loudness_tab()
    if ImGui.BeginTabBar(ctx, 'loudness_tabs') then
      sub_tab('Loudness', 'Each source', function() spans_tab.draw('loudness', proj, project) end)
      sub_tab('Loudness', 'Whole track', function() contour_tab.draw(proj, project) end)
      ImGui.EndTabBar(ctx)
    end
    -- Cleared here rather than with pending_tab: the outer tab may only show its content
    -- a frame after it is selected.
    pending_sub = nil
  end

  function ui.frame()
    refresh(false)
    if opts.test_size then
      ImGui.SetNextWindowSize(ctx, opts.test_size[1], opts.test_size[2], ImGui.Cond_Always)
    else
      -- Wide enough for the figure preview beside the steps on Space, Frequency and Loudness.
      ImGui.SetNextWindowSize(ctx, 1200, 720, ImGui.Cond_FirstUseEver)
    end
    local visible, open = ImGui.Begin(ctx, opts.title, true)
    if visible then
      draw_listen()
      if ImGui.BeginTabBar(ctx, 'tabs') then
        -- In the order a student works: sections, then sources, then what each one does.
        tab('Sections', draw_sections_tab)
        tab('Sources', draw_sources_tab)
        -- One tab per kind of diagram, each with only the values that diagram uses.
        tab('Space', function() spans_tab.draw('space', proj, project) end)
        tab('Frequency', function() spans_tab.draw('frequency', proj, project) end)
        tab('Loudness', draw_loudness_tab)
        pending_tab = nil
        ImGui.EndTabBar(ctx)
      end
      ImGui.Separator(ctx)
      if status_text ~= '' then
        -- Wrap: export messages can list several sources with missing values.
        ImGui.PushTextWrapPos(ctx, 0)
        ImGui.TextColored(ctx, status_ok and 0x3A8F3AFF or 0xC0392BFF, status_text)
        ImGui.PopTextWrapPos(ctx)
      end
      draw_lock_button()
      draw_footer()
      ImGui.End(ctx)
    end
    return open
  end

  -- For tests: show an action's result as a button would, and the lock the status line
  -- offers to clear (nil when it offers none).
  function ui.report(ok, msg, info) report(ok, msg, info) end
  function ui.lock_offer() return held_lock end

  -- For tests: what the panel last said "Listen in parts" was filtering, or nil.
  function ui.heard() return heard end

  -- For tests: the project table the panel is currently showing.
  function ui.project() refresh(false); return project end

  return ui
end

return M
