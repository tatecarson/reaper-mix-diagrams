-- Every edit the panel can make, each as one undo step ("MUS 109: ..."). The panel calls
-- these and shows the returned message; nothing here draws UI. Each action returns
-- ok (boolean) and a short message for the status line.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. 'model.lua')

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

-- Select the source's track and scroll it into view. Not an undoable edit.
function M.reveal_source(r, tr)
  r.SetOnlyTrackSelected(tr)
  r.Main_OnCommand(40913, 0) -- Track: Vertical scroll selected tracks into view
  return true, ''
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
