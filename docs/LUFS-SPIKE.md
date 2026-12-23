# Spike: measured short-term LUFS without an extension

Findings for Tate (bead `mix-hy9.3`, 2026-12-20) from `tests/lufs_spike.lua` run in a private REAPER 7.86/macOS-arm64 instance. The overlay it proposes was built in `mix-hy9.12`: see `loudness.lua` and `model.read_measured`.

## Recommendation

**Yes: REAPER's built-in `reaper.CalculateNormalization` can supply measured short-term loudness (LUFS-S, 3 s windows) for the dynamic contour overlay, with no extension.** It matches an independent BS.1770 reference to 0.00 dB on every 3 s window of the source media. Three caveats shape how it should be used:

- **Source media only.** It ignores take volume, take fades and track fader/FX, so it measures the file as recorded, not what the mix sounds like post-fader.
- **Windows start at least 3 s wide.** A range shorter than 3 s, or one past the file's end, reads up to 0.22 dB low; 3 s windows and longer ranges are exact.
- **Gain `1.0` means "nothing measured".** Silence and (for LUFS-I) audio below the −70 LUFS gate return a gain of 1.0, which as `target − 20·log10(gain)` reads as the target (−23.00 LUFS). Treat 1.0 as no reading.

For post-fader loudness the dry-run actions reached through `GetSetProjectInfo_String(proj, "RENDER_STATS", "<action>", false)` give the loudest LUFS-S value of the selected tracks, items or source media in one call, without writing a file. They are worth having for range maxima and for material with faders or FX, but they give one maximum per call, not a contour of windows. A real render to file through `RENDER_STATS` is not usable: it writes the master mix, ignores the stems-only setting and leaves REAPER's render window open.

Follow-up implementation bead: **`mix-hy9.12`** "Add measured LUFS-S overlay to dynamic contour".

## What was measured

Signals were 10 s synthetic WAVs written by the spike script (48 kHz, stereo, 32-bit float), including a steady sine at −18 dBFS, a −28 dBFS sine, 50 Hz, 10 kHz, left-only, quiet files at −68 and −80 dBFS, silence, a step from −28 dBFS to −8 dBFS at 4–7 s, and a burst at 4–5 s. The reference is a plain-Lua ITU-R BS.1770 implementation reading the WAV samples with `io.open`/`string.unpack` (K-weighting and 3 s windows), so REAPER is not compared with itself. Full numbers are in `tests/tmp/lufs_spike.txt` after a run.

### A. `CalculateNormalization` on whole files (mode 5 = LUFS-S max)

| Signal | REAPER LUFS-S max | Reference | Diff |
|---|---|---|---|
| sine_m18 | −17.99 | −17.99 | 0.00 |
| sine_m28 | −27.99 | −27.99 | 0.00 |
| sine_50hz | −22.63 | −22.63 | 0.00 |
| sine_10k | −14.65 | −14.65 | 0.00 |
| left_only | −21.00 | −21.00 | 0.00 |
| quiet_m68 | −67.99 | −67.99 | 0.00 |
| quiet_m80 | −79.99 | −79.99 | 0.00 |
| step | −7.99 | −7.99 | 0.00 |
| burst | −12.68 | −12.68 | 0.00 |
| silence | −23.00 (gain 1.0) | −∞ | no reading |

- **API shape.** First argument must be a `PCM_source` (`GetMediaItemTake_Source(take)`); a take itself errors with "PCM_source expected". Signature is `(source, mode, target, start, end)` and the return is a linear gain: `measured = target − 20·log10(gain)`. Mode 5 is LUFS-S max; 0 is LUFS-I, 1 RMS-I, 2 peak, 3 true peak, 4 LUFS-M max. The reading is identical at target −13, −23 and −33.
- **Every 0.5 s start on step and burst matches the reference to 0.00 dB** (16 windows each, 32 in all). See `tests/tmp/lufs_spike.txt`.
- **Gating.** LUFS-I returns gain 1.0 for `quiet_m80` (−80 LUFS, below the −70 LUFS absolute gate), so it reads −23.00. LUFS-S does not gate: it reads −79.99. But silence returns gain 1.0 in every mode, so LUFS-S alone cannot tell −23 LUFS from nothing: a gain of 1.0 is "no reading".

### Windows shorter or longer than 3 s

The reference pads a range shorter than 3 s with silence and takes the loudest 3 s window inside a longer range.

