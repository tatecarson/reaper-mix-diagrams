-- Writes diagram docs to files in a "Diagrams" folder next to the project file, so the
-- figures travel with the .rpp students hand in. Each doc is written in every format in
-- M.FORMATS: SVG to insert into Word, .drawio to adjust in draw.io. write_report then
-- puts every SVG in the folder on one page with PNG downloads (report.lua).
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local svg = dofile(here .. 'svg.lua')
local drawio = dofile(here .. 'drawio.lua')
local report = dofile(here .. 'report.lua')

local M = {}

M.FOLDER = 'Diagrams'
M.FORMATS = { { ext = 'svg', render = svg.render }, { ext = 'drawio', render = drawio.render } }
M.MAX_NAME = 60

local RESERVED = { CON = true, PRN = true, AUX = true, NUL = true }
for i = 1, 9 do RESERVED['COM' .. i] = true; RESERVED['LPT' .. i] = true end

-- A file name that is safe on Windows and macOS: no <>:"/\|?* or control characters,
-- no leading or trailing dots or spaces, not a reserved device name, at most MAX_NAME
-- characters (cut on a UTF-8 character boundary).
function M.safe_name(s)
  s = tostring(s or ''):gsub('[%c<>:"/\\|%?%*]', ' ')
  s = s:gsub('%s+', ' '):gsub('^[%s%.]+', ''):gsub('[%s%.]+$', '')
  local chars = {}
  for ch in s:gmatch(utf8.charpattern) do
    if #chars == M.MAX_NAME then break end
    chars[#chars + 1] = ch
  end
  s = table.concat(chars):gsub('[%s%.]+$', '')
  if s == '' then s = 'untitled' end
  if RESERVED[(s:match('^[^%.]+') or s):upper()] then s = s .. '_' end
  return s
end

function M.is_windows(r) return (r.GetOS() or ''):match('^Win') ~= nil end
function M.sep(r) return M.is_windows(r) and '\\' or '/' end

-- The folder holding the project file, or nil if the project has never been saved.
function M.project_dir(r, proj)
  local i = 0
  while true do
    local p, path = r.EnumProjects(i)
    if not p then return nil end
    if p == proj then
      if not path or path == '' then return nil end
      return path:match('^(.*)[/\\]')
    end
    i = i + 1
  end
end

-- While set, every export writes here instead of next to the project. actions.export_all
-- sets it for the instructor's batch export, which opens a copy of each project but saves
-- the figures next to the student's own file.
M.out_dir = nil

-- Returns the Diagrams folder (created if needed), or nil and a message for the student.
function M.diagram_dir(r, proj)
  if M.out_dir then
    r.RecursiveCreateDirectory(M.out_dir, 0)
    return M.out_dir
  end
  local base = M.project_dir(r, proj)
  if not base then
    return nil, 'Save the project first. Diagrams are saved next to it, in a Diagrams folder.'
  end
  local dir = base .. M.sep(r) .. M.FOLDER
  r.RecursiveCreateDirectory(dir, 0)
  return dir
end

-- Every file this tool writes ends in a signature: an XML comment holding a checksum of
-- the file's name and everything before the comment. A file is still the tool's own only
-- if the checksum matches, so a renamed copy, an edited figure and anything another app
-- has saved all read as the student's. So do figures from before files were signed: there
-- is no telling whether a student changed one.
local SIGNATURE = '<!-- MUS 109 Mix Diagrams %016x -->\n'
local SIGNATURE_LENGTH = #SIGNATURE:format(0)

-- FNV-1a, 64-bit (Lua integers wrap around).
local function checksum(s)
  local h = 0xcbf29ce484222325
  for i = 1, #s do h = (h ~ s:byte(i)) * 0x100000001b3 end
  return h
end

-- text with its signature added. name is the file name, with extension.
function M.sign(name, text) return text .. SIGNATURE:format(checksum(name .. '\n' .. text)) end

-- Whether a file called name, holding text, is exactly as this tool wrote it.
function M.is_own(name, text)
  local body = text:sub(1, -SIGNATURE_LENGTH - 1)
  return #text > SIGNATURE_LENGTH and M.sign(name, body) == text
end

-- Delete the numbered per-section figures ('<prefix> NN <section>') this tool wrote
-- earlier for one diagram kind, so a renamed or deleted section leaves no stale figure.
-- Files that aren't the tool's own (see is_own) stay, whatever they are called.
function M.clear_numbered(r, dir, prefix)
  local doomed, i = {}, 0
  -- EnumerateFiles caches each folder's listing; index -1 forces a fresh read, or files
  -- written since the last call (by the previous export) would be missed.
  r.EnumerateFiles(dir, -1)
  while true do
    local name = r.EnumerateFiles(dir, i)
    if not name then break end
    if name:sub(1, #prefix) == prefix and name:sub(#prefix + 1):match('^ %d%d+ ') then
      for _, f in ipairs(M.FORMATS) do
        if name:sub(-(#f.ext + 1)) == '.' .. f.ext then doomed[#doomed + 1] = name end
      end
    end
    i = i + 1
  end
  for _, name in ipairs(doomed) do
    local path = dir .. M.sep(r) .. name
    local file = io.open(path, 'rb')
    local text = file and file:read('a')
    if file then file:close() end
    if text and M.is_own(name, text) then os.remove(path) end
  end
end

-- REAPER Lua has neither exclusive io.open nor link. Claim the folder by renaming
-- a private candidate to one fixed name. Windows rename refuses an existing file.
-- POSIX rename replaces files, but cannot replace a nonempty directory, so there
-- we publish a directory containing a marker. Move it back intact before cleanup:
-- even a momentarily empty lock directory could be replaced by the next exporter.
-- Never steal a lock on a timer. The owner might just be paused mid-preserve.
function M.with_lock(r, dir, fn)
  local lock = dir .. M.sep(r) .. '.mus109-export-lock'
  local candidate = lock .. '-' .. r.genGuid()
  local windows = M.is_windows(r)
  local marker = windows and candidate or candidate .. '/busy'
  if not windows then r.RecursiveCreateDirectory(candidate, 0) end
  local file, err = io.open(marker, 'wb')
  if not file then
    if not windows then os.remove(candidate) end
    return false, 'Could not prepare the export lock: ' .. tostring(err)
  end
  file:close()
  local function cleanup()
    os.remove(marker)
    if not windows then os.remove(candidate) end
  end
  local acquired, reason = os.rename(candidate, lock)
  if not acquired then
    cleanup()
    return false, 'Could not lock the Diagrams folder. Try again after other exports finish. '
      .. 'If REAPER crashed, remove .mus109-export-lock only when no export is running. ' .. tostring(reason)
  end

  local ran, ok, msg, info = pcall(fn)
  local released, why = os.rename(lock, candidate)
  if released then cleanup() end
  if not ran then error(ok, 0) end
  if not released then
    return false, tostring(msg) .. ' Could not release the export lock: ' .. tostring(why)
  end
  return ok, msg, info
end

-- Only ENOENT means we can proceed without reading the previous contents.
local ENOENT, EEXIST = 2, 17

local function preserve(folder, base, ext, kept)
  local name = base .. '.' .. ext
  local path = folder .. name
  local file, err, code = io.open(path, 'rb')
  if not file then
    if code == ENOENT then return true end
    return nil, err
  end
  local text, read_err = file:read('a')
  file:close()
  if not text then return nil, read_err end
  if M.is_own(name, text) then return true end

  for i = 1, math.huge do
    local suffix = i == 1 and ' (edited)' or (' (edited %d)'):format(i)
    local copy = base .. suffix .. '.' .. ext
    local target = folder .. copy
    -- On Unix rename can replace an existing destination. A rename to itself
    -- checks the directory entry even for dangling links and unreadable files.
    local exists, probe_err, probe_code = os.rename(target, target)
    -- Windows can return EEXIST even for a rename to the same name.
    if not exists and probe_code ~= EEXIST then
      if probe_code ~= ENOENT then return nil, probe_err end
      local moved, move_err = os.rename(path, target)
      if not moved then return nil, move_err end
      kept[#kept + 1] = copy
      return true
    end
  end
end

-- Write one doc in every format, signed. Append preserved names to kept as we
-- go so the panel can report them even if a later write fails.
function M.write_doc(r, dir, base, doc, kept)
  local written, folder = {}, dir .. M.sep(r)
  kept = kept or {}
  for _, f in ipairs(M.FORMATS) do
    local name = base .. '.' .. f.ext
    local path = folder .. name
    local ok, text = pcall(f.render, doc)
    if not ok then return nil, tostring(text) end
    local safe, reason = preserve(folder, base, f.ext, kept)
    if not safe then return nil, 'Could not keep ' .. name .. ': ' .. tostring(reason) end
    local file, err = io.open(path, 'wb')
    if not file then return nil, err end
    local saved, write_err = file:write(M.sign(name, text))
    local closed, close_err = file:close()
    if not saved or not closed then return nil, write_err or close_err end
    written[#written + 1] = path
  end
  return written
end

-- Every SVG file in the folder as {name (no extension), svg}, including ones from earlier
-- exports and any the student added. Hidden files (macOS leaves '._' ones on USB drives)
-- are skipped.
function M.read_figures(r, dir)
  local names, i = {}, 0
  r.EnumerateFiles(dir, -1) -- as in clear_numbered: the listing is cached until this
  while true do
    local name = r.EnumerateFiles(dir, i)
    if not name then break end
    if name:lower():sub(-4) == '.svg' and name:sub(1, 1) ~= '.' then names[#names + 1] = name end
    i = i + 1
  end
  local figures = {}
  for _, name in ipairs(names) do
    local file = io.open(dir .. M.sep(r) .. name, 'rb')
    local text = file and file:read('a')
    if file then file:close() end
    if text then figures[#figures + 1] = { name = name:sub(1, -5), svg = text } end
  end
  return figures
end

-- (Re)write the folder's index.html. title is the song title or ''. Returns the page's
-- path and how many figures it shows, or nil and an error.
function M.write_report(r, dir, title)
  local figures = M.read_figures(r, dir)
  local ok, text = pcall(report.render, figures, { title = title })
  if not ok then return nil, tostring(text) end
  local path = dir .. M.sep(r) .. report.FILE
  local file, err = io.open(path, 'wb')
  if not file then return nil, err end
  file:write(text)
  file:close()
  return path, #figures
end

-- Open a folder in Finder or File Explorer, or a file in its usual app, without waiting.
function M.open_path(r, path)
  if M.is_windows(r) then
    r.ExecProcess('explorer "' .. path:gsub('/', '\\') .. '"', -1)
  else
    r.ExecProcess('/usr/bin/open "' .. path .. '"', -1)
  end
end

return M
