# MUS 109 Mix Diagrams

MUS 109 Mix Diagrams is a REAPER script for MUS 109 (Musicianship II). You listen to a finished recording and mark what you hear: the sections of the song, the sound sources, and where each source sits. The tool turns your notes into diagrams you can put in your paper.

The tool records what *you* hear. It does not read the pan, EQ or level settings in REAPER, and it does not analyze the audio for you. The one exception is optional: the dynamic contour can show the measured loudness next to the line you drew.

Your notes are saved inside your REAPER project file (`.rpp`). That is the same file you submit with the final paper.

## Screenshots

These come from the Fire demo (`demo/Fire demo.rpp`). Some use a copy of it with 5 of its 13 sources chosen (Vocals, Keys, Guitar 1, Guitar 2 and Kick) and an example dynamic contour drawn, which the demo file does not include.

1. The panel on the Sections tab, with the Fire demo's six sections.

   ![Sections tab](docs/images/panel-sections.png)

2. The Sources tab, with the Drums tier.

   ![Sources tab](docs/images/panel-sources.png)

3. The Carry button, under **Mark when**.

   ![Carry Verse 3 into Verse 4 button](docs/images/panel-carry.png)

4. The Space tab, with a span selected and the holistic environment preview.

   ![Space tab with preview](docs/images/panel-space.png)

5. Choosing which sources a figure includes.

   ![Source choices for the holistic environment, with 5 of 13 checked](docs/images/panel-choose.png)

6. The Frequency tab, with the frequency spectrum preview.

   ![Frequency tab](docs/images/panel-frequency.png)

7. Loudness, **Each source**, with the loudness balance preview.

   ![Loudness tab, Each source](docs/images/panel-loudness.png)

8. Loudness, **Whole track**, with the dynamic contour preview.

   ![Loudness tab, Whole track](docs/images/panel-contour.png)

9. An exported form chart.

   ![Form chart](docs/images/form-chart.png)

10. An exported frequency spectrum (one section).

    ![Frequency spectrum for Verse 3](docs/images/frequency-spectrum.png)

11. An exported frequency over time figure.

    ![Frequency over time for Verse 1](docs/images/frequency-over-time.png)

12. An exported stereo location graph.

    ![Stereo location for the whole song](docs/images/stereo-location.png)

13. An exported holistic environment.

    ![Holistic environment for Verse 3](docs/images/holistic-environment.png)

14. An exported loudness balance graph.

    ![Loudness balance for the whole song](docs/images/loudness-balance.png)

15. An exported dynamic contour with its RDL.

    ![Dynamic contour for the whole song](docs/images/dynamic-contour.png)

16. The report page that **Open report** opens.

    ![Report page with a Download PNG button](docs/images/report-page.png)

## Install

You need REAPER 7 or newer and the free ReaImGui extension. Follow [docs/INSTALL.md](docs/INSTALL.md) for Mac and Windows.

**With ReaPack (recommended):** in REAPER choose **Extensions > ReaPack > Import repositories...**, paste the address below, then install **MUS 109 Mix Diagrams** from **Extensions > ReaPack > Browse packages...**:

```
https://raw.githubusercontent.com/tatecarson/reaper-mix-diagrams/main/index.xml
```

