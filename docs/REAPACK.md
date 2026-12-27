# ReaPack: where the contour JSFX lives

How the tool ships through ReaPack (decision from bead mix-hy9.9; index and trial from bead mix-hy9.10, 2026-12-20).

## Recommendation

**Keep what the script does today: copy `mus109_dynamic_contour.jsfx` into `<resource>/Effects/MUS109/` the first time the panel opens. When the tool is published through ReaPack, ship the JSFX inside the script's package as a plain extra file, not as a ReaPack effect.**

That needs no Lua change, keeps the effect's name in saved projects as it is (`JS:MUS109/mus109_dynamic_contour.jsfx`), and the ZIP install and the ReaPack install behave the same. The cost: ReaPack doesn't manage the copy in `Effects/MUS109/`. It appears when the panel first opens, and it stays behind if the package is uninstalled, which is what saved projects want.

A second effect, `mus109_listen_in_parts.jsfx` ("Listen in parts", in Monitoring FX), ships and installs the same way (`model.install_fx`). It is copied when the panel's **Listen in parts** button is clicked, not when the panel opens.

## How it works today

- `model.install_contour_fx` reads `mus109_dynamic_contour.jsfx` from the script's own folder and writes it to `<resource>/Effects/MUS109/` when that file is missing or different. It runs when the panel opens (`ui_contour.new`) and when the contour track is made (`ensure_contour`).
- The contour track adds the effect as `JS:MUS109/mus109_dynamic_contour.jsfx`, and that is what the `.rpp` saves (`<JS MUS109/mus109_dynamic_contour.jsfx ""`). REAPER finds it by that path under `Effects/`, on macOS and Windows alike.
- `MUS109_Check_Setup.lua` checks that the JSFX is next to the scripts (`OTHER_FILES`). It doesn't check `Effects/MUS109/`, and it doesn't need to: nothing reads that copy until the panel opens.
- Opening a project on a computer without the JSFX stops at a REAPER dialog. The points stay in the project, and **Fix track** on Loudness › Whole track installs the effect and brings it back once the panel has run there.

## What ReaPack does with a package's files

ReaPack installs each file of a package into the REAPER resource folder, at a path set by the file's type and the index, not by the file's extension:

| File in the index | Lands in |
|---|---|
| `type="script"` (the default in a script package) | `Scripts/<index name>/<category>/<file>` |
| `type="effect"` | `Effects/<index name>/<category>/<file>` |
| `type="data"` | `Data/<file>` |

The index name is the `name` attribute of `<index>`. Every package sits in a category, so an effect always lands at least one folder deeper than `Effects/MUS109/`. A `.jsfx` file with no `type` in a script package is just a file: it goes next to the scripts and nothing scans it. Only files with a `main` attribute are added to the Action List.

These rules come from ReaPack's source (`Source::targetPath` in `src/source.cpp`, the parser in `src/index_v1.cpp`) and match a ReaPack install on Tate's Mac (`Scripts/ReaTeam Extensions/API/imgui.lua`). An install of this tool's own package through ReaPack was tried on 2026-12-20 (see "Trial install" below).

ReaPack owns the files it installs: it overwrites them on update and deletes them on uninstall. It leaves everything else in the resource folder alone, including `Effects/MUS109/`.

## Options

