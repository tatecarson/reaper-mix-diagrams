# MUS 109 Mix Diagrams

MUS 109 Mix Diagrams is a REAPER script for MUS 109 (Musicianship II). You listen to a finished recording and mark what you hear: the sections of the song, the sound sources, and where each source sits. The tool turns your notes into diagrams you can put in your paper.

The tool records what *you* hear. It does not read the pan, EQ or level settings in REAPER, and it does not analyze the audio for you.

Your notes are saved inside your REAPER project file (`.rpp`). That is the same file you submit with the final paper.

## Screenshots

Not taken yet. These are the ones planned:

1. The panel on the Sections tab, with the Fire demo's six sections.
2. The Sources tab, with the Drums tier.
3. The Space tab, with a span selected and the stereo arc filled in.
4. The Frequency tab, showing steps 1 to 3.
5. The Loudness tab.
6. An exported form chart.
7. An exported frequency spectrum (one section).
8. An exported frequency over time figure.
9. An exported stereo location graph.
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
| Stereo location | Where each source sits from left to right as the song goes on | Space tab | `Stereo location 01 Intro`, or `Stereo location - whole song` |

Each figure is saved twice, as an `.svg` for Word and a `.drawio` file you can edit. Both go in a `Diagrams` folder next to your `.rpp` file.

The tool does not yet export a holistic environment (sound stage) or a loudness graph.

## Course context

The final analysis paper asks for at least four diagrams of at least three types. The types it names are frequency plot, holistic sound stage, stereo image graph and loudness graph. You also submit your REAPER files.

This tool makes two of those types, the frequency plot and the stereo image graph. You need at least one more, which you draw yourself for now. [docs/WORKFLOW.md](docs/WORKFLOW.md#what-the-final-paper-asks-for) explains how.

## For developers

See [PLAN.md](PLAN.md) and [CLAUDE.md](CLAUDE.md). Tests run inside REAPER. `tools/make_release.sh` builds the release ZIP into `dist/`.