Then run **Script: MUS109_Mix_Diagrams.lua** from **Actions > Show action list...**. ReaPack also installs updates. Step 4 of [docs/INSTALL.md](docs/INSTALL.md#step-4-install-mus-109-mix-diagrams-with-reapack) has the full steps.

## Load the script

With ReaPack, the tool is already in the action list; skip to step 4. With the ZIP or another copy, load it once first:

1. In REAPER, choose **Actions > Show action list...**.
2. Click **New action...**, then **Load ReaScript...**.
3. Select `MUS109_Mix_Diagrams.lua`. Keep it in the same folder as the other `.lua` files and the two `.jsfx` files.
4. Type `MUS109` in the **Filter** box, select **Script: MUS109_Mix_Diagrams.lua** and click **Run**.

You only load it once. After that, type `MUS109` in the action list's **Filter** box and run it.

In week 1, also run **Script: MUS109_Check_Setup.lua** the same way (ReaPack installs it too; a ZIP install needs it loaded from the folder). It checks REAPER, ReaImGui and the tool's files, and tells you how to fix anything that is wrong. See [Check your setup](docs/INSTALL.md#check-your-setup).

## How to use it

Read [docs/WORKFLOW.md](docs/WORKFLOW.md). It goes from opening your song to putting figures in Word.

To try the tool first, open `demo/Fire demo.rpp`. It is a sample analysis of Waxahatchee's "Fire". It has no audio, and its values are only examples.

Four things in the panel save time:

- **Listen in parts.** At the bottom of the panel, hear your track one octave band at a time, or as mid, side, left or right. It goes in REAPER's Monitoring FX, so it is never saved in your project or rendered. See [Listen to your track in parts](docs/WORKFLOW.md#listen-to-your-track-in-parts).
- **Preview.** The Space, Frequency and Loudness tabs show your figure as you work, so you can see a change before you export.
- **Carry into the next section.** In step 1 on the Space, Frequency and Loudness tabs, a button such as **Carry Verse 1 into Verse 2** copies what is still playing at the end of one section into the next, so you only change what is different.
- **Open report.** At the bottom of the panel, **Open report** opens a web page of your exported figures. Each has a **Download PNG** button, for pasting into Google Docs.

## Figures

| Figure | What it shows | Export it from | File names |
|---|---|---|---|
| Form chart | Which sources play in each section | Sections tab | `Form chart` |
| Frequency spectrum | Each source's frequency range, one figure per section | Frequency tab | `Frequency spectrum 01 Intro`, and so on |
| Frequency over time | When each source plays and where its range sits | Frequency tab | `Frequency over time 01 Intro`, or `Frequency over time - whole song` |
| Holistic environment | Where each source sits on the sound stage, left to right and near to far, one figure per section | Space tab | `Holistic environment 01 Intro`, and so on |
| Stereo location | Where each source sits from left to right as the song goes on | Space tab | `Stereo location 01 Intro`, or `Stereo location - whole song` |
| Loudness balance | How loud each source seems next to the others, pp to ff, as the song goes on | Loudness tab, **Each source** | `Loudness balance - whole song`, or `Loudness balance 01 Intro` |
| Dynamic contour | How loud the whole track feels as it goes on, pp to ff, with the reference dynamic level (RDL) | Loudness tab, **Whole track** | `Dynamic contour - whole song`, or `Dynamic contour 01 Intro` |

Each figure is saved twice, as an `.svg` for Word and a `.drawio` file you can edit. Both go in a `Diagrams` folder next to your `.rpp` file. Every export also rebuilds `Diagrams/index.html`, the report page.

You can save edits under the original name. When you export again, the tool moves your edits to `Form chart (edited).drawio`, for example, then writes the new figure as `Form chart.drawio`. If the first copy already exists, it tries `(edited 2)`, `(edited 3)` and so on. It also protects older files without the tool's signature. The panel lists the files it kept or tells you how many. See [Exporting again](docs/WORKFLOW.md#exporting-again-and-figures-you-edited).

## Course context

The final analysis paper asks for at least four diagrams of at least three types. The types it names are frequency plot, holistic sound stage, stereo image graph and loudness graph. You also submit your REAPER files.

This tool makes all four of those types. [docs/WORKFLOW.md](docs/WORKFLOW.md#what-the-final-paper-asks-for) shows which figure is which type.

## For instructors: export every student's diagrams

`MUS109_Export_All_Projects.lua` regenerates the diagrams for a whole folder of submitted projects. Students don't need it, and it doesn't need ReaImGui.

1. With ReaPack it is already in the action list. With the ZIP, load it the same way as the main script (**Actions > Show action list... > New action... > Load ReaScript...**). Keep it in the tool's folder with the other `.lua` files.
2. Unzip the submissions into one folder first. The script lists zip, rar and 7z files in its summary but doesn't open them.
3. Run **Script: MUS109_Export_All_Projects.lua**. A message says what to pick; click **OK** and choose it. With the JS_ReaScriptAPI extension (from ReaPack) you pick the folder directly. Without it, pick any `.rpp` in the folder. The script then asks whether to use that folder, or to go up one.
4. Check the count in the next message and click **OK**. Each project opens briefly in its own tab.

What it does:

- It reads every `.rpp` in the folder and up to five folders down. It skips `Backups` folders, `*-bak` files and `__MACOSX`.
- It opens a temporary copy of each project with the audio and plugins removed, so a missing file can't stop it. The student's `.rpp` is never changed. Your own open projects aren't changed either.
- It exports all seven figure types, using the choices saved in each project (covers, tier panels, chosen sources). It skips the dynamic contour if the student never drew one.
- Figures go in a `Diagrams` folder next to each `.rpp`. If a folder holds several projects, each gets `Diagrams - <project name>`; long names are cut short, and numbered if two come out the same.
- On Windows, a student with very long folder and file names may get figures whose paths pass 259 characters. They are written, but File Explorer and Word may not open them, and the summary says which students. Shorten those folder names and run the export again.
- A `Diagrams` folder that already has files and no `Regenerated by instructor.txt` file is the student's own. It is left alone, and the new figures go in `Diagrams (regenerated)`.
- It writes `MUS109 export summary.txt` in the folder you chose. It lists each project, how many figures of each type it made, and which sources were left out of a figure for lack of a value. It also lists folders with no project in them, folders too deep to search, and projects you have open with unsaved changes (the figures come from the saved file). Read it: a project with nothing marked still counts as exported, with placeholder figures and a note.

## For developers

See [PLAN.md](PLAN.md) and [CLAUDE.md](CLAUDE.md). Tests run inside REAPER. `tools/make_release.sh` builds the release ZIP into `dist/`.

## License

This project's own code and documentation are under the [MIT License](LICENSE). The license does not cover third-party material, such as ReaImGui (LGPL-3.0), Moylan's figures or the songs analyzed.
