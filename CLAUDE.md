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

macOS has no `timeout` command. Without `MIX_TEST_QUIT=1`, REAPER stays open after the tests.

## Architecture Overview

See PLAN.md. `MUS109_Mix_Diagrams.lua` is the entry action. It runs `setup_check.lua` (pure, takes the `reaper` table, checks REAPER 7+ and ReaImGui 0.10+), then loads ReaImGui with the pinned 0.10 API (`require 'imgui' '0.10'`). Modules load from the script's own folder with `dofile`. Tests fake missing or old installs by wrapping the real `reaper` table, and set the `MIX_DIAGRAMS_SMOKE` global to run the window for N frames and report back.

- `attrs.lua` (pure) defines the state attributes students record: `pan_l`/`pan_r` in degrees (negative = left, ±45 max), `distance` 1 (near) to 5 (far), `freq_lo`/`freq_hi` in Hz, `density` 1–5, and `dynamic` pp–ff. It also handles coercion, defaults, encode/decode, and `normalize`, which returns the values plus an `unset` set so diagrams can tell which values are only defaults.
- `model.lua` maps the project to plain tables. Regions are sections. Tracks in the `ANALYSIS` folder are sources, and a folder directly inside it is a tier. Items on a source track are states, with attributes in `P_EXT:mus109_*`. Tracks carry a `P_EXT:mus109_role` of root, tier or source. `model.read(r, proj)` returns `{sections, sources, tiers, timebase}`. Writers (`add_source`, `add_state`, `add_section`, `write_attrs`) keep folder depths balanced. Callers own undo blocks.
- `shapes.lua` (pure) defines the neutral drawing format every layout returns: a `doc` with width, height, title, background and an ordered `shapes` list of rect, circle, line, polyline, polygon and text. The header comment documents every field. It also provides `validate(doc)` and `text_width` / `block_width` estimates for sizing margins. Layouts should add boxes first and labels last, and use `halo` on labels that sit over patterns.
- `svg.lua` (pure) renders a doc to standalone SVG text for Word. It uses presentation attributes only, with no CSS, `dominant-baseline` or `paint-order`. A pattern fill is drawn over a plain fill, and a halo is a stroked copy of the text drawn underneath. `drawio.lua` must accept the same docs.
- `palette.lua` (pure) provides the course figures' draw.io pastel fill/stroke pairs for sources without a track color, tints track colors (light fill, darker outline), and colors sections.
- `timeline.lua` (pure) holds the pieces every time-based diagram shares: `extent`, `scale`, `merge_spans` (split items don't show as gaps), `fit_label`, and `section_bar`, the labeled section strip with timestamps or measure numbers (`project.timebase`). Reuse it for the frequency-over-time, stereo location and dynamic contour layouts.
- `layout_*.lua` (pure) take the `model.read` table and return a shapes doc. `layout_form.lua` draws the section bar plus one row per source, grouped by tier, and widens the chart (up to `max_plot_width`) so section names fit.
- Checking SVG output by eye: tests write samples to `tests/tmp/*.svg`. `qlmanage -t` crops wide images to a square, so preview a copy whose `<svg>` width, height and viewBox are all set to the same square size.
- Model tests run in a scratch project tab (action 40859), which is then saved to `tests/tmp/` (gitignored) so closing it never prompts.

## Conventions & Patterns

_Add your project-specific conventions here_
