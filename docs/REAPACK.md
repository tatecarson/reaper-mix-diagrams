# ReaPack: where the contour JSFX lives

A recommendation for Tate (bead mix-hy9.9, 2026-12-20). Nothing here changes code yet.

## Recommendation

**Keep what the script does today: copy `mus109_dynamic_contour.jsfx` into `<resource>/Effects/MUS109/` the first time the panel opens. When the tool is published through ReaPack, ship the JSFX inside the script's package as a plain extra file, not as a ReaPack effect.**

That needs no Lua change, keeps the effect's name in saved projects as it is (`JS:MUS109/mus109_dynamic_contour.jsfx`), and the ZIP install and the ReaPack install behave the same. The cost: ReaPack doesn't manage the copy in `Effects/MUS109/`. It appears when the panel first opens, and it stays behind if the package is uninstalled, which is what saved projects want.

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

These rules come from ReaPack's source (`Source::targetPath` in `src/source.cpp`, the parser in `src/index_v1.cpp`) and match a ReaPack install on Tate's Mac (`Scripts/ReaTeam Extensions/API/imgui.lua`). An install of this tool's own package has not been tried yet (see "Left to do").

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

## If option 1 is chosen

Code: nothing now. The current Lua works under ReaPack as it is, because every module loads from the script's own folder and the JSFX will be in that folder.

When the repository is public:

1. Add a hand-written `index.xml` (or a `reapack-index` header in each entry script). One package, with the three entry scripts marked `main="main"` and everything else, including the JSFX, as plain files:

   ```xml
   <index version="1" name="MUS109">
     <category name="Mix Diagrams">
       <reapack name="MUS109_Mix_Diagrams.lua" type="script" desc="MUS 109 Mix Diagrams">
         <version name="0.0.1" author="Tate Carson" time="...">
           <source main="main">https://github.com/tatecarson/reaper-mix-diagrams/raw/<commit>/MUS109_Mix_Diagrams.lua</source>
           <source main="main" file="MUS109_Check_Setup.lua">.../MUS109_Check_Setup.lua</source>
           <source main="main" file="MUS109_Export_All_Projects.lua">.../MUS109_Export_All_Projects.lua</source>
           <!-- one plain source per module: model.lua, contour.lua, ... (no type, no main) -->
           <source file="mus109_dynamic_contour.jsfx">.../mus109_dynamic_contour.jsfx</source>
         </version>
       </reapack>
     </category>
   </index>
   ```

   With `reapack-index` instead, the JSFX needs `@noindex` (a `.jsfx` is an effect package by extension) and the main script needs `@provides [nomain] mus109_dynamic_contour.jsfx` plus its modules.
2. Docs: an "Install with ReaPack" path in `docs/INSTALL.md` (import the repository, install the package, no Load ReaScript step), the matching lines in `README.md`, and `PLAN.md`'s "Later: publish as a ReaPack repository".
3. Check Setup text: its fix for missing files says "download the ZIP again". A ReaPack install needs "Extensions > ReaPack > Reinstall" instead. One wording change, done with step 2.

Optional hardening, not needed for ReaPack: `install_contour_fx` reads the JSFX next to the script before it looks at `Effects/MUS109/`, so it reports "missing from the script folder" even when the effect is already installed. Checking the destination first would make a student who copies only the `.lua` files still able to open a saved project.

`tools/make_release.sh` stays as it is for the ZIP.

## Left to do

- Trial-install the package from a ReaPack index in a private REAPER (`tests/run_isolated.sh` style) before students are told to use it: confirm the scripts land together under `Scripts/MUS109/Mix Diagrams/`, the JSFX next to them, and that making a contour track still installs the effect.

## Sources

- ReaPack user guide: https://reapack.com/user-guide (install, synchronize, uninstall "may keep" files the package created, offline use)
- ReaPack index format: https://github.com/cfillion/reapack/wiki/Index-Format (also on Codeberg): `category`, `reapack`, `source` elements and the `file`, `type` and `main` attributes
- reapack-index packaging: https://github.com/cfillion/reapack-index/wiki/Packaging-Documentation (package type by extension, `@noindex`, `@provides`)
- ReaPack source, `src/source.cpp` and `src/index_v1.cpp`: where each file type is installed
