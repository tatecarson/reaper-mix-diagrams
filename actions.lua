-- Every edit the panel can make, each as one undo step ("MUS 109: ..."). The panel calls
-- these and shows the returned message; nothing here draws UI. Each action returns
-- ok (boolean) and a short message for the status line.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. 'model.lua')
local carry = dofile(here .. 'carry.lua')
local export = dofile(here .. 'export.lua')
local layout_form = dofile(here .. 'layout_form.lua')
local layout_freq = dofile(here .. 'layout_freq_snapshot.lua')
local layout_freq_time = dofile(here .. 'layout_freq_time.lua')
local layout_holistic = dofile(here .. 'layout_holistic.lua')
local layout_stereo_time = dofile(here .. 'layout_stereo_time.lua')
local layout_contour = dofile(here .. 'layout_dynamic_contour.lua')
local contour = dofile(here .. 'contour.lua')
local layout_loudness = dofile(here .. 'layout_loudness_balance.lua')

local M = {}

local function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')) end

-- Runs fn inside one undo block. Errors are turned into a failed result after the
-- block is closed, so REAPER's undo state is never left open.
local function edit(r, proj, label, fn)
  r.Undo_BeginBlock2(proj)
  r.PreventUIRefresh(1)
  local ok, result = pcall(fn)
  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
  r.UpdateArrange()
  r.Undo_EndBlock2(proj, 'MUS 109: ' .. label, -1)
  if not ok then return false, 'Something went wrong: ' .. tostring(result) end
  return true, result
end

function M.time_selection(r, proj)
  local s, e = r.GetSet_LoopTimeRange2(proj, false, false, 0, 0, false)
  if e - s < 0.001 then return nil end
  return s, e
end

-- ---------------------------------------------------------------- sources

function M.create_root(r, proj)
  return edit(r, proj, 'Create ANALYSIS folder', function()
    model.ensure_root(r, proj)
    return 'Created the ANALYSIS folder. Add a track for each sound you hear.'
  end)
end

function M.add_source(r, proj, name, opts)
  name = trim(name)
  if name == '' then return false, 'Type a name for the source first.' end
  opts = opts or {}
  return edit(r, proj, 'Add source', function()
    local tr = model.add_source(r, proj, name, { tier = trim(opts.tier) ~= '' and trim(opts.tier) or nil, color = opts.color })
    r.SetOnlyTrackSelected(tr)
    return ('Added %s.'):format(name)
  end)
end

function M.add_tier(r, proj, name)
  name = trim(name)
  if name == '' then return false, 'Type a name for the tier first.' end
  return edit(r, proj, 'Add tier', function()
    model.ensure_tier(r, proj, name)
    return ('Added the %s tier.'):format(name)
  end)
end

function M.rename_source(r, proj, tr, name)
  name = trim(name)
  if name == '' then return false, 'A source needs a name.' end
  return edit(r, proj, 'Rename source', function()
    model.rename_track(r, tr, name)
    return ('Renamed to %s.'):format(name)
  end)
end

function M.set_source_color(r, proj, tr, hex)
  return edit(r, proj, 'Change source color', function()
    model.set_track_color(r, tr, hex)
    return 'Color changed.'
  end)
end

-- Returns ok, message, new_track.
function M.set_source_tier(r, proj, tr, tier)
  local new
  local ok, msg = edit(r, proj, 'Move source to tier', function()
    new = model.set_source_tier(r, proj, tr, tier)
    return tier and tier ~= '' and ('Moved to %s.'):format(tier) or 'Moved out of its tier.'
  end)
  return ok, msg, new
end

function M.remove_source(r, proj, tr, name)
  return edit(r, proj, 'Remove source', function()
    model.remove_source(r, proj, tr)
    return ('Removed %s.'):format(name or 'the source')
  end)
end

-- The chooser changes one track or all tracks in a single undo step.
local function choose_sources(figure, set_in)
  return function(r, proj, tracks, include)
    return edit(r, proj, 'Choose ' .. figure .. ' sources', function()
      for _, tr in ipairs(tracks) do set_in(r, tr, include) end
      return ''
    end)
  end
