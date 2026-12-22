# MUS 109 Mix Diagrams: plan

A REAPER script for MUS 109 (Musicianship II). Students annotate a finished stereo recording while listening, and the tool exports the Moylan-style diagrams the course asks for. The analysis is stored in the `.rpp`, so the REAPER file students submit with the final paper contains everything needed to regenerate their figures.

## Decisions so far (2026-11-14)

- **Input:** finished stereo mixes (WAV/FLAC), analyzed by ear. The tool records what students hear and doesn't read track pan/EQ settings.
- **Export:** SVG for Word, `.drawio` for editing in draw.io, and an `index.html` page with PNG downloads (Google Docs can't import SVG).
- **v1 diagrams:** form/arrangement chart, frequency spectrum (snapshot and over time), holistic environment, stereo location graph.
- **Later:** dynamic contour with RDL (plus optional measured LUFS overlay) and an instructor mode that regenerates diagrams from a submitted `.rpp`.
- **UI toolkit: ReaImGui** (chosen 2026-11-14). Exported diagrams are the same with any UI toolkit. ReaImGui gives the panel real text fields, dropdowns, tables, tooltips, docking and HiDPI text without hand-rolling widgets, as ADR Cue's `adr_text.lua` had to.
  - Pin the ReaImGui **0.10 API**: `package.path = reaper.ImGui_GetBuiltinPath() .. '/?.lua'` then `require 'imgui' '0.10'`. The latest release is v0.10.0.5 (2026-04-16, checked through the GitHub API on 2026-11-14), and 0.10 renamed and moved several functions (fonts, `ChildFlags_Borders`, item flags). The minimum supported ReaImGui is 0.10. Newer ReaImGui keeps running 0.10-API code through its shim.
  - Install: students use their own PCs, on macOS and Windows (decided 2026-11-14), and install ReaPack and then ReaImGui from the default ReaTeam Extensions repo themselves. Fallback: the release ZIP includes per-platform ReaImGui binaries (LGPL-3.0, so redistribution is allowed with license and source link) plus steps to copy them into `UserPlugins/` and restart REAPER. Cover macOS Gatekeeper and Apple Silicon vs Intel.
  - Startup guard: check for a minimum REAPER version (7.x) and for ReaImGui. If `ImGui_CreateContext` is missing, show a `reaper.MB` with install steps and the detected versions, then exit cleanly.
  - A week-1 "Check setup" action reports OS, REAPER and ReaImGui versions so install problems surface before the first diagram assignment.
  - Windows needs its own test pass before release (paths, export folder, HiDPI).
  - ReaPack published: `index.xml` and ReaPack install steps are in place (docs/INSTALL.md step 4, docs/REAPACK.md), trial-installed in a private REAPER. Remaining: make the repo public, push tag `v0.0.1`, and try the Browse packages window by hand. The contour JSFX ships inside the script's package as a plain file; see [docs/REAPACK.md](docs/REAPACK.md).
  - Custom canvases (stereo arc, frequency axis, diagram preview) use the ImGui draw list and `InvisibleButton` for drag handling.
- **Distance scale** (Tate, 2026-12-22): keep the 5-row scale (1 near to 5 far), not free vertical placement.
- **License** (Tate, 2026-12-22): MIT, see [LICENSE](LICENSE).

## Course references

Course site: `~/course_websites/s-26-mus-109-musicianship-II/content/`

- `lectures/week-15/waxahatchee-fire/figures/`: holistic environment, loudness graph and frequency spectrum, drawn by hand in draw.io. These are the visual targets.
- `lectures/week-6/moylan-6/InYourEyesAnalysis.drawio.png`: frequency spectrum over measures, with a key.
- `lectures/week-9/space-2/f8.4.png`, `f8.5.png`: stereo location axis in degrees and the two-tier stereo imaging graph.
- `lectures/week-12/loudness/dynamic-contour-graph.png`: program dynamic contour with RDL.
- `assignments/final-paper.md`: requires at least 4 diagrams in at least 3 types (frequency plot, holistic sound stage, stereo image graph, loudness graph), plus the REAPER file.

## Data model (REAPER-native)

| Concept | REAPER object | Notes |
|---|---|---|
| Section (form) | Project region | Name = label ("Verse 1"). Tempo map, if set, gives measure numbers. |
| Sound source | Track in an `ANALYSIS` folder | Track name = source, track color = diagram color. Optional subfolder = tier/group (Drums, Vox). |
| Source state over time | Empty item on the source track | Item span = when the source sounds. Split the item to mark a change. |
| State attributes | Item `P_EXT:mus109_*` | `pan_l`, `pan_r` (degrees, -45..45 as in Fig 8.4), `distance` (1 front to 5 rear), `freq_lo`, `freq_hi` (Hz), `density` (1–5), `dynamic` (pp–ff). |
| Dynamic contour | "Dynamic level" envelope of `mus109_dynamic_contour.jsfx` on a `DYNAMIC CONTOUR` track | pp–ff in 11 steps (odd = between two levels); the script installs the JSFX into `Effects/MUS109/`. The RDL is stored on that track (`P_EXT:mus109_rdl`) on the same scale, because project ext state isn't undoable. |

## Panel

- Source list (add, rename, recolor). Button to create a section from the time selection.
- Editor for the selected item: drag a box on a stereo-field arc for position and width, drag a band on a log frequency axis (Low/Mid/High at 200 Hz and 1.3 kHz, matching the In Your Eyes example), click rows to set distance and density.
- Button to carry states into the next section, which copies items forward.
- Live preview of the chosen diagram at the edit cursor or the current section.

## Diagrams

1. **Form/arrangement:** section bar with timestamps or measures, plus a source × section presence grid.
2. **Frequency spectrum, snapshot:** one column per section or two panels as in Waxahatchee Fig 3, with Low/Mid/High axis and Hz labels.
3. **Frequency spectrum, over time:** sources as boxes across time or measures, with a key (In Your Eyes).
4. **Holistic environment:** trapezoid stage with a listener figure, x = stereo position and width, y = distance (Waxahatchee Fig 2). One per section.
5. **Stereo location graph:** L/C/R (and degrees) over time, optional tiers, section labels underneath (Fig 8.5).
6. **Program dynamic contour:** one pp–ff line for the whole track with a dashed RDL, section labels underneath (Fig 9.2, Waxahatchee loudness graph).

## Code layout (mirrors reaper-adr-cue)

```
MUS109_Mix_Diagrams.lua   entry point, ReaImGui guard, defer loop
ui.lua                    ReaImGui panel: source list, item editor, preview
model.lua                 read/write regions, tracks, items, P_EXT -> plain tables
layout_*.lua              one pure module per diagram: model -> shape list
svg.lua                   shape list -> SVG text
drawio.lua                shape list -> .drawio XML
report.lua                index.html with SVG->PNG download
batch_export.lua          instructor mode: every diagram for a folder of student projects
MUS109_Export_All_Projects.lua  instructor action that asks for the folder
tests/Run_tests.lua       pure-module tests, run inside REAPER
```

Layouts emit a neutral shape list (rect, line, text, polygon). Each output format renders that list, so SVG and draw.io always match.

## Milestones

- **P1, before the semester:** model, panel, form chart, both frequency spectrum diagrams, SVG and draw.io export.
- **P2, before the week 8 space lectures:** holistic environment, stereo location graph, HTML/PNG report.
- **P3, by week 12 (loudness):** dynamic contour, RDL, optional measured short-term LUFS overlay.
- **P4:** instructor regeneration mode.
