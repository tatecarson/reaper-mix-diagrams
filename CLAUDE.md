# Project Instructions for AI Agents

This file provides instructions and context for AI coding agents working on this project.

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:6cd5cc61 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/SYNC_CONCEPTS.md for details and anti-patterns.

## Agent Context Profiles

The managed Beads block is task-tracking guidance, not permission to override repository, user, or orchestrator instructions.

- **Conservative (default)**: Use `bd` for task tracking. Do not run git commits, git pushes, or Dolt remote sync unless explicitly asked. At handoff, report changed files, validation, and suggested next commands.
- **Minimal**: Keep tool instruction files as pointers to `bd prime`; use the same conservative git policy unless active instructions say otherwise.
- **Team-maintainer**: Only when the repository explicitly opts in, agents may close beads, run quality gates, commit, and push as part of session close. A current "do not commit" or "do not push" instruction still wins.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```bash
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- Do not commit or push without clear authority from the active profile or the current user request.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->


## Build & Test

Tests run inside REAPER (there is no system Lua), in a headless macOS VM on the Samples drive, so nothing opens on Tate's Mac and an open REAPER is never touched. Run them in the background; a run takes 2 to 4 minutes, most of it the VM starting:

```bash
tests/run_isolated.sh "$PWD"           # the full suite; prints tests/results.txt (ignored by git)
tools/reapack_trial.sh [checkout-dir]  # trial-installs the package through ReaPack; PASS/FAIL/INFO lines
tests/run_lufs_render.sh [OUTDIR]      # the standalone loudness experiment that writes an audio render
```

`run_isolated.sh` exits 0 when the run finished: read the results for FAIL lines. `reapack_trial.sh` exits 0 only when every check passed. `MIX_VM_KEEP=1` and `MIX_TRIAL_KEEP=1` keep the job folder.

All three drive the VM with `reaper-vm`, a tool other projects share: `/Volumes/Samples/REAPER-Test-VM/reaper-vm`, with its README.md beside it (source: `~/Developer/reaper-vm`). The VM runs one job at a time. Others wait their turn, up to 30 minutes (`REAPER_VM_WAIT=<seconds>`), and `reaper-vm status` says who has it. If the drive isn't connected the runners say so and exit 1. Don't fall back to REAPER on the Mac by yourself: `MIX_TEST_HOST=1` does that, for `run_isolated.sh` and `reapack_trial.sh`, only when Tate asks for it.

`MIX_TEST_HOLD=<seconds>` keeps the panel open longer and brings back a screenshot of the VM's screen, taken halfway: `tests/tmp/vm-screenshot.png`. The window test spends an equal share of the run on each tab. Add `MIX_TEST_TAB=Space` (or another tab name) to visit every tab in the first frames and then stay on that one. The Loudness inner tabs are `MIX_TEST_TAB='Loudness/Each source'` and `'Loudness/Whole track'`; plain `Loudness` stays on Whole track. The window test also fakes a lock left by a crash so the status line shows "Clear the export lock…", and clears it a few frames later; `MIX_TEST_LOCK=1` keeps it for screenshots. The window test alternates each tab's preview between its figures every frame; `MIX_TEST_PREVIEW=2` holds the second figure (stereo location, frequency over time) for screenshots. In test mode the window alternates between 1200 and 680 px wide, so the preview draws both beside and below the steps; with `MIX_TEST_HOLD` it stays 950 x 600 px, which fits the VM's 1024 x 768 screen, and `MIX_TEST_WIDTH=<px>` and `MIX_TEST_HEIGHT=<px>` pick another size. Every `MIX_*` variable is passed to the VM.

Checking the panel by eye: `MIX_TEST_HOLD` as above for a look, for example `MIX_TEST_HOLD=20 MIX_TEST_TAB=Space MIX_TEST_PREVIEW=2 tests/run_isolated.sh "$PWD"`. To click it, open it in the VM with `reaper-vm open` and use `reaper-vm shot` and `reaper-vm click` (see its README). Drags aren't supported there, so drag interactions need a manual check in a REAPER that is the front app.

Things that hang a command-line run, and how the runner avoids them:
- REAPER runs a command-line script before it finishes starting up, then replaces the current tab with the startup project. The runner waits 10 deferred frames before starting.
- An error inside a deferred callback opens a blocking "ReaScript Error" dialog. Test callbacks and cleanup never raise; failures go into results or the console.
- Closing an unsaved tab opens a save prompt. Scratch projects are opened from a fresh `.rpp` in `tests/tmp/` and saved in place with `Main_SaveProject` before closing. `Main_SaveProjectEx` writes a copy and leaves the project unsaved, so it doesn't prevent the prompt. The runner won't quit REAPER while any project is unsaved.
- If a run times out, look at `timeout.png` in the job folder it names: the VM's screen at that moment, usually showing the dialog.

Private REAPER instances on the Mac (`-newinst -cfgfile <temp>/reaper.ini`, only with `MIX_TEST_HOST=1`) don't touch the user's open REAPER, but they rescan every plugin unless the temp resource folder has the plugin caches. A scan takes minutes on every launch. The tests and the panel need no FX plugins: only the ReaImGui extension, which loads from the symlinked `UserPlugins`. So copy the caches into the temp folder along with `reaper.ini`:

```sh
for f in "$SRC"/reaper-vstplugins*.ini "$SRC"/reaper-auplugins*.ini "$SRC"/reaper-clap-*.ini \
         "$SRC"/reaper-jsfx.ini "$SRC"/reaper-fxtags.ini; do
  [ -e "$f" ] && cp "$f" "$RES/"
