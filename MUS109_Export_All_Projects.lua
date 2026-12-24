-- MUS 109: Export All Projects (for the instructor). Load this file through
-- Actions > New action > Load ReaScript. It asks for a folder of student submissions,
-- regenerates every diagram for each .rpp under it into a Diagrams folder next to that
-- file, and writes "MUS109 export summary.txt" in the chosen folder. Students' .rpp
-- files are only read. Needs REAPER 7; ReaImGui is not needed.
local TITLE = 'MUS 109: Export All Projects'
-- Tests set MIX_DIAGRAMS_BATCH = {r = fake reaper table, done = function(report) end}.
local hook = MIX_DIAGRAMS_BATCH
local r = hook and hook.r or reaper
local dir = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local batch = dofile(dir .. 'batch_export.lua')

local OK, CANCEL, YES = 1, 2, 6

local function parent_of(path) return path:match('^(.*[^/\\:])[/\\]+[^/\\]+$') end

-- macOS shows no title on either chooser, so say what to pick before one opens. Returns
-- false if the instructor cancels.
local function told(what) return r.MB(what, TITLE, 1) == OK end

-- The folder of submissions, or nil if cancelled. JS_ReaScriptAPI (from ReaPack) has a
-- folder chooser; without it, pick any project and walk up to the right folder.
local function pick_folder()
  if r.JS_Dialog_BrowseForFolder then
    if not told('Next, choose the folder that holds the students\' submissions, unzipped.\n\n' ..
      'Every REAPER project in it, and in the folders inside it, will be exported.') then return nil end
    local ok, folder = r.JS_Dialog_BrowseForFolder(TITLE .. ': choose the folder of submissions', '')
    if ok == 1 and folder ~= '' then return folder end
    if ok == 0 then return nil end
  end
  if not told('Next, pick any REAPER project (.rpp) inside the folder of students\' submissions.\n\n' ..
    'You can then move up from its folder to the one that holds all the submissions.') then return nil end
  local ok, file = r.GetUserFileNameForRead('', TITLE .. ': pick any .rpp in the folder of submissions', '.rpp')
  local folder = ok and file:match('^(.*)[/\\]')
  while folder do
    local answer = r.MB(('Export every project in this folder and the folders inside it?\n\n%s\n\n' ..
      'Yes: use this folder.\nNo: go up one folder.'):format(folder), TITLE, 3)
    if answer == YES then return folder end
    if answer == CANCEL then return nil end
    folder = parent_of(folder) -- nil at the top of the disk, which cancels
  end
end

local function finish(report)
  if hook and hook.done then hook.done(report) end
end

local folder = pick_folder()
if not folder then return finish(nil) end

local found = batch.find_projects(r, folder)
if #found.projects == 0 then
  r.MB(('No REAPER projects (.rpp) found in\n\n%s%s'):format(folder,
    #found.zips > 0 and '\n\nThere are zip files there. Unzip them first.' or ''), TITLE, 0)
  return finish(nil)
end

local n = #found.projects
if r.MB(('Found %d project%s in\n\n%s\n\nExport all diagrams for %s? Each project opens briefly in its own tab. ' ..
  "Your open projects and the students' .rpp files are not changed."):format(n, n == 1 and '' or 's', folder,
  n == 1 and 'it' or 'them'), TITLE, 1) ~= OK then
  return finish(nil)
end

local report = batch.run(r, folder, found)

local good, figures = 0, 0
for _, p in ipairs(report.projects) do
  if p.ok then good = good + 1 end
  figures = figures + p.figures
end
local msg = ('Exported %d of %d project%s (%d figure%s).'):format(good, n, n == 1 and '' or 's',
  figures, figures == 1 and '' or 's')
if report.stopped then msg = msg .. '\n\nStopped early: ' .. report.stopped end
if report.summary_error then
  msg = msg .. '\n\nCould not write the summary file: ' .. report.summary_error
  r.ShowConsoleMsg(batch.report_text(report))
else
  msg = msg .. '\n\nDetails are in\n' .. report.summary
end
r.MB(msg, TITLE, 0)
return finish(report)