end

M.set_in_freq_snapshot = choose_sources('frequency spectrum', model.set_in_freq_snapshot)
M.set_in_freq_time = choose_sources('over-time', model.set_in_freq_time)
M.set_in_holistic = choose_sources('holistic environment', model.set_in_holistic)
M.set_in_stereo_time = choose_sources('stereo location', model.set_in_stereo_time)
M.set_in_loudness = choose_sources('loudness balance', model.set_in_loudness)

-- Select the source's track and scroll it into view. Not an undoable edit.
function M.reveal_source(r, tr)
  r.SetOnlyTrackSelected(tr)
  r.Main_OnCommand(40913, 0) -- Track: Vertical scroll selected tracks into view
  return true, ''
end

-- ---------------------------------------------------------------- spans (states)

local function select_only(r, proj, item)
  r.SelectAllMediaItems(proj, false)
  r.SetMediaItemSelected(item, true)
end

-- Mark when a source plays: an empty item over the time selection. Returns ok, msg, item.
function M.mark_span(r, proj, source_track, source_name)
  if not source_track then return false, 'Pick a source first.' end
  local s, e = M.time_selection(r, proj)
  if not s then return false, 'Drag across the timeline to select when the source plays.' end
  local item
  local ok, msg = edit(r, proj, 'Mark span', function()
    item = model.add_state(r, source_track, s, e)
    select_only(r, proj, item)
    return ('Marked %s. Now set its values below.'):format(source_name or 'the span')
  end)
  return ok, msg, item
end

-- Split a span at time t to mark a change partway through. The new right-hand span
-- keeps the same values and becomes the selection. Returns ok, msg, right_item.
function M.split_span(r, proj, item, t)
  local start = r.GetMediaItemInfo_Value(item, 'D_POSITION')
  local finish = start + r.GetMediaItemInfo_Value(item, 'D_LENGTH')
  if t <= start or t >= finish then return false, 'Put the edit cursor inside the span where the change happens.' end
  local right
  local ok, msg = edit(r, proj, 'Split span', function()
    right = model.split_state(r, item, t)
    if not right then error('REAPER could not split the item') end
    select_only(r, proj, right)
    return 'Split. The span after the cursor is selected; change only what is different.'
  end)
  return ok, msg, right
end

