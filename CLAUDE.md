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

Tests run inside REAPER (there is no system Lua). On macOS this launches REAPER with a new empty project, runs `tests/Run_tests.lua`, writes `tests/results.txt`, and quits REAPER. Make sure REAPER isn't already open, and run it in the background because it takes a few seconds:

```bash
MIX_TEST_QUIT=1 /Applications/REAPER.app/Contents/MacOS/REAPER -new -nosplash "$PWD/tests/Run_tests.lua"; cat tests/results.txt
```

macOS has no `timeout` command. Without `MIX_TEST_QUIT=1`, REAPER stays open after the tests. `MIX_TEST_HOLD=<seconds>` keeps the panel open longer for screenshots. The window test spends an equal share of the run on each tab. Add `MIX_TEST_TAB=Space` (or another tab name) to visit every tab in the first frames and then stay on that one. In test mode the panel always opens at 680×780, so screenshots show whole tabs.

Checking the panel by eye: computer-use `app_list_windows` + `app_screenshot` on REAPER capture the "MUS 109 Mix Diagrams" window. ImGui canvases don't receive background clicks, drags or scrolls (`app_drag` / `app_scroll` move the pointer but nothing registers), so drag interactions need a manual check in a REAPER that is the front app.

Things that hang a command-line run, and how the runner avoids them:
- REAPER runs a command-line script before it finishes starting up, then replaces the current tab with the startup project. The runner waits 10 deferred frames before starting.
- An error inside a deferred callback opens a blocking "ReaScript Error" dialog. Test callbacks and cleanup never raise; failures go into results or the console.
- Closing an unsaved tab opens a save prompt. Scratch projects are opened from a fresh `.rpp` in `tests/tmp/` and saved in place with `Main_SaveProject` before closing. `Main_SaveProjectEx` writes a copy and leaves the project unsaved, so it doesn't prevent the prompt. The runner won't quit REAPER while any project is unsaved.
- If REAPER is already open (the user's own session), don't launch the tests. Ask the user first.
- If a run stalls, check REAPER's windows with the computer-use `app_list_windows` / `app_screenshot` tools, which capture only REAPER, not a full-screen screenshot.

## Architecture Overview

See PLAN.md. `MUS109_Mix_Diagrams.lua` is the entry action. It runs `setup_check.lua` (pure, takes the `reaper` table, checks REAPER 7+ and ReaImGui 0.10+), then loads ReaImGui with the pinned 0.10 API (`require 'imgui' '0.10'`). Modules load from the script's own folder with `dofile`. Tests fake missing or old installs by wrapping the real `reaper` table, and set the `MIX_DIAGRAMS_SMOKE` global to run the window for N frames and report back.

- `attrs.lua` (pure) defines the state attributes students record: `pan_l`/`pan_r` in degrees (negative = left, ±45 max), `distance` 1 (near) to 5 (far), `freq_lo`/`freq_hi` in Hz, `density` 1–5, and `dynamic` pp–ff. It also handles coercion, defaults, encode/decode, and `normalize`, which returns the values plus an `unset` set so diagrams can tell which values are only defaults.
- `model.lua` maps the project to plain tables. Regions are sections. Tracks in the `ANALYSIS` folder are sources, and a folder directly inside it is a tier. Items on a source track are states, with attributes in `P_EXT:mus109_*`. Tracks carry a `P_EXT:mus109_role` of root, tier or source. `model.read(r, proj)` returns `{sections, sources, tiers, timebase}`. Writers (`add_source`, `add_state`, `add_section`, `write_attrs`) keep folder depths balanced. Callers own undo blocks.
- `shapes.lua` (pure) defines the neutral drawing format every layout returns: a `doc` with width, height, title, background and an ordered `shapes` list of rect, circle, line, polyline, polygon and text. The header comment documents every field. It also provides `validate(doc)` and `text_width` / `block_width` estimates for sizing margins. Layouts should add boxes first and labels last, and use `halo` on labels that sit over patterns.
- `svg.lua` (pure) renders a doc to standalone SVG text for Word. It uses presentation attributes only, with no CSS, `dominant-baseline` or `paint-order`. A pattern fill is drawn over a plain fill, and a halo is a stroked copy of the text drawn underneath. `drawio.lua` must accept the same docs.
- `palette.lua` (pure) provides the course figures' draw.io pastel fill/stroke pairs for sources without a track color, tints track colors (light fill, darker outline), and colors sections.
- `timeline.lua` (pure) holds the pieces every time-based diagram shares: `extent`, `scale`, `merge_spans` (split items don't show as gaps), `fit_label`, and `section_bar`, the labeled section strip with timestamps or measure numbers (`project.timebase`). Reuse it for the frequency-over-time, stereo location and dynamic contour layouts.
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
  - `span` picks what a figure covers: one section (`section`), a run (`from`/`to` indices), or the whole song (`whole`). A figure covering two or more sections gets a section strip above the plot, dashed boundary lines, and widens up to 1100 px. `build_all` takes `cover = 'sections' | 'song' | 'range'`; the panel's "Covers" radio (Each section / Whole song / Some sections with From/To) stores `freq_time_cover` and `freq_time_from`/`_to` as region numbers so renames don't break the choice.
  - `blocks` clips each source's spans to the section and merges touching spans with the same range.
  - Boxes are see-through and drawn biggest first, with a key on the right.
  - `time_ticks` uses barlines (from `model.read` `section.barlines`) in measures mode, otherwise round-second steps.
  - Sources are never told apart by color alone (Tate asked for this, 2026-11-15, for color-blind readers and grayscale printing):
    - Each shown source gets a `LOOKS` entry (fill pattern × solid or dashed outline, 8 before repeating), and the key swatches show the same look.
    - `place_labels` writes names inside boxes without collisions. Boxes in the same spot share one label in folder order; a label is left off when there's no room.
  - Students choose which sources appear with the Frequency tab's "Includes N of M sources Choose…" popup, stored per track as `P_EXT:mus109_freq_time = 'hide'` (`source.hide_freq_time`; it carries over when moving tiers). Hidden sources leave the figure, the key and the missing note.
- `drawio.lua` (pure) renders a doc to uncompressed `.drawio` XML. It copies the conventions of Tate's own draw.io figures, read from the XML embedded in `content/lectures/week-15/waxahatchee-fire/figures/*.drawio.png` on the MUS 109 site:
  - A text centered on a box with an `id` becomes that box's `value`, so a label and its box edit as one cell. Row labels such as the form chart's source names stay separate `text;` cells.
  - Patterns map to `fillStyle=dots|hatch|cross-hatch`, drawn in the outline color, because draw.io draws a pattern in the fill color and a pastel fill made it faint. `fill_opacity` maps to `fillOpacity`.
  - Lines become `endArrow=none` edges.
  - Polygons use `shape=mxgraph.basic.polygon;polyCoords=…`.
  - A halo becomes `labelBackgroundColor`.
  - Standalone text is placed in a box sized from `shapes.block_width`, because draw.io has no baseline anchor. Rotated text rotates around the box center, not the SVG anchor.
- `export.lua` writes docs into a `Diagrams` folder next to the saved `.rpp`. If the project is unsaved, it tells the student to save first. Each doc is written in every format in `export.FORMATS`: SVG for Word and `.drawio` for editing. Other details:
  - `safe_name` makes file names safe on Windows.
  - `clear(dir, prefix, rest)` removes the tool's earlier files of one kind before re-exporting, so renamed sections leave no stale figures. Per-section exports clear only numbered files (`rest = '^ %d%d '`); whole-song and chosen-sections figures are named `<prefix> - <what it covers>` and only overwrite themselves, so students can keep several. Call `EnumerateFiles(dir, -1)` first, because REAPER caches folder listings.
  - `open_folder` uses `ExecProcess(..., -1)`, which needs no SWS.
- Export actions are `actions.export_form` / `export_frequency`, returning `ok, msg, {dir, files, missing}`. They are not undo steps. Export buttons sit on the tab that holds a diagram's values (form chart on Sections, frequency figures on Frequency). "Open Diagrams folder" is in the window footer on every tab whenever the project is saved, and creates the folder if needed. The frequency "Put each tier in its own panel" choice (shown only when the project has tiers) is the project setting `freq_panels`.
- Checking SVG output by eye: tests write samples to `tests/tmp/*.svg`. `qlmanage -t` crops wide images to a square, so preview a copy whose `<svg>` width, height and viewBox are all set to the same square size.
- `actions.lua` contains every edit the panel makes, each as one undo step labeled "MUS 109: …". Actions return `ok, message` for the panel's status line and never draw UI. `model.update_section` re-reads the region by number before writing, so an older copy of a section can't undo an earlier edit.
- `ui.lua` is the ReaImGui panel, with Sources and Sections tabs. It re-reads the model only when `GetProjectStateChangeCount` changes. Text and color fields save when the edit ends (Enter, clicking away, or releasing the mouse), so each change is one undo step. `ui.select_tab` / `ui.drawn_tab` exist for tests.
- `ui_spans.lua` draws the Space, Frequency and Loudness tabs. Each shows only the values one kind of diagram uses, at most two, because students make one diagram at a time (Tate's direction, 2026-11-14):
  - Space: stereo arc + distance, for the holistic environment and stereo location graph.
  - Frequency: log frequency band + density, for the frequency spectrum diagrams.
  - Loudness: dynamic level.
  Each tab is laid out as numbered steps in the order a student works (Tate found exports-first confusing, 2026-11-15): "1. Mark when a source plays", "2. Describe <source>, <start> to <end>" (the heading names the span being edited), and "3. Export" on tabs that have a figure. Step 1 is the same on every tab: mark a span from the time selection, or split the selected span at the edit cursor (the right part keeps its values). Its source list follows the selected span or track, and a source picked from the list holds only until the selection changes. Edits apply to every selected span. On Frequency, step 3 is a table with one row per figure: a thumbnail (a white page sketching the figure in the palette pastels, so the two figures are told apart at a glance), the figure's name matching its file name ("Frequency spectrum", "Frequency over time"), a one-line description, the option that changes only that figure, and an "Export N figures" button whose wording matches the status message ("Saved N frequency over time figures"). The arc and band are ImGui draw-list canvases over an `InvisibleButton`; a drag previews live and saves on release. Tab order: Sections, Sources, Space, Frequency, Loudness. A diagram's export and preview should go on its own tab.
- Text boxes that add things (source, tier, section names) must not use `InputTextFlags_EnterReturnsTrue`. With it, ImGui keeps the typed text inside the widget until Enter, so the Add button saw an empty name. Use `name_entry` in `ui.lua`; a test guards this.
- `editor_geom.lua` (pure) holds the arc and frequency math, snapping (whole degrees, 2-significant-figure Hz, minimum 2° width, a click on the band = third octave), and the readout labels.
- Model, action and panel tests run in scratch project tabs (see the hang notes under Build & Test).

## Conventions & Patterns

_Add your project-specific conventions here_
