# Design

Sieve's job is to sift a whole disk down to the file you meant. It looks like a terminal with the manners of a modern
app: one monospaced typeface, ink panes, and one amber signal that always means "this is it".

## Principles

1. **Names are the truth.** Every file shows its full name with its extension. The extension is quieter, but always
   there.
2. **Newest on top.** What you worked on last is what you most likely want next, whether it is a file or a folder.
3. **Visible over discoverable.** Sorting, filters, scope and match counts are on screen and phrased in words, never
   hidden behind a View Options panel.
4. **One answer first.** Search and the command bar lead with a *best match*. What it *could also be* follows in its
   own section, and a row found through another word says which ("≈ invoice").
5. **Never a dead end.** An empty result offers the next wider scope, and a missing model comes with a button to
   fetch it.
6. **Nothing moves by itself.** Lists don't reorder under the pointer, media never starts playing, and only a pane
   that is new slides in.
7. **Speed is a feature.** Nothing waits on the disk or on a system search service.

## Signature elements

- **Prompt.** An amber `❯` starts the command bar. At rest the bar shows breadcrumbs, which also accept drops; ⌘L turns
  it into a line that takes paths, commands and descriptions.
- **Panes.** Every column, list, result set and preview is a thin-ruled pane on the canvas with an 8 pt gap. Its header
  names the folder and counts what it shows ("12 of 40" when filters hide some).
- **Inverse selection.** Solid amber with ink text marks where the keyboard is. An amber tint marks the trail of
  folders that led there, and drop targets.
- **Glyphs.** Folders and files are one-colour glyphs by kind. Apps and drives keep their own icon in lists.
- **Sidebar.** Lowercase sections: `pinned`, `recent`, `drives`.
- **Status line.** Counts and free space on the left, a live index indicator on the right.
- **Icon.** A sieve plate whose lit holes form a prompt, `❯_`.

## Tokens

Defined in `Sources/Sieve/Theme.swift`.

| Role | Light | Dark | Use |
|---|---|---|---|
| Accent | `#A35F00` | `#FFB224` | prompt, folders, matches, active places |
| Selection | `#FFB224` | `#FFB224` | focused row, with `#1A1203` text |
| Accent tint | `#E69100` at 20 % | `#FFB224` at 15 % | selection trail, match highlight, drop targets |
| Accent text | `#7D4800` | `#FFC95C` | text on the tint |
| Canvas | `#EAE9E4` | `#0C0D0F` | window background |
| Pane | `#FBFAF7` | `#131518` | columns, lists, results, preview |
| Pane border | black 10 % | white 8.5 % | 1 px around panes and under headers |
| Sidebar | `#E2E1DA` | `#090A0B` | solid sidebar panel |
| Hover | black 5 % | white 5.5 % | the one row under the pointer |
| Live | `#2F7D4F` | `#5FD38D` | index is current |

- **Type:** the system monospace (SF Mono). 12 for names, 12 semibold for headers, 11 for captions.
- **Shape:** pane radius 8, row radius 5. Rows are 26 pt for browsing and 28 pt for results.
- **Spacing:** headers, rows, bars and the status line share a 14 pt gutter. Text is centred on the row by its real
  line height.
- **Motion:** 180 ms ease-out when a new pane slides in, 140 ms crossfade between places. Motion is off when
  *Reduce motion* is on.