| Signal | Start–end (s) | REAPER LUFS-S max | Reference | Diff |
|---|---|---|---|---|
| step | 4.0–7.0 | −7.99 | −7.99 | 0.00 |
| step | 3.0–6.0 | −9.73 | −9.73 | 0.00 |
| step | 2.0–8.0 | −7.99 | −7.99 | 0.00 |
| step | 4.0–5.0 | −12.99 | −12.76 | −0.22 |
| step | 4.0–4.5 | −15.78 | −15.78 | 0.00 |
| step | 8.0–11.0 (past end) | −29.86 | −29.75 | −0.11 |
| step | −1.0–2.0 (before start) | −29.86 | −29.75 | −0.11 |
| burst | 4.0–5.0 | −12.99 | −12.76 | −0.22 |
| sine_m18 | 0.0–1.0 | −22.76 | −22.76 | 0.00 |
| sine_m18 | 0.0–2.0 | −19.86 | −19.75 | −0.11 |
| sine_m18 | 2.0–3.0 | −22.99 | −22.76 | −0.22 |
| sine_m18 | 4.0–4.5 | −25.78 | −25.77 | 0.00 |

- 1–2 s ranges read 0.11–0.23 dB low; exact 3 s windows and ranges at least 3 s long are exact.
- A 0.5 s range matches the padded reference, so the very short end is not where the error is; the 1–2 s shortfall looks like windowing across the end of the range. In practice: use full 3 s windows `[t, t+3)`, which all matched, and treat a partial window at the end of a source as approximate (or leave it off the figure).

### Source media only

`CalculateNormalization` on the take's source ignores take volume (−6 dB), a 2 s fade-in and the track fader: the quiet 3 s of `step` reads −27.99 LUFS as its source media shows it. The built-in track peak API (`Track_GetPeakInfo`, 1024 = LUFS-M, 1025 = LUFS-S) returns 0 while stopped, so it is not a way to read post-fader loudness from the mixer.

### B. Dry-run loudness through `RENDER_STATS`

`GetSetProjectInfo_String(proj, "RENDER_STATS", "<action>", false)` runs a named action before returning statistics. Action numbers come from `kbd_enumerateActions` and may differ by build. On a 10-track test project with `step` at take −6 dB and track −6 dB:

| Action | Scope | Value string (excerpt) |
|---|---|---|
| 42439 | selected tracks within time selection [4, 7) s | `PEAK:-20.000063;LUFSMMAX:-19.990548;LUFSSMAX:-19.990591;LUFSI:-20.236967` |
| 42437 | selected items including FX, whole item 0–10 s | `LENGTH:0:10.000;PEAK:-20.000063;LUFSMMAX:-19.990548;LUFSSMAX:-19.990589;LUFSI:-20.496660;LRA:19.700000` |
| 42468 | selected items source media, whole item | `LENGTH:0:10.000;PEAK:-8.000000;LUFSMMAX:-7.993294;LUFSSMAX:-7.993334;LUFSI:-8.499405;LRA:19.700000` |

- They return in 0.09–0.19 s and honour selection and range: 42439 includes the −6 dB take and −6 dB track fader (−20.0 LUFS), 42468 reads source media (−8.0 LUFS).
- Each call gives one maximum for the whole scope, not values per window.
- A direct `Main_OnCommand` on these actions leaves the dry-run results window open, and a following `RENDER_STATS` read blocks until that window is closed. Use the valuestr call.
- **A real render to file through `RENDER_STATS` is unusable here.** Action `42230` (or `41824`) with `RENDER_SETTINGS=2` (stems only) and one track selected wrote all 10 tracks mixed (the master mix), and reset `RENDER_SETTINGS` to 0. Result: `PEAK:+0.261490;LUFSSMAX:-5.493292;LUFSI:-5.584127`, confirmed by sample analysis of the written file. REAPER keeps its render window open afterwards, so it does not quit. Use the dry-run actions instead. Reproduce with `LUFS_SPIKE_RENDER=1`.

### C. `GetAudioAccessorSamples` does not work from Lua in 7.86

Every call returned 0 values and left the buffer untouched (take accessor or track accessor, table or string buffer, both argument orders). That rules out reading audio for a reference or a waveform overlay from an accessor in this version. The spike's reference reads WAVs with `io`; an implementation using route A does not need either.

### Timing

| Call | Time |
|---|---|
| LUFS-S max, 3 s window on a 48 kHz float file | 1.15 ms |
| Same 3 s window again (no caching effect) | 1.15 ms |
| LUFS-I, whole 10 s file | 3.81 ms |
| True peak, 3 s window | 3.85 ms |

A 0.5 s hop is 2 windows per second of audio, about 436× real time: a 3-minute source is 360 windows ≈ 0.4 s in total, without caching results between redraws. Typed results should still be cached per source/window while the preview is open, since every redraw would otherwise rescan.

## What the overlay would cost

