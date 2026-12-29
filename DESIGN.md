# Design

Sieve's job is to sift a whole disk down to the file you meant. It looks like a terminal with the manners of a modern
app: one monospaced typeface, tiled panes, and one amber signal that always means "this is it".

## Principles

1. **Names are the truth.** Every file shows its full name with its extension. The extension is quieter, but always
   there.
2. **Newest on top.** What you worked on last is what you most likely want next, whether it is a file or a folder.
3. **One line of controls.** The top bar says where you are and how things are ordered. Details wait one step behind
   it, and anything that hides files (an active filter) always shows itself in the top bar.
4. **One answer first.** Search and the command bar lead with a *best match*. What it *could also be* follows in its
   own section, and a row found through another word says which ("≈ invoice").
5. **Never a dead end.** An empty result offers the next wider scope, and a missing model comes with a button to
   fetch it.
6. **Nothing moves by itself.** Lists don't reorder under the pointer, media never starts playing, and only a pane
   that is new slides in.
7. **Speed is a feature.** Nothing waits on the disk or on a system search service.

## Signature elements

- **Icons drawn like type.** One custom SVG set (`Sources/Sieve/Icons.swift`) on a 16-unit grid: a 1.25 pt line close
  to the stems of the typeface, square ends, sharp corners, no shading. Icons stand for places, kinds of files and the
  few actions everybody knows (back, columns, list, new, find); everything else is a lowercase word.
- **Prompt.** An amber `❯` starts the top bar. The bar shows breadcrumbs, which
  also accept drops; ⌘L turns it into a line that takes paths, commands and descriptions.
- **Find.** `find in …` sits at the end of the same line and only grows when it is used.
- **Tiled panes.** Panes share one surface and touch, with a hairline between them. Columns divide the window evenly and
  scrolling rests on a column, so none is ever cut at the edge. The folder you are in has the bright title.
- **Layout switch.** Columns and list sit side by side in the top bar, the one on screen in amber. Both are always
  visible, so the other layout is never hidden behind a menu. Search results have one layout and dim the switch.
- **View card.** Sort, filter, layout and what to show, one line each, as choices between words (⌘J).
- **Inverse selection.** Solid amber with ink text marks where the keyboard is. An amber tint marks the trail of
  folders that led there, and drop targets.
- **Kinds.** Folders are amber, files grey, each kind with its own icon. Apps and drives keep their real icon in lists.
- **Sidebar.** Icon and name under `pinned`, `recent` and `drives`; the place you are in is amber. In Recent a pin marks
  what is kept.
- **Status line.** Counts on the left, free space on the right. The index only shows while it is being built.
- **App icon.** An amber folder on near-black that is also a magnifier: its hole is the lens, the handle grows out of
  its corner. One shape, so it still reads at 16 px.

## Tokens

Defined in `Sources/Sieve/Theme.swift`.

| Role | Light | Dark | Use |
|---|---|---|---|
| Accent | `#A35F00` | `#FFB224` | prompt, matches, active places |
| Folder | `#E2950F` | `#FFB224` | folder icons |
| Selection | `#FFB224` | `#FFB224` | focused row, with `#1A1203` text |
| Accent tint | `#E69100` at 20 % | `#FFB224` at 15 % | selection trail, match highlight, drop targets |
| Accent text | `#7D4800` | `#FFC95C` | text on the tint |
| Surface | `#FBFAF7` | `#111316` | everything but the sidebar, floating cards |
| Hairline | black 10 % | white 8.5 % | 1 px between panes |
| Sidebar | `#E2E1DA` | `#090A0B` | solid sidebar panel |
| Hover | black 5 % | white 5.5 % | the one row under the pointer |

- **Type:** the system monospace (SF Mono). 12 for names, 12 semibold for headers, 11 for captions.
- **Shape:** floating card radius 8, row radius 5. Rows are 26 pt for browsing and 28 pt for results.
- **Spacing:** headers, rows, bars and the status line share a 14 pt gutter. Text is centred on the row by its real
  line height.
- **Motion:** 180 ms ease-out when a new pane slides in, 140 ms crossfade between places. Motion is off when
  *Reduce motion* is on.
