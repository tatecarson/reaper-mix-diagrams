-- Holistic environment (sound stage), in the style of Figure 2 of the course's Waxahatchee
-- "Fire" analysis: for one section, each sounding source as a labeled box on a trapezoid
-- stage seen from a listener standing below it. A box spans the source's stereo image
-- (pan_l..pan_r) and sits in the row for its distance (1, closest, at the bottom; 5,
-- farthest, at the top). Pure: takes the table from model.read and returns a shapes.lua doc.
--
-- Matches Tate's draw.io drawing: the stage is four plain lines, wider at the back; a
-- dotted center line runs from the listener to the back wall; boxes are 30 px tall,
-- square-cornered, in the draw.io pastels, with the name centered inside.
--
-- The stage edges are +/-45 degrees (attrs.lua's widest phantom image), and the stage
-- widens toward the back, so x is scaled by the stage's width at each box's depth: a
-- source panned hard left touches the left edge in every row.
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
local axis = dofile(here .. 'freq_axis.lua')
local snapshot = dofile(here .. 'layout_freq_snapshot.lua')

local M = {}

M.DEFAULTS = {
  stage_w = 640,      -- width of the back wall (distance 5); the front edge is narrower
  front_ratio = 0.82, -- front edge width / back wall width (Tate's figure: 560 / 680)
  margin = 24,
  box_h = 30,
  lane_gap = 8,       -- between stacked boxes in one distance row
  row_pad = 10,       -- above and below the boxes in a row
  label_size = 12,
  min_label_size = 9,
  min_box_w = 8,      -- px; narrower images still get a visible box
  label_gap = 6,      -- px kept clear between neighbors in a lane (boxes or spilled names)
}

local ROWS = 5 -- distance 1..5

local function message_doc(title, message)
  return { width = 480, height = 120, title = title, background = '#ffffff', missing = {}, shapes = {
    { kind = 'text', x = 240, y = 40, text = title, size = 16, weight = 'bold', anchor = 'middle' },
    { kind = 'text', x = 240, y = 76, text = message, size = 12, anchor = 'middle', color = palette.MUTED },
  } }
end

-- What a state says about where a source sits: stereo set (either edge), distance set.
local function placed(st)
  local u = st.unset or {}
  return not (u.pan_l and u.pan_r), not u.distance
end

-- Box and name extents for one entry in units of the stage half-width (-1 = hard left),
-- measured at half-width `half` px. Returns the box's u range, the name's text, size and
-- px width, whether the name fits inside the box, and the combined footprint (lo, hi)
-- padded by half the gap on each side.
local function footprint(e, half, o)
  local ul, ur = e.pan_l / geom.PAN_MAX, e.pan_r / geom.PAN_MAX
  local uc = (ul + ur) / 2
  local min_u = o.min_box_w / half
  if ur - ul < min_u then ul, ur = uc - min_u / 2, uc + min_u / 2 end
  local lw = shapes.text_width(e.text, e.size) + 8
  local inside = lw <= (ur - ul) * half
  local lo, hi = ul, ur
  if not inside then
    local lu = lw / 2 / half
    local c = math.max(-1 + lu + 4 / half, math.min(1 - lu - 4 / half, uc))
    lo, hi = math.min(lo, c - lu), math.max(hi, c + lu)
  end
  local pad = o.label_gap / 2 / half
  return ul, ur, lw, inside, lo - pad, hi + pad
end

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
  if not t0 then return message_doc(title, 'Add sections and sources to draw the sound stage.') end

  local back_half = o.stage_w / 2
  local front_half = back_half * o.front_ratio

  -- Gather what sounds in this section and where it sits.
  local entries, missing, no_pan, no_dist = {}, {}, {}, {}
  for i, src in ipairs(project.sources or {}) do
    local st = snapshot.state_in(src.states, t0, t1)
    if st then
      local has_pan, has_dist = placed(st)
      if has_pan and has_dist then
        local fill, stroke = palette.for_source(src, i)
        local text, size = timeline.fit_label(src.name, 2 * front_half - 24, o.label_size, o.min_label_size)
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
    return message_doc(title, 'No source plays in this section yet. Mark spans on the Space tab.')
  end

  -- Lanes per distance row, measured at the front edge (the narrowest), so boxes and
  -- names that clear each other there clear each other everywhere.
  local rows = {}
  for d = 1, ROWS do rows[d] = { entries = {}, lanes = 1 } end
  for _, e in ipairs(entries) do
    local _, _, _, _, lo, hi = footprint(e, front_half, o)
    e.lo, e.hi = lo, hi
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

  -- Dotted center line first, so boxes cover it.
  add({ kind = 'line', x1 = cx, y1 = stage_bottom, x2 = cx, y2 = stage_top, stroke = palette.INK, stroke_width = 2,
        dash = { 1, 3 } })

  -- Boxes. Each lane is scaled by the stage width at its bottom edge, so a hard-panned
  -- box stays inside the slanted wall.
  for d = 1, ROWS do
    local r = rows[d]
    for _, e in ipairs(r.entries) do
      local by = r.top + o.row_pad + (e.lane - 1) * (o.box_h + o.lane_gap)
      local half = half_at(by + o.box_h)
      local ul, ur, lw, inside = footprint(e, half, o)
      local x0, x1 = cx + ul * half, cx + ur * half
      add({ kind = 'rect', x = x0, y = by, w = x1 - x0, h = o.box_h, fill = e.fill, stroke = e.stroke,
            id = 'source:' .. e.name })
      if e.text ~= '' then
        local lx = (x0 + x1) / 2
        if not inside then
          local edge = half_at(by + o.box_h / 2)
          lx = math.max(cx - edge + lw / 2 + 4, math.min(cx + edge - lw / 2 - 4, lx))
        end
        local my = by + o.box_h / 2
        if inside then
          -- Centered on its box: draw.io makes it the box's text.
          labels[#labels + 1] = { kind = 'text', x = lx, y = my, text = e.text, size = e.size, anchor = 'middle',
                                  baseline = 'middle' }
        else
          -- A name wider than its box spills over the stage, so it gets a halo. It is set
          -- on its alphabetic baseline (the same spot as 'middle' in svg.lua) so draw.io
          -- keeps it a separate text cell instead of wrapping it inside the narrow box.
          labels[#labels + 1] = { kind = 'text', x = lx, y = my + 0.35 * e.size, text = e.text, size = e.size,
                                  anchor = 'middle', halo = '#ffffff' }
        end
      end
    end
  end

  -- The stage: back wall, front edge, and the two slanted sides.
  local function wall(x1, y1, x2, y2) add({ kind = 'line', x1 = x1, y1 = y1, x2 = x2, y2 = y2, stroke = palette.INK }) end
  wall(cx - back_half, stage_top, cx + back_half, stage_top)
  wall(cx - front_half, stage_bottom, cx + front_half, stage_bottom)
  wall(cx - front_half, stage_bottom, cx - back_half, stage_top)
  wall(cx + front_half, stage_bottom, cx + back_half, stage_top)

  -- Distance rows, named as on the Space tab, beside the left wall.
  for d = 1, ROWS do
    local r = rows[d]
    local my = r.top + r.h / 2
    add({ kind = 'text', x = cx - half_at(my) - 8, y = my, text = geom.DISTANCE[d], size = 10, anchor = 'end',
          baseline = 'middle', color = palette.MUTED })
  end
  add({ kind = 'text', x = cx - front_half, y = stage_bottom + 6, text = 'Left', size = 10, anchor = 'middle',
        baseline = 'top', color = palette.MUTED })
  add({ kind = 'text', x = cx + front_half, y = stage_bottom + 6, text = 'Right', size = 10, anchor = 'middle',
        baseline = 'top', color = palette.MUTED })

  -- The listener: draw.io's umlActor proportions (30 x 60), 20 px below the stage.
  local ax, ay, aw, ah = cx - 15, stage_bottom + 20, 30, 60
  add({ kind = 'circle', cx = cx, cy = ay + ah / 8, r = ah / 8, fill = '#ffffff', stroke = palette.INK, id = 'listener' })
  add({ kind = 'line', x1 = cx, y1 = ay + ah / 4, x2 = cx, y2 = ay + ah * 2 / 3, stroke = palette.INK })
  add({ kind = 'line', x1 = ax, y1 = ay + ah / 3, x2 = ax + aw, y2 = ay + ah / 3, stroke = palette.INK })
  add({ kind = 'polyline', points = { ax, ay + ah, cx, ay + ah * 2 / 3, ax + aw, ay + ah }, stroke = palette.INK })

  -- Names last, over every box and line.
  for _, l in ipairs(labels) do add(l) end

  -- Notes for sources that play here but can't be placed yet.
  local ny = ay + ah + 28
  local note_w = width - 2 * o.margin
  for _, note in ipairs({ { 'No stereo position set for: ', no_pan }, { 'No distance set for: ', no_dist } }) do
    if #note[2] > 0 then
      for _, line in ipairs(axis.wrap(note[1] .. table.concat(note[2], ', '), note_w, 11)) do
        add({ kind = 'text', x = o.margin, y = ny, text = line, size = 11, italic = true, color = palette.MUTED })
        ny = ny + 15
      end
    end
  end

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
