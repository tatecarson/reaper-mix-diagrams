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

## How to use it

Read [docs/WORKFLOW.md](docs/WORKFLOW.md). It goes from opening your song to putting figures in Word.

To try the tool first, open `demo/Fire demo.rpp`. It is a sample analysis of Waxahatchee's "Fire". It has no audio, and its values are only examples.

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

Each figure is saved twice, as an `.svg` for Word and a `.drawio` file you can edit. Both go in a `Diagrams` folder next to your `.rpp` file.

## Course context

The final analysis paper asks for at least four diagrams of at least three types. The types it names are frequency plot, holistic sound stage, stereo image graph and loudness graph. You also submit your REAPER files.

This tool makes all four of those types. [docs/WORKFLOW.md](docs/WORKFLOW.md#what-the-final-paper-asks-for) shows which figure is which type.

## For developers

See [PLAN.md](PLAN.md) and [CLAUDE.md](CLAUDE.md). Tests run inside REAPER. `tools/make_release.sh` builds the release ZIP into `dist/`.
