-- Frequency spectrum over time, in the style of the course's In Your Eyes figure: for one
-- section, each source's frequency range as a box spanning when it plays, with time or
-- measures across the bottom, the shared Low / Mid / High log axis up the side, and a
-- key. Overlapping boxes are see-through; bigger boxes are drawn first so smaller ones
-- stay visible. Pure: takes the table from model.read and returns a shapes.lua doc.
--
-- Telling sources apart never depends on color alone (color-blind readers, grayscale
-- printing): each source also gets its own fill pattern and outline style, shown the same
-- way in the key, and boxes carry their names directly where there is room. Sources the
-- student left out (source.hide_freq_time) are not drawn.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local palette = dofile(here .. 'palette.lua')
local timeline = dofile(here .. 'timeline.lua')
local axis = dofile(here .. 'freq_axis.lua')
local figure = dofile(here .. 'figure.lua')

local M = {}

M.DEFAULTS = {
  width = 820,
  min_plot_w = 380,
  plot_h = 360,
  margin = 24,
  fill_opacity = 0.4,
  box_label_size = 10,
}

-- Shared with the other figures over time (figure.lua, timeline.lua).
M.LOOKS = figure.LOOKS
M.look = figure.look
M.place_labels = figure.place_labels
M.time_ticks = timeline.time_ticks
M.span = timeline.span

