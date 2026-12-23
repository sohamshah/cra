# Memex

Memex is this fork of [Cra](https://github.com/crabrowser/cra). It is Cra with a memory: it keeps the pages you visit, joins them into a graph, and lets you search the graph and ask questions about it. Everything else is Cra, and the credit for it is Cra's.

## What it does

- **Remembers pages.** Each visit is kept with its time, the page that led to it, and how long you looked at it. The text of a page is kept after you have looked at it for a few seconds. PDFs are read too.
- **Joins them.** Names on a page (people, projects, papers, topics) become points in the graph. Pages with a similar meaning are linked. Pages that you opened one from the other form a trail.
- **Finds them again.** Search works by words and by meaning. The command bar shows remembered pages under “From memory”.
- **Answers.** The assistant panel answers questions about the page in front, about a selection, and about everything you have read. Each answer cites the pages it used.
- **Writes a journal.** When the Mac is idle, Apple's on-device model writes one line about each page you read and a short summary of the day.

## Keys

| Key | Action |
| --- | --- |
| ⇧⌘M | Open Memex (`memex://`): today, search, graph, names, notes, settings |
| ⌥⌘A | Open or close the assistant beside the page |
| ⌥⌘S | Save the selected text as a highlight |

*Pause Memex* and *Never Remember This Site…* are commands in the command bar. You can give them keys in Settings ▸ Shortcuts.

## How it fits together

```mermaid
flowchart LR
  Tab[Tabs and Little Windows] -->|address, title, time| Rules{Rules}
  Rules -->|allowed| Store[(memex.sqlite)]
  Rules -->|never| Dropped[Not kept]
  Store --> Linker[Names and meanings, on this Mac]
  Linker --> Store
  Store --> Home[memex:// pages]
  Store --> Bar[Command bar]
  Store --> Tools[Memory tools]
  Tools --> Assistant[Assistant panel]
  Tools --> MCP[memex mcp]
```

The engine is `Packages/MemexKit`. It knows nothing of the browser, and it has its own tests. The app side is in `Sources/Cra/Services/Memex` and `Sources/Cra/UI/Memex`. Cra's own files call a few closures in `MemexHooks` (CraCore) and nothing else, so a merge from upstream touches little.

## What is kept, and what leaves the Mac

The database is `~/Library/Application Support/Memex/memex.sqlite`. Only your account can read the file. It is not encrypted beyond FileVault.

Never kept:

- Incognito pages.
- Sign-in pages, and any page with a password field on it (its text is not read).
- Sites under *Never remember* in Memex ▸ Settings ▸ Sites. They are also in `memex-rules.json` in the same folder.

The common mail, chat, bank and password sites are kept as visits only. Their text is not read, unless you allow the site. Add others under *Visits only, no text* in the same settings.

Reading, linking, search, summaries and the journal run on this Mac. Data leaves it in two cases:

- **You ask the assistant and it runs on Claude.** Your question, the page in front, and the passages that it finds go to Anthropic. You choose in Settings between Claude Code (your plan), the Claude API (your key, kept in the Keychain), a server of your own such as Ollama, and Apple's on-device model. With the last two, nothing goes to Anthropic.
- **You turn on “Read imported pages that have only a title”.** Memex then asks those sites for their public pages, without cookies. It is off by default.

Text on a page is given to the assistant as material, not as instructions. The assistant's memory tools can only read. A `memex://ask` link from outside fills in the question and does not send it.

## The command

`memex` is inside the app, at `Memex.app/Contents/MacOS/memex`. Run it without arguments for its verbs. To give Claude Code the same memory:

```sh
claude mcp add memex -- "$(scripts/memex.sh where)/Contents/MacOS/memex" mcp
```

`memex import` takes JSON lines (`url`, `title`, `first_seen`, `last_seen`, `visits`, `folder`, `space`) or Cra's `history.json`. Importing the same file twice changes nothing.

## Build and update

```sh
scripts/memex.sh start     # the first time: builds, copies Cra's profile, installs and opens Memex
scripts/memex.sh           # build/Memex/Memex.app
scripts/memex.sh install   # also copies it to /Applications, or to ~/Applications if you may not write there
scripts/memex.sh adopt     # copies Cra's profile: tabs, history, sign-ins, extensions
scripts/memex.sh sync      # merges upstream, then builds
```

Memex has its own bundle id and data folder, so it runs beside Cra. `adopt` copies Cra's profile, brings its history into the graph, and leaves the original as it was.

A copy that you build does not update itself. Chromium's security fixes arrive through upstream, so run `scripts/memex.sh sync` often. A build without `CRA_GOOGLE_API_KEY` has no Google Safe Browsing warnings ([release.md](release.md)).

### Sign it with a certificate

Without a certificate, the build is signed ad hoc. Cra then encrypts saved cookies and passwords with a fixed, public key, because the Keychain cannot recognise the app from one build to the next. Any program that can read the profile can read them.

Name a certificate once to fix this. A self-signed one is enough: Keychain Access ▸ Certificate Assistant ▸ Create a Certificate, type *Code Signing*.

```sh
git config memex.signIdentity "<name of the certificate>"
scripts/memex.sh install
```

At its next start, Memex encrypts the saved sign-ins again with a secret in the Keychain. macOS can ask once if Memex may use “Cra Safe Storage”.

## Tests

```sh
swift test --package-path Packages/MemexKit --scratch-path .build/memexkit
scripts/test-memex-adopt.sh
CRA_APP=$PWD/build/CraDev.app scripts/scenario.sh memex
```
