# Changelog

## Unreleased

- **Listen in parts**, at the bottom of the panel: hear your track one octave band at a time, or as mid, side, left or right. Its window shows the bands on the figures' frequency axis, with a bar that follows the song in each, and the signal on the sound stage. It goes in REAPER's Monitoring FX, so it changes only what you hear: it is never saved in your project and never changes a render. **Back to normal** returns to the whole mix, and so does restarting REAPER.

## 0.0.5 (2026-12-24)

- On Windows, you can now export from a project saved very deep in folders. Before, when the folder path came to about 250 characters, no figures were saved.
- On Windows, **Open Diagrams folder** and **Open report** now tell you when a path is too long for Windows to open (over 259 characters), and how to fix it. Before, they opened your Documents folder or the wrong folder instead.
- Holistic environment: a long source name now goes on two lines. One too long for that is cut off and numbered, with the full name under the stage.
- For instructors: `MUS109_Export_All_Projects.lua` now says what to pick before the folder or file window opens. On a Mac, those windows have no title.
- For instructors: two projects in one folder whose long names start alike no longer share a figures folder, where the second replaced the first one's figures.
- For instructors: the export summary now lists folders with no project, folders too deep to search, `.rar` and `.7z` files, contours that look undrawn or lack an RDL, and projects open with unsaved changes. On Windows, it also notes figures whose paths are too long for File Explorer or Word to open.

## 0.0.4 (2026-12-23)

- Dynamic contour: **Show measured loudness (LUFS)** now reads reversed audio, and items that play only a section of their file, as you hear them. Before, the dotted line could follow the file from its start and in its forward order.
- Dynamic contour, on a Mac: when you replace the audio file with a new mix of a different length, the dotted line now uses the new length.
- Dynamic contour: the small picture beside the export button now shows a line that slides between levels, like the figure, not stair steps.
- **Check Setup**, on Windows: the steps for copying the report now work. Right-click inside the **ReaScript console output** window, choose **Select All**, then press **Ctrl+C**.
- Install guide: added help for Windows laptops with ARM processors, including which ReaPack file to download.
- The tool's automated tests now pass on Windows (in a virtual machine) as well as on a Mac.

## 0.0.3 (2026-12-22)

- Dynamic contour: **Show measured loudness (LUFS)** measures again when you replace the audio file with a new mix of the same name. Before, the dotted line could keep showing the old mix's loudness. With the panel open, the line updates a few seconds after the new file is saved.
- For instructors: `MUS109_Export_All_Projects.lua` now exports the dynamic contours students drew. Before, it skipped every one. The contour's effect doesn't need to be installed on the instructor's computer.
- The tool now has an MIT license.

## 0.0.2 (2026-12-21)

- Dynamic contour: **Show measured loudness (LUFS)** adds a dotted line of the audio file's short-term loudness (LUFS-S, one reading every 3 seconds) with its own scale, to compare with what you drew. Off by default.

## 0.0.1 (2026-12-21)

The first version of MUS 109 Mix Diagrams.

### Panel

- Sections, Sources, Space, Frequency and Loudness tabs.
- Sections are REAPER regions, sources are tracks in an ANALYSIS folder, tiers are folders inside it, and spans are empty items.
- Mark a span from the time selection, or split one at the edit cursor. Edit several selected spans at once.
- Stereo position and width on an arc, with gradual pans. Distance, frequency range, density and dynamic level.
- A live preview of the figure beside the controls on the Space, Frequency and Loudness tabs (both Loudness inner tabs).
- **Carry** button in step 1 of the Space, Frequency and Loudness tabs: copies the sources still playing at the end of a section into the next one, as one undo step.
- **Open Diagrams folder** and **Open report** buttons at the bottom of every tab.
- Each change is one undo step.
- A startup check for REAPER 7 and ReaImGui 0.10, with install steps if either is missing.

### Figures

- Form chart.
- Frequency spectrum, one figure per section.
- Frequency over time, for each section, the whole song or a run of sections.
- Holistic environment sound stage, one figure per section.
- Stereo location graph over time.
- Loudness balance graph: each source's dynamic level, pp to ff, over time.
- Dynamic contour: how loud the whole track feels, drawn as a REAPER envelope, with the reference dynamic level (RDL).
- Sources are told apart by fill pattern and outline style as well as color, in the frequency over time and stereo location figures, and by line style and labels on the lines in the loudness balance graph.
- Each source keeps the same pattern and outline, or line style, in every figure.
- Tier panels, source selection, and time or measure labels.
- Export to SVG and draw.io, in a Diagrams folder next to the project.
- Report page (`Diagrams/index.html`): every exported figure with its caption and a **Download PNG** button, for Google Docs.
- Exporting again removes only the tool's own out-of-date figures. A renamed copy, such as `Form chart edited.drawio`, is kept. A figure edited and kept under its original name is still replaced when that figure is exported again.

### For instructors

- `MUS109_Export_All_Projects.lua`: regenerates every diagram for every `.rpp` under a folder of submissions, without changing the students' files, and writes `MUS109 export summary.txt`.

### Other

- **MUS 109 Check Setup** (`MUS109_Check_Setup.lua`): a week 1 check of REAPER, ReaImGui and the tool's files, with a fix and an install-guide heading for each problem.

- Install guide for Mac and Windows.
- Student workflow guide.
- A demo project based on Waxahatchee's "Fire".

### Not included yet

- A test pass on Windows.
