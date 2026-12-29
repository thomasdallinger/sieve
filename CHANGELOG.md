# Changelog

## Unreleased

- **Layout switch in the top bar:** columns and list are one click apart. The one on screen is amber.
- **Column names answer the pointer:** in the list, hovering one shows in soft grey the arrow it would sort by.
- Changing the default view in Settings now applies to the open window right away.
- `.DS_Store` files are never listed, not even with hidden files on. Finder does the same.
- Fixed: apps and other packages show their real size instead of "Zero KB", and sort and filter by it. Sizes are added up in the background.
- Fixed: rows no longer show through a gap above the headers of the list and search results.

## 1.0.0 (2026-12-29)

### Find things faster
- **Newest first:** files and folders sort together by date modified. *Folders on top* is now an option.
- **Command bar (⌘L):** takes paths, `cd`, `open`, `mkdir`, `touch`, or a description like "invoice from last week". Built-in rules answer first, a local AI model adds more words.
- **Clearer results:** search and command bar show one *best match*, then what it *could also be*. A built-in synonym list (en, de, es, fr) works without the model, and weak matches are dropped.

### Less clicking
- **Recent replaces window tabs:** opened folders stay in the sidebar. ⌃Tab steps through them, ⌘W removes one, pinned ones survive the night.
- **New folder (⇧⌘N) and new file (⌥⌘N):** also from the top bar, column headers and command bar.
- **One top bar:** sort, filters, layout and hidden files moved to a single card (⌘J). Active filters stay visible.

### New look
- **Terminal-style redesign:** monospaced type, one amber accent, dark and light.
- **Custom SVG icons** for places, file kinds and actions, plus a new app icon.
- **Even spacing:** columns tile the window without gaps or cut-off edges. Transitions are shorter and respect *Reduce motion*.

### Fixed
- Dragging files onto folders, sidebar places and breadcrumbs moves them. Drops between two sidebar rows go to the nearest one.
- Rows no longer stay highlighted after scrolling under the pointer.
- Video and audio no longer play when selected.
- Deeper columns stay open when a parent folder changes on disk.
- List view fits its columns to the window instead of hiding the last ones.
