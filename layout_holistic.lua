-- Holistic environment (sound stage), in the style of Figure 2 of the course's Waxahatchee
-- "Fire" analysis: for one section, each sounding source as a labeled box on a trapezoid
-- stage seen from a listener standing below it. A box spans the source's stereo image
-- (pan_l..pan_r) and sits in the row for its distance (1, closest, at the bottom; 5,
-- farthest, at the top). Pure: takes the table from model.read and returns a shapes.lua doc.
--
-- Matches Tate's draw.io drawing: the stage is four plain lines, wider at the back; a
-- dotted center line runs from the listener (a dot) to the back wall; boxes are 30 px tall,
-- square-cornered, in the draw.io pastels, with the name centered inside. Added for
-- reading the figure: the floor is banded by distance (labeled as on the Space tab), and
-- a degree scale under the front edge marks the stage edges (45) and speakers (30), with
-- faint guides carrying the speaker lines back through the stage.
--
-- The stage edges are +/-45 degrees (attrs.lua's widest phantom image), and the stage
-- widens toward the back, so x is scaled by the stage's width at each box's depth: a
-- source panned hard left touches the left edge in every row.
--
-- A long name stays close to its box: one that neither fits inside nor within max_label_w
-- is set on two lines, and one too long for that is cut, with a number keyed to the full
-- name under the stage.
--
-- Sources at the same distance whose boxes (or names) would overlap are stacked in lanes
-- inside that distance's row, as Tate stacked High hat and Open High hat. Nothing overlaps,
-- so every source is told apart by its own label and position, never by color alone, and
-- the fill patterns layout_freq_time needs for see-through boxes aren't needed here.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local shapes = dofile(here .. 'shapes.lua')
local palette = dofile(here .. 'palette.lua')
local timeline = dofile(here .. 'timeline.lua')
local geom = dofile(here .. 'editor_geom.lua')
local figure = dofile(here .. 'figure.lua')
local snapshot = dofile(here .. 'layout_freq_snapshot.lua')

local M = {}
M.HIDDEN = 'hide_holistic'

M.DEFAULTS = {
  stage_w = 640,      -- width of the back wall (distance 5); the front edge is narrower
  front_ratio = 0.82, -- front edge width / back wall width (Tate's figure: 560 / 680)
  margin = 24,
  box_h = 30,
  lane_gap = 8,       -- between stacked boxes in one distance row
  row_pad = 10,       -- above and below the boxes in a row
  label_size = 12,
  two_line_size = 11, -- both lines of a two-line name fit the box height
  max_label_w = 150,  -- px; the widest a name gets unless its box is wider
  min_box_w = 8,      -- px; narrower images still get a visible box
  label_gap = 6,      -- px kept clear between neighbors in a lane (boxes or names beside them)
  name_gap = 5,       -- px between a box and a name set beside it
}

local ROWS = 5 -- distance 1..5

-- What a state says about where a source sits: stereo set (either edge), distance set.
local function placed(st)
  local u = st.unset or {}
  return not (u.pan_l and u.pan_r), not u.distance
end

-- figure.wrap, but a word wider than the line is broken between characters.
local function wrap(text, width, size)
  local out = {}
  for _, line in ipairs(figure.wrap(text, width, size)) do
    while shapes.text_width(line, size) > width do
      local head, rest = '', line
      for ch in line:gmatch(utf8.charpattern) do
        if head ~= '' and shapes.text_width(head .. ch, size) > width then break end
        head, rest = head .. ch, rest:sub(#ch + 1)
      end
      if rest == '' then break end
      out[#out + 1], line = head, rest
    end
    out[#out + 1] = line
  end
  return out
end

-- The label for a box box_w px wide: the text (one or two lines), its size, and whether
-- any of the name was cut, in which case the label ends in an ellipsis and mark.
local function name_label(name, box_w, o, mark)
  local room = math.max(o.max_label_w, box_w - 8)
  if shapes.text_width(name, o.label_size) <= room then return name, o.label_size, false end
  local size = o.two_line_size
  local lines = wrap(name, room, size)
  if #lines <= 2 then return table.concat(lines, '\n'), size, false end
  local rest = name:gsub('%s+', ' '):gsub('^ ', ''):sub(#lines[1] + 1):gsub('^ ', '')
  local head = ''
  for ch in rest:gmatch(utf8.charpattern) do
    if shapes.text_width(head .. ch .. '…' .. mark, size) > room then break end
    head = head .. ch
  end
  return lines[1] .. '\n' .. head:gsub(' $', '') .. '…' .. mark, size, true
end

-- Where an entry's box and name go, in units of the stage half-width (-1 = hard left)
-- at half-width `half` px. The name sits 'inside' its box when it fits; otherwise beside
-- it, on the side away from the center line first ('left' or 'right'), so the dotted line
-- stays clear; and only when neither side has room, centered 'over' the box. `side`
-- repeats a choice made at the front edge. Returns {ul, ur, side, lx, lo, hi}: the box,
-- the name's anchor, and the footprint padded by half the gap on each side.
local function footprint(e, half, o, side)
  local ul, ur = e.pan_l / geom.PAN_MAX, e.pan_r / geom.PAN_MAX
  local uc = (ul + ur) / 2
  local min_u = o.min_box_w / half
  if ur - ul < min_u then ul, ur = uc - min_u / 2, uc + min_u / 2 end
  local tu = shapes.block_width(e.text, e.size) / half
  local gap, inset = o.name_gap / half, 4 / half
  local function fits(s)
    if s == 'inside' then return tu + 8 / half <= ur - ul end
    if s == 'left' then return ul - gap - tu >= -1 + inset end
    if s == 'right' then return ur + gap + tu <= 1 - inset end
    return true
  end
  if not side then
    local outward = (ul >= 0 or ur <= 0) and uc < 0 and 'left' or 'right'
    local inward = outward == 'left' and 'right' or 'left'
    for _, s in ipairs({ 'inside', outward, inward, 'over' }) do
      if fits(s) then side = s; break end
    end
  end
  local lo, hi, lx = ul, ur, uc
  if side == 'left' then lo, lx = ul - gap - tu, ul - gap
  elseif side == 'right' then hi, lx = ur + gap + tu, ur + gap
  elseif side == 'over' then
    lx = math.max(-1 + tu / 2 + inset, math.min(1 - tu / 2 - inset, uc))
    lo, hi = math.min(lo, lx - tu / 2), math.max(hi, lx + tu / 2)
  end
  local pad = o.label_gap / 2 / half
  return { ul = ul, ur = ur, side = side, lx = lx, lo = lo - pad, hi = hi + pad }
end

-- The stage floor alternates light bands so each distance reads as its own strip. The
-- gray is the section strips' (palette.for_section), darker than palette.STRIPE so it
-- survives printing.
local BAND = '#f2f2f2'
local function band_fill(d) return d % 2 == 1 and BAND or '#ffffff' end

-- opts: overrides for M.DEFAULTS, plus section (index into project.sections; default 1)
-- and title. Returns a doc; doc.missing lists sources that play here but have no stereo
-- position or no distance set (they aren't drawn).
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end

  local sections = project.sections or {}
  local sec = #sections > 0 and sections[o.section or 1] or nil
  local t0, t1
  if sec then
    t0, t1 = sec.start, sec.finish
  else
    t0, t1 = timeline.extent(project)
  end
  local heading = snapshot.section_heading(project, sec)
  local title = o.title or ('Holistic Environment: ' .. heading)
  if not t0 then return figure.message_doc(title, 'Add sections and sources to draw the sound stage.') end

  local back_half = o.stage_w / 2
  local front_half = back_half * o.front_ratio

  -- Gather what sounds in this section and where it sits.
  local entries, missing, no_pan, no_dist = {}, {}, {}, {}
  local cut = {} -- full names of the labels that were cut, in the order of their marks
  for i, src in ipairs(project.sources or {}) do
    local st = not src[M.HIDDEN] and snapshot.state_in(src.states, t0, t1)
    if st then
      local has_pan, has_dist = placed(st)
      if has_pan and has_dist then
        local fill, stroke = palette.for_source(src, i)
        local box_w = (st.attrs.pan_r - st.attrs.pan_l) / geom.PAN_MAX * front_half
        local mark = (' [%d]'):format(#cut + 1)
        local text, size, shortened = name_label(src.name, box_w, o, mark)
        if shortened then cut[#cut + 1] = mark:sub(2) .. ' ' .. src.name end
        entries[#entries + 1] = { name = src.name, pan_l = st.attrs.pan_l, pan_r = st.attrs.pan_r,
                                  distance = st.attrs.distance, fill = fill, stroke = stroke, text = text, size = size }
      else
        missing[#missing + 1] = src.name
        if not has_pan then no_pan[#no_pan + 1] = src.name end
        if not has_dist then no_dist[#no_dist + 1] = src.name end
      end
    end
  end
  if #entries == 0 and #missing == 0 then
    return figure.message_doc(title, 'No source plays in this section yet. Mark spans on the Space tab.')
  end

  -- Lanes per distance row, measured at the front edge (the narrowest), so boxes and
  -- names that clear each other there clear each other everywhere.
  local rows = {}
  for d = 1, ROWS do rows[d] = { entries = {}, lanes = 1 } end
  for _, e in ipairs(entries) do
    local f = footprint(e, front_half, o)
    e.lo, e.hi, e.side = f.lo, f.hi, f.side
    table.insert(rows[e.distance].entries, e)
  end
  for d = 1, ROWS do rows[d].lanes = math.max(1, snapshot.assign_lanes(rows[d].entries)) end

  -- Horizontal: distance labels | stage | the same gutter again, so the listener is
  -- centered on the page.
  local gutter = 0
  for _, name in ipairs(geom.DISTANCE) do gutter = math.max(gutter, shapes.text_width(name, 10)) end
  gutter = math.ceil(gutter) + 12
  local cx = o.margin + gutter + back_half
  local width = math.ceil(2 * cx)

  -- Vertical: rows 5 (back) to 1 (front), each tall enough for its lanes.
  local stage_top = project.title and 68 or 54
  local y = stage_top
  for d = ROWS, 1, -1 do
    local r = rows[d]
    r.top = y
    r.h = 2 * o.row_pad + r.lanes * o.box_h + (r.lanes - 1) * o.lane_gap
    y = y + r.h
  end
  local stage_bottom = y
  local function half_at(yy)
    return back_half + (front_half - back_half) * (yy - stage_top) / (stage_bottom - stage_top)
  end

  local out, labels = {}, {}
  local function add(s) out[#out + 1] = s end
  add({ kind = 'text', x = width / 2, y = 30, text = title, size = 16, weight = 'bold', anchor = 'middle' })
  if project.title then
    add({ kind = 'text', x = width / 2, y = 50, text = project.title, size = 12, anchor = 'middle', color = palette.MUTED })
  end

  -- The floor: one band per distance, alternating with the white page.
  for d = 1, ROWS do
    local r = rows[d]
    if band_fill(d) ~= '#ffffff' then
      local ya, yb = r.top, r.top + r.h
      add({ kind = 'polygon', points = { cx - half_at(ya), ya, cx + half_at(ya), ya, cx + half_at(yb), yb,
                                         cx - half_at(yb), yb }, fill = band_fill(d), id = 'distance:' .. d })
    end
  end

  -- Speaker guides: faint lines receding from the 30-degree ticks on the front edge to
  -- the back wall, so a reader can see where the speakers fall at every depth.
  local spk = geom.SPEAKER / geom.PAN_MAX
  for _, sgn in ipairs({ -1, 1 }) do
    add({ kind = 'line', x1 = cx + sgn * spk * front_half, y1 = stage_bottom, x2 = cx + sgn * spk * back_half,
          y2 = stage_top, stroke = palette.GUIDE, dash = { 2, 4 } })
  end

  -- The listener: a dot below the front edge, with the dotted center line running from it
  -- to the back wall under the boxes, as in Tate's figure.
  local listener_y = stage_bottom + 30
  add({ kind = 'line', x1 = cx, y1 = listener_y, x2 = cx, y2 = stage_top, stroke = palette.INK, stroke_width = 2,
        dash = { 1, 3 } })

  -- Boxes. Each lane is scaled by the stage width at its bottom edge, so a hard-panned
  -- box stays inside the slanted wall.
  for d = 1, ROWS do
    local r = rows[d]
    for _, e in ipairs(r.entries) do
      local by = r.top + o.row_pad + (e.lane - 1) * (o.box_h + o.lane_gap)
      local half = half_at(by + o.box_h)
      local f = footprint(e, half, o, e.side)
      local x0, x1 = cx + f.ul * half, cx + f.ur * half
      add({ kind = 'rect', x = x0, y = by, w = x1 - x0, h = o.box_h, fill = e.fill, stroke = e.stroke,
            id = 'source:' .. e.name })
      if e.text ~= '' then
        local lx, my = cx + f.lx * half, by + o.box_h / 2
        local name = { kind = 'text', x = lx, y = my, text = e.text, size = e.size, baseline = 'middle' }
        if f.side == 'inside' then
          name.anchor = 'middle' -- centered on its box: draw.io makes it the box's text
        elseif f.side == 'over' then
          -- No room beside the box: centered over it, haloed in the floor's color. Set on
          -- its alphabetic baseline (the same spot as 'middle' in svg.lua) so draw.io keeps
          -- it a separate text cell instead of wrapping it inside the box.
          local _, breaks = e.text:gsub('\n', '')
          name.anchor, name.baseline, name.halo = 'middle', nil, band_fill(d)
          name.y = my + (0.35 - 0.6 * breaks) * e.size -- two lines straddle the middle
        else
          -- Beside the box. The halo matches the floor, so it only shows where the name
          -- crosses the dotted center line.
          name.anchor, name.halo = f.side == 'left' and 'end' or 'start', band_fill(d)
        end
        labels[#labels + 1] = name
      end
    end
  end

  -- The stage: back wall, front edge, and the two slanted sides.
  local function wall(x1, y1, x2, y2) add({ kind = 'line', x1 = x1, y1 = y1, x2 = x2, y2 = y2, stroke = palette.INK }) end
  wall(cx - back_half, stage_top, cx + back_half, stage_top)
  wall(cx - front_half, stage_bottom, cx + front_half, stage_bottom)
  wall(cx - front_half, stage_bottom, cx - back_half, stage_top)
  wall(cx + front_half, stage_bottom, cx + back_half, stage_top)

  -- Distance bands, named as on the Space tab, beside the left wall.
  for d = 1, ROWS do
    local r = rows[d]
    local my = r.top + r.h / 2
    add({ kind = 'text', x = cx - half_at(my) - 8, y = my, text = geom.DISTANCE[d], size = 10, anchor = 'end',
          baseline = 'middle', color = palette.MUTED })
  end

  -- Stereo scale under the front edge, in the degrees students enter: the stage edges
  -- (45) and the speakers (30). The dotted center line marks center.
  for _, deg in ipairs({ -45, -30, 30, 45 }) do
    local x = cx + deg / geom.PAN_MAX * front_half
    add({ kind = 'line', x1 = x, y1 = stage_bottom, x2 = x, y2 = stage_bottom + 4, stroke = palette.MUTED })
    add({ kind = 'text', x = x, y = stage_bottom + 7, text = ('%d° %s'):format(math.abs(deg), deg < 0 and 'L' or 'R'),
          size = 9, anchor = 'middle', baseline = 'top', color = palette.MUTED })
  end
  add({ kind = 'circle', cx = cx, cy = listener_y, r = 4, fill = palette.INK, id = 'listener' })
  add({ kind = 'text', x = cx, y = listener_y + 9, text = 'Listener', size = 10, anchor = 'middle', baseline = 'top',
        color = palette.MUTED })

  -- Names last, over every box and line.
  for _, l in ipairs(labels) do add(l) end

  -- The full names of cut labels, then notes for sources that can't be placed yet.
  local ny = listener_y + 46
  local note_w = width - 2 * o.margin
  for _, full in ipairs(cut) do
    for _, line in ipairs(wrap(full, note_w, 11)) do
      add({ kind = 'text', x = o.margin, y = ny, text = line, size = 11, color = palette.MUTED })
      ny = ny + 15
    end
  end
  ny = figure.missing_note(add, 'No stereo position set for: ', no_pan, o.margin, ny, note_w)
  ny = figure.missing_note(add, 'No distance set for: ', no_dist, o.margin, ny, note_w)

  return { width = width, height = math.ceil(ny + o.margin - 10), title = title, background = '#ffffff',
           missing = missing, shapes = out }
end

-- One doc per section (or one for the whole song when there are no sections).
function M.build_all(project, opts)
  local out = {}
  local n = #(project.sections or {})
  for i = 1, math.max(n, 1) do
    local o = {}
    for k, v in pairs(opts or {}) do o[k] = v end
    o.section = i
    out[#out + 1] = { section = project.sections and project.sections[i], doc = M.build(project, o) }
  end
  return out
end

return M