-- "Vocals and Keys", "Vocals, Keys and Bass".
local function list(names)
  if #names < 2 then return names[1] or '' end
  return table.concat(names, ', ', 1, #names - 1) .. ' and ' .. names[#names]
end

-- Copy what each source sounds like at the end of the section around time t (the edit
-- cursor) into the next section, so only the changes need editing (see carry.lua).
-- keep_track: the source the student is working on; its new span gets selected. Only one
-- is selected, because panel edits apply to every selected span.
function M.carry_states(r, proj, t, keep_track)
  local project = model.read(r, proj)
  if #project.sections == 0 then return false, 'Add sections on the Sections tab first.' end
  local current, nxt = carry.sections_at(project.sections, t)
  if not current then return false, 'Put the edit cursor inside the section you want to copy from.' end
  if not nxt then return false, ('%s is the last section, so there is nowhere to carry to.'):format(current.name) end
  local plan = carry.plan(project, current, nxt)
  if #plan.copies == 0 then
    if #plan.kept > 0 then
      return false, ('Nothing to carry: %s already has spans for %s.'):format(nxt.name, list(plan.kept))
    end
    return false, ('Nothing plays at the end of %s, so there is nothing to carry.'):format(current.name)
  end
  return edit(r, proj, 'Carry states into next section', function()
    r.SelectAllMediaItems(proj, false)
    local names = {}
    for i, c in ipairs(plan.copies) do
      local item = model.copy_state(r, c.source.track, c.state.item, c.start, c.finish)
      if c.source.track == keep_track then r.SetMediaItemSelected(item, true) end
      names[i] = c.source.name
    end
    local what = #names <= 3 and list(names) or ('%d sources'):format(#names)
    local msg = ('Carried %s from %s into %s. Change only what is different there.'):format(what, current.name, nxt.name)
    if #plan.kept > 0 then
      msg = msg .. (' Already marked in %s, so left alone: %s.'):format(nxt.name, list(plan.kept))
    end
    if #plan.stopped > 0 then
      msg = msg .. (' Stopped before %s ends, so not carried: %s.'):format(current.name, list(plan.stopped))
    end
    return msg
  end)
end

-- values: {name = value | false}; false clears that value. Applies to every item.
function M.set_span_values(r, proj, items, values)
  if #items == 0 then return false, 'Select a span first.' end
  return edit(r, proj, 'Set span values', function()
    for _, item in ipairs(items) do model.write_attrs(r, item, values) end
    r.UpdateArrange()
    return #items == 1 and 'Saved.' or ('Saved to %d spans.'):format(#items)
  end)
end

-- ---------------------------------------------------------------- sections

function M.add_section_from_selection(r, proj, name, color)
  name = trim(name)
  if name == '' then return false, 'Type a section name first (for example, Verse 1).' end
  local s, e = M.time_selection(r, proj)
  if not s then return false, 'Drag across the timeline to select the section first.' end
  return edit(r, proj, 'Add section', function()
    model.add_section(r, proj, name, s, e, color)
    return ('Added %s.'):format(name)
  end)
end

function M.rename_section(r, proj, section, name)
  name = trim(name)
  if name == '' then return false, 'A section needs a name.' end
  return edit(r, proj, 'Rename section', function()
    model.update_section(r, proj, section, { name = name })
    return ('Renamed to %s.'):format(name)
  end)
end

function M.set_section_color(r, proj, section, hex)
  return edit(r, proj, 'Change section color', function()
    model.update_section(r, proj, section, { color = hex })
    return 'Color changed.'
  end)
end

function M.set_section_to_selection(r, proj, section)
  local s, e = M.time_selection(r, proj)
  if not s then return false, 'Drag across the timeline to select the new range first.' end
  return edit(r, proj, 'Change section range', function()
    model.update_section(r, proj, section, { start = s, finish = e })
    return ('%s now matches the time selection.'):format(section.name)
  end)
end

function M.delete_section(r, proj, section)
  return edit(r, proj, 'Delete section', function()
    model.delete_section(r, proj, section)
    return ('Deleted %s.'):format(section.name)
  end)
end

-- Select the section's range and move the edit cursor to its start. Not undoable.
function M.select_section(r, proj, section)
  r.GetSet_LoopTimeRange2(proj, true, false, section.start, section.finish, false)
  r.SetEditCurPos2(proj, section.start, true, false)
  return true, ''
end

-- ---------------------------------------------------------------- export
-- Exports don't change the project, so they aren't undo steps. Each returns
-- ok, message, info where info = {dir, files, kept, figures, missing}, plus, for figures made
-- per section, where = {source = {figure names}} and unset = what those sources lack.
-- Each also rebuilds the folder's report page (index.html).

M.FORM_FILE = 'Form chart'
M.FREQ_PREFIX = 'Frequency spectrum'
M.FREQ_TIME_PREFIX = 'Frequency over time'
M.STEREO_PREFIX = 'Stereo location'
M.HOLISTIC_PREFIX = 'Holistic environment'
M.LOUDNESS_PREFIX = 'Loudness balance'

local function write_report(r, proj, dir)
  return export.write_report(r, dir, model.get_setting(r, proj, 'title', ''))
end

-- Rebuild the report after an export. The figures are saved either way, so a failure
-- only adds to the message.
local function with_report(r, proj, dir, msg)
  local path, err = write_report(r, proj, dir)
  if path then return msg end
  return msg .. ' Could not update the report: ' .. tostring(err)
end

-- Open the Diagrams folder, made first if needed. Not an undo step.
function M.open_folder(r, proj)
  local dir, err = export.diagram_dir(r, proj)
  if not dir then return false, err end
  local ok, msg = export.open_path(r, dir, 'the Diagrams folder')
  return ok, msg or ''
end

-- Open the report page, rebuilt first so it matches the folder. Not an undo step.
function M.open_report(r, proj)
  local dir, err = export.diagram_dir(r, proj)
  if not dir then return false, err end
  local path, n, held = export.with_lock(r, dir, function() return write_report(r, proj, dir) end)
  if held and held.lock then return false, n, held end
  if not path then return false, 'Could not save the report: ' .. tostring(n) end
  if n == 0 then return false, 'Export a diagram first. The report shows your exported figures.' end
  local ok, msg = export.open_path(r, path, 'the report')
  return ok, msg or ''
end

local function with_kept(msg, kept)
  if #kept == 0 then return msg end
  if #kept > 2 then
    return msg .. (' Kept %d earlier files marked "edited" in the Diagrams folder.'):format(#kept)
  end
  return msg .. ' Kept your work as ' .. table.concat(kept, ' and ') .. '.'
end

function M.export_form(r, proj)
  local dir, err = export.diagram_dir(r, proj)
  if not dir then return false, err end
  local project = model.read(r, proj)
  return export.with_lock(r, dir, function()
    local kept = {}
    local files, werr = export.write_doc(r, dir, M.FORM_FILE, layout_form.build(project), kept)
    if not files then return false, with_kept('Could not save the form chart: ' .. tostring(werr), kept) end
    local msg = with_report(r, proj, dir, ('Saved %s to the Diagrams folder.'):format(M.FORM_FILE))
    return true, with_kept(msg, kept), { dir = dir, files = files, kept = kept, figures = 1, missing = {} }
  end)
end

local function all_hidden(sources, field)
  for _, s in ipairs(sources) do if not s[field] then return false end end
  return #sources > 0
end

-- One figure per section from layout.build_all, saved as '<prefix> NN <section>'.
-- what names the figures in the message ('frequency spectrum'), and unset names the
-- value a source that plays can be missing ('frequency range').
local function export_per_section(r, proj, layout, prefix, what, unset, layout_opts)
  local dir, err = export.diagram_dir(r, proj)
  if not dir then return false, err end
  local project = model.read(r, proj)
  -- A direct call after choosing None must not replace the previous figures with placeholders.
  if layout.HIDDEN and all_hidden(project.sources, layout.HIDDEN) then
    return false, 'Every source is left out of this figure. Choose some under Export.'
  end
  local figures = layout.build_all(project, layout_opts)
  local unmeasured = 0 -- figures whose measured-loudness overlay has nothing to show
  for _, fig in ipairs(figures) do if fig.doc.no_measured then unmeasured = unmeasured + 1 end end
  -- A one-per-section export replaces the earlier numbered figures, so renamed or deleted
  -- sections leave none behind, even when no sections are left. Whole-song and
  -- chosen-sections figures (the ones with a label) are named for what they cover and only
  -- overwrite themselves, so a student can keep several.
  return export.with_lock(r, dir, function()
    if figures[1] and not figures[1].label then export.clear_numbered(r, dir, prefix) end
    local files, missing, where, kept = {}, {}, {}, {}
    for i, fig in ipairs(figures) do
      local base = fig.section
        and ('%s %02d %s'):format(prefix, i, export.safe_name(fig.section.name))
        or (prefix .. ' - ' .. export.safe_name(fig.label or 'whole song'))
      local written, werr = export.write_doc(r, dir, base, fig.doc, kept)
      if not written then return false, with_kept('Could not save ' .. base .. ': ' .. tostring(werr), kept) end
      for _, path in ipairs(written) do files[#files + 1] = path end
      for _, name in ipairs(fig.doc.missing or {}) do
        if not where[name] then where[name] = {}; missing[#missing + 1] = name end
        where[name][#where[name] + 1] = fig.section and fig.section.name or fig.label or 'whole song'
      end
    end
    local msg = ('Saved %d %s figure%s to the Diagrams folder.'):format(#figures, what, #figures == 1 and '' or 's')
    if #missing > 0 then
      local parts = {}
      for _, name in ipairs(missing) do parts[#parts + 1] = ('%s (%s)'):format(name, table.concat(where[name], ', ')) end
      msg = msg .. (' No %s set yet for: '):format(unset) .. table.concat(parts, '; ') .. '.'
    end
    msg = with_report(r, proj, dir, msg)
    return true, with_kept(msg, kept), { dir = dir, files = files, kept = kept, figures = #figures, missing = missing, where = where, unset = unset,
      unmeasured = unmeasured }
  end)
end

-- Frequency spectrum snapshots, one per section. opts.panels: 'single' or 'tiers'.
function M.export_frequency(r, proj, opts)
  return export_per_section(r, proj, layout_freq, M.FREQ_PREFIX, 'frequency spectrum', 'frequency range',
    { panels = opts and opts.panels or 'single' })
end

-- Frequency over time. opts.cover: 'sections' (default, one per section), 'song', or
-- 'range' with opts.from / opts.to section indices (see layout_freq_time.build_all).
function M.export_frequency_time(r, proj, opts)
  return export_per_section(r, proj, layout_freq_time, M.FREQ_TIME_PREFIX, 'frequency over time',
    'frequency range', opts or {})
end

-- Holistic environment sound stages, one per section.
function M.export_holistic(r, proj)
  return export_per_section(r, proj, layout_holistic, M.HOLISTIC_PREFIX, 'holistic environment',
    'stereo position or distance')
end

-- Stereo location over time. opts.cover / from / to as for export_frequency_time, and
-- opts.panels: 'single' or 'tiers'.
function M.export_stereo(r, proj, opts)
  return export_per_section(r, proj, layout_stereo_time, M.STEREO_PREFIX, 'stereo location',
    'stereo location', opts or {})
end

-- Clear a Diagrams folder's export lock after the student confirmed (export.clear_lock).
-- token: the lock_info token the confirmation showed. Not an undo step.
function M.clear_export_lock(r, proj, token)
  local dir, err = export.diagram_dir(r, proj)
  if not dir then return false, err end
  return export.clear_lock(r, dir, token)
end

-- ---------------------------------------------------------------- dynamic contour

-- Make the DYNAMIC CONTOUR track (installing its JSFX if this computer doesn't have it),
-- or show it again, with its Dynamic level lane open and the track selected.
function M.create_contour(r, proj)
  local existed = model.contour_track(r, proj) ~= nil
  return edit(r, proj, existed and 'Show dynamic contour track' or 'Create dynamic contour track', function()
    local tr = model.ensure_contour(r, proj)
    r.SetOnlyTrackSelected(tr)
    r.Main_OnCommand(40913, 0) -- Track: Vertical scroll selected tracks into view
    if existed then return 'The DYNAMIC CONTOUR track is selected, with its Dynamic level lane showing.' end
    return 'Created the DYNAMIC CONTOUR track. Draw the contour on its Dynamic level lane.'
  end)
end

-- level: on the contour scale (0 = pp ... 10 = ff), or nil to clear the RDL.
function M.set_rdl(r, proj, level)
  if not model.contour_track(r, proj) then return false, 'Create the dynamic contour track first (step 1).' end
  return edit(r, proj, level and 'Set reference dynamic level' or 'Clear reference dynamic level', function()
    model.set_rdl(r, proj, level)
    return level and ('RDL set to %s.'):format(contour.level_name(level)) or 'RDL cleared.'
  end)
end

M.CONTOUR_PREFIX = 'Dynamic contour'

-- The dynamic contour. opts.cover / from / to as for export_frequency_time; the panel
-- passes 'song' by default. The measured-loudness overlay follows the project's saved
-- choice (model.measured_on); opts.measured = false leaves it out.
function M.export_contour(r, proj, opts)
  local c = model.read_contour(r, proj)
  if not c then return false, 'Create the dynamic contour track first (step 1).' end
  if #c.points == 0 then
    return false, 'Draw the contour first: Shift-click on the DYNAMIC CONTOUR track\'s Dynamic level lane to add points.'
  end
  local ok, msg, info = export_per_section(r, proj, layout_contour, M.CONTOUR_PREFIX, 'dynamic contour', '',
    opts or { cover = 'song' })
  if ok and not model.get_rdl(r, proj) then msg = msg .. ' The RDL isn\'t set yet, so the figures leave it out.' end
  if ok and info.unmeasured > 0 then
    msg = msg .. (info.unmeasured == info.figures and ' There was no audio to measure, so the figures show no measured loudness.'
      or (' %d of the %d figures have no audio to measure.'):format(info.unmeasured, info.figures))
  end
  return ok, msg, info
end

-- Loudness balance (each source's dynamic level over time). opts.cover / from / to as
-- for export_frequency_time, and opts.panels: 'single' or 'tiers'.
function M.export_loudness(r, proj, opts)
  return export_per_section(r, proj, layout_loudness, M.LOUDNESS_PREFIX, 'loudness balance',
    'dynamic level', opts or {})
end

-- ---------------------------------------------------------------- export everything

-- The export choices saved in the project, read the same way the panel reads them.
-- setting is 'freq_panels' or 'stereo_panels'. Returns 'single' or 'tiers'.
function M.saved_panels(r, proj, setting)
  return model.get_setting(r, proj, setting, 'single') == 'tiers' and 'tiers' or 'single'
end

-- What an over-time figure covers. key is 'freq_time' or 'stereo_time'; the chosen run is
-- stored by region number so it survives renames. default: the cover before the student
-- chooses ('sections' unless given). Returns cover, from, to (indices).
function M.saved_cover(r, proj, sections, key, default)
  if #sections == 0 then return 'sections', 1, 0 end
  local function index_of(name, fallback)
    local num = model.get_setting(r, proj, key .. name, '')
    for i, s in ipairs(sections) do if tostring(s.number) == num then return i end end
    return fallback
  end
  local from = index_of('_from', 1)
  return model.get_setting(r, proj, key .. '_cover', default or 'sections'), from, math.max(from, index_of('_to', #sections))
end

local function over_time_options(r, proj, project, key, default)
  local cover, from, to = M.saved_cover(r, proj, project.sections, key, default)
  return { cover = cover, from = from, to = to }
end

-- Every diagram export, in the order export_all runs them. To add a diagram, write its
-- M.export_<name>(r, proj, opts) action and add a row here (a test fails until you do).
--   action  : the name of the export function in this module
--   name    : what the summary calls the figure
--   options : optional function(r, proj, project) returning opts from the saved choices
--   hidden  : optional source field; when every source has it, the panel disables that
--             export, so export_all skips it
--   skip    : optional function(r, proj, project) returning a reason to leave this figure
--             out (something the student hasn't made), or nil
M.EXPORTS = {
  { action = 'export_form', name = 'Form chart' },
  { action = 'export_frequency', name = 'Frequency spectrum', hidden = layout_freq.HIDDEN,
    options = function(r, proj) return { panels = M.saved_panels(r, proj, 'freq_panels') } end },
  { action = 'export_frequency_time', name = 'Frequency over time', hidden = 'hide_freq_time',
    options = function(r, proj, project) return over_time_options(r, proj, project, 'freq_time') end },
  { action = 'export_stereo', name = 'Stereo location', hidden = 'hide_stereo_time',
    options = function(r, proj, project)
      local opts = over_time_options(r, proj, project, 'stereo_time')
      opts.panels = M.saved_panels(r, proj, 'stereo_panels')
      return opts
    end },
  { action = 'export_holistic', name = 'Holistic environment', hidden = layout_holistic.HIDDEN },
  { action = 'export_loudness', name = 'Loudness balance', hidden = 'hide_loudness',
    options = function(r, proj, project)
      local opts = over_time_options(r, proj, project, 'loudness', 'song')
      opts.panels = M.saved_panels(r, proj, 'loudness_panels')
      return opts
    end },
  { action = 'export_contour', name = 'Dynamic contour',
    skip = function(r, proj)
      local c = model.read_contour(r, proj)
      if not c then return 'no dynamic contour track' end
      if #c.points == 0 then return 'no contour drawn' end
    end,
    options = function(r, proj, project) return over_time_options(r, proj, project, 'contour', 'song') end },
}

-- measured: false leaves the measured-loudness overlay out of the dynamic contour.
local function run_exports(r, proj, project, measured)
  local info = { files = {}, figures = 0, missing = {}, results = {} }
  local failed, seen = {}, {}
  for _, e in ipairs(M.EXPORTS) do
    local result = { name = e.name, action = e.action }
    info.results[#info.results + 1] = result
    local reason = e.skip and e.skip(r, proj, project)
    if reason then
      result.ok, result.skipped = true, reason
    elseif e.hidden and all_hidden(project.sources, e.hidden) then
      result.ok, result.skipped = true, 'every source is left out of this figure'
    else
      -- One diagram failing must not stop the others.
      local ran, ok, msg, got = pcall(function()
        local opts = e.options and e.options(r, proj, project) or nil
        if e.action == 'export_contour' then opts.measured = measured end
        return M[e.action](r, proj, opts)
      end)
      if not ran then ok, msg, got = false, 'Something went wrong: ' .. tostring(ok), nil end
      result.ok, result.message = ok, msg
      -- A held lock fails every diagram the same way: say why once.
      local lock = not ok and got and got.lock
      if lock and info.lock then
        failed[#failed + 1] = ('%s: the Diagrams folder is locked.'):format(e.name)
      elseif not ok then
        failed[#failed + 1] = ('%s: %s'):format(e.name, msg)
      end
      if lock then info.lock = info.lock or lock end
      if got then
        info.dir = got.dir
        result.lock = got.lock
        result.figures, result.missing = got.figures, got.missing
        result.where, result.unset = got.where, got.unset
        info.figures = info.figures + (got.figures or 0)
        for _, path in ipairs(got.files or {}) do info.files[#info.files + 1] = path end
        for _, name in ipairs(got.missing or {}) do
          if not seen[name] then seen[name] = true; info.missing[#info.missing + 1] = name end
        end
      end
    end
  end
  return info, failed
end

-- Every diagram in M.EXPORTS, using the choices saved in the project. opts.dir: write the
-- figures there instead of the Diagrams folder next to the project. opts.measured = false:
-- leave out the measured-loudness overlay. Returns ok, message,
-- info = {dir, files, figures, missing, lock, results = {{name, action, ok, message, skipped,
-- figures, missing, where, unset, lock}}}. ok is false if any diagram failed. lock (the
-- export.lock_info of a lock another export holds) is set when that stopped a diagram.
function M.export_all(r, proj, opts)
  local project = model.read(r, proj)
  if #project.sources == 0 and #project.sections == 0 then
    return false, 'Nothing to export: the project has no sections and no sources in an ANALYSIS folder.'
  end
  local outer = export.out_dir
  export.out_dir = opts and opts.dir or outer
  local dir, err = export.diagram_dir(r, proj)
  if not dir then
    export.out_dir = outer
    return false, err
  end
  local ran, info, failed = pcall(run_exports, r, proj, project, opts and opts.measured)
  export.out_dir = outer
  if not ran then return false, 'Something went wrong: ' .. tostring(info) end
  local msg = ('Saved %d figure%s to %s.'):format(info.figures, info.figures == 1 and '' or 's',
    opts and opts.dir or 'the Diagrams folder')
  if #info.missing > 0 then msg = msg .. ' Some values are not set for: ' .. table.concat(info.missing, ', ') .. '.' end
  if #failed > 0 then msg = msg .. ' Failed: ' .. table.concat(failed, ' ') end
  return #failed == 0, msg, info
end

-- ---------------------------------------------------------------- settings

function M.set_title(r, proj, title)
  return edit(r, proj, 'Set song title', function()
    model.set_setting(r, proj, 'title', trim(title))
    return 'Title saved.'
  end)
end

function M.set_timebase(r, proj, timebase)
  return edit(r, proj, 'Change diagram time labels', function()
    model.set_setting(r, proj, 'timebase', timebase)
    return timebase == 'measures' and 'Diagrams will label measures.' or 'Diagrams will label minutes and seconds.'
  end)
end

return M
