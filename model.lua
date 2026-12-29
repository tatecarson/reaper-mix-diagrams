-- Reads and writes the analysis stored in a REAPER project. Every function takes the
-- reaper API table (r) and a project, so tests can run against a scratch project tab.
--
-- Layout in the project:
--   Sections  = regions (name, start, finish, color).
--   Sources   = tracks inside the ANALYSIS folder track. A folder directly inside
--               ANALYSIS is a tier (e.g. Drums) and its tracks are that tier's sources.
--   States    = items on a source track; each item's span is when that state holds,
--               and its attributes live in P_EXT:mus109_* (see attrs.lua).
--   Settings = title and timebase on the master track, in P_EXT:mus109_setting_* (with
--              old project ext state as a read fallback). Figure options remain in
--              project ext state: unlike title and timebase, they aren't undo steps.
--   Dynamic contour = the "Dynamic level" envelope of mus109_dynamic_contour.jsfx on a
--               DYNAMIC CONTOUR track (role 'contour', outside ANALYSIS), which also
--               holds the reference dynamic level (RDL) in P_EXT:mus109_rdl. See contour.lua.
--   Measured loudness = LUFS-S of the song's audio in 3 s windows, read with REAPER's
--               CalculateNormalization when the 'contour_measured' option is on. See
--               loudness.lua.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local attrs = dofile(here .. 'attrs.lua')
local contour = dofile(here .. 'contour.lua')
local loudness = dofile(here .. 'loudness.lua')

local M = {}
M.ROOT_NAME = 'ANALYSIS'
M.EXT_SECTION = 'MUS109_MIX'
local ROLE = 'P_EXT:' .. attrs.PREFIX .. 'role'
local RDL = 'P_EXT:' .. attrs.PREFIX .. 'rdl' -- on the contour track: the reference dynamic level
local SETTING = 'P_EXT:' .. attrs.PREFIX .. 'setting_' -- on the master track, so undo restores it
local MASTER_SETTINGS = { title = true, timebase = true }

-- The same track fields are read by the layouts and copied when a tier move replaces a track.
local SOURCE_CHOICES = {
  hide_freq_snapshot = 'P_EXT:' .. attrs.PREFIX .. 'freq_snapshot',
  hide_freq_time = 'P_EXT:' .. attrs.PREFIX .. 'freq_time',
  hide_holistic = 'P_EXT:' .. attrs.PREFIX .. 'holistic',
  hide_stereo_time = 'P_EXT:' .. attrs.PREFIX .. 'stereo_time',
  hide_loudness = 'P_EXT:' .. attrs.PREFIX .. 'loudness',
}

-- ---------------------------------------------------------------- helpers

local function depth(r, tr) return math.floor(r.GetMediaTrackInfo_Value(tr, 'I_FOLDERDEPTH')) end
local function set_depth(r, tr, d) r.SetMediaTrackInfo_Value(tr, 'I_FOLDERDEPTH', d) end

local function get_str(r, tr, key)
  local ok, v = r.GetSetMediaTrackInfo_String(tr, key, '', false)
  return ok and v or ''
end
local function set_str(r, tr, key, v) r.GetSetMediaTrackInfo_String(tr, key, v, true) end

function M.native_to_hex(r, native)
  native = math.floor(native or 0)
  if native & 0x1000000 == 0 then return nil end
  local red, green, blue = r.ColorFromNative(native & 0xFFFFFF)
  return string.format('#%02x%02x%02x', red, green, blue)
end

function M.hex_to_native(r, hex)
  if not hex then return 0 end
  local red, green, blue = hex:match('^#?(%x%x)(%x%x)(%x%x)$')
  if not red then return 0 end
  return r.ColorToNative(tonumber(red, 16), tonumber(green, 16), tonumber(blue, 16)) | 0x1000000
end

function M.set_track_color(r, tr, hex)
  r.SetMediaTrackInfo_Value(tr, 'I_CUSTOMCOLOR', M.hex_to_native(r, hex))
end

-- ---------------------------------------------------------------- folder structure