-- A source's states inside [t0, t1] as boxes {start, finish, lo, hi}: clipped to the
-- window, states with no range skipped, and touching states with the same range merged
-- (a split for some other value shouldn't split the box). Also returns whether the
-- source sounds in the window at all.
function M.blocks(states, t0, t1)
  local sorted = {}
  for _, st in ipairs(states or {}) do sorted[#sorted + 1] = st end
  table.sort(sorted, function(a, b) return a.start < b.start end)
  local out, sounds = {}, false
  for _, st in ipairs(sorted) do
    local s, f = math.max(st.start, t0), math.min(st.finish, t1)
    if f - s > 1e-6 then
      sounds = true
      if not (st.unset and st.unset.freq_lo and st.unset.freq_hi) then
        local lo, hi = st.attrs.freq_lo, st.attrs.freq_hi
        local last = out[#out]
        if last and last.lo == lo and last.hi == hi and s <= last.finish + 0.05 then
          last.finish = math.max(last.finish, f)
        else
          out[#out + 1] = { start = s, finish = f, lo = lo, hi = hi }
        end
      end
    end
  end
  return out, sounds
end

-- opts: overrides for M.DEFAULTS, plus what to cover (see M.span) and title.
-- A figure covering two or more sections gets a strip of section names above the plot
-- and dashed lines at the section boundaries, and widens a little per section.
-- Returns a doc; doc.missing lists sources that play but have no range set anywhere here.
function M.build(project, opts)
  local o = {}
  for k, v in pairs(M.DEFAULTS) do o[k] = v end
  for k, v in pairs(opts or {}) do o[k] = v end

  local t0, t1, secs, heading = M.span(project, o)
  local multi = #secs >= 2
  if multi and not (opts and opts.width) then o.width = math.min(1100, math.max(o.width, 560 + 90 * #secs)) end
  local sec = #secs > 0 and { barlines = timeline.barlines(secs) } or nil
  local title = o.title or ('Frequency Over Time: ' .. heading)
  if not t0 then return figure.message_doc(title, 'Add sections and sources to draw frequency over time.') end

  local entries, missing = {}, {}
  for i, src in ipairs(project.sources or {}) do
    if not src.hide_freq_time then
      local blocks, sounds = M.blocks(src.states, t0, t1)
      if #blocks > 0 then
        local fill, stroke = palette.for_source(src, i)
        local look = M.look(i)
        entries[#entries + 1] = { name = src.name, fill = fill, stroke = stroke, blocks = blocks,
                                  pattern = look.pattern, dash = look.dash }
      elseif sounds then
        missing[#missing + 1] = src.name
      end
    end
  end
  if #entries == 0 and #missing == 0 then
    return figure.message_doc(title, (multi and 'No source plays here yet.' or 'No source plays in this section yet.')
      .. ' Mark spans on the Frequency tab.')
  end

  -- Horizontal layout: band names | plot | Hz ticks | key.
  local key_w = figure.key_width(entries)
  local x0 = o.margin + axis.gutter()
  local plot_w = math.max(o.min_plot_w, o.width - o.margin - key_w - 20 - axis.RIGHT_TICKS - x0)
  local key_x = x0 + plot_w + axis.RIGHT_TICKS + 20
  local width = math.ceil(key_x + key_w + o.margin)
  local x_of = timeline.scale(t0, t1, x0, x0 + plot_w)

  local strip_y = project.title and 64 or 52
  local STRIP_H = 22
  local top = multi and strip_y + STRIP_H + 6 or strip_y
  local bottom = top + o.plot_h
  local y_of = axis.y_mapper(top, bottom)

  local out = {}
  local function add(s) out[#out + 1] = s end
  add({ kind = 'text', x = width / 2, y = 30, text = title, size = 16, weight = 'bold', anchor = 'middle' })
  if project.title then
    add({ kind = 'text', x = width / 2, y = 50, text = project.title, size = 12, anchor = 'middle', color = palette.MUTED })
  end
  axis.frame(add, x0, plot_w, top, bottom, y_of, 8)

  -- Section strip and boundary lines, so a reader can tell where each section falls.
  if multi then
    for k, s in ipairs(secs) do
      local sx0, sx1 = x_of(math.max(s.sec.start, t0)), x_of(math.min(s.sec.finish, t1))
      if sx1 > sx0 then
        add({ kind = 'rect', x = sx0, y = strip_y, w = sx1 - sx0, h = STRIP_H, fill = palette.for_section(s.sec, s.index),
              stroke = palette.MUTED, id = 'section:' .. s.sec.name })
        local text, size = timeline.fit_label(s.sec.name, sx1 - sx0 - 6, 11, 8)
        if text ~= '' then
          add({ kind = 'text', x = (sx0 + sx1) / 2, y = strip_y + STRIP_H / 2, text = text, size = size,
                anchor = 'middle', baseline = 'middle' })
        end
        if k > 1 then
          add({ kind = 'line', x1 = sx0, y1 = top, x2 = sx0, y2 = bottom, stroke = palette.GUIDE, dash = { 4, 3 } })
        end
      end
    end
  end

  -- Boxes, biggest first so smaller ones stay visible on top.
  local draws = {}
  for ei, e in ipairs(entries) do
    for _, b in ipairs(e.blocks) do
      local bx0, bx1 = x_of(b.start), x_of(b.finish)
      local y_top, y_bot = y_of(b.hi), y_of(b.lo)
      if y_bot - y_top < 4 then
        local mid = (y_top + y_bot) / 2
        y_top, y_bot = mid - 2, mid + 2
      end
      local box = { kind = 'rect', x = bx0, y = y_top, w = math.max(bx1 - bx0, 1), h = y_bot - y_top, rx = 1,
                    fill = e.fill, fill_opacity = o.fill_opacity, stroke = e.stroke, stroke_width = 1.5,
                    pattern = e.pattern, dash = e.dash, id = 'source:' .. e.name }
      draws[#draws + 1] = { shape = box, x = box.x, w = box.w, h = box.h,
                            name = e.name, order = ei, bands = { figure.rect_band(box) }, label_box = box }
    end
  end
  figure.biggest_first(draws)
  for _, d in ipairs(draws) do add(d.shape) end

  -- Names on the boxes, off any smaller box on top; boxes in exactly the same place share
  -- one label.
  local box_labels = figure.box_labels(draws, o.box_label_size)

  axis.band_labels(add, x0, y_of)
  axis.hz_ticks(add, x0 + plot_w, top, y_of)

  -- Time axis.
  local ticks, caption = M.time_ticks(project, sec, t0, t1, plot_w)
  for _, tk in ipairs(ticks) do
    local x = x_of(tk.t)
    add({ kind = 'line', x1 = x, y1 = bottom, x2 = x, y2 = bottom + (tk.label and 6 or 3), stroke = palette.MUTED })
    if tk.label then
      add({ kind = 'text', x = x, y = bottom + 8, text = tk.label, size = 10, anchor = 'middle', baseline = 'top',
            color = palette.MUTED })
    end
  end
  add({ kind = 'text', x = x0 + plot_w / 2, y = bottom + 36, text = caption, size = 11, anchor = 'middle' })

  for _, l in ipairs(box_labels) do add(l) end

  -- Key: each swatch shows the source's color, pattern and outline.
  local key_bottom = figure.key(add, entries, key_x, top, o.fill_opacity)

  local y = axis.missing_note(add, missing, o.margin, math.max(bottom + 58, key_bottom + 10), width - 2 * o.margin)
  return { width = width, height = math.ceil(math.max(y, key_bottom) + o.margin - 10), title = title,
           background = '#ffffff', missing = missing, shapes = out }
end

-- One doc per section (or one for the whole song when there are no sections).
-- opts.cover: 'sections' (default), 'song', or 'range' (see timeline.build_all).
function M.build_all(project, opts) return timeline.build_all(project, opts, M.build) end

return M
