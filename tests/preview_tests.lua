-- Tests for the live preview: imgui_draw.lua (pure planning, and paint against a recorder)
-- and ui_preview.lua's pure parts. Run_tests.lua runs this file:
--   dofile(testdir .. 'preview_tests.lua')(test, bundle, fixtures)
-- fixtures: {space_project = fn, stereo_project = fn, freq_time_project = fn}.
return function(test, bundle, fixtures)
  local draw = dofile(bundle .. 'imgui_draw.lua')
  local ui_preview = dofile(bundle .. 'ui_preview.lua')
  local shapes = dofile(bundle .. 'shapes.lua')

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

  test('preview builds and plans every figure it offers', function()
    local projects = { space = fixtures.space_project(), frequency = fixtures.freq_time_project() }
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
end
