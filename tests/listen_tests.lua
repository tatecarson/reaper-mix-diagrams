-- Tests for "Listen in parts": mus109_listen_in_parts.jsfx, measured by running test tones
-- through it in REAPER, and listen.lua, which keeps it in Monitoring FX. Run_tests.lua
-- runs this file:
--   dofile(testdir .. 'listen_tests.lua')(test, bundle, fixtures)
-- fixtures: {tmpdir, in_scratch_project = fn, note = fn(line)}. note() writes an INFO line
-- into the results with a measured number.
return function(test, bundle, fixtures)
  local r = reaper
  local listen = dofile(bundle .. 'listen.lua')
  local model = dofile(bundle .. 'model.lua')
  local tmpdir, in_scratch_project, note = fixtures.tmpdir, fixtures.in_scratch_project, fixtures.note
  local RATE = 48000

  local function read_file(path)
    local f = assert(io.open(path, 'rb'))
    local text = f:read('a')
    f:close()
    return text
  end

  -- ------------------------------------------------------------ tones and measuring

  -- A 32-bit float stereo WAV. left(t) and right(t) give the samples.
  local function write_wav(path, seconds, left, right)
    local parts = {}
    for i = 0, math.floor(seconds * RATE) - 1 do
      local t = i / RATE
      parts[#parts + 1] = string.pack('<ff', left(t), right(t))
    end
    local data = table.concat(parts)
    local f = assert(io.open(path, 'wb'))
    f:write('RIFF', string.pack('<I4', 36 + #data), 'WAVEfmt ',
      string.pack('<I4I2I2I4I4I2I2', 16, 3, 2, RATE, RATE * 8, 8, 32), 'data', string.pack('<I4', #data), data)
    f:close()
  end

  -- The two channels of a stereo WAV that REAPER wrote (16 or 24 bit, or float).
  local function read_wav(path)
    local text = read_file(path)
    local at, format, data, size = 13
    while at + 8 <= #text do
      local id, n = string.unpack('<c4I4', text, at)
      if id == 'fmt ' then
        local tag, channels, rate, _, _, bits = string.unpack('<I2I2I4I4I2I2', text, at + 8)
        format = { tag = tag, channels = channels, rate = rate, bits = bits }
      elseif id == 'data' then
        data, size = at + 8, n
      end
      at = at + 8 + n + n % 2
    end
    assert(format and data and format.channels == 2 and format.rate == RATE, 'unexpected WAV ' .. path)
    local bytes = format.bits // 8
    local float = format.bits == 32 and format.tag ~= 1
    local scale = float and 1 or 2 ^ (format.bits - 1)
    local kind = float and '<f' or '<i' .. bytes
    local left, right = {}, {}
    for i = 0, size // (2 * bytes) - 1 do
      local p = data + i * 2 * bytes
      left[i + 1] = string.unpack(kind, text, p) / scale
      right[i + 1] = string.unpack(kind, text, p + bytes) / scale
    end
    return left, right
  end

  local function sine(hz, amp)
    return function(t) return amp * math.sin(2 * math.pi * hz * t) end
  end
  local function sum(...)
    local fns = { ... }
    return function(t)
      local v = 0
      for _, fn in ipairs(fns) do v = v + fn(t) end
      return v
    end
  end

  -- The amplitude of the hz part of samples, over `seconds` from `from`. Over a whole
  -- second, different whole-number frequencies don't leak into each other.
  local function amplitude(samples, hz, from, seconds)
    local first, n = math.floor((from or 0.5) * RATE), math.floor((seconds or 1) * RATE)
    assert(#samples >= first + n, ('only %d samples'):format(#samples))
    local re, im, step = 0, 0, 2 * math.pi * hz / RATE
    for i = first, first + n - 1 do
      local v = samples[i + 1]
      re = re + v * math.cos(step * i)
      im = im + v * math.sin(step * i)
    end
    return 2 * math.sqrt(re * re + im * im) / n
  end

  local function peak(samples, from, to)
    local p = 0
    for i = from or 1, to or #samples do p = math.max(p, math.abs(samples[i])) end
    return p
  end

  local function differ(a, b, from, to)
    local d = 0
    for i = from or 1, to or math.min(#a, #b) do d = math.max(d, math.abs(a[i] - b[i])) end
    return d
  end

  -- Run a WAV through the effect on a track with "Item: Apply track FX to items", which
  -- renders through the same code as Monitoring FX, without a dialog. setup(tr, fx) sets
  -- the effect before it runs. Returns the two output channels.
  local function through(proj, input, seconds, setup)
    local ok, err = model.install_fx(r, listen.FX_FILE)
    assert(ok, err)
    r.GetSetProjectInfo(proj, 'PROJECT_SRATE', RATE, true)
    r.GetSetProjectInfo(proj, 'PROJECT_SRATE_USE', 1, true)
    local at = r.CountTracks(proj)
    r.InsertTrackAtIndex(at, false)
    local tr = r.GetTrack(proj, at)
    local item = r.AddMediaItemToTrack(tr)
    local take = r.AddTakeToMediaItem(item)
    r.SetMediaItemTake_Source(take, r.PCM_Source_CreateFromFile(input))
    r.SetMediaItemInfo_Value(item, 'D_LENGTH', seconds)
    r.SetMediaItemInfo_Value(item, 'D_FADEINLEN', 0)
    r.SetMediaItemInfo_Value(item, 'D_FADEOUTLEN', 0)
    local fx = r.TrackFX_AddByName(tr, listen.FX_NAME, false, -1)
    assert(fx >= 0, 'REAPER could not load the effect')
    setup(tr, fx)
    r.SelectAllMediaItems(proj, false)
    r.SetMediaItemSelected(item, true)
    r.Main_OnCommand(40209, 0)
    assert(r.CountTakes(item) == 2, 'the effect was not applied')
    local path = r.GetMediaSourceFileName(r.GetMediaItemTake_Source(r.GetActiveTake(item)), '')
    local left, right = read_wav(path)
    r.DeleteTrack(tr)
    os.remove(path)
    return left, right
  end

  local function choose(band, signal)
    return function(tr, fx)
      r.TrackFX_SetParam(tr, fx, listen.BAND_PARAM, band)
      r.TrackFX_SetParam(tr, fx, listen.SIGNAL_PARAM, signal)
    end
  end

  local function input(name) return ('%slisten-%s-%d.wav'):format(tmpdir, name, os.time()) end

  -- ------------------------------------------------------------ the effect's sliders

  test('listen.lua names the bands and signals as the JSFX sliders do', function()
    local jsfx = read_file(bundle .. listen.FX_FILE)
    assert(jsfx:find('<0,10,1{Full range,' .. table.concat(listen.BANDS, ',') .. '}>', 1, true), 'band names differ')
    local signals = {}
    for _, s in ipairs(listen.SIGNALS) do signals[#signals + 1] = s:sub(1, 1):upper() .. s:sub(2) end
    assert(jsfx:find('<0,4,1{Stereo,' .. table.concat(signals, ',') .. '}>', 1, true), 'signal names differ')
    assert(listen.describe(0, 0) == nil)
    assert(listen.describe(5, 0) == '500 Hz band')
    assert(listen.describe(0, 2) == 'side only')
    assert(listen.describe(10, 4) == '16 kHz band, right only')
  end)

  -- ------------------------------------------------------------ measured bands

  -- Every band's centre and edge, as whole numbers so a one-second window separates them.
  local TONES = { 32, 44, 63, 89, 125, 177, 250, 354, 500, 707, 1000, 1414, 2000, 2828, 4000, 5657, 8000,
                  11314, 16000 }
  local CENTRES = { 32, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 }

  -- The gain in dB an 8th-order Butterworth band gives a tone, as a digital (bilinear)
  -- filter at RATE. The lowest band has no highpass and the highest no lowpass.
  local function expected(band, hz)
    if band == 0 then return 0 end
    local centre = band == 1 and 31.5 or band == 2 and 63 or 125 * 2 ^ (band - 3)
    local function w(f) return math.tan(math.pi * f / RATE) end
    local db = 0
    if band >= 2 then db = db - 10 * math.log(1 + (w(centre / math.sqrt(2)) / w(hz)) ^ 16, 10) end
    if band <= 9 then db = db - 10 * math.log(1 + (w(hz) / w(centre * math.sqrt(2))) ^ 16, 10) end
    return db
  end

  in_scratch_project('each listen band passes its own octave and cuts the others', function(proj)
    local parts = {}
    for _, hz in ipairs(TONES) do parts[#parts + 1] = sine(hz, 0.05) end
    local all = sum(table.unpack(parts))
    local path = input('tones')
    write_wav(path, 2, all, all)
    local bad = {}
    for band = 0, 10 do
      local left, right = through(proj, path, 2, choose(band, 0))
      assert(differ(left, right) < 1e-4, 'left and right differ for the same input')
      local heard = {}
      for _, hz in ipairs(TONES) do
        local db = 20 * math.log(amplitude(left, hz) / 0.05 + 1e-12, 10)
        heard[hz] = db
        local want = expected(band, hz)
        if want > -50 and math.abs(db - want) > 0.5 or want <= -50 and db > -48 then
          bad[#bad + 1] = ('%s at %d Hz: %.1f dB, expected %.1f'):format(listen.BANDS[band] or 'full', hz, db, want)
        end
      end
      if band > 0 then
        local own = heard[CENTRES[band]]
        assert(own > -0.6 and own < 0.1, ('%s band at its own centre: %.2f dB'):format(listen.BANDS[band], own))
        local beside = {}
        for _, other in ipairs({ band - 1, band + 1 }) do
          if CENTRES[other] then
            local db = heard[CENTRES[other]]
            assert(db < -20, ('%s band an octave away, at %d Hz: %.1f dB'):format(listen.BANDS[band], CENTRES[other], db))
            beside[#beside + 1] = ('%d Hz %.1f dB'):format(CENTRES[other], db)
          end
        end
        note(('%s band: centre %.2f dB; neighbours %s'):format(listen.BANDS[band], own, table.concat(beside, ', ')))
      end
    end
    os.remove(path)
    assert(#bad == 0, table.concat(bad, '; '))
  end)

  -- ------------------------------------------------------------ measured signals

  -- Left holds 400 Hz, right holds 700 Hz, and both hold 1000 Hz.
  local LEFT = sum(sine(400, 0.4), sine(1000, 0.3))
  local RIGHT = sum(sine(700, 0.4), sine(1000, 0.3))

  in_scratch_project('listen mid, side, left and right play in both ears, and stereo stays put', function(proj)
    local path = input('signals')
    write_wav(path, 2, LEFT, RIGHT)
    -- {400, 700, 1000} in the left ear, then the right ear.
    local want = {
      stereo = { { 0.4, 0, 0.3 }, { 0, 0.4, 0.3 } },
      mid = { { 0.2, 0.2, 0.3 }, { 0.2, 0.2, 0.3 } },
      side = { { 0.2, 0.2, 0 }, { 0.2, 0.2, 0 } },
      left = { { 0.4, 0, 0.3 }, { 0.4, 0, 0.3 } },
      right = { { 0, 0.4, 0.3 }, { 0, 0.4, 0.3 } },
    }
    local names = { [0] = 'stereo', table.unpack(listen.SIGNALS) }
    for signal = 0, 4 do
      local name = names[signal]
      local left, right = through(proj, path, 2, choose(0, signal))
      local got = {}
      for ear, samples in ipairs({ left, right }) do
        got[ear] = {}
        for i, hz in ipairs({ 400, 700, 1000 }) do
          got[ear][i] = amplitude(samples, hz)
          assert(math.abs(got[ear][i] - want[name][ear][i]) < 0.002,
            ('%s, %s ear, %d Hz: %.4f, expected %.4f'):format(name, ear == 1 and 'left' or 'right', hz,
              got[ear][i], want[name][ear][i]))
        end
      end
      if name ~= 'stereo' then assert(differ(left, right) < 1e-6, name .. ' is not the same in both ears') end
      note(('%s: left ear 400/700/1000 Hz %.3f %.3f %.3f, right ear %.3f %.3f %.3f'):format(name,
        got[1][1], got[1][2], got[1][3], got[2][1], got[2][2], got[2][3]))
    end
    os.remove(path)
  end)

  in_scratch_project('a listen band and signal combine', function(proj)
    local path = input('combine')
    -- Side holds 1000 and 200 Hz; 1100 Hz is in the middle.
    write_wav(path, 2, sum(sine(1000, 0.3), sine(200, 0.3), sine(1100, 0.2)),
      sum(sine(1000, -0.3), sine(200, -0.3), sine(1100, 0.2)))
    local left, right = through(proj, path, 2, choose(6, 2))
    assert(math.abs(amplitude(left, 1000) - 0.3) < 0.005, 'the side tone in the band is gone')
    assert(amplitude(left, 200) < 0.001, 'the side tone below the band came through')
    assert(amplitude(left, 1100) < 0.001, 'the middle tone came through')
    assert(differ(left, right) < 1e-6)
    os.remove(path)
  end)

  in_scratch_project('listen side of a mono track is silent', function(proj)
    local path = input('mono')
    write_wav(path, 2, LEFT, LEFT)
    local left, right = through(proj, path, 2, choose(0, 2))
    assert(peak(left, RATE // 2) < 1e-4 and peak(right, RATE // 2) < 1e-4, 'side of a mono track: '
      .. peak(left, RATE // 2))
    os.remove(path)
  end)

  in_scratch_project('listen on full range and stereo leaves the sound untouched', function(proj)
    local path = input('untouched')
    write_wav(path, 1, LEFT, RIGHT)
    local left, right = through(proj, path, 1, choose(0, 0))
    local d = 0
    for i = 1, RATE do
      local t = (i - 1) / RATE
      d = math.max(d, math.abs(left[i] - LEFT(t)), math.abs(right[i] - RIGHT(t)))
    end
    assert(d < 1e-6, 'changed by ' .. d)
    os.remove(path)
  end)

  -- ------------------------------------------------------------ the bars in the window

  in_scratch_project('listen measures each band of the chosen signal for its bars', function(proj)
    local path = input('meter')
    -- 32 and 500 Hz in the middle, 4000 and 16000 Hz only in the side. The tones fade in
    -- and out, because a sudden start or stop spreads into every band.
    local function faded(fn)
      return function(t) return fn(t) * math.min(1, t / 0.2, (2 - t) / 0.2) end
    end
    write_wav(path, 2, faded(sum(sine(32, 0.2), sine(500, 0.25), sine(4000, 0.25), sine(16000, 0.1))),
      faded(sum(sine(32, 0.2), sine(500, 0.25), sine(4000, -0.25), sine(16000, -0.1))))
    r.gmem_attach('MUS109ListenInParts')
    -- The dB each bar should show: {band row, amplitude of its tone}.
    local middle = { [1] = 0.2, [5] = 0.25 }
    local side = { [8] = 0.25, [10] = 0.1 }
    local all = { [1] = 0.2, [5] = 0.25, [8] = 0.25, [10] = 0.1 }
    for _, case in ipairs({ { 'stereo', 0, 0, all }, { 'mid', 0, 1, middle }, { 'side', 0, 2, side },
                            -- Listening to one band still shows the others.
                            { 'stereo on the 500 Hz band', 5, 0, all } }) do
      local name, band, signal, want = table.unpack(case)
      for i = 0, 9 do r.gmem_write(i, -200) end
      r.gmem_write(10, 0)
      through(proj, path, 2, choose(band, signal))
      assert(r.gmem_read(10) >= 20, 'looked ' .. r.gmem_read(10) .. ' times')
      local got = {}
      for row = 1, 10 do
        local db = r.gmem_read(row - 1)
        got[#got + 1] = ('%.0f'):format(db)
        if want[row] then
          local expect = 20 * math.log(want[row], 10)
          assert(math.abs(db - expect) < 1, ('%s, %s bar: %.1f dB, expected %.1f'):format(name,
            listen.BANDS[row], db, expect))
        else
          -- The 63 Hz bar hears a little of a 32 Hz tone: the two bands are a few
          -- frequency steps apart.
          assert(db < (row == 2 and -40 or -55), ('%s, %s bar: %.1f dB for no tone'):format(name,
            listen.BANDS[row], db))
        end
      end
      note(('bars, %s: %s dB'):format(name, table.concat(got, ' ')))
    end
    os.remove(path)
  end)

  -- ------------------------------------------------------------ switching and ceiling

  in_scratch_project('switching what listen plays neither clicks nor bursts', function(proj)
    -- Frequencies and times chosen so that no switch lands on a zero crossing.
    local low_l, high_l, low_r, high_r = 0.25, 0.25, 0.15, 0.2
    local path = input('switching')
    write_wav(path, 6, sum(sine(53, low_l), sine(997, high_l)), sum(sine(53, low_r), sine(997, high_r)))
    local plan = { -- time, band, signal
      { 0, 0, 0 }, { 0.5013, 6, 0 }, { 1.0037, 2, 0 }, { 1.5071, 0, 0 }, { 2.0029, 0, 2 }, { 2.5043, 9, 3 },
      -- Choices closer together than one switch takes.
      { 3.0017, 0, 4 }, { 3.0311, 6, 1 }, { 3.0622, 2, 0 }, { 3.0931, 1, 0 },
      { 3.5059, 10, 1 }, { 4.0083, 0, 0 }, { 4.5011, 6, 0 }, { 5.0047, 0, 0 },
    }
    local left, right = through(proj, path, 6, function(tr, fx)
      for param = 0, 1 do
        local env = r.GetFXEnvelope(tr, fx, param, true)
        for _, p in ipairs(plan) do r.InsertEnvelopePoint(env, p[1], p[2 + param], 1, 0, false, true) end
        r.Envelope_SortPoints(env)
      end
    end)
    -- The steepest the input gets, which nothing filtered or crossfaded from it exceeds by
    -- much. A click is a jump many times this.
    local steepest = 2 * math.pi * (low_l * 53 + high_l * 997) / RATE
    local worst, at = 0, 0
    for _, samples in ipairs({ left, right }) do
      for i = 2, math.floor(5.9 * RATE) do
        local d = math.abs(samples[i] - samples[i - 1])
        if d > worst then worst, at = d, i / RATE end
      end
    end
    local loudest = math.max(peak(left), peak(right))
    note(('switching: largest step %.4f (input %.4f), peak %.3f (input %.3f)'):format(worst, steepest, loudest,
      low_l + high_l))
    assert(worst < 1.1 * steepest, ('a jump of %.4f at %.3f s (input steps at most %.4f)'):format(worst, at, steepest))
    assert(loudest <= (low_l + high_l) * 1.02, 'a burst: peak ' .. loudest)
    -- The switches did happen.
    assert(amplitude(left, 53, 0.75, 0.2) < 0.02 and amplitude(left, 997, 0.75, 0.2) > 0.2, '1 kHz band')
    assert(amplitude(left, 997, 1.25, 0.2) < 0.02 and amplitude(left, 53, 1.25, 0.2) > 0.2, '63 Hz band')
    assert(math.abs(amplitude(left, 997, 2.25, 0.2) - (high_l - high_r) / 2) < 0.01, 'side')
    assert(math.abs(amplitude(left, 997, 4.25, 0.2) - high_l) < 0.01
      and math.abs(amplitude(right, 997, 4.25, 0.2) - high_r) < 0.01, 'back to stereo')
    os.remove(path)
  end)

  in_scratch_project('listen never comes out above full scale while filtering', function(proj)
    -- A square wave just under full scale: its fundamental alone, which the 125 Hz band
    -- passes, is above full scale.
    local path = input('square')
    local function square(t) return (t * 100) % 1 < 0.5 and 0.99 or -0.99 end
    write_wav(path, 2, square, square)
    local left = through(proj, path, 2, choose(3, 0))
    local fundamental, third = amplitude(left, 100), amplitude(left, 300)
    note(('ceiling: peak %.4f, 100 Hz %.3f, 300 Hz %.4f'):format(peak(left), fundamental, third))
    assert(peak(left) <= 1.000001, 'peak ' .. peak(left))
    assert(fundamental > 0.85 and fundamental < 1.02, 'fundamental ' .. fundamental)
    -- Turned down, not clipped off: clipping would put a strong third harmonic back.
    assert(third < 0.015, 'third harmonic ' .. third)
    os.remove(path)
  end)

  in_scratch_project('a saved listen choice comes back as the whole mix', function(proj)
    -- The same restore happens to Monitoring FX when REAPER starts.
    local ok, err = model.install_fx(r, listen.FX_FILE)
    assert(ok, err)
    r.InsertTrackAtIndex(0, false)
    local tr = r.GetTrack(proj, 0)
    local fx = r.TrackFX_AddByName(tr, listen.FX_NAME, false, -1)
    choose(5, 2)(tr, fx)
    assert(r.TrackFX_GetParam(tr, fx, 0) == 5 and r.TrackFX_GetParam(tr, fx, 1) == 2)
    local _, path = r.EnumProjects(-1)
    r.Main_SaveProject(proj, false)
    assert(read_file(path):find('\n%s+5 2 '), 'the choice was not saved, so nothing was restored')
    r.Main_openProject('noprompt:' .. path)
    tr = r.GetTrack(r.EnumProjects(-1), 0)
    assert(r.TrackFX_GetCount(tr) == 1)
    assert(r.TrackFX_GetParam(tr, 0, 0) == 0 and r.TrackFX_GetParam(tr, 0, 1) == 0,
      ('came back as band %g, signal %g'):format(r.TrackFX_GetParam(tr, 0, 0), r.TrackFX_GetParam(tr, 0, 1)))
  end)

  -- ------------------------------------------------------------ installing

  test('a listen effect that cannot be written whole is not installed', function()
    -- A resource folder of its own, so the installed effect is left alone.
    local fake = setmetatable({ GetResourcePath = function() return tmpdir .. 'listen-full-disk' end },
      { __index = r })
    local path = model.fx_path(fake, listen.FX_FILE)
    local real_open = io.open
    local function open_fails(write_ok, close_ok)
      local closed = false
      io.open = function(p, mode)
        if p ~= path or mode ~= 'wb' then return real_open(p, mode) end
        return {
          write = function(file) if write_ok then return file end return nil, 'No space left on device' end,
          close = function() closed = true if close_ok then return true end return nil, 'No space left on device' end,
        }
      end
      local ran, ok, err = pcall(model.install_fx, fake, listen.FX_FILE)
      io.open = real_open
      assert(ran, ok)
      assert(not ok and tostring(err):find('No space', 1, true), 'reported as installed: ' .. tostring(err))
      assert(closed, 'the file was left open')
    end
    open_fails(false, true)
    open_fails(true, false)
  end)

  -- ------------------------------------------------------------ Monitoring FX

  in_scratch_project('listen goes into Monitoring FX, out of the project and the render', function(proj)
    local master = r.GetMasterTrack(proj)
    assert(#listen.instances(r) == 0, 'Monitoring FX already holds the effect')
    local others = r.TrackFX_GetRecCount(master)
    local path = input('render')
    local two = sum(sine(500, 0.25), sine(5000, 0.25))
    write_wav(path, 2, two, two)
    r.InsertTrackAtIndex(0, false)
    local tr = r.GetTrack(proj, 0)
    local item = r.AddMediaItemToTrack(tr)
    r.SetMediaItemTake_Source(r.AddTakeToMediaItem(item), r.PCM_Source_CreateFromFile(path))
    r.SetMediaItemInfo_Value(item, 'D_LENGTH', 2)
    r.Main_SaveProject(proj, false)
    local changes, undo = r.GetProjectStateChangeCount(proj), r.Undo_CanUndo2(proj)

    local fx = listen.add(r)
    local ok, err = pcall(function()
      assert(fx and listen.add(r) == fx and #listen.instances(r) == 1, 'added once')
      assert(r.TrackFX_GetRecCount(master) == others + 1 and r.TrackFX_GetCount(master) == 0,
        'not in Monitoring FX')
      assert(listen.filtering(r) == nil, 'starts on the whole mix')
      r.TrackFX_SetParam(master, fx, listen.BAND_PARAM, 5)
      r.TrackFX_SetParam(master, fx, listen.SIGNAL_PARAM, 2)
      assert(listen.filtering(r) == '500 Hz band, side only', tostring(listen.filtering(r)))
      r.TrackFX_SetEnabled(master, fx, false)
      assert(listen.filtering(r) == nil, 'a bypassed effect filters nothing')
      listen.add(r)
      assert(r.TrackFX_GetEnabled(master, fx), 'the button switches it back on')
      -- REAPER's MONITOR FX button bypasses the whole chain.
      r.Main_OnCommand(listen.BYPASS_ACTION, 0)
      assert(r.GetToggleCommandState(listen.BYPASS_ACTION) == 1 and listen.filtering(r) == nil,
        'a bypassed Monitoring FX chain filters nothing')
      local opened_bypassed, said = listen.open(r)
      assert(opened_bypassed and said:find('was bypassed', 1, true), 'the button does not say: ' .. tostring(said))
      assert(r.GetToggleCommandState(listen.BYPASS_ACTION) == 0 and listen.filtering(r), 'the button lifts the bypass')
      -- A second copy, added by hand: with both filtering, say so rather than name one.
      local other = r.TrackFX_AddByName(master, listen.FX_NAME, true, -1)
      other = other & 0x1000000 ~= 0 and other or 0x1000000 + other
      assert(#listen.instances(r) == 2, 'no second copy')
      assert(listen.filtering(r) == '500 Hz band, side only', 'one copy filters: ' .. tostring(listen.filtering(r)))
      r.TrackFX_SetParam(master, other, listen.SIGNAL_PARAM, 3)
      assert(listen.filtering(r) == 'by 2 copies', 'two copies filter: ' .. tostring(listen.filtering(r)))
      r.TrackFX_SetParam(master, fx, listen.BAND_PARAM, 0)
      r.TrackFX_SetParam(master, fx, listen.SIGNAL_PARAM, 0)
      assert(listen.filtering(r) == 'left only', 'the second copy alone: ' .. tostring(listen.filtering(r)))
      r.TrackFX_SetParam(master, fx, listen.BAND_PARAM, 5)
      assert(listen.normal(r) and listen.filtering(r) == nil, 'back to normal resets every copy')
      r.TrackFX_Delete(master, other)
      r.TrackFX_SetParam(master, fx, listen.BAND_PARAM, 5)
      assert(listen.normal(r) and listen.filtering(r) == nil, 'back to normal')
      local opened, msg = listen.open(r)
      assert(opened and r.TrackFX_GetFloatingWindow(master, fx), tostring(msg))
      assert(not msg:find('bypassed', 1, true), 'speaks of a bypass that was not there')
      r.TrackFX_Show(master, fx, 2)
      -- None of that is an edit of the project.
      assert(r.GetProjectStateChangeCount(proj) == changes and r.Undo_CanUndo2(proj) == undo
        and r.IsProjectDirty(proj) == 0, 'the project was marked as changed')

      r.TrackFX_SetParam(master, fx, listen.BAND_PARAM, 5)
      r.Main_SaveProject(proj, false)
      local _, rpp = r.EnumProjects(-1)
      assert(not read_file(rpp):lower():find('listen_in_parts', 1, true), 'the .rpp holds the effect')

      -- Render the project while Monitoring FX lets only 500 Hz through: both tones stay.
      local name = ('listen-mix-%d'):format(os.time())
      for key, value in pairs({ RENDER_SETTINGS = 0, RENDER_BOUNDSFLAG = 1, RENDER_CHANNELS = 2,
                                RENDER_SRATE = RATE, RENDER_ADDTOPROJ = 0, RENDER_DITHER = 0,
                                RENDER_NORMALIZE = 0, RENDER_TAILFLAG = 0, PROJECT_SRATE = RATE,
                                PROJECT_SRATE_USE = 1 }) do
        r.GetSetProjectInfo(proj, key, value, true)
      end
      r.GetSetProjectInfo_String(proj, 'RENDER_FILE', (tmpdir:gsub('[/\\]+$', '')), true)
      r.GetSetProjectInfo_String(proj, 'RENDER_PATTERN', name, true)
      r.GetSetProjectInfo_String(proj, 'RENDER_FORMAT', 'evaw', true)
      r.Main_OnCommand(42230, 0) -- render with these settings, closing the dialog
      local out = tmpdir .. name .. '.wav'
      local left = read_wav(out)
      local a500, a5000 = amplitude(left, 500), amplitude(left, 5000)
      note(('render with Monitoring FX on the 500 Hz band: 500 Hz %.4f, 5000 Hz %.4f (both 0.25 in)'):format(a500, a5000))
      assert(math.abs(a500 - 0.25) < 0.002 and math.abs(a5000 - 0.25) < 0.002, 'the render was filtered')
      assert(listen.filtering(r) == '500 Hz band', 'rendering left Monitoring FX as it was')
      os.remove(out)
    end)
    for _, i in ipairs(listen.instances(r)) do r.TrackFX_Delete(master, i) end
    r.DeleteTrack(tr)
    os.remove(path)
    assert(ok, err)
    assert(r.TrackFX_GetRecCount(master) == others, 'left something in Monitoring FX')
  end)
end
