# Blas brand

The identity has two parts. **Fossil** is the mark: a clay relief with a rounded cap, three openings on its right side and a broad foot. **Slip** is the lettering of the names *Blas* and *Blas Labs*. A fossil keeps the shape of something that has moved on, and Blas keeps the pages that you have left.

## Files

| File | Use |
| --- | --- |
| `blas-lockup-*.svg` | Fossil and the name *Blas*. The minimum width is 100 px. |
| `blas-labs-lockup-*.svg` | Fossil and the name *Blas Labs*. The minimum width is 180 px. |
| `blas-wordmark-*.svg`, `blas-labs-wordmark-*.svg` | The names without the mark. |
| `fossil-*.svg` | The mark, for more than 24 px. |
| `fossil-tab-*.svg` | The mark, drawn again for 16 to 24 px. |
| `../../resources/Blas.icon` | The app icon. Do not redraw it or put it on another background. |
| `../../resources/brand/blas` | The lockup, the engravings and the clay picture that the app loads. |
| `../../resources/fonts` | Fraunces Display and Geist Mono. Their licences are in `../../resources/licenses`. |

*Ink* is for light grounds and *bone* is for dark grounds. *Clay* is an option on light grounds. Keep a clear space of one quarter of the mark's height on each side. Do not stretch, turn or outline the mark.

## Colour

The values are in `BlasLook.Tone` (CraCore). `BlasLookTests` checks the contrast of each pair that carries text.

| Role | Light (chalk) | Dark (kiln) |
| --- | --- | --- |
| Canvas | `#F2EADF` | `#171412` |
| Surface | `#E8DDCD` | `#211B17` |
| Paper | `#F8F0E4` | `#2B231D` |
| Ink | `#181512` | `#F2EADF` |
| Muted text | `#615348` | `#BBAA98` |
| Accent | `#8A432C` | `#E49A76` |
| Fill of the selected item | `#AC593A` | `#E49A76` |

Clay is the only hue. It marks what is selected, or a link to follow. It never stands for a kind of thing: a person, a topic and a project differ by shape (`BlasShape`). `#AC593A` is a fill, not a text colour.

## Type

- **Fraunces Display** is for large names: the name of a view, a day, a person. Use its default spacing.
- **Geist Mono** is for times and short labels, in capitals with wide spacing.
- **The system font** is for reading and for controls.

## Where it goes

Web pages come first in a browser, so the strong elements stay in the Dock and in Memory. The sidebar has only the small flat mark. The clay picture is for poster sizes: the first launch and nothing smaller than 100 pt.

- Memory pages have a quiet ground, thin rules, square edges and numbered figures. The names of pages stand out more than the decoration.
- In the graph, a solid line joins related things and a dashed line is a visit trail.
- An empty page keeps its frame. It shows the blank slip, says what will be there, and gives one next step.
- Text in the app uses direct labels: "Open Page", "Related pages", "No pages recorded yet". The line "Reading leaves a trace." is for launch material only.
- The opening, *Impression*, is one silent second. It plays once, at the first launch. With Reduce Motion on, it does not play.

Use these views and values for a new page: `BlasStyle.swift` has the colours, type, labels, plates, buttons and fields, and `BlasComponents.swift` has the rows, chips and sections.
