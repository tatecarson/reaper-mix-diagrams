-- Builds demo/Fire demo.rpp: an analysis of Waxahatchee's "Fire" laid out the way a
-- student would, for trying the panel and its exports. No audio is included; the
-- "Song" track is where the recording would go. Values approximate the course's own
-- Fire figures and are for demonstration, not a model answer.
--
-- Run it from REAPER (Actions > Load ReaScript) or on the command line. It rebuilds the
-- file from scratch each time. With MIX_DEMO_QUIT=1 in the environment, REAPER quits after.

-- REAPER runs a command-line script before startup finishes and then swaps the current
-- tab, so wait a few frames first (same as the test runner).
if not MIX_DEMO_READY then
  local path, ticks = debug.getinfo(1, 'S').source:sub(2), 0
  local function wait()
    ticks = ticks + 1
    if ticks < 10 then return reaper.defer(wait) end
    MIX_DEMO_READY = true
    local ok, err = pcall(dofile, path)
    MIX_DEMO_READY = nil
    if not ok then reaper.ShowConsoleMsg('Demo build failed: ' .. tostring(err) .. '\n') end
  end
  reaper.defer(wait)
  return
end

local r = reaper
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. '../model.lua')
local sep = (r.GetOS() or ''):match('^Win') and '\\' or '/'
local file = here .. 'Fire demo.rpp'

-- Start from an empty project file and open it in a new tab, so the result is saved in
-- place and closing it never prompts.
local f = assert(io.open(file, 'w'))
f:write('<REAPER_PROJECT 0.1 "7.0" 0\n>\n')
f:close()
r.Main_OnCommand(40859, 0) -- New project tab
r.Main_openProject('noprompt:' .. file)
local proj = r.EnumProjects(-1)

r.PreventUIRefresh(1)
r.SetCurrentBPM(proj, 120, false) -- 4/4 at 120: a measure every 2 seconds
model.set_setting(r, proj, 'title', 'Fire (Waxahatchee)')

-- Where the student's recording goes, outside the ANALYSIS folder.
r.InsertTrackAtIndex(0, true)
r.GetSetMediaTrackInfo_String(r.GetTrack(proj, 0), 'P_NAME', 'Song: drag the WAV or FLAC here', true)

for i, s in ipairs({
  { 'Intro', 0, 20 }, { 'Verse 1', 20, 62 }, { 'Verse 2', 62, 91 },
  { 'Verse 3', 91, 112 }, { 'Verse 4', 112, 140 }, { 'Outro', 140, 170 },
}) do
  model.add_section(r, proj, s[1], s[2], s[3], i % 2 == 0 and '#6c8ebf' or nil)
end