`mix-hy9.12` proposes:

- A small pure helper (for example `loudness.lua`) that calls `reaper.CalculateNormalization(GetMediaItemTake_Source(take), 5, -23, t, t + 3)`, turns the gain into dB (`-23 - 20 * log10(gain)`), treats gain `1.0` or a failed call as no reading, and caches per source and window. It also handles the short trailing window or leaves it off.
- Drawing measured points or bands on the dynamic contour tab in `ui_contour.lua` / `layout_dynamic_contour.lua`, shown by an option that persists in project ext state like the other panel options (not undo steps).
- Sharing the same window positions between the Space tab preview and the export (`ui_preview.lua` / `export.lua`) so both draw the same measured values.
- Optional post-fader range maximum from the dry-run actions in B for the selected track or time selection.

Caveats to carry into that work:

- Measured LUFS-S is the source media, pre-take volume/fade and pre-fader/FX. Label it as source loudness, or offer the dry-run action for post-fader maxima.
- Gain `1.0` is indistinguishable from a real −23.00 LUFS reading in REAPER's return; no reading is the safe interpretation (it also covers silence).
- Short trailing windows read up to ~0.2 dB low; full 3 s windows are exact.
- Action numbers 42439/42437/42468 come from `kbd_enumerateActions`; look them up or note they may differ by build.
- The original spike ran on macOS. The follow-up below also checked Windows.
- `tests/tmp/lufs_spike.txt` is a generated, git-ignored report; the spike is standalone and `tests/Run_tests.lua` does not load it.

## File replacement and reversed takes (mix-hy9.15)

In REAPER 7.86 on Windows 11 and macOS, a stereo 1 kHz sine stepping from −30 to −12 dBFS in 6 dB steps every 3 s gave −29.99, −23.99, −17.99 and −11.99 LUFS on both systems.

Windows allowed reading the open WAV for a fingerprint. Overwriting, renaming and removing it all failed while the media was online. With the media offline, replacing the WAV with a mix 5 dB louder raised all four overlay readings by 5 LU even before the media came back online.

macOS allowed renaming a new WAV over the open file. Reopening the original path gave the new audio but still reported 12 s after replacements of 6 s and 9 s. Opening the same file as `folder/./song.wav` returned 6 s and 9 s respectively. The overlay uses that spelling for measurements and keeps the original path for file checks.

On both systems, `GetMediaSourceFileName` returned the underlying WAV path for a section, a reversed section and **Toggle take reverse**. Opening that path gives the full file in forward order. The overlay uses `PCM_Source_GetSectionInfo` to map each window back to file time, so all three share the file's cache and replacement watcher. For example, the reversed 3–9 s section reads 6–9 s first and 3–6 s second. A fixed section keeps its bounds when the file changes length. A whole-file reversal starts at the new end.

## How the spike was run

Run `tests/run_lufs_render.sh [OUTDIR]` to reproduce the real-render branch in the headless REAPER VM on the Samples drive. The output directory contains `tmp/lufs_spike.txt` and the rendered WAV. Set `REAPER_VM_ROOT` if the VM is installed in a different folder.

The VM is driven by `reaper-vm`, which other projects share. It is installed in that folder with a README.md; its source is `~/Developer/reaper-vm`.

For the dry-run comparison or to debug a local render with its window visible, launch the spike manually:

Use the private-instance setup that `tests/run_isolated.sh` has for `MIX_TEST_HOST=1` (own `-cfgfile` resource folder, copied plugin caches, `-newinst -nosplash`), with `tests/lufs_spike.lua` in place of `tests/Run_tests.lua`:

```sh
RES="$(mktemp -d /tmp/lufs-spike.XXXXXX)"
# copy reaper.ini, license, plugin caches and link UserPlugins/Scripts/Effects
# as tests/run_isolated.sh does, then:
MIX_TEST_QUIT=1 /Applications/REAPER.app/Contents/MacOS/REAPER \
  -cfgfile "$RES/reaper.ini" -newinst -nosplash -new "$PWD/tests/lufs_spike.lua"
```

It writes `tests/tmp/lufs_spike.txt` (git-ignored) and progress to `/tmp/lufs_progress.txt`, and quits when `MIX_TEST_QUIT=1`. Without `LUFS_SPIKE_RENDER=1` it does not render to disk and quits in a few seconds. `LUFS_SPIKE_RENDER=1` runs the B2 real-render branch, which leaves REAPER's render window open; close that window to let the instance quit. Never point it at Tate's open REAPER.

## Left to do

- Check `CalculateNormalization` returns the same reading on Windows.
- Re-run this spike if a later REAPER changes the return for silence or the short-range behaviour.
