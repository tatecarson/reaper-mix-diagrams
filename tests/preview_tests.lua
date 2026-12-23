-- Tests for the live preview: imgui_draw.lua (pure planning, and paint against a recorder)
-- and ui_preview.lua's pure parts. Run_tests.lua runs this file:
--   dofile(testdir .. 'preview_tests.lua')(test, bundle, fixtures)
-- fixtures: {space_project = fn, stereo_project = fn, freq_time_project = fn}.
return function(test, bundle, fixtures)
  local draw = dofile(bundle .. 'imgui_draw.lua')
  local ui_preview = dofile(bundle .. 'ui_preview.lua')
  local shapes = dofile(bundle .. 'shapes.lua')
  local svg = dofile(bundle .. 'svg.lua')
  local attrs = dofile(bundle .. 'attrs.lua')
  local actions = dofile(bundle .. 'actions.lua')

  local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end
  local function finite(n) return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge end

  -- -------------------------------------------------------------- geometry

  test('preview fit scales a figure down to the box and never enlarges it', function()
    local s, w, h = draw.fit(800, 400, 400)
    assert(s == 0.5 and w == 400 and h == 200)
    s, w, h = draw.fit(800, 400, 400, 100)
    assert(s == 0.25 and w == 200 and h == 100, 'the height limit wins when tighter')
    assert(draw.fit(100, 100, 500) == 1 and draw.fit(100, 100, 500, nil, 2) == 2)
  end)

  test('preview colors convert to ImGui RGBA with opacity', function()
    assert(draw.color('#ff8000') == 0xff8000ff)
    assert(draw.color('#000000', 0.5) == 0x00000080 and draw.color('#ffffff', 0) == 0xffffff00)
  end)

  test('preview dashes follow the dash list and carry on round corners', function()
    local segs = draw.dash_segments({ 0, 0, 20, 0 }, { 4, 3 })
    assert(#segs == 3 and near(segs[1][3], 4) and near(segs[2][1], 7) and near(segs[3][1], 14) and near(segs[3][3], 18))
    segs = draw.dash_segments({ 0, 0, 20, 0 }, { 2 })
    assert(#segs == 5 and near(segs[2][1], 4), 'an odd dash list repeats, as in SVG')
    -- 4 on, 2 off: the gap turns the corner, so the next dash starts 1 px down the second edge.
    segs = draw.dash_segments({ 0, 0, 5, 0, 5, 5 }, { 4, 2 })
    assert(#segs == 2 and near(segs[2][1], 5) and near(segs[2][2], 1) and near(segs[2][4], 5), 'gap carried round the corner')
    local on = 0
    for _, g in ipairs(draw.dash_segments({ 0, 0, 10, 0, 10, 10, 0, 10 }, { 5, 5 }, true)) do
      on = on + math.sqrt((g[3] - g[1]) ^ 2 + (g[4] - g[2]) ^ 2)
    end
    assert(near(on, 20), 'a closed 40 px outline is half dashes: ' .. on)
    assert(#draw.dash_segments({ 0, 0, 10, 0 }, { 0, 0 }) == 1, 'an all-zero dash list draws solid')
  end)

  -- An L shape: concave, like a stereo outline that steps.
  local L = { 0, 0, 10, 0, 10, 4, 4, 4, 4, 10, 0, 10 }

  test('preview clips lines to concave shapes and through corners', function()
    local ts = draw.clip_line(-5, 2, 1, 0, L)
    assert(#ts == 2 and near(ts[1], 5) and near(ts[2], 15), 'y = 2 crosses the full width')
    ts = draw.clip_line(-5, 7, 1, 0, L)
    assert(#ts == 2 and near(ts[1], 5) and near(ts[2], 9), 'y = 7 is inside only the narrow arm')
    local square = { 0, 0, 10, 0, 10, 10, 0, 10 }
    assert(#draw.clip_line(0, 10, 1, -1, square) % 2 == 0, 'a line through two corners still pairs up')
    assert(#draw.clip_line(0, 0, 1, -1, square) % 2 == 0, 'a line touching one corner still pairs up')
    assert(draw.inside(2, 8, L) and not draw.inside(8, 8, L))
  end)

  test('preview hatching stays inside the shape at 45 degrees', function()
    for _, kind in ipairs({ 'hatch', 'crosshatch' }) do
      local segs = draw.hatch_segments(L, kind, 2)
      assert(#segs > 3, kind .. ' draws lines')
      local rising, falling = 0, 0
      for _, g in ipairs(segs) do
        local dx, dy = g[3] - g[1], g[4] - g[2]
        assert(near(math.abs(dx), math.abs(dy), 1e-6), 'every line is diagonal')
        if dx * dy < 0 then rising = rising + 1 else falling = falling + 1 end
        local mx, my = (g[1] + g[3]) / 2, (g[2] + g[4]) / 2
        assert(draw.inside(mx, my, L), ('%s line midpoint %.2f,%.2f is outside'):format(kind, mx, my))
      end
      assert(rising > 0 and (kind == 'hatch') == (falling == 0), kind .. ' directions')
    end
  end)

  test('preview dots stay inside the shape and thin out on big shapes', function()
    local dots = draw.dot_centers(L, 2)
    assert(#dots > 5)
    for _, d in ipairs(dots) do assert(draw.inside(d[1], d[2], L)) end
    local many = draw.dot_centers({ 0, 0, 5000, 0, 5000, 5000, 0, 5000 }, 2)
    assert(#many <= draw.MAX_DOTS * 1.2, #many .. ' dots')
  end)

  -- -------------------------------------------------------------- plan

  local function by_op(ops, kind)
    local out = {}
    for _, o in ipairs(ops) do if o.op == kind then out[#out + 1] = o end end
    return out
  end

  -- A fixed-width font: every letter 5 px at size 10.
  local function measure(text, size) return utf8.len(text) * size / 2 end

  test('preview plan places text by anchor and baseline', function()
    local doc = { width = 200, height = 100, shapes = {
      { kind = 'text', x = 100, y = 20, text = 'abcd', size = 10, anchor = 'middle', baseline = 'top' },
      { kind = 'text', x = 100, y = 50, text = 'ab', size = 10, anchor = 'end' },
      { kind = 'text', x = 10, y = 80, text = 'one\ntwo', size = 10, baseline = 'middle' },
    } }
    local texts = by_op(draw.plan(doc, 2, measure), 'text')
    assert(#texts == 4)
    assert(near(texts[1].x, 200 - 20) and near(texts[1].y, 40) and near(texts[1].size, 20), 'centered, top at y')
    assert(near(texts[2].x, 200 - 20) and near(texts[2].y, 100 - draw.ASCENT * 20), 'ends at x, baseline at y')
    assert(near(texts[4].y - texts[3].y, 10 * draw.LINE_HEIGHT * 2), 'second line one line height down')
    assert(near((texts[3].y + texts[4].y) / 2 + draw.ASCENT * 20, (80 + 3.5) * 2), 'block centered on y')
  end)

  test('preview plan draws halos, bold, opacity, dashes, patterns and turned text', function()
    local doc = { width = 300, height = 200, background = '#eeeeee', shapes = {
      { kind = 'rect', x = 10, y = 10, w = 100, h = 50, fill = '#ff0000', fill_opacity = 0.5, stroke = '#000000',
        pattern = 'hatch', dash = { 5, 3 } },
      { kind = 'polygon', points = { 120, 10, 200, 10, 200, 40, 160, 40, 160, 80, 120, 80, 120, 10 },
        fill = '#00ff00', stroke = '#0000ff', pattern = 'dots' },
      { kind = 'circle', cx = 50, cy = 150, r = 10, fill = '#123456', stroke = '#654321', dash = { 2, 2 } },
      { kind = 'line', x1 = 0, y1 = 190, x2 = 300, y2 = 190 },
      { kind = 'polyline', points = { 0, 0, 10, 10, 10, 10, 20, 0 }, stroke = '#333333' },
      { kind = 'text', x = 60, y = 35, text = 'Halo', size = 12, halo = '#ffffff', weight = 'bold' },
      { kind = 'text', x = 250, y = 150, text = 'Up', size = 10, rotate = -90 },
    } }
    assert(shapes.validate(doc))
    local ops = draw.plan(doc, 1, measure)
    assert(ops[1].op == 'rect_fill' and ops[1].col == draw.color('#eeeeee'), 'background first')
    assert(ops[2].op == 'rect_fill' and ops[2].col == 0xff000080, 'see-through fill')
    for _, o in ipairs(ops) do
      for k, v in pairs(o) do
        if type(v) == 'number' then assert(finite(v), o.op .. '.' .. k .. ' is not finite') end
      end
      -- Pattern lines and dots stay inside the shapes they fill.
      if o.op == 'line' and o.col == draw.color('#000000') and o.y1 < 70 then
        assert(o.x1 >= 10 - 1e-6 and o.x2 <= 110 + 1e-6 and math.min(o.y1, o.y2) >= 10 - 1e-6, 'hatch inside its box')
      end
    end
    assert(#by_op(ops, 'rect') == 0, 'a dashed outline is drawn as dashes, not a solid rect')
    assert(#by_op(ops, 'poly_fill') == 1 and #by_op(ops, 'poly_fill')[1].pts == 12, 'polygon fill with the closing repeat removed')
    local dots = 0
    for _, o in ipairs(by_op(ops, 'circle_fill')) do
      if o.col == draw.color('#0000ff') then dots = dots + 1; assert(draw.inside(o.x, o.y, by_op(ops, 'poly_fill')[1].pts)) end
    end
    assert(dots > 10, 'dots fill the polygon')
    local poly = by_op(ops, 'poly')
    assert(#poly == 2 and #poly[2].pts == 6, 'polyline drops a repeated point')
    local halo, ink, up = 0, 0, 0
    for _, o in ipairs(by_op(ops, 'text')) do
      if o.text == 'Halo' and o.col == draw.color('#ffffff') then halo = halo + 1 end
      if o.text == 'Halo' and o.col == draw.color('#000000') then ink = ink + 1 end
      if o.text == 'U' or o.text == 'p' then up = up + 1 end
    end
    assert(halo == 16 and ink == 2, ('8 halo copies and bold doubling: %d, %d'):format(halo, ink))
    assert(up == 2, 'turned text is drawn a letter at a time')
    local u, p
    for _, o in ipairs(by_op(ops, 'text')) do if o.text == 'U' then u = o elseif o.text == 'p' then p = o end end
    assert(near(u.x, p.x) and p.y < u.y, 'text turned -90 reads upward')
  end)

  -- Records every ImGui call paint() makes.
  local function recorder()
    local calls = {}
    local fake = setmetatable({ DrawFlags_None = 0, DrawFlags_Closed = 1 }, { __index = function(_, name)
      return function(...) calls[#calls + 1] = { name = name, args = table.pack(...) } end
    end })
    return fake, calls
  end

  test('preview paint replays planned ops at the given corner', function()
    local doc = { width = 100, height = 50, shapes = {
      { kind = 'rect', x = 10, y = 10, w = 20, h = 10, fill = '#ff0000', stroke = '#000000' },
      { kind = 'polygon', points = { 0, 0, 10, 0, 5, 8 }, fill = '#00ff00' },
      { kind = 'text', x = 1, y = 20, text = 'Hi' },
    } }
    local fake, calls = recorder()
    draw.paint(fake, 'dl', 'font', draw.plan(doc, 1, measure), 100, 200)
    local names = {}
    for _, c in ipairs(calls) do names[c.name] = (names[c.name] or 0) + 1 end
    assert(names.DrawList_AddRectFilled == 2 and names.DrawList_AddRect == 1)
    assert(names.DrawList_PathLineTo == 3 and names.DrawList_PathFillConcave == 1)
    assert(names.DrawList_AddTextEx == 1)
    local rect
    for _, c in ipairs(calls) do if c.name == 'DrawList_AddRect' then rect = c.args end end
    assert(rect[1] == 'dl' and rect[2] == 110 and rect[3] == 210 and rect[4] == 130 and rect[5] == 220, 'offset by the corner')
    for _, c in ipairs(calls) do
      local listed = false
      for _, n in ipairs(draw.IMGUI_FUNCTIONS) do if n == c.name then listed = true end end
      assert(listed, c.name .. ' is missing from IMGUI_FUNCTIONS')
    end
  end)

  -- Guessed function names only fail when that line runs, which can hang a REAPER run in
  -- a deferred frame. Check every ImGui.Name the panel uses against the installed API.
  test('panel code uses only ImGui functions the 0.10 API has', function()
    package.path = reaper.ImGui_GetBuiltinPath() .. '/?.lua;' .. package.path
    local ImGui = require 'imgui' '0.10'
    local missing = {}
    local function check(name, where)
      if not pcall(function() return ImGui[name] end) then missing[#missing + 1] = where .. ': ' .. name end
    end
    for _, n in ipairs(draw.IMGUI_FUNCTIONS) do check(n, 'imgui_draw.IMGUI_FUNCTIONS') end
    for _, file in ipairs({ 'ui.lua', 'ui_spans.lua', 'ui_contour.lua', 'ui_preview.lua', 'imgui_draw.lua' }) do
      for line in io.lines(bundle .. file) do
        if not line:match('^%s*%-%-') then
          for name in line:gmatch('ImGui%.([%a_][%w_]*)') do check(name, file) end
        end
      end
    end
    assert(#missing == 0, table.concat(missing, ', '))
  end)

  -- -------------------------------------------------------------- ui_preview (pure)

  local sections = { { name = 'Intro', number = 1, start = 0, finish = 20 },
                     { name = 'Verse 1', number = 2, start = 20, finish = 62 },
                     { name = 'Verse 2', number = 5, start = 62, finish = 91 } }

  test('preview sits beside the steps when there is room, else below', function()
    local steps, figure = ui_preview.columns(984, 8)
    assert(steps == ui_preview.STEPS_WIDTH and steps + 8 + figure == 984, 'the two columns fill the tab')
    local least = ui_preview.STEPS_WIDTH + 8 + ui_preview.MIN_WIDTH
    assert(ui_preview.columns(least, 8) and not ui_preview.columns(least - 1, 8))
    assert(not ui_preview.columns(664, 8), 'a 680 px window stacks')
  end)

  test('preview follows the section at the edit cursor', function()
    assert(ui_preview.section_at(sections, 30) == 2 and ui_preview.section_at(sections, 20) == 2)
    assert(ui_preview.section_at(sections, -5) == 1, 'before the first section')
    assert(ui_preview.section_at(sections, 100) == 3, 'after the last section')
    assert(ui_preview.section_at({}, 10) == nil)
  end)

  test('preview covers what the export covers', function()
    local spectrum, over_time = ui_preview.FIGURES.frequency[1], ui_preview.FIGURES.frequency[2]
    local project = { sections = sections }
    local opts, caption = ui_preview.figure_opts(spectrum, project, 2, { panels = 'tiers', cover = 'song' })
    assert(opts.section == 2 and not opts.whole and opts.panels == 'tiers', 'a spectrum is always one section')
    assert(caption == 'Shows Verse 1, the section at the edit cursor.', caption)
    opts = ui_preview.figure_opts(over_time, project, 3, { panels = 'tiers', cover = 'sections' })
    assert(opts.section == 3 and opts.panels == nil, 'frequency over time has no panels choice')
    opts, caption = ui_preview.figure_opts(over_time, project, 3, { cover = 'song' })
    assert(opts.whole and not opts.section and caption:find('whole song'))
    -- From/To are stored as region numbers, so Verse 2 (region 5) is index 3.
    opts, caption = ui_preview.figure_opts(over_time, project, 1, { cover = 'range', from = '2', to = '5' })
    assert(opts.from == 2 and opts.to == 3 and caption == 'Shows Verse 1 to Verse 2, as chosen under Covers.', caption)
    opts = ui_preview.figure_opts(over_time, project, 1, { cover = 'range', from = '5', to = '1' })
    assert(opts.from == 3 and opts.to == 3, 'To never comes before From')
    opts, caption = ui_preview.figure_opts(over_time, { sections = {} }, nil, { cover = 'range' })
    assert(not opts.section and caption:find('Add sections'))
  end)

  -- A song with dynamic levels, a drawn contour and an RDL.
  local function loudness_project()
    local p = fixtures.freq_time_project()
    for i, src in ipairs(p.sources) do
      for j, st in ipairs(src.states) do
        -- The second source plays but has no level yet.
        st.attrs, st.unset = attrs.normalize(i ~= 2 and { dynamic = attrs.DYNAMICS[(i + j) % 6 + 1] } or {})
      end
    end
    p.contour = { fx = 'ok', points = {} }
    for i, pt in ipairs({ { 0, 2 }, { 20, 5 }, { 70, 7 }, { 150, 3 } }) do
      p.contour.points[i] = { time = pt[1], value = pt[2], shape = 0, tension = 0 }
    end
    p.rdl = 5
    p.measured = {}
    for i = 0, 40 do p.measured[#p.measured + 1] = { start = 3 * i, finish = 3 * i + 3, lufs = -30 + i / 4 } end
    for i, sec in ipairs(p.sections) do sec.number = i * 3 end -- region numbers, not positions
    return p
  end

  test('preview builds and plans every figure it offers', function()
    local loud = loudness_project()
    local projects = { space = fixtures.space_project(), frequency = fixtures.freq_time_project(),
                       loudness = loud, contour = loud }
    -- The stereo figure needs positions; a moving span makes a slanted outline.
    local stereo = fixtures.stereo_project('measures')
    for kind, figs in pairs(ui_preview.FIGURES) do
      for _, fig in ipairs(figs) do
        local project = fig.key == 'stereo' and stereo or projects[kind]
        for _, settings in ipairs({ { panels = 'single', cover = 'sections' }, { panels = 'tiers', cover = 'song' } }) do
          for at = 1, #project.sections do
            local opts = ui_preview.figure_opts(fig, project, at, settings)
            local doc = fig.build(project, opts)
            assert(shapes.validate(doc))
            local scale = draw.fit(doc.width, doc.height, 640, ui_preview.MAX_HEIGHT)
            local ops = draw.plan(doc, scale, measure)
            assert(#ops > 10, fig.key .. ' draws something')
            for _, o in ipairs(ops) do
              for _, k in ipairs({ 'x', 'y', 'x0', 'x1', 'y0', 'y1', 'x2', 'y2' }) do
                if o[k] then assert(finite(o[k]) and o[k] > -50 and o[k] < 700, fig.key .. ' op outside the preview') end
              end
            end
          end
        end
      end
    end
  end)

  test('contour export thumbnail slides between levels, like the figure', function()
    local fake, calls = recorder()
    fake.GetCursorScreenPos = function() return 0, 0 end
    local ui_contour = dofile(bundle .. 'ui_contour.lua')
    ui_contour.new(reaper, fake, 'ctx', {}).thumbnail(64, 48)
    local x, y, sloped, level = nil, nil, 0, 0
    for _, c in ipairs(calls) do
      local a = c.args
      if c.name == 'DrawList_AddLine' and a[7] == 1.5 then -- the contour; guides are thinner
        assert(not x or (near(a[2], x) and near(a[3], y)), 'one unbroken line')
        assert(not near(a[2], a[4]), 'no upright stair risers')
        if near(a[3], a[5]) then level = level + 1 else sloped = sloped + 1 end
        x, y = a[4], a[5]
      end
    end
    assert(sloped >= 2 and level >= 1, ('%d sloped, %d level segments'):format(sloped, level))
  end)

  -- -------------------------------------------------------------- ui_preview (drawn)

  -- Runs the real preview against a stand-in ImGui and a stand-in project whose settings
  -- live in a table. show(kind, project) draws one frame and returns the doc the figure was
  -- last built from (nil if the preview wasn't drawn) and the text on screen; builds()
  -- counts rebuilds.
  local function with_preview(fn)
    local stored, cursor, width = {}, 0, 1184
    local r = {
      GetMasterTrack = function() return 'master' end,
      GetSetMediaTrackInfo_String = function(_, key, value, set)
        if set then stored[key] = value end
        return true, stored[key] or ''
      end,
      GetProjExtState = function(_, _, key) local v = stored[key]; return v and 1 or 0, v or '' end,
      SetProjExtState = function(_, _, key, v) stored[key] = v end,
      GetCursorPositionEx = function() return cursor end,
    }
    local texts = {}
    local known = {
      GetContentRegionAvail = function() return width, 700 end,
      GetStyleVar = function() return 8 end,
      GetTextLineHeightWithSpacing = function() return 17 end,
      GetFontSize = function() return 13 end,
      GetScrollMaxY = function() return 0 end,
      GetCursorPosY = function() return 0 end,
      GetCursorScreenPos = function() return 0, 0 end,
      CalcTextSize = function(_, text) return 7 * #text, 13 end,
      IsRectVisible = function() return true end,
      BeginChild = function() return true end,
      CollapsingHeader = function() return true end,
      RadioButton = function(_, label) texts[#texts + 1] = label; return false end,
      Text = function(_, text) texts[#texts + 1] = text end,
      TextDisabled = function(_, text) texts[#texts + 1] = text end,
    }
    local ImGui = setmetatable(known, { __index = function(_, name)
      if name:match('_') and not name:match('^DrawList_') then return 0 end -- a constant
      return function() end
    end })
    local last, count, originals = {}, 0, {}
    for kind, figs in pairs(ui_preview.FIGURES) do
      for _, fig in ipairs(figs) do
        local build = fig.build
        originals[fig] = build
        fig.build = function(project, opts)
          count = count + 1
          last[kind] = build(project, opts)
          return last[kind]
        end
      end
    end
    local smoke = MIX_DIAGRAMS_SMOKE
    MIX_DIAGRAMS_SMOKE = { previews = {} }
    local preview = ui_preview.new(r, ImGui, 'ctx')
    local t = { r = r, stored = stored }
    function t.cursor(at) cursor = at end
    function t.width(w) width = w end
    function t.figure(i) MIX_DIAGRAMS_SMOKE.preview_figure = i end
    function t.builds() return count end
    function t.show(kind, project)
      texts = {}
      local steps = 0
      preview.layout(kind, 0, project, function() steps = steps + 1 end)
      assert(steps == 1, 'the steps are drawn once')
      for key, v in pairs(MIX_DIAGRAMS_SMOKE.previews) do assert(type(v) == 'number', key .. ': ' .. v) end
      return last[kind], table.concat(texts, '\n')
    end
    local ok, err = pcall(fn, t)
    MIX_DIAGRAMS_SMOKE = smoke
    for fig, build in pairs(originals) do fig.build = build end
    if not ok then error(err, 0) end
  end

  -- The figure as the export writes it: the options actions.EXPORTS reads from the project,
  -- through the layout's own build_all.
  local function exported(t, project, action, layout, at)
    local opts
    for _, e in ipairs(actions.EXPORTS) do
      if e.action == action then opts = e.options and e.options(t.r, 0, project) or {} end
    end
    local figs = dofile(bundle .. layout).build_all(project, opts)
    return svg.render((figs[at] or figs[1]).doc)
  end

  local LOUDNESS = { { 'loudness', 'export_loudness', 'layout_loudness_balance.lua' },
                     { 'contour', 'export_contour', 'layout_dynamic_contour.lua' } }

  test('loudness previews match their exports for every saved choice', function()
    with_preview(function(t)
      local project = loudness_project()
      project.sources[1].hide_loudness = true
      local secs = project.sections
      local figures = { LOUDNESS[1], LOUDNESS[2],
        { 'space', 'export_stereo', 'layout_stereo_time.lua', 2 },
        { 'frequency', 'export_frequency_time', 'layout_freq_time.lua', 2 } }
      for _, f in ipairs(figures) do
        local kind, action, layout = f[1], f[2], f[3]
        t.figure(f[4] or 1)
        local prefix = ui_preview.FIGURES[kind][f[4] or 1].cover
        local seen = {}
        for _, cover in ipairs({ false, 'song', 'range', 'sections' }) do
          t.stored[prefix .. '_cover'] = cover or nil
          t.stored[prefix .. '_from'] = tostring(secs[2].number)
          t.stored[prefix .. '_to'] = tostring(secs[3].number)
          for _, panels in ipairs({ 'single', 'tiers' }) do
            t.stored[prefix == 'stereo_time' and 'stereo_panels' or 'loudness_panels'] = panels
            for at, sec in ipairs(secs) do
              t.cursor(sec.start + 1)
              local got = svg.render((t.show(kind, project)))
              assert(got == exported(t, project, action, layout, at),
                ('%s, cover %s, panels %s, section %d differs from its export'):format(kind, tostring(cover), panels, at))
              seen[got] = true
            end
          end
        end
        local n = 0
        for _ in pairs(seen) do n = n + 1 end
        assert(n > #secs, kind .. ': the choices change the figure')
      end
    end)
  end)

  test('loudness previews start on the whole song and leave out hidden sources', function()
    with_preview(function(t)
      local project = loudness_project()
      for _, f in ipairs(LOUDNESS) do
        local doc, text = t.show(f[1], project)
        assert(doc.title:find('Whole song') and text:find('Shows the whole song', 1, true), text)
      end
      local name = project.sources[1].name
      local function draws(doc)
        for _, s in ipairs(doc.shapes) do if s.id == 'source:' .. name then return true end end
      end
      assert(draws(t.show('loudness', project)))
      project = loudness_project() -- the panel re-reads the project after a change
      project.sources[1].hide_loudness = true
      assert(not draws(t.show('loudness', project)))
    end)
    local project = loudness_project()
    for _, s in ipairs(project.sources) do s.hide_loudness = true end
    local doc = ui_preview.build(ui_preview.FIGURES.loudness[1], project, { whole = true })
    assert(svg.render(doc):find('Every source is left out', 1, true))
  end)

  test('loudness previews rebuild only when the project or a setting changes', function()
    with_preview(function(t)
      local project = loudness_project()
      for _, f in ipairs(LOUDNESS) do
        local kind, prefix = f[1], f[1]
        t.stored[prefix .. '_cover'] = nil
        local n = t.builds()
        for i = 1, 20 do t.cursor(i * 8); t.show(kind, project) end
        assert(t.builds() == n + 1, 'the cursor moving must not rebuild a whole-song figure')
        t.width(900); t.show(kind, project); t.width(1184); t.show(kind, project)
        assert(t.builds() == n + 1, 'resizing only re-plans')
        t.stored[prefix .. '_cover'] = 'sections'
        t.cursor(project.sections[1].start + 1); t.show(kind, project)
        t.cursor(project.sections[1].start + 2); t.show(kind, project)
        assert(t.builds() == n + 2, 'once for the new Covers choice')
        t.cursor(project.sections[2].start + 1); t.show(kind, project); t.show(kind, project)
        assert(t.builds() == n + 3, 'once for the next section')
        project = loudness_project()
        t.show(kind, project); t.show(kind, project)
        assert(t.builds() == n + 4, 'once for a changed project')
      end
    end)
  end)

  test('loudness previews say what to do when there is little to draw', function()
    with_preview(function(t)
      local function says(doc, what) assert(svg.render(doc):find(what, 1, true), 'expected: ' .. what) end
      for _, w in ipairs({ 1184, 660 }) do -- beside and below the steps
        t.width(w)
        local empty = { sections = {}, sources = {}, tiers = {}, timebase = 'time' }
        says(t.show('contour', empty), 'Create the dynamic contour track')
        empty = { sections = {}, sources = {}, tiers = {}, timebase = 'time', contour = { fx = 'ok', points = {} } }
        says(t.show('contour', empty), 'Draw the contour')
        local points = loudness_project().contour.points
        empty = { sections = {}, sources = {}, tiers = {}, timebase = 'time', contour = { fx = 'ok', points = { points[1] } } }
        says(t.show('contour', empty), 'Add sections')
        empty = { sections = {}, sources = {}, tiers = {}, timebase = 'time', contour = { fx = 'ok', points = points } }
        local doc, text = t.show('contour', empty)
        assert(doc.no_rdl and text:find('Add sections to preview one at a time', 1, true), 'a contour needs no sources or sections')

        local n = t.builds()
        t.show('loudness', empty)
        assert(t.builds() == n, 'without sources, Each source shows only its first step')

        local bare = loudness_project()
        bare.sections = {}
        for _, s in ipairs(bare.sources) do s.states = {} end
        says(t.show('loudness', bare), 'Add sections and sources')
        bare = loudness_project()
        for _, s in ipairs(bare.sources) do s.states = {} end
        says(t.show('loudness', bare), 'No source plays here yet')
        local unset = loudness_project()
        unset.sections = {}
        for _, s in ipairs(unset.sources) do
          for _, st in ipairs(s.states) do st.attrs, st.unset = attrs.normalize({}) end
        end
        doc = t.show('loudness', unset)
        says(doc, 'No dynamic level set for: ')
        assert(#doc.missing == #unset.sources and shapes.validate(doc))
      end
    end)
  end)
end
