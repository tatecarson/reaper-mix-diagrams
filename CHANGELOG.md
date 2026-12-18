# Changelog

## 0.0.1 (not released yet)

The first version of MUS 109 Mix Diagrams.

### Panel

- Sections, Sources, Space, Frequency and Loudness tabs.
- Sections are REAPER regions, sources are tracks in an ANALYSIS folder, tiers are folders inside it, and spans are empty items.
- Mark a span from the time selection, or split one at the edit cursor. Edit several selected spans at once.
- Stereo position and width on an arc, with gradual pans. Distance, frequency range, density and dynamic level.
- A live preview of the figure beside the controls on the Space and Frequency tabs.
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
- Tier panels, source selection, and time or measure labels.
- Export to SVG and draw.io, in a Diagrams folder next to the project.

### Other

- Install guide for Mac and Windows.
- Student workflow guide.
- A demo project based on Waxahatchee's "Fire".

### Not included yet

- A test pass on Windows.