-- name, tier, color, spans: {start, finish, values}
local SOURCES = {
  { 'Vocals', nil, '#b85450', {
    { 62, 75, { pan_l = -4, pan_r = 4, distance = 1, freq_lo = 250, freq_hi = 5000, density = 3, dynamic = 'mf' } },
    { 75, 140, { pan_l = -4, pan_r = 4, distance = 1, freq_lo = 250, freq_hi = 8000, density = 3, dynamic = 'f' } },
    -- Pulls back for the outro (only the dynamic changes, so other figures don't split).
    { 140, 165, { pan_l = -4, pan_r = 4, distance = 1, freq_lo = 250, freq_hi = 8000, density = 3, dynamic = 'mf' } },
  } },
  { 'Vocals DT', nil, '#b85450', {
    { 91, 165, { pan_l = -8, pan_r = 8, distance = 1, freq_lo = 250, freq_hi = 5000, dynamic = 'mf' } },
  } },
  { 'Vocals BG', nil, '#b85450', {
    { 140, 165, { pan_l = -14, pan_r = 14, distance = 2, freq_lo = 300, freq_hi = 4000, dynamic = 'mp' } },
  } },
  { 'Keys', nil, '#d6b656', {
    { 0, 62, { pan_l = -20, pan_r = 20, distance = 3, freq_lo = 300, freq_hi = 1200, dynamic = 'mp' } },
    { 62, 170, { pan_l = -20, pan_r = 20, distance = 3, freq_lo = 300, freq_hi = 1200, dynamic = 'mf' } },
  } },
  { 'String Synth', nil, '#d6b656', {
    { 4, 112, { pan_l = -30, pan_r = 30, distance = 5, freq_lo = 1300, freq_hi = 12000, density = 2, dynamic = 'p' } },
    { 112, 170, { pan_l = -30, pan_r = 30, distance = 5, freq_lo = 1300, freq_hi = 12000, density = 2, dynamic = 'mp' } },
  } },
  -- Plays, but no range yet: shows the "No frequency range set" note.
  { 'Low Synth', nil, '#d6b656', {
    { 8, 170, { pan_l = -24, pan_r = 24, distance = 5, dynamic = 'pp' } },
  } },
  { 'Guitar 1', nil, '#6c8ebf', {
    { 26, 112, { pan_l = -30, pan_r = -26, distance = 3, freq_lo = 250, freq_hi = 2500, dynamic = 'mf' } },
    { 112, 140, { pan_l = -30, pan_r = -26, distance = 3, freq_lo = 250, freq_hi = 2500, dynamic = 'f' } },
    { 140, 170, { pan_l = -30, pan_r = -26, distance = 3, freq_lo = 250, freq_hi = 2500, dynamic = 'mp' } },
  } },
  { 'Guitar 2', nil, '#6c8ebf', {
    { 26, 112, { pan_l = 26, pan_r = 30, distance = 3, freq_lo = 250, freq_hi = 2500, dynamic = 'mf' } },
    { 112, 140, { pan_l = 26, pan_r = 30, distance = 3, freq_lo = 250, freq_hi = 2500, dynamic = 'f' } },
    { 140, 170, { pan_l = 26, pan_r = 30, distance = 3, freq_lo = 250, freq_hi = 2500, dynamic = 'mp' } },
  } },
  { 'Bass', nil, '#9673a6', {
    { 62, 140, { pan_l = -3, pan_r = 3, distance = 4, freq_lo = 40, freq_hi = 200, density = 3, dynamic = 'mp' } },
  } },
  { 'Kick', 'Drums', '#d79b00', {
    { 20, 160, { pan_l = -2, pan_r = 2, distance = 2, freq_lo = 40, freq_hi = 120, density = 4, dynamic = 'f' } },
  } },
  { 'Snare', 'Drums', '#d79b00', {
    { 30, 160, { pan_l = 3, pan_r = 8, distance = 2, freq_lo = 150, freq_hi = 1000, dynamic = 'mf' } },
  } },
  { 'Hi-hat', 'Drums', '#d79b00', {
    { 30, 112, { pan_l = -10, pan_r = -5, distance = 3, freq_lo = 5000, freq_hi = 16000, dynamic = 'mp' } },
    { 118, 160, { pan_l = -10, pan_r = -5, distance = 3, freq_lo = 5000, freq_hi = 16000, dynamic = 'mp' } },
  } },
  { 'Toms', 'Drums', '#d79b00', {
    { 112, 140, { pan_l = -30, pan_r = 30, distance = 3, freq_lo = 80, freq_hi = 400, dynamic = 'mf' } },
  } },
}

local first_vocal
for _, s in ipairs(SOURCES) do
  local tr = model.add_source(r, proj, s[1], { tier = s[2], color = s[3] })
  for _, span in ipairs(s[4]) do
    local item = model.add_state(r, tr, span[1], span[2], span[3])
    first_vocal = first_vocal or item
  end
end

-- Select the first vocal span so the Space, Frequency and Loudness tabs open on it.
r.SelectAllMediaItems(proj, false)
r.SetMediaItemSelected(first_vocal, true)
r.SetEditCurPos2(proj, 62, true, false)
r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()

r.Main_SaveProject(proj, false)
r.ShowConsoleMsg(('Built %s%s\n'):format(file, r.IsProjectDirty(proj) == 0 and '' or ' (still unsaved!)'))

if os.getenv('MIX_DEMO_QUIT') == '1' and r.IsProjectDirty(proj) == 0 then
  r.Main_OnCommand(40004, 0) -- File: Quit REAPER
end
