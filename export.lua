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

-- Whether anything is at path. A rename to itself checks the directory entry for files
-- and folders alike; Windows may refuse it with EEXIST (see preserve). Anything but
-- ENOENT, or ENOTDIR (a path through a file), counts as there, so an unreadable lock is
-- never taken for a missing one.
local function exists(path)
  local ok, _, code = os.rename(path, path)
  return ok ~= nil or (code ~= 2 and code ~= 20)
end

-- Longer than any path REAPER on Windows fails to create (see make_dir).
local LONG_PATH = 270

-- Create the folder at dir and any folders above it. Returns whether it is there.
-- REAPER on Windows (7.86) creates no folder whose full path is 248 to 255 characters,
-- though shorter and longer ones work, and so do the files in it. So make one with a longer
-- name beside it and rename that into place.
function M.make_dir(r, dir)
  r.RecursiveCreateDirectory(dir, 0)
  if exists(dir) then return true end
  if not M.is_windows(r) then return false end
  local parent = dir:match('^(.*)[/\\][^/\\]+$')
  if not parent or not M.make_dir(r, parent) then return false end
  local temp = parent .. '\\mus109-new-folder-' .. r.genGuid()
  temp = temp .. ('_'):rep(LONG_PATH - (utf8.len(temp) or #temp))
  r.RecursiveCreateDirectory(temp, 0)
  os.rename(temp, dir)
  return exists(dir)
end

-- While set, every export writes here instead of next to the project. actions.export_all
-- sets it for the instructor's batch export, which opens a copy of each project but saves
-- the figures next to the student's own file.
M.out_dir = nil

-- Returns the Diagrams folder (created if needed), or nil and a message for the student.
function M.diagram_dir(r, proj)
  local dir = M.out_dir
  if not dir then
    local base = M.project_dir(r, proj)
    if not base then
      return nil, 'Save the project first. Diagrams are saved next to it, in a Diagrams folder.'
    end
    dir = base .. M.sep(r) .. M.FOLDER
  end
  if not M.make_dir(r, dir) then
    return nil, 'Could not make the folder ' .. dir .. '. Check that you can save files there, '
      .. 'or move the project to a folder with a shorter path.'
  end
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
--
-- A crash leaves the lock behind, so the marker records who took it: a token for this
-- lock, this REAPER session's id and the time. While fn runs, the token is also kept in
-- non-persistent ext state (shared by every script in this REAPER, gone when it quits).
-- Exports run synchronously on REAPER's main thread, so when another export finds a lock
-- from its own session whose token isn't the running one, nothing can still hold it: it
-- is certainly stale. A lock from another session may belong to a second REAPER that is
-- exporting now, so only the student can say it is safe to clear (clear_lock).
M.LOCK_NAME = '.mus109-export-lock'
local EXT = 'MUS109_MIX_EXPORT'

-- This REAPER session's id, made on first use and never saved.
function M.session(r)
  local id = r.GetExtState(EXT, 'session')
  if id == '' then
    id = r.genGuid()
    r.SetExtState(EXT, 'session', id, false)
  end
  return id
end

local function lock_path(r, dir) return dir .. M.sep(r) .. M.LOCK_NAME end
-- The file holding the owner's details inside a lock (or a candidate) at path.
local function marker_of(r, path) return M.is_windows(r) and path or path .. '/busy' end

local function read_marker(r, path)
  local file = io.open(marker_of(r, path), 'rb')
  local text = file and file:read('a')
  if file then file:close() end
  local fields = {}
  for key, value in (text or ''):gmatch('(%w+)=([^\n]*)') do fields[key] = value end
  return fields
end

-- The lock on dir, or nil if there is none: {token, session, time (os.time, or nil for a
-- lock from a version that didn't record it), when (readable time or nil), mine (taken in
-- this REAPER session), running (its export is running in this REAPER now), stale (mine
-- and not running, so certainly left behind)}.
function M.lock_info(r, dir)
  local lock = lock_path(r, dir)
  if not exists(lock) then return nil end
  local f = read_marker(r, lock)
  local info = { path = lock, token = f.token, session = f.session, time = tonumber(f.time) }
  info.when = info.time and os.date('%Y-%m-%d %H:%M', info.time) or nil
  info.mine = f.session ~= nil and f.session == M.session(r)
  info.running = f.token ~= nil and r.GetExtState(EXT, 'running') == f.token
  info.stale = info.mine and not info.running
  return info
end

-- What to tell a student whose export found the lock taken.
function M.lock_message(info)
  local made = info.when and (' (made ' .. info.when .. ')') or ''
  if info.running then
    return 'Could not lock the Diagrams folder: an export in this REAPER is running right now. Try again when it finishes.'
  elseif info.stale then
    return 'Could not lock the Diagrams folder: an earlier export in this REAPER stopped before it finished and left its lock'
      .. made .. '. No export is running now, so it is safe to clear: click "Clear the export lock".'
  end
  return 'Could not lock the Diagrams folder: another export holds its lock' .. made .. '. '
    .. 'Another export may still be running, or REAPER may have quit during an export. '
    .. 'Try again when other exports finish. If none is running, click "Clear the export lock".'
end

-- Claim dir's lock. owner: optional {session, time}, for tests that fake a lock from an
-- earlier session. Returns a handle for release, or nil and a message, and the lock's
-- info when another export holds it.
function M.claim(r, dir, owner)
  owner = owner or {}
  local lock = lock_path(r, dir)
  local token = r.genGuid()
  local candidate = lock .. '-' .. token
  local windows = M.is_windows(r)
  local marker = marker_of(r, candidate)
  if not windows then r.RecursiveCreateDirectory(candidate, 0) end
  local file, err = io.open(marker, 'wb')
  if not file then
    if not windows then os.remove(candidate) end
    return nil, 'Could not prepare the export lock: ' .. tostring(err)
  end
  file:write(('MUS 109 export lock\ntoken=%s\nsession=%s\ntime=%d\n'):format(token,
    owner.session or M.session(r), owner.time or os.time()))
  file:close()
  local handle = { lock = lock, candidate = candidate, marker = marker, windows = windows, token = token }
  local acquired, reason = os.rename(candidate, lock)
  if not acquired then
    M.discard(handle)
    local info = M.lock_info(r, dir)
    if not info then return nil, 'Could not lock the Diagrams folder: ' .. tostring(reason) end
    return nil, M.lock_message(info), info
  end
  return handle
end

-- Remove a candidate that is no longer (or never was) the lock.
function M.discard(handle)
  os.remove(handle.marker)
  if not handle.windows then os.remove(handle.candidate) end
end

-- Give the lock back: true, or nil and a message.
function M.release(handle)
  local released, why = os.rename(handle.lock, handle.candidate)
  if not released then return nil, 'Could not release the export lock: ' .. tostring(why) end
  M.discard(handle)
  return true
end

-- Run fn() holding dir's lock. Returns what fn returns, or false, a message and
-- {dir, lock = lock_info} when another export holds the lock.
function M.with_lock(r, dir, fn)
  local handle, err, held = M.claim(r, dir)
  if not handle then return false, err, held and { dir = dir, lock = held } or nil end
  r.SetExtState(EXT, 'running', handle.token, false)
  local ran, ok, msg, info = pcall(fn)
  if r.GetExtState(EXT, 'running') == handle.token then r.DeleteExtState(EXT, 'running', false) end
  local released, why = M.release(handle)
  if not ran then error(ok, 0) end
  if not released then return false, tostring(msg) .. ' ' .. why end
  return ok, msg, info
end

-- Remove dir's lock after the student confirmed, and nothing else in the folder. token is
-- the lock_info token the confirmation described, so a lock that changed since then (one
-- export finished and another started) is left alone. A lock whose export is running in
-- this REAPER is never removed. Returns ok, message.
function M.clear_lock(r, dir, token)
  local info = M.lock_info(r, dir)
  if not info then return true, 'The export lock is already gone. Export again.' end
  if info.running then
    return false, 'An export in this REAPER is running right now, so its lock stays. Try again when it finishes.'
  end
  if (info.token or '') ~= (token or '') then
    return false, 'The export lock changed after you asked to clear it, so another export may be running. Try exporting again.'
  end
  -- Move it aside first, so a lock another export claims meanwhile is never deleted.
  local aside = info.path .. '-cleared-' .. r.genGuid()
  local moved, err = os.rename(info.path, aside)
  if not moved then return false, 'Could not clear the export lock: ' .. tostring(err) end
  if (read_marker(r, aside).token or '') ~= (token or '') then
    os.rename(aside, info.path)
    return false, 'The export lock changed after you asked to clear it, so another export may be running. Try exporting again.'
  end
  local handle = { candidate = aside, marker = marker_of(r, aside), windows = M.is_windows(r) }
  M.discard(handle)
  return true, 'Cleared the export lock. Export again.'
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

-- The longest path File Explorer, and most Windows programs, open: MAX_PATH less its
-- closing byte. Handed a longer one, Explorer opens Documents instead.
M.WINDOWS_PATH = 259

-- A path's length as Windows counts it, in UTF-16 units: a character outside the Basic
-- Multilingual Plane (four bytes in UTF-8) counts twice.
function M.path_length(path)
  local _, pairs_of_units = path:gsub('[\240-\244]', '')
  return (utf8.len(path) or #path) + pairs_of_units
end

function M.too_long_to_open(r, path)
  return M.is_windows(r) and M.path_length(path) > M.WINDOWS_PATH
end

-- Open a folder in Finder or File Explorer, or a file in its usual app, without waiting.
-- Returns true. A path too long for Windows isn't opened: returns false and what to tell
-- the student, naming path as what ('the report').
function M.open_path(r, path, what)
  if M.too_long_to_open(r, path) then
    return false, ('Windows can\'t open %s: its path is %d characters long, and Windows opens %d at most. '
      .. 'Close REAPER, move the project folder higher up (into Documents, for example) or give the folders '
      .. 'it is in shorter names, then open the project from its new place.')
      :format(what, M.path_length(path), M.WINDOWS_PATH)
  end
  if M.is_windows(r) then
    r.ExecProcess('explorer "' .. path:gsub('/', '\\') .. '"', -1)
  else
    r.ExecProcess('/usr/bin/open "' .. path .. '"', -1)
  end
  return true
end

return M