-- Tracks inside the folder at idx: {index, track, level, depth}, level 1 = direct child.
function M.descendants(r, proj, idx)
  local out = {}
  if depth(r, r.GetTrack(proj, idx)) ~= 1 then return out end
  local level = 1
  for j = idx + 1, r.CountTracks(proj) - 1 do
    local tr = r.GetTrack(proj, j)
    local d = depth(r, tr)
    out[#out + 1] = { index = j, track = tr, level = level, depth = d }
    level = level + d
    if level <= 0 then break end
  end
  return out
end

-- Insert a new track as the last child of the track at parent_idx. Returns track, index.
local function insert_child(r, proj, parent_idx)
  local parent = r.GetTrack(proj, parent_idx)
  local parent_depth = depth(r, parent)
  local kids = parent_depth == 1 and M.descendants(r, proj, parent_idx) or {}
  local last = kids[#kids]
  local at = last and last.index + 1 or parent_idx + 1
  r.InsertTrackAtIndex(at, true)
  local tr = r.GetTrack(proj, at)
  if not last then
    -- Parent had no children: it becomes a folder, and the new track closes it plus
    -- whatever the parent used to close.
    set_depth(r, parent, 1)
    set_depth(r, tr, math.min(parent_depth, 0) - 1)
  else
    -- The previous last child stops closing this folder; the new track takes that over.
    local extra = math.max(0, -(last.level + last.depth))
    set_depth(r, last.track, 1 - last.level)
    set_depth(r, tr, -1 - extra)
  end
  return tr, at
end

-- ---------------------------------------------------------------- root and tiers

function M.root_index(r, proj)
  local by_name
  for i = 0, r.CountTracks(proj) - 1 do
    local tr = r.GetTrack(proj, i)
    if get_str(r, tr, ROLE) == 'root' then return i, tr end
    if not by_name and get_str(r, tr, 'P_NAME'):upper() == M.ROOT_NAME then by_name = i end
  end
  if by_name then return by_name, r.GetTrack(proj, by_name) end
end

function M.ensure_root(r, proj)
  local idx, tr = M.root_index(r, proj)
  if tr then
    if get_str(r, tr, ROLE) ~= 'root' then set_str(r, tr, ROLE, 'root') end
    return tr, idx
  end
  local n = r.CountTracks(proj)
  -- Close any folder left open at the end of the project so the root lands at top level.
  local open = 0
  for i = 0, n - 1 do open = open + depth(r, r.GetTrack(proj, i)) end
  if open > 0 then
    local last = r.GetTrack(proj, n - 1)
    set_depth(r, last, depth(r, last) - open)
  end
  r.InsertTrackAtIndex(n, true)
  tr = r.GetTrack(proj, n)
  set_str(r, tr, 'P_NAME', M.ROOT_NAME)
  set_str(r, tr, ROLE, 'root')
  set_depth(r, tr, 0)
  return tr, n
end

local function find_tier(r, proj, root_idx, name)
  for _, k in ipairs(M.descendants(r, proj, root_idx)) do
    if k.level == 1 and get_str(r, k.track, ROLE) == 'tier' and get_str(r, k.track, 'P_NAME') == name then
      return k.track, k.index
    end
  end
end

function M.ensure_tier(r, proj, name)
  local _, root_idx = M.ensure_root(r, proj)
  local tr, idx = find_tier(r, proj, root_idx, name)
  if tr then return tr, idx end
  tr, idx = insert_child(r, proj, root_idx)
  set_str(r, tr, 'P_NAME', name)
  set_str(r, tr, ROLE, 'tier')
  return tr, idx
end

-- opts: {color = '#rrggbb', tier = 'Drums'}. Returns the new track.
function M.add_source(r, proj, name, opts)
  opts = opts or {}
  local parent_idx
  if opts.tier and opts.tier ~= '' then
    local _, idx = M.ensure_tier(r, proj, opts.tier)
    parent_idx = idx
  else
    local _, idx = M.ensure_root(r, proj)
    parent_idx = idx
  end
  local tr = insert_child(r, proj, parent_idx)
  set_str(r, tr, 'P_NAME', name)
  set_str(r, tr, ROLE, 'source')
  if opts.color then M.set_track_color(r, tr, opts.color) end
  return tr
end

-- ---------------------------------------------------------------- editing sources

function M.track_index(r, tr) return math.floor(r.GetMediaTrackInfo_Value(tr, 'IP_TRACKNUMBER')) - 1 end

function M.rename_track(r, tr, name) set_str(r, tr, 'P_NAME', name) end

-- Sources start out included. Only an explicit 'hide' leaves one out of a figure.
local function source_choice(key)
  return function(r, tr, include)
    set_str(r, tr, key, include and '' or 'hide')
  end
end

M.set_in_freq_snapshot = source_choice(SOURCE_CHOICES.hide_freq_snapshot)
M.set_in_freq_time = source_choice(SOURCE_CHOICES.hide_freq_time)
M.set_in_holistic = source_choice(SOURCE_CHOICES.hide_holistic)
M.set_in_stereo_time = source_choice(SOURCE_CHOICES.hide_stereo_time)
M.set_in_loudness = source_choice(SOURCE_CHOICES.hide_loudness)

-- Delete a non-folder track without disturbing the folder structure: whatever folders it
-- closed are closed by the track before it instead.
local function remove_track(r, proj, tr)
  local d = depth(r, tr)
  assert(d <= 0, 'remove_track: refusing to delete a folder track')
  local idx = M.track_index(r, tr)
  if d < 0 and idx > 0 then
    local prev = r.GetTrack(proj, idx - 1)
    set_depth(r, prev, depth(r, prev) + d)
  end
  set_depth(r, tr, 0)
  r.DeleteTrack(tr)
end

-- The tier name a source sits in, or nil.
function M.tier_of(r, proj, tr)
  local root_idx = M.root_index(r, proj)
  if not root_idx then return nil end
  local names = {}
  for _, k in ipairs(M.descendants(r, proj, root_idx)) do
    if k.depth == 1 or get_str(r, k.track, ROLE) == 'tier' then names[k.level] = get_str(r, k.track, 'P_NAME') end
    if k.track == tr then return k.level > 1 and names[k.level - 1] or nil end
  end
end

-- Remove a tier track once nothing is left in it.
local function drop_tier_if_empty(r, proj, name)
  if not name then return end
  local _, root_idx = M.ensure_root(r, proj)
  local tr = find_tier(r, proj, root_idx, name)
  if tr and depth(r, tr) ~= 1 then remove_track(r, proj, tr) end
end

-- Move a source into another tier (nil = directly in ANALYSIS). REAPER can't reparent
-- one track through the API without reshuffling folders, so this makes a new track in
-- place, moves the items (with their attributes) over, and deletes the old one.
-- Returns the source's new track.
function M.set_source_tier(r, proj, tr, tier)
  if tier == '' then tier = nil end
  local old = M.tier_of(r, proj, tr)
  if old == tier then return tr end
  local new = M.add_source(r, proj, get_str(r, tr, 'P_NAME'), { tier = tier })
  r.SetMediaTrackInfo_Value(new, 'I_CUSTOMCOLOR', r.GetMediaTrackInfo_Value(tr, 'I_CUSTOMCOLOR'))
  -- Which figures leave the source out goes with it.
  for _, key in pairs(SOURCE_CHOICES) do
    local hide = get_str(r, tr, key)
    if hide ~= '' then set_str(r, new, key, hide) end
  end
  for i = r.CountTrackMediaItems(tr) - 1, 0, -1 do
    r.MoveMediaItemToTrack(r.GetTrackMediaItem(tr, i), new)
  end
  remove_track(r, proj, tr)
  drop_tier_if_empty(r, proj, old)
  return new
end

-- Delete a source and its states; an emptied tier goes with it.
function M.remove_source(r, proj, tr)
  local old = M.tier_of(r, proj, tr)
  remove_track(r, proj, tr)
  drop_tier_if_empty(r, proj, old)
end

-- ---------------------------------------------------------------- states

local function ext_key(name) return 'P_EXT:' .. attrs.PREFIX .. name end

-- values: {name = value}. A value of false clears that attribute.
function M.write_attrs(r, item, values)
  for name, v in pairs(values) do
    if attrs.BY_NAME[name] then
      local text = v == false and '' or attrs.encode(name, v)
      if text then r.GetSetMediaItemInfo_String(item, ext_key(name), text, true) end
    end
  end
end

function M.read_state(r, item)
  local raw = {}
  for _, spec in ipairs(attrs.SPEC) do
    local ok, v = r.GetSetMediaItemInfo_String(item, ext_key(spec.name), '', false)
    if ok and v ~= '' then raw[spec.name] = v end
  end
  local values, unset = attrs.normalize(raw)
  local start = r.GetMediaItemInfo_Value(item, 'D_POSITION')
  local _, guid = r.GetSetMediaItemInfo_String(item, 'GUID', '', false)
  return {
    guid = guid, item = item, attrs = values, unset = unset,
    start = start, finish = start + r.GetMediaItemInfo_Value(item, 'D_LENGTH'),
  }
end

function M.add_state(r, source_track, start, finish, values)
  local item = r.AddMediaItemToTrack(source_track)
  r.SetMediaItemInfo_Value(item, 'D_POSITION', start)
  r.SetMediaItemInfo_Value(item, 'D_LENGTH', finish - start)
  if values then M.write_attrs(r, item, values) end
  r.UpdateItemInProject(item)
  return item
end

-- The stored attribute text of a state, {name = text}; unset attributes are absent.
local function stored_attrs(r, item)
  local out = {}
  for _, spec in ipairs(attrs.SPEC) do
    local ok, v = r.GetSetMediaItemInfo_String(item, ext_key(spec.name), '', false)
    if ok and v ~= '' then out[spec.name] = v end
  end
  return out
end

-- A new state on source_track from start to finish that sounds like item does where it
-- ends: the same set values, and after a gradual pan, still at the end position.
function M.copy_state(r, source_track, item, start, finish)
  local saved = stored_attrs(r, item)
  local values, unset = attrs.normalize(saved)
  if attrs.moves(values, unset) then
    saved.pan_l, saved.pan_r = saved.pan_l_end, saved.pan_r_end
  end
  saved.pan_l_end, saved.pan_r_end = nil, nil
  return M.add_state(r, source_track, start, finish, saved)
end

-- Split a state at time t (strictly inside it). The right-hand part keeps the left
-- part's attributes, so a student only edits what changed. A gradual pan is cut where it
-- is at t: the left part ends there and the right part starts there, so the move reads
-- the same as before. Returns the right item.
function M.split_state(r, item, t)
  local start = r.GetMediaItemInfo_Value(item, 'D_POSITION')
  local finish = start + r.GetMediaItemInfo_Value(item, 'D_LENGTH')
  if t <= start + 1e-6 or t >= finish - 1e-6 then return nil end
  local saved = stored_attrs(r, item)
  local right = r.SplitMediaItem(item, t)
  if not right then return nil end
  for name, text in pairs(saved) do
    local ok, v = r.GetSetMediaItemInfo_String(right, ext_key(name), '', false)
    if not ok or v ~= text then r.GetSetMediaItemInfo_String(right, ext_key(name), text, true) end
  end
  local values, unset = attrs.normalize(saved)
  if attrs.moves(values, unset) then
    local l, h = attrs.pan_at(values, unset, (t - start) / (finish - start))
    M.write_attrs(r, item, { pan_l_end = l, pan_r_end = h })
    M.write_attrs(r, right, { pan_l = l, pan_r = h })
  end
  return right
end

local function read_states(r, tr)
  local out = {}
  for i = 0, r.CountTrackMediaItems(tr) - 1 do
    out[#out + 1] = M.read_state(r, r.GetTrackMediaItem(tr, i))
  end
  table.sort(out, function(a, b) return a.start < b.start end)
  return out
end

-- ---------------------------------------------------------------- sections

function M.add_section(r, proj, name, start, finish, color)
  return r.AddProjectMarker2(proj, true, start, finish, name, -1, M.hex_to_native(r, color))
end

-- The region with this number as it is in the project right now, or nil.
local function current_region(r, proj, number)
  local i = 0
  while true do
    local ret, is_region, start, finish, name, n, color = r.EnumProjectMarkers3(proj, i)
    if ret == 0 then return nil end
    if is_region and n == number then
      return { name = name, start = start, finish = finish, color = M.native_to_hex(r, color) }
    end
    i = i + 1
  end
end

-- section: a table from read_sections (only its number is trusted; the other fields are
-- re-read so an older copy can't undo an earlier edit). changes: any of name, start,
-- finish, color. Returns false if the section no longer exists.
function M.update_section(r, proj, section, changes)
  local now = current_region(r, proj, section.number)
  if not now then return false end
  local color = now.color
  if changes.color ~= nil then color = changes.color end
  r.SetProjectMarker3(proj, section.number, true, changes.start or now.start,
    changes.finish or now.finish, changes.name or now.name, M.hex_to_native(r, color))
  return true
end

function M.delete_section(r, proj, section)
  r.DeleteProjectMarker(proj, section.number, true)
end

function M.read_sections(r, proj)
  local out, i = {}, 0
  while true do
    local ret, is_region, start, finish, name, number, color = r.EnumProjectMarkers3(proj, i)
    if ret == 0 then break end
    if is_region then
      -- end_measure is the last measure inside the section: a section ending exactly on a
      -- barline doesn't count the next measure.
      local start_measure = M.measure_at(r, proj, start)
      local end_measure, end_beat = M.measure_at(r, proj, finish)
      if end_beat < 1.001 and end_measure > start_measure then end_measure = end_measure - 1 end
      -- Barlines inside the section, from the tempo map, for measure ticks on time axes.
      local barlines = {}
      for m = start_measure, math.min(end_measure + 1, start_measure + 400) do
        local t = r.TimeMap2_beatsToTime(proj, 0, m - 1)
        if t >= start - 1e-6 and t <= finish + 1e-6 then barlines[#barlines + 1] = { measure = m, time = t } end
      end
      out[#out + 1] = { name = name, start = start, finish = finish, number = number,
                        color = M.native_to_hex(r, color),
                        start_measure = start_measure, end_measure = end_measure, barlines = barlines }
    end
    i = i + 1
  end
  table.sort(out, function(a, b) return a.start < b.start end)
  return out
end

-- ---------------------------------------------------------------- time and settings

-- 1-based measure and beat at time t, from the project's tempo map.
function M.measure_at(r, proj, t)
  local beat, measure = r.TimeMap2_timeToBeats(proj, t)
  return measure + 1, beat + 1
end

-- REAPER doesn't undo project ext state. The master track always exists, so the title and
-- timebase can live there without making an ANALYSIS or contour track. '=' marks a value
-- as present, including an empty one; otherwise a cleared legacy title would reappear.
-- Figure options deliberately stay in project ext state: they aren't undo steps, and an
-- unlabeled option change must not be captured by a later undo of the title or timebase.
function M.get_setting(r, proj, key, default)
  if MASTER_SETTINGS[key] then
    local master = r.GetMasterTrack(proj)
    local ok, v = r.GetSetMediaTrackInfo_String(master, SETTING .. key, '', false)
    if ok and v:sub(1, 1) == '=' then
      v = v:sub(2)
      return v ~= '' and v or default
    end
  end
  local old_ok, old = r.GetProjExtState(proj, M.EXT_SECTION, key)
  if old_ok > 0 and old ~= '' then return old end
  return default
end

function M.set_setting(r, proj, key, value)
  if MASTER_SETTINGS[key] then
    r.GetSetMediaTrackInfo_String(r.GetMasterTrack(proj), SETTING .. key, '=' .. tostring(value), true)
  else
    r.SetProjExtState(proj, M.EXT_SECTION, key, tostring(value))
  end
end

-- Song title for diagram headings: the 'title' setting, else the project file name.
function M.title(r, proj)
  local t = M.get_setting(r, proj, 'title', nil)
  if t then return t end
  local name = r.GetProjectName(proj, '')
  name = name and name:gsub('%.[Rr][Pp][Pp]$', '') or ''
  return name ~= '' and name or nil
end

-- ---------------------------------------------------------------- dynamic contour

-- The DYNAMIC CONTOUR track and its index, or nil.
function M.contour_track(r, proj)
  for i = 0, r.CountTracks(proj) - 1 do
    local tr = r.GetTrack(proj, i)
    if get_str(r, tr, ROLE) == 'contour' then return tr, i end
  end
end

-- Index of the contour JSFX on a track, or nil. Also finds it when REAPER couldn't load
-- it (fx_ident still names the file).
function M.contour_fx(r, tr)
  local stem = contour.FX_FILE:gsub('%.jsfx$', '')
  for i = 0, r.TrackFX_GetCount(tr) - 1 do
    local ok, ident = r.TrackFX_GetNamedConfigParm(tr, i, 'fx_ident')
    if ok and ident:find(stem, 1, true) then return i end
    local _, name = r.TrackFX_GetFXName(tr, i, '')
    if name:find('MUS 109 Dynamic contour', 1, true) then return i end
  end
end

-- Where REAPER looks for one of the tool's JSFX.
function M.fx_path(r, file)
  local sep = (r.GetOS() or ''):match('^Win') and '\\' or '/'
  return table.concat({ r.GetResourcePath(), 'Effects', contour.FX_DIR, file }, sep),
    table.concat({ r.GetResourcePath(), 'Effects', contour.FX_DIR }, sep)
end

-- Copy a JSFX that ships next to this script into REAPER's Effects folder, so a computer
-- that never had it can load it. Writes only when the file is missing or different. If
-- the script folder has no JSFX but the effect is already installed (a student copied
-- only the .lua files), keep the installed copy. Returns true, or nil and an error.
function M.install_fx(r, file)
  local src = io.open(here .. file, 'rb')
  local text
  if src then
    text = src:read('a')
    src:close()
  end
  local path, dir = M.fx_path(r, file)
  local cur = io.open(path, 'rb')
  if cur then
    local have = cur:read('a')
    cur:close()
    if not src then
      if have ~= '' then return true end
      return nil, 'the file ' .. file .. ' is missing from the script folder and the installed copy is empty'
    end
    if have == text then return true end
  elseif not src then
    return nil, 'the file ' .. file .. ' is missing from the script folder'
  end
  r.RecursiveCreateDirectory(dir, 0)
  local out, err = io.open(path, 'wb')
  if not out then return nil, err end
  local wrote, write_err = out:write(text)
  -- Lua buffers writes, so a full disk may only show when the file is closed.
  local closed, close_err = out:close()
  if not wrote or not closed then return nil, write_err or close_err end
  return true
end

function M.contour_fx_path(r) return M.fx_path(r, contour.FX_FILE) end
function M.install_contour_fx(r) return M.install_fx(r, contour.FX_FILE) end

M.CONTOUR_START = 6 -- mf, the JSFX slider's default

-- New points on an envelope join the next point with a straight line, like Moylan's
-- contours (Fig 9.2), where the level slides between points. REAPER gives the JSFX's
-- stepped slider square points by default (DEFSHAPE 1), which would draw stairs.
local function linear_by_default(r, env)
  local ok, chunk = r.GetEnvelopeStateChunk(env, '', false)
  if not ok then return end
  local new, n = chunk:gsub('\nDEFSHAPE %-?%d+', '\nDEFSHAPE 0', 1)
  if n == 0 then new = chunk:gsub('\n>%s*$', '\nDEFSHAPE 0 -1 -1\n>\n') end
  if new ~= chunk then r.SetEnvelopeStateChunk(env, new, false) end
end

-- The Dynamic level envelope, created if needed, with its lane shown. A new envelope
-- gets linear points by default and starts with one linear point at 0:00 on mf, for the
-- student to drag to where the track starts. REAPER usually puts a square point there
-- itself (sometimes only when the undo block closes), so make sure of both here.
local function contour_envelope(r, tr, fx)
  local new = r.GetFXEnvelope(tr, fx, 0, false) == nil
  local env = r.GetFXEnvelope(tr, fx, 0, true)
  if env then
    r.GetSetEnvelopeInfo_String(env, 'VISIBLE', '1', true)
    r.GetSetEnvelopeInfo_String(env, 'SHOWLANE', '1', true)
    if new then
      linear_by_default(r, env)
      if r.CountEnvelopePoints(env) == 0 then
        r.InsertEnvelopePoint(env, 0, M.CONTOUR_START, contour.SHAPE.linear, 0, false, true)
      end
      for i = 0, r.CountEnvelopePoints(env) - 1 do
        r.SetEnvelopePoint(env, i, nil, nil, contour.SHAPE.linear, nil, nil, true)
      end
      r.Envelope_SortPoints(env)
    end
  end
  return env
end

-- Find or make the DYNAMIC CONTOUR track (at the end, outside any folder) with the
-- contour JSFX and its envelope lane showing. Returns track, envelope; errors if the
-- JSFX can't be installed or loaded.
function M.ensure_contour(r, proj)
  local ok, err = M.install_contour_fx(r)
  if not ok then error('could not install the dynamic contour effect: ' .. tostring(err)) end
  local tr = M.contour_track(r, proj)
  if not tr then
    local n = r.CountTracks(proj)
    local open = 0
    for i = 0, n - 1 do open = open + depth(r, r.GetTrack(proj, i)) end
    if open > 0 then
      local last = r.GetTrack(proj, n - 1)
      set_depth(r, last, depth(r, last) - open)
    end
    r.InsertTrackAtIndex(n, true)
    tr = r.GetTrack(proj, n)
    set_str(r, tr, 'P_NAME', contour.TRACK_NAME)
    set_str(r, tr, ROLE, 'contour')
    set_depth(r, tr, 0)
  end
  local fx = M.contour_fx(r, tr)
  if fx and r.TrackFX_GetOffline(tr, fx) then
    -- Saved on a computer without the JSFX: it is installed now, so load it again.
    r.TrackFX_SetOffline(tr, fx, false)
  end
  if not fx then
    fx = r.TrackFX_AddByName(tr, contour.FX_NAME, false, -1)
    if fx < 0 then error('REAPER could not load ' .. contour.FX_NAME) end
  end
  return tr, contour_envelope(r, tr, fx)
end

-- The contour as drawn: {track, points = {{time, value, shape, tension}}, fx} or nil
-- when there is no DYNAMIC CONTOUR track. fx: 'ok', 'offline' (REAPER couldn't load the
-- JSFX, or the batch export took it out; points come from the saved chunk) or 'none' (the
-- effect was removed).
function M.read_contour(r, proj)
  local tr = M.contour_track(r, proj)
  if not tr then return nil end
  local fx = M.contour_fx(r, tr)
  local env = fx and r.GetFXEnvelope(tr, fx, 0, false)
  local offline = fx and r.TrackFX_GetOffline(tr, fx)
  if env and not offline then
    local points = {}
    for i = 0, r.CountEnvelopePoints(env) - 1 do
      local ok, time, value, shape, tension = r.GetEnvelopePoint(env, i)
      if ok then points[#points + 1] = { time = time, value = value, shape = shape, tension = tension } end
    end
    table.sort(points, function(a, b) return a.time < b.time end)
    return { track = tr, points = points, fx = 'ok' }
  end
  local _, chunk = r.GetTrackStateChunk(tr, '', false)
  local points = contour.parse_chunk(chunk)
  return { track = tr, points = points or {}, fx = points and 'offline' or 'none' }
end

-- The reference dynamic level on the contour scale (0 = pp ... 10 = ff), or nil. It is
-- stored on the DYNAMIC CONTOUR track rather than in project ext state, because REAPER's
-- undo doesn't restore project ext state and a track's P_EXT it does.
function M.get_rdl(r, proj)
  local tr = M.contour_track(r, proj)
  return tr and contour.coerce(get_str(r, tr, RDL)) or nil
end

-- level: on the contour scale, or nil to clear it. Needs the contour track.
function M.set_rdl(r, proj, level)
  local tr = M.contour_track(r, proj)
  if not tr then error('there is no DYNAMIC CONTOUR track') end
  local v = level and contour.coerce(level)
  set_str(r, tr, RDL, v and ('%.10g'):format(v) or '')
end

-- ---------------------------------------------------------------- measured loudness

-- Whether the dynamic contour figure shows the measured-loudness overlay. A figure option
-- in project ext state, like the panel and cover choices: not an undo step.
function M.measured_on(r, proj)
  return M.get_setting(r, proj, 'contour_measured', 'off') == 'on'
end

-- What REAPER has measured in each file: path -> {print, length, readings = {[source
-- start] = LUFS, or false for silence}}. The panel re-reads the project on every change, so
-- only new windows are measured. A new print drops the file's readings.
local measured_cache = {}

local PIECES, PIECE = 512, 256

-- A fingerprint of a file's contents: its size and PIECES pieces spread evenly through it
-- (a small file whole). Lua can't read a modification time without an extension, and a new
-- mix with the same name and length has the same size. false when the file can't be read.
function M.file_print(path)
  local f = io.open(path, 'rb')
  if not f then return false end
  local size = f:seek('end')
  if not size then f:close() return false end
  local parts = { tostring(size) }
  if size <= PIECES * PIECE then
    f:seek('set', 0)
    parts[2] = f:read('a')
  else
    for i = 0, PIECES - 1 do
      f:seek('set', i * (size - PIECE) // (PIECES - 1))
      parts[#parts + 1] = f:read(PIECE)
    end
  end
  f:close()
  return table.concat(parts)
end

-- On macOS, opening the exact path again can return the new audio with the
-- old length while the take is online. A separate spelling avoids REAPER's
-- shared metadata. Keep the real path for fingerprints and cache keys.
local function fresh_source(r, path)
  if path:sub(1, 1) == '/' then path = path:gsub('/([^/]+)$', '/./%1') end
  return r.PCM_Source_CreateFromFile(path)
end

-- The cache entry for the file at path as it is now, and its print. A file that can't be
-- read keeps what was measured in it. The length is the file's own: the take's source still
-- has the old one after a replacement, and 0 while REAPER has the media offline.
local function measured_file(r, path)
  local fp = M.file_print(path)
  local entry = measured_cache[path]
  if not entry or (fp and fp ~= entry.print) then
    entry = { print = fp, readings = {} }
    measured_cache[path] = entry
    local source = fp and fresh_source(r, path)
    if source then
      entry.length = r.GetMediaSourceLength(source)
      r.PCM_Source_Destroy(source)
    end
  end
  return entry, fp
end

-- LUFS-S of the 3 s of source starting at t0, or nil for no reading. The second value is
-- false when the call failed, which says nothing about the audio.
local function measure(r, source, t0)
  local ok, gain = pcall(r.CalculateNormalization, source, loudness.MODE, loudness.TARGET, t0, t0 + loudness.WINDOW)
  if not (ok and type(gain) == 'number' and gain > 0 and gain < math.huge) then return nil, false end
  return loudness.to_lufs(loudness.TARGET, gain), true
end

local function is_muted(r, tr)
  while tr do
    if r.GetMediaTrackInfo_Value(tr, 'B_MUTE') ~= 0 then return true end
    tr = r.GetParentTrack(tr)
  end
  return false
end

-- A reversed section can span exactly the old file. GetSectionInfo then looks
-- identical to Toggle take reverse, but only the latter follows a new file end.
-- Check the active take's mode only when the file length has changed.
local function whole_reverse(r, item, take)
  local ok, chunk = r.GetItemStateChunk(item, '', false)
  if not ok then return false end
  -- The first take has no TAKE line. Subsequent takes start with TAKE or TAKE SEL.
  local at = 1
  for i = 1, r.GetMediaItemTakeInfo_Value(take, 'IP_TAKENUMBER') do
    at = chunk:find('\nTAKE%s', at + 1)
    if not at then return false end
  end
  local header = chunk:match('<SOURCE SECTION%s+([^<]+)', at)
  return header and header:match('MODE 3%s')
end

-- SECTION sources report the WAV's path too. We reopen that file without the
-- section, so put the take's offset, direction and limits in file time first.
local function map_section(r, m, item, take)
  local section, start, length, reverse = r.PCM_Source_GetSectionInfo(m.source)
  if not section then return end
  -- The old length can persist after a rename. Offline, a whole reversal reports zero.
  if reverse and start == 0 and length ~= m.length and (length == 0 or whole_reverse(r, item, take)) then
    length = m.length
  end
  m.low, m.high = math.max(0, start), math.min(m.length, start + length)
  if reverse then
    m.offset, m.rate = start + length - m.offset, -m.rate
  else
    m.offset = start + m.offset
  end
end

-- The song's short-term loudness in 3 s windows (loudness.lua), {start, finish, lufs} in
-- time order, for the dynamic contour's overlay. It measures the audio on every unmuted
-- track outside ANALYSIS, which is where students keep the song (docs/WORKFLOW.md); spans
-- inside ANALYSIS are only marks. The windows run from the first audio item to the last.
-- Several tracks (stems) are measured apart and added as powers. Source media only: take
-- volume and fades, track faders and FX are ignored. Also returns {path = file_print} for
-- the files it read, for M.measured_changed.
function M.read_measured(r, proj)
  local out, prints, files = {}, {}, {}
  if type(r.CalculateNormalization) ~= 'function' then return out, prints end
  local analysis = {}
  local root_idx = M.root_index(r, proj)
  if root_idx then
    analysis[root_idx] = true
    for _, k in ipairs(M.descendants(r, proj, root_idx)) do analysis[k.index] = true end
  end
  local media, t0, t1 = {}, nil, nil
  for i = 0, r.CountTracks(proj) - 1 do
    local tr = r.GetTrack(proj, i)
    if not analysis[i] and get_str(r, tr, ROLE) ~= 'contour' and not is_muted(r, tr) then
      local on_track = {}
      for j = 0, r.CountTrackMediaItems(tr) - 1 do
        local item = r.GetTrackMediaItem(tr, j)
        local take = r.GetActiveTake(item)
        local source = take and not r.TakeIsMIDI(take) and r.GetMediaItemTake_Source(take)
        if source and r.GetMediaItemInfo_Value(item, 'B_MUTE') == 0 then
          local path = r.GetMediaSourceFileName(source)
          local length = r.GetMediaSourceLength(source)
          if path ~= '' then
            if not files[path] then
              local entry, fp = measured_file(r, path)
              files[path], prints[path] = { entry = entry, print = fp }, fp
            end
            local own = files[path].entry.length
            if own and own > 0 then length = own end
          end
          if length > 0 then
            local start = r.GetMediaItemInfo_Value(item, 'D_POSITION')
            local m = { start = start, finish = start + r.GetMediaItemInfo_Value(item, 'D_LENGTH'),
              offset = r.GetMediaItemTakeInfo_Value(take, 'D_STARTOFFS'), rate = r.GetMediaItemTakeInfo_Value(take, 'D_PLAYRATE'),
              length = length, source = source, key = path ~= '' and path or nil }
            if m.key then map_section(r, m, item, take) end
            on_track[#on_track + 1] = m
            t0, t1 = math.min(t0 or m.start, m.start), math.max(t1 or m.finish, m.finish)
          end
        end
      end
      for _, m in ipairs(loudness.merge(on_track)) do media[#media + 1] = m end
    end
  end
  if not t0 then return out, prints end

  -- After a file is replaced, a source REAPER already has open can go on reading the old
  -- audio, so new windows are asked of a source opened now.
  local function reading(m, from)
    local file = m.key and files[m.key]
    if not file then return (measure(r, m.source, from)) end
    local at = ('%.4f'):format(from)
    local v = file.entry.readings[at]
    if v ~= nil then return v or nil end
    if file.source == nil then file.source = fresh_source(r, m.key) or false end
    -- A section take cannot accept a window in file time.
    if not file.source and m.low then return nil end
    local ran
    v, ran = measure(r, file.source or m.source, from)
    if ran and file.print then file.entry.readings[at] = v or false end
    return v
  end

  for _, w in ipairs(loudness.windows(t0, t1)) do
    local readings = {}
    for _, m in ipairs(media) do
      local from = loudness.source_start(m, w)
      if from then readings[#readings + 1] = reading(m, from) end
    end
    local lufs = loudness.combine(readings)
    if lufs then out[#out + 1] = { start = w.start, finish = w.finish, lufs = lufs } end
  end
  for _, file in pairs(files) do
    if file.source then r.PCM_Source_Destroy(file.source) end
  end
  return out, prints
end

-- True when a file behind project.measured differs from what was read and has stopped
-- changing: this call and the one before saw the same new contents. Replacing a file
-- changes nothing in the project, so the panel asks now and then. seen: a table the caller
-- keeps between calls.
function M.measured_changed(project, seen)
  local changed = false
  for path, read in pairs(project.measured_files or {}) do
    local now = M.file_print(path)
    if now and now ~= read and now == seen[path] then changed = true end
    seen[path] = now
  end
  return changed
end

-- ---------------------------------------------------------------- whole project

-- Plain tables for layouts: {title, sections, sources, tiers, timebase, contour, rdl,
-- measured}. contour: from M.read_contour (nil without a DYNAMIC CONTOUR track); rdl:
-- M.get_rdl; measured: M.read_measured's LUFS-S readings, only while the overlay's option
-- is on (nil otherwise; see M.measured_on), with measured_files beside them.
-- Each section: {name, start, finish, color, number, start_measure, end_measure,
--   barlines = {{measure, time}, ...}} (barlines inside the section, in order).
-- Each source: {guid, name, color, tier, index, track, states}.
function M.read(r, proj)
  local project = {
    title = M.title(r, proj),
    sections = M.read_sections(r, proj),
    sources = {}, tiers = {},
    timebase = M.get_setting(r, proj, 'timebase', 'time'),
    contour = M.read_contour(r, proj),
    rdl = M.get_rdl(r, proj),
  }
  if M.measured_on(r, proj) then project.measured, project.measured_files = M.read_measured(r, proj) end
  local root_idx = M.root_index(r, proj)
  if not root_idx then return project end
  local folder_names = {}
  for _, k in ipairs(M.descendants(r, proj, root_idx)) do
    local name = get_str(r, k.track, 'P_NAME')
    if k.depth == 1 or get_str(r, k.track, ROLE) == 'tier' then
      folder_names[k.level] = name
      if k.level == 1 then project.tiers[#project.tiers + 1] = name end
    elseif get_str(r, k.track, ROLE) == 'contour' then
      -- The DYNAMIC CONTOUR track dragged into ANALYSIS is still not a source.
    else
      local source = {
        guid = r.GetTrackGUID(k.track), name = name, track = k.track, index = k.index,
        color = M.native_to_hex(r, r.GetMediaTrackInfo_Value(k.track, 'I_CUSTOMCOLOR')),
        tier = k.level > 1 and folder_names[k.level - 1] or nil,
        states = read_states(r, k.track),
      }
      for field, key in pairs(SOURCE_CHOICES) do
        source[field] = get_str(r, k.track, key) == 'hide'
      end
      project.sources[#project.sources + 1] = source
    end
  end
  return project
end

return M