done
```

`SRC` is `~/Library/Application Support/REAPER`, and `RES` is the temp resource folder. With the caches copied, REAPER finds no new plugins and starts without scanning. A launch that ran a script and quit took about 5 seconds (2026-12-18). Copy the files rather than symlink them, so the private instance can't rewrite the user's caches. Also copy `ReaImGui/` rather than symlink it, because it holds ImGui window and docking state.

### Windows

Run the Mac suite for ordinary code changes. The suite also runs in a Windows 11 VM, but never automatically: run it only

- before a version is released to students,
- after a change to files, folders, paths, exporting, the export lock or installing, where Windows behaves differently,
- for a Windows problem a student reports, or when Tate asks.

```bash
W=/Volumes/Samples/REAPER-Test-VM/windows; OUT=$(mktemp -d)
"$W/../reaper-vm" status                                        # must say free: win-vm start doesn't wait its turn
nohup "$W/win-vm" start >"$OUT/vm.log" 2>&1 &
until "$W/win-vm" ssh hostname; do sleep 3; done; sleep 10      # about 40 s; the desktop logs in by itself
"$W/run-mix-tests.sh" "$PWD" "$OUT"                             # about 2 min; prints the PASS/FAIL counts
"$W/win-vm" stop                                                # always: it blocks the Mac VM while it runs
```

Results and `tests/tmp` land in `$OUT/checkout/tests/`, and the checkout is only read. `$OUT/end.png` is the screen at the end: look there first if it times out. `SHOTS=1` takes a screenshot every few seconds, and `MIX_TEST_*` settings are passed on (the screen is 800 x 600). `run-script.sh` there runs any other ReaScript and brings its files back, such as an audio render.

It is Windows 11 ARM under QEMU, running x64 REAPER and x64 ReaImGui, the files students install. It doesn't show how a real PC's graphics or display scaling behave. `windows/clean/` is the untouched install: to reset, copy its contents over `windows/vm/` while the VM is off.

When writing tests, build paths with `sep`. On Windows `os.rename` never replaces an existing file, and a media file REAPER has open can't be written, renamed or removed until its media is offline.

## Architecture Overview

See PLAN.md. `MUS109_Mix_Diagrams.lua` is the entry action. It runs `setup_check.lua` (pure, takes the `reaper` table, checks REAPER 7+ and ReaImGui 0.10+), then loads ReaImGui with the pinned 0.10 API (`require 'imgui' '0.10'`). Modules load from the script's own folder with `dofile`. Tests fake missing or old installs by wrapping the real `reaper` table, and set the `MIX_DIAGRAMS_SMOKE` global to run the window for N frames and report back.

- `MUS109_Check_Setup.lua` is the week 1 "Check setup" action: PASS/FAIL lines with a fix and a `docs/INSTALL.md` heading each, in a message box, plus a pasteable report in the ReaScript console. It never uses ReaImGui and loads only `setup_check.lua` (reporting it if missing). It finds Lua files by following `dofile` lines from the main script, so every `dofile` line must name its file as a quoted `'x.lua'` (a test guards this), and it separately checks the `OTHER_FILES` list for bundled non-Lua files (currently `mus109_dynamic_contour.jsfx`). Add each new bundled non-Lua file to `OTHER_FILES`. When ReaPack owns the script (`ReaPack_GetOwner` on `dir .. MAIN`), the missing-files and missing-`setup_check.lua` fixes tell the student to Reinstall **MUS 109 Mix Diagrams** from Extensions > ReaPack > Browse packages... and cite `Step 4: install MUS 109 Mix Diagrams with ReaPack`; otherwise they give the ZIP instructions and cite `Step 5: load and run MUS 109 Mix Diagrams from the ZIP`. Renaming an INSTALL.md heading the action cites fails a test. Tests run it with the `MIX_CHECK_SETUP` global and a fake `reaper` table, so no dialog opens.
- `attrs.lua` (pure) defines the state attributes students record: `pan_l`/`pan_r` in degrees (negative = left, ±45 max), `distance` 1 (near) to 5 (far), `freq_lo`/`freq_hi` in Hz, `density` 1–5, and `dynamic` pp–ff. A span whose sound pans gradually also has `pan_l_end`/`pan_r_end`, where it is at the span's end: `moves(values, unset)` says whether a span moves, and `pan_at(values, unset, t)` interpolates its position at a fraction `t` of the span. `pan_l`/`pan_r` are always the start, which is what the holistic environment (one moment per figure) reads. It also handles coercion, defaults, encode/decode, and `normalize`, which returns the values plus an `unset` set so diagrams can tell which values are only defaults.
- `model.lua` maps the project to plain tables. Regions are sections. Tracks in the `ANALYSIS` folder are sources, and a folder directly inside it is a tier. Items on a source track are states, with attributes in `P_EXT:mus109_*`. Tracks carry a `P_EXT:mus109_role` of root, tier or source. `model.read(r, proj)` returns `{sections, sources, tiers, timebase}`. Writers (`add_source`, `add_state`, `add_section`, `write_attrs`) keep folder depths balanced. Callers own undo blocks. Splitting a moving span cuts the move where it is split: the left part ends, and the right part starts, at the interpolated position.
  - `model.read` also returns `contour` (`read_contour`: `{track, points = {{time, value, shape, tension}}, fx}`, or nil without a contour track) and `rdl` (`get_rdl`, or nil). The contour track is a top-level track with role `contour`, named DYNAMIC CONTOUR, outside ANALYSIS; it's never read as a source, even if dragged into the folder. The RDL is stored on that track as `P_EXT:mus109_rdl`, not in project ext state, because REAPER's undo doesn't restore project ext state. The song title and timebase are likewise undoable on the always-present master track as `P_EXT:mus109_setting_title` / `_timebase`, with old `MUS109_MIX` project ext state as a read fallback; setting them creates no tracks. Panel and cover options deliberately remain in project ext state and aren't undo steps, so an unlabeled option change isn't captured by a later title/timebase undo. `ensure_contour` installs the JSFX, makes the track, adds the effect and shows its envelope lane. `read_contour` reads points through the API, and when the effect is offline it parses the track chunk instead (`fx = 'offline'`).
- `shapes.lua` (pure) defines the neutral drawing format every layout returns: a `doc` with width, height, title, background and an ordered `shapes` list of rect, circle, line, polyline, polygon and text. The header comment documents every field. It also provides `validate(doc)` and `text_width` / `block_width` estimates for sizing margins. Layouts should add boxes first and labels last, and use `halo` on labels that sit over patterns.
- `svg.lua` (pure) renders a doc to standalone SVG text for Word. It uses presentation attributes only, with no CSS, `dominant-baseline` or `paint-order`. A pattern fill is drawn over a plain fill, and a halo is a stroked copy of the text drawn underneath. `drawio.lua` must accept the same docs.
- The program dynamic contour (Moylan Fig 9.2) is drawn by students with REAPER's own envelope tools: the "Dynamic level" envelope of `mus109_dynamic_contour.jsfx`, a do-nothing JSFX in the repo root whose enum slider runs 0 = pp … 10 = ff, with odd values between two levels, so the lane reads "mp" or "between mp and mf". Tate's bead suggested this, and it was chosen over a volume envelope (dB readout) and over spans (2026-12-17). Things checked in REAPER 7:
  - REAPER loads `JS:MUS109/mus109_dynamic_contour.jsfx` as soon as the file is in `<resource>/Effects/MUS109/`, with no rescan. An absolute `JS:` path does not load. `model.install_contour_fx` copies the JSFX there when it's missing or different. It runs when the panel opens (`ui_contour.new`) and when the track is made. If the script folder has no JSFX but the effect is already installed (a student who copied only the `.lua` files), it keeps the installed copy instead of failing. Keep this when the tool ships through ReaPack: the JSFX travels as a plain file in the script's package, not as a ReaPack effect, so the name saved in projects doesn't change. `index.xml` at the repo root is generated by `tools/make_index.sh` (default source URLs at tag `v<version>`); a test checks it lists every package file with the right `main` attributes. `tools/reapack_trial.sh` trial-installs the package in the VM's REAPER from a `file://` index (API + auto-install), or from a published index with `MIX_TRIAL_INDEX_URL`; `docs/REAPACK.md` has the options, how the index is set up, the trial result and what remains untested (Browse packages GUI, Windows), and how to release. ReaPack only offers an update when `VERSION` changes: a release needs the bump, a regenerated `index.xml` and tag `v<version>` pushed.
  - Envelope point values are in slider units (0–10, not normalized). REAPER gives the stepped parameter square points by default (`DEFSHAPE 1`), which draws stairs. `ensure_contour` sets a new envelope's `DEFSHAPE` to 0 (linear), because Moylan's contours (Fig 9.2, checked against the scan in the week 12 lecture) slide between levels and climb on steep slopes rather than stepping (Tate's choice, 2026-12-18). A point set to square still steps.
  - REAPER gives a new FX envelope one square point at 0:00 on the parameter's current value, usually as soon as `GetFXEnvelope` creates it, sometimes only when the undo block closes. For a new envelope, `ensure_contour` adds that point if it's missing (mf) and makes it linear, so a new contour always starts with one linear point. Students drag it to where the track starts.
  - Opening a project whose JSFX is missing stops at a REAPER dialog, so never do that in tests.
- `contour.lua` (pure) holds the contour scale (`LEVELS`, `NAMED`, `level_name`, `coerce`), the JSFX's names, `parse_chunk` (points of our JS block's `PARMENV 0`), and `path(points, t0, t1)` / `value_at`. These turn points into a line the way REAPER plays them: square points step, linear points ramp, curves are approximated, and the first and last values hold past the ends. Keep `LEVELS` in step with the JSFX slider; a test checks this.
- `palette.lua` (pure) provides the course figures' draw.io pastel fill/stroke pairs for sources without a track color, tints track colors (light fill, darker outline), and colors sections.
- `timeline.lua` (pure) holds the pieces every time-based diagram shares. Reuse it for the dynamic contour layout too:
  - `extent`, `scale`, `merge_spans` (split items don't show as gaps) and `fit_label`.
  - `section_bar`, the labeled section strip with timestamps or measure numbers (`project.timebase`). Pass `first_index` when the strip starts partway through the song, so sections keep their colors.
  - `span` picks what a figure covers: one section (`section`), a run (`from`/`to` indices), or the whole song (`whole`). It returns `t0, t1, secs, heading`; `section_heading` names one section.
  - `barlines(secs)` gathers the covered sections' barlines, and `time_ticks` uses them in measures mode, otherwise round-second steps.
  - `build_all(project, opts, build)` makes the figures for `cover = 'sections' | 'song' | 'range'`.
- `figure.lua` (pure) holds what every layout draws, whatever its axes: `message_doc` (the placeholder when there is nothing to draw), `wrap`, `missing_note`, the non-color `LOOKS`/`look`, `place_labels` and `box_labels` (names in their boxes without collisions, inside a slanted band, or just above or below a covered band when the layout sets `spill`), `biggest_first`, and the key (`key_width`, `key`).
- `layout_*.lua` (pure) take the `model.read` table and return a shapes doc. `layout_form.lua` draws the section bar plus one row per source, grouped by tier, and widens the chart (up to `max_plot_width`) so section names fit.
- `layout_freq_snapshot.lua` draws one section's frequency spectrum on a log axis (high at the top, Low/Mid/High band labels with Hz on the left, ticks on the right):
  - Each source uses the state that covers most of the section (`state_in`).
  - Overlapping ranges get separate lanes and non-overlapping ones share, with the fewest lanes possible (`assign_lanes`); ties keep folder order.
  - `panels = 'tiers'` gives one panel per tier.
  - Sources that play but have no range are listed under the chart and returned in `doc.missing`.
  - `build_all` makes one figure per section.
  - Density shows as a second label line when it fits.
- `freq_axis.lua` (pure) is the frequency axis shared by both frequency figures: bands, frame, band names, Hz ticks, and the missing-range note.
- `layout_freq_time.lua` (pure) draws frequency over time, like the In Your Eyes figure:
  - `span` (from `timeline.lua`) picks what a figure covers. A figure covering two or more sections gets a section strip above the plot, dashed boundary lines, and widens up to 1100 px. `build_all` takes `cover = 'sections' | 'song' | 'range'`; the panel's "Covers" radio (Each section / Whole song / Some sections with From/To) stores `freq_time_cover` and `freq_time_from`/`_to` as region numbers so renames don't break the choice.
  - `blocks` clips each source's spans to the section and merges touching spans with the same range.
  - Boxes are see-through and drawn biggest first, with a key on the right.
  - `time_ticks` (from `timeline.lua`) uses barlines (from `model.read` `section.barlines`) in measures mode, otherwise round-second steps.
  - Sources are never told apart by color alone (Tate asked for this, 2026-11-15, for color-blind readers and grayscale printing):
    - Each shown source gets a `LOOKS` entry (from `figure.lua`) (fill pattern × solid or dashed outline, 8 before repeating), and the key swatches show the same look. Pass `look()` the source’s index in `project.sources`. Hidden, silent and unset sources still count, so each source keeps its look across figures (Tate, 2026-12-18). Sources eight positions apart can share a look even when only two appear.
    - `place_labels` writes names inside boxes without collisions. Boxes in the same spot share one label in folder order; a label is left off when there's no room. This figure doesn't set `spill`, so its names never go outside their boxes.
  - Students choose which sources appear with the Frequency tab's "Includes N of M sources Choose…" popup, stored per track as `P_EXT:mus109_freq_time = 'hide'` (`source.hide_freq_time`; it carries over when moving tiers). Hidden sources leave the figure, the key and the missing note.
- `layout_stereo_time.lua` (pure) draws the stereo location graph over time, like Moylan's Figures 8.4 and 8.5. It reuses `timeline.lua` and `figure.lua` the same way `layout_freq_time.lua` does (covers, section strip, barline ticks, looks, labels, key, `doc.missing`):
  - The vertical axis is degrees with left at the top: L/C/R at -30/0/+30 with dashed guides, degree ticks out to ±45.
  - `blocks` clips each source's spans to the figure and merges touching spans at the same position. A moving span's block runs from its start position to its end position.
  - `runs` joins blocks that touch in time and overlap at the join, and `outline` draws each run as one shape: a rect for a lone still span, otherwise one polygon whose edges step at a jump and slant during a gradual pan. A name goes in the run's widest still stretch; when there is none (the band moves across its whole span) or that box is covered, `place_labels` searches the run's own bands for a spot inside the slanted shape.
  - Every source shown gets its name on the figure when a spot can be found, not only in the key: inside its band clear of smaller bands drawn on top, or, for a band tall enough for its name whose middle is covered (Kick -2..2 over Vocals -4..4), just above or below the band where no other source's band or label is drawn and inside its panel. A band too thin for its name (Kick in a tier panel) or boxed in above and below (Snare under Toms) stays in the key only. The Space tab preview and the export both call `M.build`, so they draw the same labels.
  - `panels = 'tiers'` gives one panel per tier, with untiered sources first.
  - Students choose its sources separately from frequency over time: `P_EXT:mus109_stereo_time = 'hide'` (`source.hide_stereo_time`).
- `dynamic_axis.lua` (pure) draws the shared pp–ff axis for dynamic contour and loudness balance. `y_mapper(top, bottom)` returns a function mapping contour steps 0–10 to y and the height of one of six equal bands. Each level name sits at its band’s center, so odd contour steps fall on band edges. `names_width` measures the widest name and `draw` adds the axis lines, ticks and names.
- `layout_dynamic_contour.lua` (pure) draws the program dynamic contour, like Moylan Fig 9.2 and the Waxahatchee loudness graph:
  - The level names and ticks come from `dynamic_axis.lua`. The names pp … ff are on the left (ff at the top), with a tick between each pair.
  - The contour is one black polyline (`id = 'contour'`). The RDL is a dashed line (`id = 'rdl'`) with a boxed "RDL" label (`id = 'rdl_label'`) left of the level names. When the RDL falls between two levels, its dashes cross the label column.
  - Time or measure ticks run along the bottom, with the section bar under them.
  - `span` / `build_all` work as in the stereo graph, and the panel defaults to the whole song. Without sections, the drawn points set the time span. `doc.no_rdl` is true when the RDL isn't set.
- `loudness.lua` (pure) and `model.read_measured` supply the optional measured-loudness overlay of the dynamic contour (mix-hy9.12; API notes in `docs/LUFS-SPIKE.md`):
  - The "Show measured loudness (LUFS)" checkbox on the contour's export row stores the project setting `contour_measured` (`on`, default off; not an undo step). `model.read` returns `measured` (`{start, finish, lufs}` per 3 s window) only while it is on. `project.measured` is the layout's only switch, so the preview and every export draw the same overlay. `opts.measured = false` leaves it out.
  - It measures audio on unmuted tracks **outside** ANALYSIS, where students keep the song. Spans are empty items, so source tracks have nothing to measure. Tracks are measured apart and added as powers.
  - Each reading is `CalculateNormalization(source, 5, -23, t, t + 3)`, converted by `loudness.to_lufs`. Gain 1.0, a failed call, or a result under -70 LUFS is no reading and breaks the line. Readings are cached per file and window, because the panel re-reads the project on every change. A file can be replaced without the project changing, so each read takes `model.file_print` (size plus 512 pieces spread through the file; Lua has no modification time) and a new print drops that file's readings. A change confined to less than the space between pieces (about 100 KB in a 50 MB file) and keeping the size would be missed. New windows are measured through a source opened then, never the take's: after a file is renamed over, REAPER's open source keeps reading the old audio. The file's length also comes from a fresh source, because an offline take source reports 0. A failed call (an error, or a gain that isn't a positive number) isn't cached. While the overlay is on, `ui.lua` asks `model.measured_changed` every 2 s and re-reads once a changed file has stayed the same for two looks.
  - Windows sit on the song, one every 3 s from the first audio item, never on a figure. A section's figure cuts them at its edges and keeps the whole song's LUFS axis. `loudness.merge` rejoins the pieces of a split item. A window that audio only partly covers, or that runs past the file's end, has no reading.
  - It measures the source media: take volume, fades, track faders and FX are ignored. The figure's key and the docs say so.
  - The layout draws dotted gray steps (`id = 'measured'`) under the RDL and contour, with a LUFS axis on the right (`dynamic_axis.draw_lufs`) and a key. LUFS and pp-ff are separate scales, so nothing maps one to the other. With no reading in a figure it writes a note and sets `doc.no_measured`; the export message counts those.
  - The instructor batch strips audio from its copy, so it passes `measured = false` and adds a note to the summary when it exports the contour of a project with the overlay on.
- `layout_loudness_balance.lua` (pure) draws the loudness balance graph, after Moylan's musical balance graph and the loudness graph in Tate's Fire analysis: each source's dynamic level (pp–ff) over time on one shared axis. It reuses `timeline.lua` and `figure.lua` like the stereo location graph (covers, section bar underneath, tier panels, key, `doc.missing`):
  - Each dynamic marking is a horizontal band (ff at the top, alternate bands shaded) and each source a step line (`polyline`). Inside every band each source has its own lane, in the same order in every band (`bands`), so sources at the same level run side by side instead of hiding one another. With six levels several sources usually share one, which is why it isn't a plain line chart.
  - `blocks` clips spans and merges touching spans at the same level; spans with no dynamic set are gaps. `runs` groups touching steps into one unbroken line, so a silence breaks the line.
  - As with `LOOKS`, pass `look()` the index in `project.sources` even when earlier sources are omitted. Sources are told apart without color by `LINE_LOOKS` (dash pattern × width, 8 before repeating), matched by the key's line samples (`figure.key` draws a line sample for entries with `line`), and by `line_labels`: the name sits on its own line with a halo, once per run, without collisions.
  - Its own source choice: `P_EXT:mus109_loudness = 'hide'` (`source.hide_loudness`). `model.set_source_tier` carries all three hide choices to the new track.
- `timeline.axis_below` draws the time axis plus the section bar under a plot (with the Time/Measures and Sections captions); `figure.panels` splits entries into one panel per tier. The stereo location and loudness balance graphs share both.
- `layout_holistic.lua` (pure) draws the holistic environment sound stage for one section, like the course's Waxahatchee Figure 2: a trapezoid stage, wider at the back, with a listener below it.
  - A box spans the source's stereo position (the start of a moving span) and sits in the row for its distance, 1 at the bottom to 5 at the top. Boxes or names that would collide stack in lanes, so nothing overlaps and no fill patterns are needed.
  - `build_all` makes one figure per section. Sources that play but lack a stereo position or distance aren't drawn; they are noted under the stage and returned in `doc.missing`.
- `drawio.lua` (pure) renders a doc to uncompressed `.drawio` XML. It copies the conventions of Tate's own draw.io figures, read from the XML embedded in `content/lectures/week-15/waxahatchee-fire/figures/*.drawio.png` on the MUS 109 site:
  - A text centered on a box with an `id` becomes that box's `value`, so a label and its box edit as one cell. Row labels such as the form chart's source names stay separate `text;` cells.
  - Patterns map to `fillStyle=dots|hatch|cross-hatch`, drawn in the outline color, because draw.io draws a pattern in the fill color and a pastel fill made it faint. `fill_opacity` maps to `fillOpacity`.
  - Lines become `endArrow=none` edges. Dashed strokes get `fixDash=1` so draw.io keeps the dash lengths fixed instead of multiplying them by the stroke width.
  - Polygons use `shape=mxgraph.basic.polygon;polyCoords=…`.
  - A halo becomes `labelBackgroundColor`.
  - Standalone text is placed in a box sized from `shapes.block_width`, because draw.io has no baseline anchor. Rotated text rotates around the box center, not the SVG anchor.
- `report.lua` (pure) builds `Diagrams/index.html`: every SVG in the folder (course order by file-name prefix, `KINDS`; anything else under "Other figures"), captioned with the SVG's `<title>`, each with a "Download PNG" button for Google Docs. The page is opened from disk (`file://`), where it can't fetch its neighbors and a canvas that drew a neighboring file is tainted, so each figure is embedded as a base64 `data:` URL in an `<img>`. That also keeps one figure's pattern ids from clashing with another's and never runs scripts in a student's own SVG. The button draws a copy whose SVG width and height are multiplied by `SCALE` (2) onto a white canvas. Nothing on the page loads from elsewhere.
- `export.lua` writes docs into a `Diagrams` folder next to the saved `.rpp`. If the project is unsaved, it tells the student to save first. Each doc is written in every format in `export.FORMATS`: SVG for Word and `.drawio` for editing. Other details:
  - `safe_name` makes file names safe on Windows.
  - Every exported file ends in a signature (`sign`): an XML comment with a checksum of the file's name and contents. `is_own(name, text)` is true only for a file exactly as the tool wrote it, so renamed copies, edited files and figures from before signing count as the student's. `write_doc` signs.
  - `clear_numbered(r, dir, prefix)` removes the tool's own numbered figures (`<prefix> NN <section>`) of one kind before a per-section export, including when no sections are left, so renamed or deleted sections leave no stale figures. It never deletes a file that fails `is_own`. Whole-song and chosen-sections figures are named `<prefix> - <what it covers>` and only overwrite themselves, so students can keep several. The form chart has one fixed name and just overwrites itself. Writing doesn't check `is_own`, so a figure edited under its original name is overwritten when that figure is exported again (mix-xr7); `docs/WORKFLOW.md` says so. Call `EnumerateFiles(dir, -1)` first, because REAPER caches folder listings.
  - `write_report` reads every SVG (`read_figures`, again resetting `EnumerateFiles`; hidden `._` files are skipped) and writes `index.html`.
  - `open_path` (the folder or the report) uses `ExecProcess(..., -1)`, which needs no SWS.
  - `with_lock(r, dir, fn)` runs one export (cleanup, preservation, both formats, report) holding `.mus109-export-lock` in the Diagrams folder, claimed with one atomic rename (`claim` / `release`): a file on Windows, a folder holding a `busy` marker on macOS. It never steals a lock on a timer, because the owner may be paused mid-preserve. The marker records a token, the REAPER session (`export.session`, a GUID in non-persistent ext state, shared by every script in one REAPER and gone when it quits) and the time. While `fn` runs, its token is in non-persistent ext state too. Exports run synchronously on the main thread, so `lock_info` calls a lock from this session whose token isn't running `stale` (certainly left behind). A lock from another session may be a second REAPER exporting now. When the lock is taken, `with_lock` returns `false, lock_message(info), {dir, lock = info}`, and every export action passes that on. The panel then shows "Clear the export lock…" under the status line; it confirms first (when the lock was made, and whether it is certainly stale) and calls `clear_lock(r, dir, token)`. `clear_lock` refuses a running export's lock and a lock whose token changed since the confirmation, moves the lock aside before checking it again, and removes only the lock. The instructor batch never clears a lock: `batch_export.lock_text` puts one line in the summary per locked folder.
- Export actions are `actions.export_form`, `export_frequency`, `export_frequency_time`, `export_holistic`, `export_stereo`, `export_loudness` and `export_contour`, returning `ok, msg, info`, where `info` is `{dir, files, figures, missing}` (the per-section ones also return `where` and `unset`). They are not undo steps. `export_per_section` calls `export.clear_numbered` unless the figures cover the whole song or chosen sections. Every export rebuilds the report page (`with_report`; if that fails, the message says so and the export still counts), and `actions.open_report` rebuilds it again before opening it; with no figures it asks the student to export first. A new kind of figure needs its file prefix in `report.KINDS` (a test checks the `actions` prefixes). Export buttons sit on the tab that holds a diagram's values (form chart on Sections, frequency figures on Frequency, holistic environment and stereo location on Space, loudness balance on Loudness › Each source, dynamic contour on Loudness › Whole track). "Open Diagrams folder" and "Open report" are in the window footer on every tab whenever the project is saved; the folder is created if needed. The frequency "Put each tier in its own panel" choice (shown only when the project has tiers) is the project setting `freq_panels`; the stereo location one is `stereo_panels`, and its Covers choice is `stereo_time_cover` / `_from` / `_to`; the loudness balance ones are `loudness_panels` and `loudness_cover` / `_from` / `_to`. Loudness balance covers the whole song until the student chooses otherwise (`cover_option`'s `default`), because it is about how the balance changes across sections. `export_contour` refuses with a next step when there's no contour track or no points, and its message says when the RDL isn't set. Its Covers choice is `contour_cover` / `_from` / `_to`, and it defaults to the whole song. The contour's undoable actions are `create_contour` ("Create dynamic contour track", or "Show dynamic contour track" when the track exists; it also brings an offline effect back) and `set_rdl`.
- Checking SVG output by eye: tests write samples to `tests/tmp/*.svg`. `qlmanage -t` crops wide images to a square, so preview a copy whose `<svg>` width, height and viewBox are all set to the same square size.
- `actions.export_all(r, proj, opts)` runs every diagram export with the choices saved in the project (`saved_panels` and `saved_cover`, which the panel reads too). It walks the `actions.EXPORTS` list. **A new diagram export needs a row there**, e.g. `{ action = 'export_holistic', name = 'Holistic environment' }`, plus `options` / `hidden` if it has saved choices, and `skip` if the student may not have made it (the dynamic contour is skipped without its track or points); a test fails when an `export_*` action is missing. Export through `export.diagram_dir` and return `info = {dir, files, figures, missing, where, unset}` (`export_per_section` does both), so the batch export can redirect and summarize it. One failing diagram doesn't stop the others.
- `MUS109_Export_All_Projects.lua` is the instructor's action (no ReaImGui needed): it picks a folder (`JS_Dialog_BrowseForFolder`, or any `.rpp` plus "go up a folder"), confirms, and calls `batch_export.lua`, which exports every `.rpp` under it and writes `MUS109 export summary.txt` there. Rules it keeps:
  - A student's `.rpp` is only read. REAPER opens a temporary copy (in `<resource>/MUS109_export_tmp`) with `<SOURCE>`, FX and project bay chunks stripped, so missing media or plugins can't open a dialog. Anything a diagram needs from those chunks is lost unless the batch reads it from the student's file. It does that for the dynamic contour: `strip` also returns each track's FX chain text, and the wrapped `r`'s `GetTrackStateChunk` hands it to `model.read_contour`, which parses the points as it does for an offline effect. So the contour's JSFX never loads here and needn't be installed.
  - The copy opens with `noprompt:template:`, so the tab is untitled, nothing is ever saved, and it stays out of Recent projects. `GetProjectName` is empty there, so the batch passes a wrapped `r` that returns the file name (the title fallback); `export.project_dir` is nil, so exports must go through `export.diagram_dir`.
  - A tab marked as changed is replaced with a blank template (`noprompt:`) before closing. Tabs that were open before the batch are never replaced or closed.
  - Figures go to `Diagrams` next to the `.rpp` (`Diagrams - <project>` when a folder holds several). A folder with files and no `Regenerated by instructor.txt` marker is the student's own: it is left alone and `Diagrams (regenerated)` is used.
  - Backups (`Backups/`, `*-bak`), `__MACOSX` and `._*` files are skipped. Zips are listed in the summary, not opened.
  - Tests run the real script with `MIX_DIAGRAMS_BATCH = {r = fake, done = fn}` so no dialog opens.
- `actions.lua` contains every edit the panel makes, each as one undo step labeled "MUS 109: …". Actions return `ok, message` for the panel's status line and never draw UI. `model.update_section` re-reads the region by number before writing, so an older copy of a section can't undo an earlier edit.
- `ui.lua` is the ReaImGui panel: the Sections and Sources tabs, the tabs `ui_spans.lua` and `ui_contour.lua` draw, and a footer with "Open Diagrams folder" and "Open report" and the status line. It re-reads the model only when `GetProjectStateChangeCount` changes. Text and color fields save when the edit ends (Enter, clicking away, or releasing the mouse), so each change is one undo step. `ui.select_tab` / `ui.drawn_tab` exist for tests.
- `ui_spans.lua` draws the Space, Frequency and Loudness tabs. Each shows only the values one kind of diagram uses, at most two, because students make one diagram at a time (Tate's direction, 2026-11-14):
  - Space: stereo arc + distance, for the holistic environment and stereo location graph.
  - Frequency: log frequency band + density, for the frequency spectrum diagrams.
  - Loudness: dynamic level, for the loudness balance graph.
  The Loudness tab has two inner tabs, because its two diagrams use different data: "Each source" (`ui_spans.lua`, dynamic level per span) and "Whole track" (`ui_contour.lua`, the dynamic contour). `ui.select_tab('Loudness/Whole track')` picks an inner tab, and `ui.drawn_tab()` then returns that name.
  Each tab is laid out as numbered steps in the order a student works (Tate found exports-first confusing, 2026-11-15): "1. Mark when a source plays", "2. Describe <source>, <start> to <end>" (the heading names the span being edited), and "3. Export" on tabs that have a figure. Step 1 is the same on every tab: mark a span from the time selection, or split the selected span at the edit cursor (the right part keeps its values). Its source list follows the selected span or track, and a source picked from the list holds only until the selection changes. Edits apply to every selected span. On Space, step 2's stereo row has "Moves during this span" for a gradual pan: the arc then shows the start on the outer ring and the end on the inner ring, and "Drag sets: Start / End" picks which one a drag changes. Step 3 is a table with one row per figure (Frequency and Space each have two, Loudness one): a thumbnail (a white page sketching the figure in the palette pastels, so a tab's two figures are told apart at a glance), the figure's name matching its file name ("Frequency spectrum", "Frequency over time", "Holistic environment", "Stereo location", "Loudness balance"), a one-line description, the options that change only that figure (built from the shared `panels_option`, `cover_option` and `sources_option` helpers), and an "Export N figures" button whose wording matches the status message ("Saved N frequency over time figures"). The arc and band are ImGui draw-list canvases over an `InvisibleButton`; a drag previews live and saves on release. Tab order: Sections, Sources, Space, Frequency, Loudness. A diagram's export and preview should go on its own tab.
- `ui_contour.lua` draws Loudness › Whole track in four steps:
  1. Make the contour track. Shows "Fix track" when the effect is offline or was removed.
  2. Draw the contour, with how-to text and a small live drawing of the line, the RDL, section boundaries and the edit cursor. Tate chose to keep this drawing (2026-12-18), even though the figure preview now sits beside the steps: it shows the edit cursor and gives level names on hover, which the figure preview doesn't.
  3. Set the RDL from a dropdown of the 11 levels.
  4. Export, as the same kind of table row as the other tabs, built from `ui_spans`' `tab.export_helpers(proj)` (`cover_option` takes a default cover).
- Text boxes that add things (source, tier, section names) must not use `InputTextFlags_EnterReturnsTrue`. With it, ImGui keeps the typed text inside the widget until Enter, so the Add button saw an empty name. Use `name_entry` in `ui.lua`; a test guards this.
- `ImGui.BeginDisabled(ctx, x)` disables when `x` is nil, because nil reads as a missing argument and the default is true. `a and b` is nil whenever `a` is, so pass an expression that is always a boolean (`not x`, a comparison). This kept "Moves during this span" disabled even after a position was set; a test guards it.
- `imgui_draw.lua` draws any shapes doc into an ImGui draw list, scaled to fit, with `svg.lua` as the reference for each field. `plan(doc, scale, measure)` is pure: it turns the doc into draw ops in px once, so frames only replay them. ImGui has no patterns or dashes, so `plan` makes them from line segments: `dash_segments` walks an outline, and `hatch_segments` / `dot_centers` fill a shape through even-odd clipping (`clip_line`, `inside`), which handles the stereo graph's concave outlines. Hatching keeps at least `MIN_PATTERN_STEP` px between lines, and dots thin out past `MAX_DOTS`. ImGui can't turn text, so rotated text is drawn a letter at a time along the turned baseline. Bold is a second copy 0.5 px to the right, and a halo is 8 offset copies. `paint(ImGui, dl, font, ops, x, y)` is the only part that calls ImGui, and `IMGUI_FUNCTIONS` lists what it calls.
- `ui_preview.lua` is the figure preview on the Space (holistic environment, stereo location), Frequency (spectrum, over time) and Loudness tabs. `M.FIGURES` has a kind per tab: `space`, `frequency`, `loudness` (Each source: loudness balance) and `contour` (Whole track: dynamic contour). `ui_contour.lua` makes its own `ui_preview` and calls `layout('contour', …)`. A figure entry's fields: `key`, `name`, `build`; `panels` (the tier-panels setting); `cover` (prefix of the Covers settings); `default_cover` (what it covers before the student chooses; keep it in step with `actions.EXPORTS`, a test compares them); `hidden` (the source's `hide_*` field that leaves a source out; when every source is out, the preview says so instead of "no source plays here"); `no_sources` (the figure needs no sources, so the contour preview works with none). `ui_spans.lua` passes each tab's steps to `preview.layout(kind, proj, project, draw_steps)`, which puts the steps and the preview in two columns that scroll separately. The preview must not move when a value changes (Tate, 2026-12-18); a window test guards this. When the tab is too narrow for both (`columns`, about 875 px of window), the preview is a collapsible block below the steps. Radio buttons pick the figure; a tab with one figure shows its name instead. It shows the section at the edit cursor (`section_at`), or what the figure's Covers setting says (`figure_opts`, which also reads the panels setting). It rebuilds the doc only when the `project` table, the section or those settings change, re-plans only when the width changes, and skips painting when scrolled out of view. Below the steps, the figure is fitted to the width left by a scrollbar, so the scrollbar appearing or disappearing doesn't resize it. Build, plan and paint run under `pcall`: an error shows as a line of text and never escapes a deferred frame. To preview a new figure, add it to `M.FIGURES`.
- A test (`tests/preview_tests.lua`) checks every `ImGui.Name` used in `ui.lua`, `ui_spans.lua`, `ui_contour.lua`, `ui_preview.lua` and `imgui_draw.lua` against the installed 0.10 API, so a guessed name fails the suite instead of hanging a deferred frame.
- `carry.lua` (pure) plans "Carry Verse 1 into Verse 2" (step 1 on the span tabs). `actions.carry_states` applies it as one undo step, and `model.copy_state` writes each new span. The rules (mix-7go.6):
  - The section copied from is the one the **edit cursor** is in (not the selected span's, since a long span covers several). A section includes its start but not its end.
  - A source is carried if a span of it is still sounding at that section's end (`carry.TOL` = `timeline.GAP`, 0.05 s).
  - A source with any span already in the next section is left alone entirely, including one that crosses the boundary. Its gaps aren't filled, because they may be deliberate silence.
  - The new span covers the next section and butts up to the old one, so `merge_spans` shows continuous presence. Set values are copied, unset ones stay unset, and a gradual pan carries its end position as a still image.
  - Only the current source's new span gets selected (or none), because panel edits apply to every selected span.
- `editor_geom.lua` (pure) holds the arc and frequency math, snapping (whole degrees, 2-significant-figure Hz, minimum 2° width, a click on the band = third octave), and the readout labels.
- Model, action and panel tests run in scratch project tabs (see the hang notes under Build & Test). The contour tests and the panel test make a contour track, which installs the JSFX into the REAPER resource folder's `Effects/MUS109/`. The isolated runner links that folder to the real one. The panel test visits the inner tabs as `Loudness/Each source` and `Loudness/Whole track`.

## Conventions & Patterns

_Add your project-specific conventions here_
