<p align="center"><img src="app-icon.png" width="128" alt="Sieve icon"></p>

<h1 align="center">Sieve</h1>

<p align="center">A fast, keyboard-first file browser for macOS: half terminal, half Finder.<br>
Search in milliseconds, with a small model running on your own Mac.</p>

---

Sieve treats searching as sifting: every name passes through a literal contains filter in milliseconds, and a small
model running on your own Mac shakes loose the names you didn't think to type. It browses in columns, always shows
the full file name, puts what changed last on top, and has a command bar that takes paths, commands and plain words.

## Highlights

- **A command bar that understands descriptions.** ⌘L, then type a path (`~/Downloads`), a command (`mkdir Client Work`,
  `touch notes.md`, `cd ..`) or what you remember: "invoice from last week", "newest screenshot on the desktop". Sieve
  answers with one *best match* and a few that it *could also be*. Built-in rules answer in milliseconds; the local
  model adds words when it is available.
- **Search that matches what you type.** "inv" finds `Rechnung_INVOICE.pdf`, `invoiceService.ts` and `Invoices/`.
  The match is a case- and accent-insensitive *contains* match on the name: no word-prefix rules, and no hits
  from file contents or metadata you can't see. Every match is highlighted. A search over ~900,000 names takes
  2–14 ms.
- **Other words for the same thing.** Searching "rechnung" also finds *invoice*, *bill* and *receipt*. A built-in
  word list (English, German, Spanish, French) answers at once, and a small model running locally through
  [Ollama](https://ollama.com) suggests more. Those words go through the same literal filter, and each row shows
  which word it matched. Nothing leaves your Mac.
- **Newest first.** Files and folders are sorted together by date modified, so what you just worked on is on top.
  Any other order is one click away and phrased in words, and one rule applies everywhere. *Folders on top* is an option.
- **Recent instead of tabs.** Folders and files you open line up in the sidebar. Clicking one doesn't shuffle the
  list, ⌃Tab steps through it, ⌘W removes an entry, and a pin keeps it. The rest clears overnight.
- **Full names, always.** Extensions are part of the name and always shown, drawn in a quieter tone.
- **Columns by default.** Folders tile the window edge to edge, always a whole number of them, each with its name and
  item count on top. Arrow keys move between panes, Return renames, Space peeks, ⌘↑ goes up a level.
- **One line of controls.** Back, forward, the prompt, the current order, *new* and *find*. Sorting,
  filters (kind, date, size), layout and hidden files share one card behind the order (⌘J). Active filters show up in
  the top bar until you clear them.
- **A terminal look, without the terminal.** Monospaced type, one amber accent and a custom icon set drawn to match,
  in dark and light.
- **Instant everywhere.** A live name index of your home folder and Applications loads in about 0.1 s and stays
  current through FSEvents. Folders are read with `getattrlistbulk`, many entries per system call.

Also included:
- a list view with sortable headers
- a preview pane; video and audio wait for you to press play
- new folders and files from the menu, the top bar, the column headers or the command bar, ready to be named
- drag & drop between columns, onto sidebar places and onto breadcrumbs
- undo for rename, move, copy and trash
- recently modified files, and search scopes with live counts
- Copy Path, Open in Terminal, and pinned folders

## Requirements

- macOS 14 or later, Apple silicon or Intel
- Swift 5.10 (the Command Line Tools are enough; Xcode is not needed)
- Optional: [Ollama](https://ollama.com) for more suggestions. Sieve can start it and download the model
  (`qwen3.5:2b-q4_K_M`, 1.9 GB) from the search results or from Settings.

## Build and run

```sh
./scripts/setup-signing.sh   # once: a local signing identity, so folder permissions survive rebuilds
./scripts/build-app.sh       # → dist/Sieve.app
./scripts/install.sh         # build, copy to /Applications, launch
```

During development, `swift run Sieve` runs the app straight from the package.

## Default file viewer

Settings → *Reveal files in Sieve instead of Finder* sets the global `NSFileViewer` default. "Show in Finder" in
other apps and `open -R` in Terminal then show the item selected in a Sieve window. Folders also offer Sieve under
*Open With*.

Finder stays in charge of the desktop, the Trash and opening folders from other apps. macOS refuses to change the
default app for folders, so no other app can take that over. Sieve's own *Reveal in Finder* still goes to Finder;
the first time, macOS asks for permission to control Finder.

If you delete Sieve while the setting is on, run `defaults delete -g NSFileViewer` to give reveals back to Finder.

## Keyboard

| Keys | Action |
|---|---|
| ← → ↑ ↓ | Move between columns and rows |
| Return | Rename (selects the name without its extension) |
| ⌘↓ / ⌘O | Open |
| Space / ⌘Y | Peek (Quick Look) |
| ⌘F | Find by name; ↓ or Return moves into the results, Esc clears |
| ⌘R | Reveal a search result in its folder |
| ⌘[ ⌘] ⌘↑ | Back, forward, up one level |
| ⌘L / ⌘T / ⇧⌘G | Command bar: path, command or description (Tab completes) |
| ⌃Tab, ⌃⇧Tab | Next, previous folder in Recent |
| ⌘W, ⇧⌘W | Remove from Recent, close window |
| ⌘J | View options: sort, filter, layout |
| ⌥⌘0 | Clear all filters |
| ⌘1 / ⌘2 | Columns / List |
| ⇧⌘. | Show hidden files |
| ⌥⌘P, ⌃⌘S | Preview pane, sidebar |
| ⇧⌘N, ⌥⌘N | New folder, new file |
| ⌘D, ⌘⌫ | Duplicate, move to Trash (⌘Z undoes) |
| ⌘C, ⌘V, ⌥⌘V | Copy, paste, move here |
| ⌥⌘C | Copy path |
| ⌃⌥⌘1…4 | Sort by name, kind, date modified, size |
| ⇧⌘F, ⇧⌘H, ⇧⌘D, ⇧⌘O, ⌥⌘L, ⇧⌘A | Recently modified, Home, Desktop, Documents, Downloads, Applications |
| ⌃⌘T | Pin the selected folder to the sidebar |

## Privacy

- **Local index.** The name index lives in `~/Library/Caches/io.github.thomasdallinger.sieve/` and never leaves
  your Mac.
- **Local model.** Suggestions come from a model on your own machine (`127.0.0.1`). Only the text you typed is
  sent to it; no file names or contents are.
- **No network calls otherwise.** Sieve has no analytics and no update checks.

## Project layout

```
Sources/SieveCore    UI-free engine: directory reader, name index, matching, descriptions, sort/filter, local model client
Sources/Sieve         the AppKit app (SwiftUI for the view options card and Settings)
Sources/SieveCheck   checks and benchmarks for SieveCore (`sieve-check`)
scripts/             app bundling, signing, icon
docs/                development notes and the reasoning behind Sieve
```

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for architecture, checks, benchmarks and the scripted UI runner,
[DESIGN.md](DESIGN.md) for the visual language, [docs/WHY-SIEVE.md](docs/WHY-SIEVE.md) for the problems Sieve sets out
to solve, and [CHANGELOG.md](CHANGELOG.md) for what changed.

## License

MIT. See [LICENSE](LICENSE) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

Sieve is an independent project and is not affiliated with or endorsed by Apple. macOS, Finder and Quick Look are
trademarks of Apple Inc.
