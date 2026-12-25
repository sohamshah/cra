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
| `../../resources/fonts` | Blas Slip, the typeface made from the name. |
| `type` | The strokes of each letter and the script that builds the typeface. |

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

There are two fonts, and one rule decides between them.

- **Blas Slip** is for what names a part of the app and for what is pressed: titles, headings, labels, buttons and filters.
- **The system font** is for what is read: page titles in lists, the names of browser tabs, summaries, dates, addresses, settings text and what the user types.

Do not add a third font, and do not set labels in capitals with wide spacing. Commands and code use the system's monospaced font.

Blas Slip is the lettering of the name as a typeface. In its heavy cut, *b*, *l*, *a* and *s* are the outlines of the logo. The other letters are drawn to match: round ends, stems with a waist, small tilted holes, and flat feet that stand on the line.

| Cut | Use |
| --- | --- |
| `BlasSlip-Display.ttf` | From 22 pt. It has the weight of the logo. |
| `BlasSlip-Text.ttf` | Below 22 pt. The holes are larger and the letters stand further apart, because the logo's weight fills in at small sizes. |

`BlasLook.Cut` selects the cut from the size. Both cuts have the letters of the Western and Central European languages, figures and common signs. For another script, macOS uses the system font.

To change a letter, edit its strokes in `type/letters.py` and build the fonts again. The script needs Python with numpy, scikit-image and fontTools.

```sh
python3 brand/blas/type/build.py resources/fonts
```

## Where it goes

Web pages come first in a browser, so the strong elements stay in the Dock and in Memory. The browser around the page has the paper, the thin edges, the square corners and the clay marks, but no drawings. Settings has a drawing only at the head of a page. The sidebar has only the small flat mark. The clay picture is for poster sizes: the first launch and nothing smaller than 100 pt.

- Memory pages have a quiet ground, thin rules, square edges and numbered figures. The names of pages stand out more than the decoration.
- In the graph, a solid line joins related things and a dashed line is a visit trail.
- Drawings made from data use the same ink and lines as the engravings. In *Layers*, the pattern of a bed shows the kind of page, and clay shows only the layer that is open. A shell beside a name has one chamber for each month.
- On a web page, clay marks the text that you saved. A slip at the foot of the page has one line, one or two buttons and a close button.
- In a narrow page, the rail folds to the mark and the numbers.
- An empty page keeps its frame. It shows the blank slip, says what will be there, and gives one next step.
- Text in the app uses direct labels: "Open Page", "Related pages", "No pages recorded yet". The line "Reading leaves a trace." is for launch material only.
- The opening, *Impression*, is one silent second. It plays once, at the first launch. With Reduce Motion on, it does not play.
- Motion shows where a thing comes from. A part that opens grows from its own place, and it closes the same way. Nothing bounces, and nothing changes size at once.

The space editor has nine glazes: chalk, ash, celadon, chun, shino, terracotta, iron red, cobalt and tenmoku. They are for the user's spaces and are never used in Memory, where clay is the only hue.

Use these views and values for a new page: `BlasStyle.swift` has the colours, type, labels, plates, buttons and fields, `BlasComponents.swift` has the rows, chips and sections, and `BlasCoreView.swift` has the drawings made from data.