| | 1. Script copies the JSFX (today), JSFX ships as a plain file in the package | 2. ReaPack installs the JSFX as an effect | 3. No effect: keep the contour in track state |
|---|---|---|---|
| Student | Installs one package. Nothing else. | Installs the package, which brings the effect. Nothing at first use. | Installs one package. Draws the contour in the panel, not on a REAPER envelope lane. |
| On ReaPack install or update | Scripts and the JSFX source are replaced under `Scripts/`. `Effects/MUS109/` is untouched and refreshed at the next panel open if the JSFX changed. | ReaPack replaces both. | Scripts only. |
| Projects already saved | Unchanged. | The effect is now `JS:<index name>/<category>/mus109_dynamic_contour.jsfx`. Projects saved with `JS:MUS109/…` (Tate's own, the test projects) open with the effect missing until each one's `<JS` line is renamed, or the old copy is left in place too. | The existing contour (an FX envelope) isn't read anymore; it would need a one-time conversion. |
| Project opened on another computer | Missing-effect dialog until the panel has been opened there once, then **Fix track**. Same as today. | The effect is there as soon as the package is installed, so no dialog. With the ZIP install there is no effect file unless the script still copies it, which brings back option 1 and two owners of one file. | Nothing is missing, ever. |
| Windows and macOS | Same layout and the same saved name on both. The resource folder differs and comes from `GetResourcePath()`. | Same. ReaPack writes the same relative paths on both. | Same. |
| Check Setup | Passes as written: the JSFX is next to the scripts. | `OTHER_FILES` check must look in `Effects/<index name>/<category>/` instead. | The check and `OTHER_FILES` entry go away. |
| Maintained by | This repo. | This repo plus the index, which must list both files in step. | This repo, with a new editor, tests and workflow docs. |
| Code change | None. | `contour.FX_DIR` / `FX_NAME`, `install_contour_fx`, `ensure_contour`, Check Setup, tests, docs. | A new contour editor and storage, against the 2026-12-17 choice to draw with REAPER's envelope tools. |

Option 2 could keep today's exact path with `file="../mus109_dynamic_contour.jsfx"` in an index named `MUS109`: ReaPack's path code honors `..` up to the index-name folder. That is untested and easy to break when the index is regenerated, so it isn't recommended.

## Why option 1

- It is the only option where the ZIP install and the ReaPack install run the same code and save the same effect name. Students use both (ReaPack needs the internet; the ZIP is the fallback).
- The one real advantage of option 2, the effect arriving before the panel is first opened, matters only for a project made on another computer and opened before the tool is run. The Fix track button already covers that.
- The copy in `Effects/MUS109/` is read only by REAPER, when a project with a contour track is opened (the instructor batch export strips FX and doesn't need it), so "updated at the next panel open" is soon enough.

## How the package is set up

`tools/make_index.sh` builds the index for this repo:

- `index.xml` at the repo root is the generated index, committed with the scripts. A test checks that it lists every root `.lua` and `.jsfx` file once, with the right `main` attributes and version. Files added since the released version stay out until the next release (the test lists them for that version).
- The package is one `<reapack name="MUS109_Mix_Diagrams.lua" type="script" desc="MUS 109 Mix Diagrams">` in category `Mix Diagrams`, index name `MUS109`. The three entry scripts (`MUS109_Mix_Diagrams.lua`, `MUS109_Check_Setup.lua`, `MUS109_Export_All_Projects.lua`) have `<source main="main">`; every other `.lua` file and `mus109_dynamic_contour.jsfx` are plain sources with `file="..."`, no type and no main. The JSFX therefore lands next to the scripts in `Scripts/MUS109/Mix Diagrams/`.
- By default each source URL is `https://github.com/tatecarson/reaper-mix-diagrams/raw/v<version>/<file>`: the release tag, so a release's files stay put. `tools/make_index.sh <base-url>` overrides the base, and `tools/reapack_trial.sh` passes `file://<checkout>` to install from the local checkout.
- To release a new version, follow "Releasing an update" below.

Students follow step 4 of `docs/INSTALL.md`: **Extensions > ReaPack > Import repositories...** with `https://raw.githubusercontent.com/tatecarson/reaper-mix-diagrams/main/index.xml`, then **Browse packages...**, filter `MUS109`, right-click **MUS 109 Mix Diagrams**, **Install v<version>**, **Apply**. Step 5 keeps the ZIP and Load ReaScript path as the fallback.

Code changes that came with this:

- `MUS109_Check_Setup.lua`'s missing-files fix asks whether ReaPack owns the script (`ReaPack_GetOwner`). If so, it says to reinstall **MUS 109 Mix Diagrams** from **Browse packages...** and points at step 4 of `docs/INSTALL.md`; if not (a ZIP copy, an older ReaPack without that query, or an error), it keeps the "unzip the download again" fix and points at step 5.
- `model.install_contour_fx` keeps an already-installed `Effects/MUS109/mus109_dynamic_contour.jsfx` when the script folder has no JSFX (for example a student who copied only the `.lua` files). With the JSFX next to the scripts it still updates a missing or different installed copy as before.

`tools/make_release.sh` stays as it is for the ZIP.

## Trial install (2026-12-20)

(Since 2026-12-21 the trial runs in the headless test VM on the Samples drive; the 2026-12-20 results below are from a private REAPER on the Mac, and all 15 checks also pass in the VM, from the checkout and from the published index.) `tools/reapack_trial.sh` starts a REAPER of its own (`-newinst -cfgfile`, with its own empty `Scripts` and `Effects` folders and ReaPack's config and registry inside the temp resource folder), builds an index for the checkout with `tools/make_index.sh "file://$CHECKOUT"`, and runs `tools/reapack_trial.lua`. The driver adds that index as repository `MUS109` with `ReaPack_AddSetRepository('MUS109', URL, true, 1)` and calls `ReaPack_ProcessQueue(true)` so ReaPack synchronizes and installs with auto-install on.

On 2026-12-20 in REAPER 7.86/macOS-arm64 with ReaPack 1.2.6, every check passed:

- All 34 package files (33 Lua files and the JSFX) were installed into `Scripts/MUS109/Mix Diagrams/`, byte-identical to the checkout, with nothing else in that folder. `Effects/MUS109/` did not exist yet.
- `ReaPack_GetOwner` reported ReaPack owns every installed file.
- Only the three entry scripts appeared in the Action List; no module or the JSFX did.
- `MUS109_Check_Setup.lua` run from the installed folder passed and found all 31 checked files next to the script.
- Making a contour track copied the JSFX into `Effects/MUS109/` and the track saved `JS:MUS109/mus109_dynamic_contour.jsfx`; REAPER loaded the effect by name.
- The panel opened from the installed folder for 20 frames.

On 2026-12-21 the same trial passed over the internet: with `MIX_TRIAL_INDEX_URL` set to the PR branch's `index.xml` on `raw.githubusercontent.com`, ReaPack downloaded every file from tag `v0.0.1` on GitHub (the repository is public), and all 15 checks passed, including byte-identical files.

The trial itself uses ReaPack's ReaScript API (`ReaPack_AddSetRepository`) with auto-install, not ReaPack's windows. On 2026-12-21 step 4 was clicked through by hand on macOS, in a private REAPER 7.86 with ReaPack 1.2.6 and the published `main` index:

- **Import repositories...** shows "Type or paste one or more repository index URLs (one per line):". After **OK**, it and the **Manage repositories** window behind it closed with no message; reopening **Manage repositories...** listed **MUS109** with the index URL.
- **Browse packages...** listed **MUS 109 Mix Diagrams** (category Mix Diagrams, version 0.0.1, author Tate Carson); filter `MUS109` left that one row. The right-click menu item reads **Install v0.0.1**. **Apply** showed a **Transaction report**: "All done!", Installed (1), Errors (0). All 34 files landed in `Scripts/MUS109/Mix Diagrams/`.
- The action list, filtered on `MUS109`, showed the three entry scripts and no modules. **Script: MUS109_Mix_Diagrams.lua** opened the panel (v0.0.1, ReaImGui 0.10.0.2) and copied the JSFX to `Effects/MUS109/`.

Not yet tried by hand: Check Setup's Reinstall hint in a ReaPack install, **Synchronize packages**, and Windows.

Tags `v0.0.1` through `v0.0.5` are pushed. `MIX_TRIAL_INDEX_URL=https://raw.githubusercontent.com/tatecarson/reaper-mix-diagrams/main/index.xml tools/reapack_trial.sh` checks the published index; then run the GUI import/install once (and on Windows if possible) before students are told to use step 4.

## Releasing an update

ReaPack offers an update only when the version changes. `main`'s `index.xml` is live at once and downloads every file from tag `v<version>`, so **always push the tag before merging**. Merged without its tag, a release breaks installs and updates until the tag is pushed. For each release, on a release branch:

1. Bump `VERSION` in `MUS109_Mix_Diagrams.lua` and in `MUS109_Check_Setup.lua`. Add a `CHANGELOG.md` entry, and update the example version in `docs/INSTALL.md`.
2. Commit.
3. Run `tools/make_index.sh > index.xml`.
4. Commit.
5. Run the tests: `tests/run_isolated.sh "$PWD"` and `tools/reapack_trial.sh "$PWD"`, and `tests/run_windows.sh "$PWD"` before a release to students.
6. Tag that commit `v<version>` and push the tag.
7. Check that every URL in the index downloads the file in the checkout. This prints nothing when they all do:

   ```sh
   grep -o 'https://[^<]*/raw/v[^<]*' index.xml | while read -r url; do
     curl -fsSL "$url" | cmp -s - "${url##*/}" || echo "BAD $url"
   done
   ```

8. Merge to `main`. This publishes the update.
9. Check the published index: `MIX_TRIAL_INDEX_URL=https://raw.githubusercontent.com/tatecarson/reaper-mix-diagrams/main/index.xml tools/reapack_trial.sh`.

Once the tag is pushed, don't change a packaged file (`*.lua`, `*.jsfx`) on the release branch: the tag wouldn't include the change, so it needs a new version. Never add a file to the index under a version that is already tagged. A fix merged without these steps never reaches ReaPack users.

## Sources

- ReaPack user guide: https://reapack.com/user-guide (install, synchronize, uninstall "may keep" files the package created, offline use)
- ReaPack index format: https://github.com/cfillion/reapack/wiki/Index-Format (also on Codeberg): `category`, `reapack`, `source` elements and the `file`, `type` and `main` attributes
- reapack-index packaging: https://github.com/cfillion/reapack-index/wiki/Packaging-Documentation (package type by extension, `@noindex`, `@provides`)
- ReaPack source, `src/source.cpp` and `src/index_v1.cpp`: where each file type is installed; `src/reapack.cpp`, `src/api_repo.cpp`, `src/import.cpp` and `src/receipt.cpp`: the ReaScript API, import dialog and Reinstall ticket
