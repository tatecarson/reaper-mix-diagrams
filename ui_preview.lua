-- The live figure preview on the Space, Frequency and Loudness tabs: the figure the tab
-- exports, for the section at the edit cursor (or what the figure's Covers choice says),
-- drawn with imgui_draw.lua.
--
-- It sits in its own column beside the tab's steps, so it stays put while they scroll and
-- while rows come and go (Tate's request, 2026-12-18: under step 3 it moved whenever a
-- value changed). In a window too narrow for two columns it is a collapsible block below.
--
-- Fast by design: the doc is rebuilt only when the project table changes (ui.lua re-reads
-- it when REAPER's state change count moves, or after the panel's own edits), the
-- cursor's section changes, or a setting the figure reads changes; it is re-planned only
-- when the width changes; each frame just replays the planned draw ops, and skips them
-- when the preview is scrolled out of sight.
--
-- M.columns, M.section_at, M.figure_opts and M.build are pure; M.new builds the ImGui part.
local here = debug.getinfo(1, 'S').source:sub(2):match('^(.*[/\\])')
local model = dofile(here .. 'model.lua')
local draw = dofile(here .. 'imgui_draw.lua')
local figure = dofile(here .. 'figure.lua')

local M = {}

M.MAX_HEIGHT = 460 -- px, when stacked; taller figures (one panel per tier) shrink to fit
M.STEPS_WIDTH = 510 -- px the steps need: the 380 px arc, its label column and a scrollbar
M.MIN_WIDTH = 340   -- px; a narrower preview is too small to read, so it goes below

-- The two column widths for a tab avail px wide with gap px between them, or nil when the
-- preview has to go below the steps. Extra width goes to the preview.
function M.columns(avail, gap)
  local rest = avail - M.STEPS_WIDTH - gap
  if rest < M.MIN_WIDTH then return nil end
  return M.STEPS_WIDTH, rest
end

-- The figures each tab previews, in the order their export rows list them. panels: the
-- setting for "Put each tier in its own panel"; cover: the prefix of the Covers settings
-- (<cover>_cover, _from, _to), and default_cover what it covers before the student chooses
-- ('sections' unless given; keep it in step with actions.EXPORTS). Figures without cover are
-- always one section. hidden: the source field that leaves a source out of the figure.
-- no_sources: the figure doesn't need any sources.
-- Loudness has two inner tabs: 'loudness' is Each source, 'contour' is Whole track.
-- Each dofile names its file: Check Setup reads these lines to list the tool's files.
M.FIGURES = {
  space = {
    { key = 'holistic', name = 'Holistic environment', build = dofile(here .. 'layout_holistic.lua').build,
      hidden = 'hide_holistic' },
    { key = 'stereo', name = 'Stereo location', build = dofile(here .. 'layout_stereo_time.lua').build,
      panels = 'stereo_panels', cover = 'stereo_time', hidden = 'hide_stereo_time' },
  },
  frequency = {
    { key = 'spectrum', name = 'Frequency spectrum', build = dofile(here .. 'layout_freq_snapshot.lua').build,
      panels = 'freq_panels', hidden = 'hide_freq_snapshot' },
    { key = 'over_time', name = 'Frequency over time', build = dofile(here .. 'layout_freq_time.lua').build,
      cover = 'freq_time', hidden = 'hide_freq_time' },
  },
  loudness = {
    { key = 'balance', name = 'Loudness balance', build = dofile(here .. 'layout_loudness_balance.lua').build,
      panels = 'loudness_panels', cover = 'loudness', default_cover = 'song', hidden = 'hide_loudness' },
  },
  contour = {
    { key = 'contour', name = 'Dynamic contour', build = dofile(here .. 'layout_dynamic_contour.lua').build,
      cover = 'contour', default_cover = 'song', no_sources = true },
  },
}

-- The section the edit cursor (time t) is in, as an index into sections, or nil when
-- there are none. Between sections it is the one that last started; before the first
-- section, the first.
function M.section_at(sections, t)
  if #sections == 0 then return nil end
  local at = 1
  for i, s in ipairs(sections) do
    if s.start <= t + 1e-9 then at = i end
  end
  return at
end

-- What the preview of figure fig shows. at: the cursor's section index (or nil).
-- settings: {panels = 'single' | 'tiers', cover = 'sections' | 'song' | 'range',
-- from, to = region numbers as stored by the Covers choice}. Returns the layout opts and
-- a one-line caption saying what is shown.
function M.figure_opts(fig, project, at, settings)
  local secs = project.sections or {}
  local opts = { panels = fig.panels and settings.panels or nil }
  if #secs == 0 then
    return opts, 'Shows the whole song. Add sections to preview one at a time.'
  end
  local cover = fig.cover and settings.cover or 'sections'
  if cover == 'song' then
    opts.whole = true
    return opts, 'Shows the whole song, as chosen under Covers.'
  elseif cover == 'range' then
    local function index_of(num, fallback)
      for i, s in ipairs(secs) do if tostring(s.number) == tostring(num) then return i end end
      return fallback
    end
    opts.from = index_of(settings.from, 1)
    opts.to = math.max(opts.from, index_of(settings.to, #secs))
    local a, b = secs[opts.from].name, secs[opts.to].name
    return opts, ('Shows %s, as chosen under Covers.'):format(a == b and a or (a .. ' to ' .. b))
  end
  opts.section = at or 1
  return opts, ('Shows %s, the section at the edit cursor.'):format(secs[opts.section].name)
end

-- The doc the preview shows. With every source left out there is nothing to export, so it
-- says that instead of the layout's "no source plays here".
function M.build(fig, project, opts)
  local left_out = fig.hidden ~= nil and #project.sources > 0
  for _, s in ipairs(project.sources) do left_out = left_out and s[fig.hidden] end
  if left_out then
    return figure.message_doc(fig.name, 'Every source is left out of this figure. Choose some under Export.')
  end
  return fig.build(project, opts)
end

function M.new(r, ImGui, ctx)
  local preview = {}
  local chosen = {} -- tab kind -> index of the figure shown
  local cache = {}  -- tab kind -> {key, project, doc, err, scale, ops}

  -- Text width in px at a font size, from ImGui's own font.
  local function measure(text, size)
    local w = ImGui.CalcTextSize(ctx, text)
    return w * size / ImGui.GetFontSize(ctx)
  end

  local function settings_for(proj, fig)
    local s = { panels = 'single', cover = 'sections' }
    if fig.panels then s.panels = model.get_setting(r, proj, fig.panels, 'single') end
    if fig.cover then
      s.cover = model.get_setting(r, proj, fig.cover .. '_cover', fig.default_cover or 'sections')
      s.from = model.get_setting(r, proj, fig.cover .. '_from', '')
      s.to = model.get_setting(r, proj, fig.cover .. '_to', '')
    end
    return s
  end

  -- The figure picker, caption and figure. beside: in its own column, where the figure may
  -- use the column's whole height. Returns where the figure went (x, y, width), or nil.
  local function draw_figure(kind, proj, project, beside)
    local figs = M.FIGURES[kind]
    local i = chosen[kind] or 1
    -- The window test can't click: it picks the figure, and reads back what each drew.
    local smoke = MIX_DIAGRAMS_SMOKE
    if smoke and smoke.preview_figure then i = math.min(smoke.preview_figure, #figs) end
    if #figs == 1 then ImGui.Text(ctx, figs[1].name) end
    for j, f in ipairs(#figs > 1 and figs or {}) do
      if j > 1 then ImGui.SameLine(ctx) end
      if ImGui.RadioButton(ctx, f.name .. '##preview_' .. f.key, i == j) then i = j; chosen[kind] = j end
    end
    local fig = figs[i]
    local settings = settings_for(proj, fig)
    local at = M.section_at(project.sections, r.GetCursorPositionEx(proj))
    local opts, caption = M.figure_opts(fig, project, at, settings)
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextDisabled(ctx, caption)
    ImGui.PopTextWrapPos(ctx)

    -- The project table is compared by identity (and held here), not by its address as
    -- text: a freed table's address can come back for the next one.
    local key = table.concat({ fig.key, tostring(opts.section), tostring(opts.whole),
      tostring(opts.from), tostring(opts.to), tostring(opts.panels) }, '|')
    local c = cache[kind]
    if not c or c.key ~= key or c.project ~= project then
      c = { key = key, project = project }
      cache[kind] = c
      local ok, doc = pcall(M.build, fig, project, opts)
      if ok then c.doc = doc else c.err = tostring(doc) end
    end

    -- Stacked, fit the width the window has with a scrollbar, so the scrollbar coming and
    -- going doesn't resize the figure every other frame. The column doesn't scroll.
    local avail, avail_h = ImGui.GetContentRegionAvail(ctx)
    local max_h = beside and math.max(avail_h, 80) or M.MAX_HEIGHT
    if not beside and ImGui.GetScrollMaxY(ctx) <= 0 then avail = avail - ImGui.GetStyleVar(ctx, ImGui.StyleVar_ScrollbarSize) end
    if c.doc and not c.err then
      local scale = draw.fit(c.doc.width, c.doc.height, math.max(avail, 80), max_h)
      if c.scale ~= scale then
        local ok, ops = pcall(draw.plan, c.doc, scale, measure)
        if ok then c.scale, c.ops = scale, ops else c.err = tostring(ops) end
      end
    end
    if smoke and smoke.previews then smoke.previews[fig.key] = c.err or #c.ops end
    if c.err then
      ImGui.TextDisabled(ctx, 'The preview could not be drawn: ' .. c.err)
      return
    end

    local w, h = c.doc.width * c.scale, c.doc.height * c.scale
    local x, y = ImGui.GetCursorScreenPos(ctx)
    local visible = ImGui.IsRectVisible(ctx, w, h)
    ImGui.Dummy(ctx, w, h)
    ImGui.SetItemTooltip(ctx, 'Updates as you work. Export saves it full size.')
    if not visible then return x, y, w end
    local dl = ImGui.GetWindowDrawList(ctx)
    ImGui.DrawList_PushClipRect(dl, x, y, x + w, y + h, true)
    local ok, err = pcall(draw.paint, ImGui, dl, ImGui.GetFont(ctx), c.ops, x, y)
    ImGui.DrawList_PopClipRect(dl)
    if not ok then
      c.err = tostring(err)
      if smoke and smoke.previews then smoke.previews[fig.key] = c.err end
    end
    return x, y, w
  end

  -- Draws a tab: its steps (draw_steps) and its preview. kind: the tab ('space' |
  -- 'frequency' | 'loudness' | 'contour'); a tab without figures in M.FIGURES, or whose
  -- figures need sources when there are none, gets only its steps.
  function preview.layout(kind, proj, project, draw_steps)
    local figs = M.FIGURES[kind]
    if not figs or (#project.sources == 0 and not figs[1].no_sources) then return draw_steps() end
    local smoke = MIX_DIAGRAMS_SMOKE
    local avail, avail_h = ImGui.GetContentRegionAvail(ctx)
    local gap = ImGui.GetStyleVar(ctx, ImGui.StyleVar_ItemSpacing)
    local steps_w, figure_w = M.columns(avail, gap)
    if smoke and smoke.layouts then smoke.layouts[steps_w and 'beside' or 'below'] = true end
    if not steps_w then
      draw_steps()
      ImGui.Spacing(ctx)
      if ImGui.CollapsingHeader(ctx, 'Preview##preview_' .. kind, nil, ImGui.TreeNodeFlags_DefaultOpen) then
        ImGui.TextDisabled(ctx, 'Widen this window to keep the preview beside the steps.')
        draw_figure(kind, proj, project, false)
      end
      return
    end
    -- Leave room for the window's footer, always counting two lines of status message, so
    -- a message appearing after an edit doesn't resize the columns.
    local footer = 4 * ImGui.GetTextLineHeightWithSpacing(ctx) + 12
    local h = math.max(avail_h - footer, 240)
    local steps_end
    if ImGui.BeginChild(ctx, 'steps_' .. kind, steps_w, h) then
      ImGui.PushTextWrapPos(ctx, 0)
      draw_steps()
      ImGui.PopTextWrapPos(ctx)
      steps_end = ImGui.GetCursorPosY(ctx)
      ImGui.EndChild(ctx)
    end
    ImGui.SameLine(ctx)
    if ImGui.BeginChild(ctx, 'figure_' .. kind, figure_w, h, nil, ImGui.WindowFlags_NoScrollbar) then
      ImGui.SeparatorText(ctx, 'Preview')
      local x, y, w = draw_figure(kind, proj, project, true)
      if smoke and smoke.places and x then
        smoke.places[#smoke.places + 1] = { kind = kind, x = x, y = y, w = w, steps_end = steps_end, frame = smoke.frame }
      end
      ImGui.EndChild(ctx)
    end
  end

  return preview
end

return M
