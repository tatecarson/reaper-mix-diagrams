# MUS 109 Mix Diagrams

MUS 109 Mix Diagrams is a REAPER script for MUS 109 (Musicianship II). You listen to a finished recording and mark what you hear: the sections of the song, the sound sources, and where each source sits. The tool turns your notes into diagrams you can put in your paper.

The tool records what *you* hear. It does not read the pan, EQ or level settings in REAPER, and it does not analyze the audio for you.

Your notes are saved inside your REAPER project file (`.rpp`). That is the same file you submit with the final paper.

## Screenshots

These come from the Fire demo (`demo/Fire demo.rpp`). The Word screenshot is not taken yet.

1. The panel on the Sections tab, with the Fire demo's six sections.

   ![Sections tab](docs/images/panel-sections.png)

2. The Sources tab, with the Drums tier.

   ![Sources tab](docs/images/panel-sources.png)

3. The Space tab, with a span selected and the stereo arc filled in.

   ![Space tab](docs/images/panel-space.png)

4. The Frequency tab, showing steps 1 to 3.

   ![Frequency tab](docs/images/panel-frequency.png)

5. The Loudness tab.

   ![Loudness tab](docs/images/panel-loudness.png)

6. An exported form chart.

   ![Form chart](docs/images/form-chart.png)

7. An exported frequency spectrum (one section).

   ![Frequency spectrum for Verse 3](docs/images/frequency-spectrum.png)

8. An exported frequency over time figure.

   ![Frequency over time for Verse 1](docs/images/frequency-over-time.png)

9. An exported stereo location graph.

   ![Stereo location for the whole song](docs/images/stereo-location.png)

10. A figure placed in Word with a caption.

## Install

You need REAPER 7 or newer and the free ReaImGui extension. Follow [docs/INSTALL.md](docs/INSTALL.md) for Mac and Windows.

## Load the script

1. In REAPER, choose **Actions > Show action list...**.
2. Click **New action...**, then **Load ReaScript...**.
3. Select `MUS109_Mix_Diagrams.lua`. Keep it in the same folder as the other `.lua` files.
4. Click **Run**.

You only load it once. After that, type `MUS109` in the action list's **Filter** box and run it.

In week 1, also load and run `MUS109_Check_Setup.lua` the same way. It checks REAPER, ReaImGui and the tool's files, and tells you how to fix anything that is wrong. See [Check your setup](docs/INSTALL.md#check-your-setup).

## How to use it

Read [docs/WORKFLOW.md](docs/WORKFLOW.md). It goes from opening your song to putting figures in Word.

To try the tool first, open `demo/Fire demo.rpp`. It is a sample analysis of Waxahatchee's "Fire". It has no audio, and its values are only examples.

Three things in the panel save time:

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

1. Load it in REAPER the same way as the main script (**Actions > Show action list... > New action... > Load ReaScript...**). Keep it in the tool's folder with the other `.lua` files.
2. Unzip the submissions into one folder first. The script lists zip files in its summary but doesn't open them.
3. Run **Script: MUS109_Export_All_Projects.lua** and choose the folder. With the JS_ReaScriptAPI extension (from ReaPack) you pick a folder directly. Without it, pick any `.rpp` in the folder. The script then asks whether to use that folder, or to go up one.
4. Check the count in the message and click **OK**. Each project opens briefly in its own tab.

What it does:

- It reads every `.rpp` in the folder and the folders inside it. It skips `Backups` folders, `*-bak` files and `__MACOSX`.
- It opens a temporary copy of each project with the audio and plugins removed, so a missing file can't stop it. The student's `.rpp` is never changed. Your own open projects aren't changed either.
- It exports all seven figure types, using the choices saved in each project (covers, tier panels, chosen sources). It skips the dynamic contour if the student never drew one.
- Figures go in a `Diagrams` folder next to each `.rpp`. If a folder holds several projects, each gets `Diagrams - <project name>`.
- A `Diagrams` folder that already has files and no `Regenerated by instructor.txt` file is the student's own. It is left alone, and the new figures go in `Diagrams (regenerated)`.
- It writes `MUS109 export summary.txt` in the folder you chose. It lists each project, how many figures of each type it made, and which sources were left out of a figure for lack of a value.

## For developers

See [PLAN.md](PLAN.md) and [CLAUDE.md](CLAUDE.md). Tests run inside REAPER. `tools/make_release.sh` builds the release ZIP into `dist/`.
