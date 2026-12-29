# Student workflow guide

This guide takes you from a song to finished diagrams. Install the tool first with [INSTALL.md](INSTALL.md), and run **MUS 109 Check Setup** there to make sure it works.

The examples come from `demo/Fire demo.rpp`, a sample analysis of Waxahatchee's "Fire". Open it and follow along. It has no audio, and its values are only examples, so do your own listening. Some screenshots use a copy of the demo with 5 of its 13 sources chosen and an example dynamic contour drawn.

## What the final paper asks for

| The paper asks for | What to do |
|---|---|
| At least three recordings | Make one REAPER project for each recording. |
| At least four diagrams | Export them from this tool, or draw them. |
| At least three diagram types: frequency plot, holistic sound stage, stereo image graph, loudness graph | See the table below. |
| Figure numbers in your text | Use Word captions ([step 9](#9-put-the-figures-in-word)). |
| Timestamps when you describe sounds | Read them from the section list and the figures. |
| WAV, FLAC or another uncompressed file (no MP3) | Use it from the start. |
| Your REAPER files | Submit the `.rpp` files you used. |

Read the assignment page on the course site for the full instructions and rubric.

| Diagram type | How you get it | Values it uses |
|---|---|---|
| Frequency plot | **Frequency spectrum** or **Frequency over time** | Frequency, Density |
| Stereo image graph | **Stereo location** | Stereo |
| Holistic sound stage | **Holistic environment** | Stereo, Distance |
| Loudness graph | **Loudness balance** or **Dynamic contour** | Dynamic, or the contour you draw |

The two frequency figures count as **one** type, and so do the two loudness figures. The form chart counts as a type too.

Diagrams should help you compare recordings and support your argument. Pick the ones that show your point.

## 1. Set up your project

1. Make a new folder for this recording.
2. Open REAPER and start a new project.
3. Drag your WAV or FLAC file into the project. Put its start at 0:00, so your timestamps match the recording.
4. Choose **File > Save project as...** and save into your new folder.

Give each recording its own folder. Figures are saved in a `Diagrams` folder next to the project. Two projects in one folder would overwrite each other's figures.

## 2. Open the panel

Run **Script: MUS109_Mix_Diagrams.lua** from **Actions > Show action list...**. The panel has five tabs: **Sections**, **Sources**, **Space**, **Frequency** and **Loudness**. Work from left to right.

Press Cmd+S (Mac) or Ctrl+S (Windows) often. Your analysis is stored in the project file. **Edit > Undo** works on changes you make in the panel.

## 3. Mark the sections

Go to the **Sections** tab.

1. Type the song title in the box that says **Song title, for diagram headings**.
2. Next to **Label diagrams by:**, leave **Time** selected. Choose **Measures** only if you have set the project tempo to match the song.
3. Listen to the song. Drag across the ruler at the top of REAPER to select one section.
4. In the panel, click a quick name such as **Verse** or **Chorus**, or type your own name.
5. Click **Add from time selection**.
6. Repeat until the whole song is covered.

The list shows each section's **Start** and **Length**. **Select** selects that section in REAPER. **Use selection** changes the section to match your new time selection. **Delete** removes it.

In the demo, the sections are Intro, Verse 1, Verse 2, Verse 3, Verse 4 and Outro. Verse 2 starts at 1:02.

## 4. Add sources and tiers

A source is one sound you hear, such as a voice, an instrument or an effect. A tier is a group of related sources, such as a drum kit.

Go to the **Sources** tab.

1. The first time, click **Create ANALYSIS folder**.
2. If you want a tier, type its name where it says **Tier name, e.g. Drums** and click **Add tier**.
3. Type a source name where it says **Source name, e.g. Lead vocal**. Pick a tier or **No tier**, pick a color, and click **Add source**.
4. Repeat for every sound you want in your analysis.

The demo has a **Drums** tier with Kick, Snare, Hi-hat and Toms. Vocals, Keys, the guitars and the rest have no tier.

Keep your audio track outside the ANALYSIS folder. Only sources go inside it.

## 5. Mark when each source plays

A **span** is a stretch of time when a source plays and sounds the same. In REAPER it is an empty item on the source's track.

The **Space**, **Frequency** and **Loudness** tabs all start with **1. Mark when a source plays**.

1. Drag across the ruler to select the time when the source plays.
2. In the panel, choose the source in the list after **Mark when**.
3. Click **plays in the time selection**.

If the sound changes partway through, split the span. Click the span in REAPER, put the edit cursor where the change happens, and click **Split at edit cursor**. The part after the cursor keeps the same values. Change only what is different.

### Carry a section into the next one

Most sources keep sounding when a new section starts. Instead of marking them again, copy them forward.

1. Put the edit cursor anywhere inside the section you want to copy from. Click the ruler to place it.
2. Click the **Carry** button under **Mark when**. It names both sections, such as **Carry Verse 1 into Verse 2**.

![Carry Verse 3 into Verse 4 button under Mark when](images/panel-carry.png)

The button copies every source that is still playing at the end of that section. Each copy covers the next section and keeps the values you set, so you only change what is different. The panel's message lists what it carried.

- A source that stopped before the end of the section is not carried. The message names it.
- A source that already has a span in the next section is left alone, even if that span doesn't cover all of it. A gap there may be on purpose.
- A gradual pan is carried as a still position, at where it ended.
- The button is greyed out when the edit cursor is in the last section, or outside every section.
- **Edit > Undo** removes all the copies in one step.

In the demo, Vocals has one span from 1:02 to 1:15 and another from 1:15 on. The second one is louder (**f** instead of **mf**) and reaches higher.

If the source stops and starts again, mark two separate spans. The demo's Hi-hat has a gap like that.

## 6. Describe each span

Click a span in REAPER. The panel shows **2. Describe** with the source name and times. Each tab shows only the values its diagrams need, so you can work on one kind of diagram at a time.

To give several spans the same values, select them all. The panel says that changes apply to all of them.

A value you haven't set says **not set**. Click **Clear** to remove a value.

The Space, Frequency and Loudness tabs show a **Preview** of your figure as you work. The tab names the figures it can show, such as **Frequency spectrum** and **Frequency over time**. Click one to switch. The preview shows the section at the edit cursor, or whatever you chose under **Covers** in step 3. On **Loudness**, both **Each source** (loudness balance) and **Whole track** (dynamic contour) have a preview. Their **Covers** starts on **Whole song**. A source you left out with **Choose…** is left out of the preview too. In a wide window the preview sits beside the controls. In a narrow one it is a **Preview** block at the bottom, so widen the window if you want it beside them.

![Space tab with the holistic environment preview beside the controls](images/panel-space.png)

### Listen to your track in parts

You can hear your own track one octave band at a time, or as only its **Mid**, **Side**, **Left** or **Right** signal. Use it as evidence for what you mark on the **Space** and **Frequency** tabs.

1. At the top of the panel, click **Listen in parts**. A small window opens.
2. Drag across the ruler to select a short part, turn on repeat in REAPER's transport bar, and press play.
3. Click a band, a signal, or one of each. **500 Hz** with **Side** plays only the side signal between 355 and 710 Hz.
4. When you are done, click **Back to normal**.

![Listen in parts window with the 250 Hz band and Side chosen](images/listen-in-parts.png)

- **The window looks like your figures.** The bands are on the frequency axis, with high sounds at the top, and the signal you chose is filled in on the sound stage.
- **The bars** show how much of the song is in each band as it plays, so you can see where to listen. With **Side** chosen, they show the side signal only. They are a guide: mark what you hear.
- **It changes only what you hear.** It sits in REAPER's **Monitoring FX**, so it is never saved in your project and never changes a render.
- **It stays on** when you close its window, close the panel or open another project. While it is filtering, the top of the panel says **FILTERED** and has a **Back to normal** button. REAPER also shows a **MONITOR FX** button at the top right. Restarting REAPER goes back to the whole mix.
- **If you had switched Monitoring FX off** with that **MONITOR FX** button, **Listen in parts** switches it back on, along with anything else in it.
- **If the panel says FILTERED by 2 copies**, you have added the plugin twice. Open **View > Monitoring FX** and delete one.
- **Bands** are one octave wide. **31.5 Hz** is everything below 44 Hz, and **16 kHz** is everything above 11.3 kHz. They aren't level matched, so a band with little in it sounds quiet, and that is part of what you hear. If you turn your headphones up for a quiet band, turn them down again before you go back to normal.
- **Mid** is what left and right share. **Side** is where they differ. Mid, Side, Left and Right play in both ears. The stage shades its outer parts for **Side**, but Side isn't only the sounds at the edges: a sound a little off center is in both Mid and Side.
- **A mono recording** has no side signal, so **Side** is silent. The window says when what you are playing sounds mono.

Keep the plugin out of your tracks. If you add **MUS 109 Listen in parts** to a track yourself, it does change your render, and its window warns you.

### Space tab (stereo and distance)

- **Stereo.** Drag across the arc to mark where you hear the sound, and how wide it is. L and R mark the speakers, at 30 degrees. The arc goes to 45 degrees for sounds that seem to come from outside the speakers. You can also type numbers in **Left edge** and **Right edge**. Minus means left.
- **Moves during this span.** Check this for a slow pan. Then use **Drag sets:** to choose **Start** or **End**, and drag the arc for each. If the sound changes direction partway, split the span.
- **Distance.** Choose from **1 Close** to **5 Far**.

In the demo, the first vocal span sits in the center, from 4° L to 4° R, at distance **1 Close**. Guitar 1 is far left and Guitar 2 is far right.

### Frequency tab (range and density)

- **Frequency.** Drag across the **Low**, **Mid** and **High** bands where most of the sound's energy is. A single click marks a narrow range. You can also type numbers in **Low** and **High**, in Hz.
- **Density.** Choose from **1 Sparse** to **5 Very dense**.

To help your ears, loop a short part and [listen to it in parts](#listen-to-your-track-in-parts).

In the demo, the first vocal span runs from 250 Hz to 5 kHz with density **3**.

### Loudness tab (dynamic)

Open **Each source** inside the Loudness tab. (**Whole track** is for the [dynamic contour](#dynamic-contour).)

- **Dynamic.** Choose how loud the sound seems compared with the other sounds: **pp**, **p**, **mp**, **mf**, **f** or **ff**.

## 7. Check your work

Every span should have the values your figures need. A source that plays with no frequency range is listed under the frequency figure. The demo leaves Low Synth without a range so you can see this. The stereo location graph does the same for a source with no stereo position, the holistic environment does it for a source with no stereo position or no distance, and the loudness balance graph does it for a source with no dynamic level.

The panel also names those sources in a message at the bottom after you export.

## 8. Export

Save your project first. If it has never been saved, the panel says **Save the project to export diagrams.**

Use each figure to make one comparison. Pick the 4 or 5 sources whose relationship you are writing about, and leave the rest out.

Each **Choose…** button applies only to its own figure. The form chart always shows every source.

![Source choices for the holistic environment, with 5 of 13 sources checked](images/panel-choose.png)

### Form chart

On the **Sections** tab, click **Export form chart**.

### Frequency figures

On the **Frequency** tab, under **3. Export**, you have two rows.

- **Frequency spectrum** compares each source's range, with one figure per section. If a value changes during a section, the figure shows the one that lasts longest. Next to **Includes N of M sources**, click **Choose…** and uncheck the sources you want to leave out. If you have tiers, you can check **Put each tier in its own panel**.
- **Frequency over time** shows when each source plays and where its range sits. After **Covers**, choose **Each section**, **Whole song** or **Some sections**. For **Some sections**, pick **From** and **to**. Next to **Includes N of M sources**, click **Choose…** to leave out sources you don't need.

Then click the export button on that row. It says how many figures you will get, such as **Export 6 figures**.

![Frequency tab with the frequency spectrum preview and both export rows](images/panel-frequency.png)

### Holistic environment

On the **Space** tab, under **3. Export**, use the **Holistic environment** row. It saves one sound stage for each section. Each source is a box: left to right from its **Stereo** value, near to far from its **Distance** value. If a value changes during a section, the figure shows the one that lasts longest. If a source's stereo position moves during a span, the figure uses where it starts. A long source name goes on two lines. One too long for that is cut off and numbered, with the full name under the stage.

Next to **Includes N of M sources**, click **Choose…** and uncheck the sources you want to leave out. Check the preview, then click the export button.

![Exported holistic environment for Verse 3](images/holistic-environment.png)

### Stereo location graph

On the **Space** tab, under **3. Export**, use the **Stereo location** row. It has the same **Covers** and **Choose…** options, plus the tier option. Click the export button.

### Loudness balance graph

On the **Loudness** tab, open **Each source**. Under **3. Export**, use the **Loudness balance** row. Each source is a line that steps up and down between **pp** at the bottom and **ff** at the top as its **Dynamic** value changes. A gap in a line means the source is silent. Sources at the same level run side by side, each with its own line style, so none hides another. This row starts on **Whole song**, because the graph is about how the balance changes from section to section. It has the same **Covers**, **Choose…** and tier options as the stereo location graph. Click the export button.

![Loudness tab, Each source, with the loudness balance preview](images/panel-loudness.png)

![Exported loudness balance for the whole song](images/loudness-balance.png)

### Dynamic contour

This figure is one line for how loud the whole track feels, not each source. On the **Loudness** tab, open **Whole track**.

1. Click **Create dynamic contour track**. It adds a DYNAMIC CONTOUR track with a **Dynamic level** lane. The track doesn't change the sound.
2. Listen to the whole track and draw on the lane. Drag the first point to the level the track starts at, then Shift-click to add a point wherever the level changes. The level slides in a straight line between points. For a sudden change, put two points close together. To draw freehand, Ctrl-drag (Cmd on a Mac). In the panel, the small drawing in this step follows your edit cursor, and hovering over it names the level. The **Preview** shows the finished figure.
3. Choose the **RDL** (reference dynamic level), the track's home level. **Clear** puts it back to **Not set**.
4. Click the export button. This row also starts on **Whole song**.

To compare what you heard with a measurement, tick **Show measured loudness (LUFS)** in step 4. Draw your contour by ear first. The figure then adds a dotted gray line of short-term loudness (LUFS-S), one reading for every 3 seconds, with its own scale on the right. The two scales are different, so compare the shapes: where each line rises, falls or stays level. A gap in the dotted line means silence, or less than 3 seconds of audio.

REAPER measures the audio files on the tracks outside your ANALYSIS folder and skips muted tracks. It reads the file itself, so clip volume, fades, track faders and effects don't change the line. If there is nothing to measure, the figure says so.

If you open this project on another computer, open the MUS 109 Mix Diagrams panel there once first. That installs the small effect the lane needs.

![Loudness tab, Whole track, with the four steps and the preview](images/panel-contour.png)

![Exported dynamic contour with the RDL](images/dynamic-contour.png)

### Find your files

At the bottom of the panel, once the project is saved, there are two buttons on every tab.

- **Open Diagrams folder** opens the folder. Each figure is there twice, as an `.svg` and a `.drawio` file.
- **Open report** opens `index.html` from that folder in your web browser. It shows every figure you have exported, in course order, with its caption. Each has a **Download PNG** button. Use it to put a figure in Google Docs (see step 9). The page is rebuilt every time you export, so reload it to see the newest figures.

![Report page with the form chart and its Download PNG button](images/report-page.png)

On Windows, a project saved very deep in folders can have a path too long for Windows to open: more than 259 characters. The buttons then say **Windows can't open the Diagrams folder** (or **the report**) instead of opening it. Your exported figures are still there. Close REAPER, move the project folder higher up (into Documents, for example) or give the folders it is in shorter names, then open the project from its new place.

### Exporting again, and figures you edited

You can save your edits to an `.svg` or `.drawio` file under its original name. For example, if you edit `Form chart.drawio` and export the form chart again, the tool renames your version `Form chart (edited).drawio` and writes the new figure as `Form chart.drawio`. If the first name is taken, it tries `Form chart (edited 2).drawio`, then `Form chart (edited 3).drawio`, until it finds a free name.

Figures exported before the tool began signing files have no signature to check. When a new export needs the same name, the tool keeps the unsigned file as an edited copy even if you never changed it.

Check the message at the bottom of the panel. For one or two files, it lists their names, for example, **Kept your work as Form chart (edited).drawio.** For three or more, it gives a count, for example, **Kept 3 earlier files marked "edited" in the Diagrams folder.** Click **Open Diagrams folder** to find them.

When you rename or delete a section and export again, the tool removes obsolete figures of that kind only if it can verify they are unchanged. Renamed, edited and unsigned files stay in place if the new export doesn't need their names.

If an export says **Could not lock the Diagrams folder**, another export may still be running, or REAPER quit in the middle of one. Wait for other exports to finish and try again. If nothing else is exporting, click **Clear the export lock…** under the message, then export again. Clearing removes only the lock, never your figures.

## 9. Put the figures in Word

1. In Word, click where the figure should go.
2. Choose **Insert > Pictures** and pick the `.svg` file. On Windows, choose **This Device**. On a Mac, choose **Picture from File**.
3. Drag a corner to size it. SVG stays sharp at any size.
4. Right-click the figure and choose **Insert Caption** (or use **References > Insert Caption**). This numbers your figures.
5. In your text, use **References > Cross-reference** to point to a figure by number. Then say what the figure shows.

### Put the figures in Google Docs

Google Docs can't insert SVG files, so use a PNG.

1. Click **Open report** at the bottom of the panel.
2. Under the figure, click **Download PNG**.
3. In Google Docs, choose **Insert > Image > Upload from computer** and pick the PNG.

If you edit a figure in draw.io, use **File > Export as > PNG** instead.

### Edit a figure in draw.io

1. Go to [app.diagrams.net](https://app.diagrams.net/) or open the draw.io desktop app.
2. Choose **File > Open From > Device** and pick the `.drawio` file.
3. Make your changes. Move labels, rewrite text or change colors.
4. Choose **File > Export as > SVG** (or **PNG**) and put that picture in Word.

Fix wrong values in REAPER and export again. That way your `.rpp` file and your figures agree.

## Before you submit

- [ ] At least four diagrams, of at least three types.
- [ ] Every figure has a number, and your text refers to it.
- [ ] You give timestamps for the sounds you describe.
- [ ] Your recordings are uncompressed.
- [ ] You have the `.rpp` file for every recording.
