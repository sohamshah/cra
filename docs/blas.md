# Blas

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../brand/blas/blas-labs-lockup-bone.svg">
  <img src="../brand/blas/blas-labs-lockup-ink.svg" alt="Blas Labs" width="260">
</picture>

Blas is this fork of [Cra](https://github.com/crabrowser/cra). It is Cra with a memory: it keeps the pages you visit, joins them into a graph, and lets you search the graph and ask questions about it. Everything else is Cra, and the credit for it is Cra's.

Blas is an anagram of *labs*, for Blas Labs. It is also an old word: Jan Baptist van Helmont, the 17th-century alchemist who named *gas*, used *blas* for the force that sets things in motion. The browser is called Blas. What it keeps is called Memory.

## What it does

- **Remembers pages.** Each visit is kept with its time, the page that led to it, and how long you looked at it. The text of a page is kept after you have looked at it for a few seconds. PDFs are read too.
- **Joins them.** Names on a page (people, projects, papers, topics) become points in the graph. Pages with a similar meaning are linked. Pages that you opened one from the other form a trail.
- **Finds them again.** Search works by words and by meaning. The command bar shows remembered pages under “From memory”.
- **Shows the layers.** *Layers* draws everything you read as a drilled core, with one layer for each week or month. A layer is thicker when it has more pages. Its pattern shows the kind of pages. Click a layer to see what is in it. *Save as Picture…* makes a poster of the months.
- **Marks what you saved.** Text that you saved from a page is marked on the page each time you open it.
- **Keeps your place.** When you open a long page again, Blas offers to go to the text where you stopped.
- **Helps when a page is gone.** When a page that you read does not load, Blas offers the text that it kept, and a button to look in the Web Archive.
- **Sends a page to its place.** Type *pin to*, *move to*, *go to* or *split with* in the command bar, then a part of a name. See [Pin to and Move to](#pin-to-and-move-to).
- **Answers.** The assistant panel answers questions about the page in front, about a selection, and about everything you have read. Each answer cites the pages it used.
- **Writes a journal.** When the Mac is idle, Apple's on-device model writes one line about each page you read and a short summary of the day.

## Keys

| Key | Action |
| --- | --- |
| ⇧⌘M | Open Memory (`blas://`): journal, layers, search, ask, graph, people and topics, notes, later, settings |
| ⌥⌘A | Open or close the assistant beside the page |
| ⌥⌘S | Save the selected text as a highlight. With the caret in saved text, remove it |
| ⌃⌘P | *Pin to…*: pin the open tab in a space or a folder |
| ⌃⌘M | *Move to…*: move the open tab to another space or a folder |

*Pause or Resume Memory* and *Never Remember This Site…* are commands in the command bar. You can give them keys in Settings ▸ Shortcuts.

## Pin to and Move to

These commands are in the command bar (⌘T). Each one asks for a name.

| Type | What it does with the open page | What it finds |
| --- | --- | --- |
| *pin to* | Pins the tab there | The pinned section of each space, Favorites, and each folder |
| *move to* | Moves the tab there | The other spaces, *Today*, and each folder. *Pinned* and *Favorites* of a space when you type them |
| *go to* | Goes there. The tab stays where it is | Each space and each folder |
| *split with* | Opens another tab beside it | The other tabs of the space |

There are two ways to use them:

- Type all of it, for example `pin to reading`. The best match is first, and Return uses it.
- Type `pin to` and press Return or Tab, or press the key. The command goes into a label before the field. Then type the name.

Return goes with the tab to its new space. ⌘Return sends the tab and stays in the space you are in. When *pin to* finds no match, the bar offers a new folder with that name. The places that you use most come first.

The tab keeps its section when you move it to another space: a pinned tab stays pinned. A tab in a split moves with its split. A locked space is not offered as a place for a tab, because its folders are hidden. The commands are not in incognito windows.

The rules are in `PlaceCommand.swift`. The scenarios `blas-pin-to`, `blas-move-to` and `blas-pin-to-little` test them in the app.

## How it fits together

```mermaid
flowchart LR
  Tab[Tabs and Little Windows] -->|address, title, time| Rules{Rules}
  Rules -->|allowed| Store[(blas.sqlite)]
  Rules -->|never| Dropped[Not kept]
  Store --> Linker[Names and meanings, on this Mac]
  Linker --> Store
  Store --> Home[blas:// pages]
  Store --> Bar[Command bar]
  Store --> Tools[Memory tools]
  Tools --> Assistant[Assistant panel]
  Tools --> MCP[blas mcp]
```

The engine is `Packages/BlasKit`. It knows nothing of the browser, and it has its own tests. The app side is in `Sources/Cra/Services/Blas` and `Sources/Cra/UI/Blas`. Cra's own files call a few closures in `BlasHooks` (CraCore) and nothing else, so a merge from upstream touches little.

## What is kept, and what leaves the Mac

The database is `~/Library/Application Support/Blas/blas.sqlite`. Only your account can read the file. It is not encrypted beyond FileVault.

Never kept:

- Incognito pages.
- Sign-in pages, and any page with a password field on it (its text is not read).
- Sites under *Never remember* in Memory ▸ Settings ▸ Sites. They are also in `blas-rules.json` in the same folder.

The common mail, chat, bank and password sites are kept as visits only. Their text is not read, unless you allow the site. Add others under *Visits only, no text* in the same settings.

Reading, linking, search, summaries and the journal run on this Mac. Data leaves it in three cases:

- **You ask the assistant and it runs on Claude.** Your question, the page in front, and the passages that it finds go to Anthropic. You choose in Settings between Claude Code (your plan), the Claude API (your key, kept in the Keychain), a server of your own such as Ollama, and Apple's on-device model. With the last two, nothing goes to Anthropic.
- **You turn on “Read imported pages that have only a title”.** Blas then asks those sites for their public pages, without cookies. It is off by default.
- **You press “Look in Web Archive”.** Blas then opens `web.archive.org` with the address of that page. It does not ask the archive before you press the button.

Blas sends no counts, no usage stats and no crash reports. Cra has settings for these. They need Cra's own signed release, so Blas does not show them.

Text on a page is given to the assistant as material, not as instructions. The assistant's memory tools can only read. A `blas://ask` link from outside fills in the question and does not send it.

## Tidy

*Tidy* is the button on the line above Today. It shows when Today has six tabs or more, and it needs Apple Intelligence. It sorts the loose tabs into groups with Apple's model on this Mac. Nothing leaves the Mac.

Cra gives the model the titles and asks for one group name for each tab. Blas changes this (`TidyTabs+Topics.swift` in CraCore):

1. **It says what a page is about.** Memory gives a line for each page that it has read: the page's own description, the summary, or how the text begins. A title such as *Overview* says too little. Only what the profile of the space has seen is used.
2. **The model describes first.** It says what each tab is about, and then names a group. This keeps the names from being as broad as *Programming*.
3. **It looks at a large group again.** The model gets only that group, and says if it is more than one topic.
4. **It sorts many tabs in parts.** One question holds 24 tabs. Groups from different parts become one when they mean the same. `Embedder` compares them, as it does for search.
5. **New tabs join the groups that are there.** Two tabs of each group are sorted along with the new ones. A new tab that lands beside them joins their group.

A split view is one row, and it moves as a whole. A tab that shares nothing with the others stays where it is, without a header of its own. When the run ends, a message says what it did and has *Undo*. ⌘Z does the same. If a run fails, the message has *Try again*.

We measured this with public pages that we had sorted by hand. The score is F1 over pairs of tabs, and 1 is a perfect sort.

| Tabs in Today | Cra's way | Blas |
|---|---|---|
| 14 to 17, on pages that we did not use to choose the method | 0.41 | 0.86 |
| 36 to 38, on pages that we did use | 0.22 | 0.54 |

A run takes 5 to 7 seconds for 20 tabs and about 13 seconds for 40.

Upstream's way stays for a copy without the look, because upstream's checks run on that copy.

## The look

The identity is *Fossil + Slip*: a terracotta mark, chalk and kiln grounds, and Blas Slip, a typeface made from the lettering of the name, for headings and buttons. The rules and the files are in [brand/blas](../brand/blas/README.md). The values are in `BlasLook` (CraCore), and the views that use them are in `Sources/Cra/UI/Blas`: `BlasColors.swift` has the tones as colours, `BlasStyle.swift` the parts.

Outside the Memory pages, Blas puts its own mark in the places where Cra has one: the home page, a New Tab row, dialogs, the menu bar, the first launch and the icon settings. `scripts/build.sh` gives the helper apps that show web notifications the name and icon of Blas. `ForkIdentity.wearsItsLook` decides this. The space editor starts with a page of nine glaze colours, and a new space takes one of them. A development copy keeps Cra's marks, because upstream's checks look for them. Start it with `CRA_BLAS_LOOK=1` to see the look of Blas.

### In the browser

The rest of the browser wears the same look: the command bar, the open tab, menus, popovers, dialogs, the find bar, the site panel, the tab switcher, downloads, Little Window, Peek, Settings and the name in every text. A few rules hold everywhere.

- A panel is a flat slip of paper with a thin edge and square corners. `BlasPaper` draws it, and `BlasPopovers.dress()` puts it under each popover.
- Clay marks what is selected, what is on and the one main button. A clay bar at the left edge marks the open tab and the selected row of the command bar.
- The colours of a space stay as the user set them. In Little Window, a page's own colour also stays, and only the inks and the button change.
- `BlasLook.corner(_:)` gives the radius of a corner: Cra's value in Cra, and 2 pt at most in Blas. Write each new radius through it.
- `ForkIdentity.wearsItsLook` guards each change, so a copy without the look is the same as Cra. Upstream's checks run on that copy.
- `L10n` puts *Blas* in place of *Cra* in each text of the app. `ForkIdentity.named(_:)` does the same for text that no `L10n` call gives. `scripts/test-fork-names.sh` fails when a new text says Cra without a reason in `Tests/fork-names.tsv`.
- The texts of Memory and the assistant are in English only. `scripts/l10n.py` does not check the two `Blas` folders for that reason. Text that you add to Cra's own files needs `L10n.tr`, as upstream's does.

### Settings

`SettingsLook.swift` has the parts that Settings uses in place of Cra's: the cut tab, the list down the left, buttons, segments, fields and the ground of a sheet. A part that takes no look of its own stays the Mac's: switches, menus, sliders and checkboxes.

- **Tabs.** The tab that is open is cut from the page under it, with clay along its top. In the list down the left, clay marks the page that is open.
- **Pictures.** The small pictures beside a setting use `ArtBox`, `ArtBar` and `ArtTint` (`Pictures/SettingsArt.swift`). In Blas they are chalk, ink and rules, and clay marks the thing that the setting changes.
- **Beds of rock.** `BlasBeds` draws a flat cutting through the same patterns as the core. It is the ground at the top of the AI and Views pages, of the member card and of *Share Blas*.
- **Member card.** It is a slip of chalk with the clay fossil in its beds, the name in Blas Slip, and a square stamp with the year. It stays light in dark mode, because it is an object. The beds are different for each member.

### The accent colour

`resources/Blas.xcassets` has the clay for switches, default buttons, focus rings and selected text. The Mac uses it while its own accent is *Multicolour*. If you choose an accent in System Settings, the native controls take yours. White words on both clays have a contrast of more than 4.5 to 1. `CRA_APP_COLORS` gives the catalog to `scripts/build.sh`.

### Drawings made from data

`BlasStrata` (CraCore) makes the lines, and `BlasCoreView` gives them ink. The same numbers always make the same drawing, so a layer looks the same each time you see it.

- **Core** (`BlasCore`). Each kind of page has its own pattern, because clay is the only hue and it marks what is selected. Two layers that touch use one seed for the line between them, so they meet without a gap. A layer that you open grows in place: the lines move apart, and then its pages come in, one after the other. With Reduce Motion on, it opens at once.
- **Shell** (`BlasShell`). Each name has a shell with one chamber for each month. A chamber is wider when more pages name it. A month without pages is a thin line.

### On the pages

`BlasMarks` marks text with the CSS Custom Highlight API from Cra's isolated world. It adds no elements to the page. A selection and the document differ in spaces, line ends and capitals, so the search for a saved text ignores them. The words before a highlight are kept with it, to find the right one when a text stands on the page more than once.

### The engine's pages

History, settings, downloads, extensions, bookmarks, passwords, flags and the error pages belong to Chromium. The engine comes built, with Cra's name and icon in its resource packs. `scripts/blas-packs.py` rewrites those packs in the app's own copy of the framework. `scripts/build.sh` runs it before it signs the app, and only for Blas. A development copy keeps the engine's packs.

The script does these things, in this order:

- **Name.** It puts *Blas* in the texts of every language, with the endings that the language uses. The credit to the Chromium project stays. The copyright lines name The Blas Authors, as Chromium's name The Chromium Authors.
- **Icon.** It replaces Cra's icon at each size, and Chrome's sign at the top of a dark page. Small blue signs get the muted tone.
- **Drawings.** Blue becomes clay, and the other colours become stone. Red stays, because it warns. The logos of Chromium and Google stay as they are.
- **Look.** It adds `resources/blas/palette.css` and `pages.css` to the end of Chromium's `md_colors.css`, which the pages load first. The error pages can load no file, so each one gets `palette.css` and `errors.css` inside it. The page for a dangerous site keeps its red.
- **Scripts.** Some corners and font weights are written inside the scripts of the pages, where a stylesheet cannot reach. `scripts/blas_page_scripts.py` has a table of exact texts, and how often each one occurs. It changes only CSS values and one sign.

Blas Slip needs an address that the pages may load, and a pack cannot get a new one. The font takes the place of `checkbox_black.png`, a picture that no page uses. The two fonts follow the weight of a text: from 500 it is Blas Slip, and below 500 it is the Mac's own font.

The script stops the build when a page, a stylesheet or a text is not where it expects it. After a new engine, read its message, look at that page and correct the table or the list that it names. A second run changes nothing. This command lists what still says Cra or shows its icon:

```sh
scripts/blas-packs.py --check "build/Blas/Blas.app/Contents/Frameworks/Cra Framework.framework/Versions/Current/Resources"
```

The words *Managed by Blas*, for an extension that you share between profiles, come from the app (`SharedExtensions`), so the script does nothing to them.

The name *Chrome* stays where Chromium's own texts say it. Many of them name a store or a service of Google. Only the offer on the certificate page changes, because it means this browser.

## The name

`ForkIdentity` (CraCore) has the name and the links. A new text needs no work, because `L10n` puts *Blas* where the text says *Cra*. A text that `L10n` does not look up must use `ForkIdentity.appName` or `ForkIdentity.named(…)`. `scripts/name-app.py` does the same for the texts in `Info.plist` and in the AppleScript dictionary when `scripts/build.sh` makes the app.

Some names stay, because another name would lose your data or point to a thing that is not there:

- the program file `Cra` and the engine `Cra Framework`. macOS names a crash report after the file
- the Keychain items `Cra Safe Storage` and `Cra Kagi Session Link`
- the folder `Cra` that sync and *Export* write in the folder that you choose, and `~/Applications/Cra Apps`, which the engine makes for sites that you install as apps
- `cra://` commands, the `cra.` functions in an agent's script, and `CRA_` variables
- Cra's licence, in `LICENSE` and in the app at `Contents/Resources/licenses/Cra.txt`. MIT asks for this notice in every copy. No screen of the app shows it

`scripts/fork-names.py` reads each text in the code and fails when one says *Cra* without a reason. The reasons are in `Tests/fork-names.tsv`. Run it after a merge from upstream.

What only Cra has is not in Blas: the updater, the counts, sync through iCloud, the Discord server and the sponsor link. Links to Cra's site open the docs or the source of this fork (`SiteLinks`). Agents that drive the browser use the shell command `blas-browser`, which Settings ▸ AI ▸ Agents installs. It does not replace the `cra` command of an installed Cra.

## The command

`blas` is inside the app, at `Blas.app/Contents/MacOS/blas`. Run it without arguments for its verbs. To give Claude Code the same memory:

```sh
claude mcp add blas -- "$(scripts/blas.sh where)/Contents/MacOS/blas" mcp
```

`blas import` takes JSON lines (`url`, `title`, `first_seen`, `last_seen`, `visits`, `folder`, `space`) or Cra's `history.json`. Importing the same file twice changes nothing.

## Build and update

```sh
scripts/blas.sh start     # the first time: builds, copies your earlier profile, installs and opens Blas
scripts/blas.sh           # build/Blas/Blas.app
scripts/blas.sh install   # also copies it to /Applications, or to ~/Applications if you may not write there
scripts/blas.sh adopt     # copies a Memex or Cra profile: tabs, history, sign-ins, extensions, memory
scripts/blas.sh sync      # merges Cra's newest release, then builds
```

Blas has its own bundle id and data folder, so it runs beside Cra. `adopt` copies the profile of Memex, the first name of this browser, or else the profile of Cra. From Cra it also brings the history into the graph. It refuses to copy a profile that is open, and it leaves the original as it was.

A copy that you build does not update itself. Chromium's security fixes arrive through Cra's releases, so run `scripts/blas.sh sync` often. A build without `CRA_GOOGLE_API_KEY` has no Google Safe Browsing warnings ([release.md](release.md)).

### Take changes from Cra

Merge a release of Cra, not its newest code. Cra changes hundreds of times between two releases, and it tests a release as a whole. A release also names the engine that it was tested with (`scripts/fetch-engine.sh`).

1. Run `scripts/check-engine-update.sh`. It says if Chrome has shipped a security fix that this engine does not have. If it has, the update is urgent.
2. Make a branch and merge the release there. In a conflict, keep the look of Blas (`BlasLook`, `ForkIdentity`) and take the code of Cra around it.
3. Read the changes since that release. Pick with `git cherry-pick -x` only those that protect data, stop a crash or close a security hole. The `-x` writes the number of Cra's commit in the message, so the next merge is easier to read.
4. Run the tests below, `scripts/lint.py` and `scripts/l10n.py check`. Then compare each failure with a build of the plain release. Some checks fail there too, because they expect another macOS, another compiler or a dark screen.

If the build says that a type in a new file is not there, touch `Package.swift`. SwiftPM keeps its list of files, and it does not see a new file in `Packages/CraCore`.

Blas has Cra 1.0.8, and some fixes from after it. This command lists the fixes:

```sh
git log --grep "cherry picked from commit" --oneline
```

Not taken: Cra's account and iCloud parts, which only Cra can offer.

### Sign it with a certificate

Without a certificate, the build is signed ad hoc. Cra then encrypts saved cookies and passwords with a fixed, public key, because the Keychain cannot recognise the app from one build to the next. Any program that can read the profile can read them.

Name a certificate once to fix this. A self-signed one is enough: Keychain Access ▸ Certificate Assistant ▸ Create a Certificate, type *Code Signing*.

```sh
git config blas.signIdentity "<name of the certificate>"
scripts/blas.sh install
```

At its next start, Blas encrypts the saved sign-ins again with a secret in the Keychain.

A self-signed certificate has no Apple team, so the Keychain takes each new build for a new app. After you install a build, macOS asks once if Blas may use “Cra Safe Storage”. Enter your Mac password and choose *Always Allow*. If you refuse, Blas does not open the profile, because Chromium would drop the sign-ins that it cannot decrypt. A certificate with a team (Apple Development or Developer ID) does not ask again.

The Keychain item is needed to read the sign-ins. A copy of the profile on another Mac has everything except them.

## Speed and memory

These choices keep the memory cheap on a library of tens of thousands of pages. Keep them when you change the code.

- The browser's main thread never waits for the database. `BlasStore` writes and `BlasReader` reads, each on its own connection.
- A Memory tab or panel loads again only while it can be seen (`BlasSurface`). Behind another tab it does nothing.
- All vectors are in memory and each search looks at all of them, which takes a few milliseconds. A passage gets an id that was never used before, so the search reads only the passages that are new since the last search.
- The work that repeats every few seconds uses partial indexes. If you change the condition in such a query, change its index too.

`blas-lets-go.scenario` opens every kind of view, closes them all, and checks that none stays in memory. `scripts/perf/soak.sh` with `PARTS=memory` measures growth over many rounds.

## Tests

```sh
swift test --package-path Packages/BlasKit --scratch-path .build/blaskit
scripts/test-blas-adopt.sh
scripts/test-blas-packs.sh                       # the engine's pages, on made-up packs
scripts/test-fork-names.sh                       # no text says Cra without a reason
scripts/test-fork-names.sh build/Blas/Blas.app   # and nothing in a built app
CRA_APP=$PWD/build/CraDev.app scripts/scenario.sh blas
CRA_APP=$PWD/build/CraDev.app scripts/scenario.sh blas-lets-go
CRA_APP=$PWD/build/CraDev.app scripts/scenario.sh blas-closed-windows
CRA_APP=$PWD/build/CraDev.app scripts/scenario.sh blas-look
CRA_APP=$PWD/build/CraDev.app scripts/scenario.sh blas-pages
```
