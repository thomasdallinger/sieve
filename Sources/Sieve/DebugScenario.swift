#if DEBUG || SCENARIO
import AppKit
import SieveCore

/// Debug-only scenario runner for verifying the UI without Screen Recording permission.
///
///     SIEVE_SCENARIO=steps.txt .build/debug/Sieve
///
/// One command per line: `wait <s>`, `go <path>`, `search <text>`, `mode columns|list`, `key <name>`
/// (down, up, left, right, return, space, escape), `select <path>`, `recents`, `filter <kind|none>`, `sizefilter <any|over100MB|…>`,
/// `sort <key>`, `action <selector>` (menu action, e.g. newFolder), `type <text>` (into the active text field),
/// `appearance light|dark`, `fileviewer on|off` (Sieve as the default file viewer), `index <path>`, `bench <path>`,
/// `dump`, `shot <file.png>` (renders the window in-process), `shotwin <title> <file.png>` (any window by title), `quit`.
enum DebugScenario {
    static func runIfRequested() {
        guard let file = ProcessInfo.processInfo.environment["SIEVE_SCENARIO"],
              let text = try? String(contentsOfFile: file) else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        let steps = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        run(steps[...])
    }

    private static func run(_ steps: ArraySlice<String>) {
        guard let step = steps.first else { return }
        let rest = steps.dropFirst()
        let parts = step.split(separator: " ", maxSplits: 1).map(String.init)
        let command = parts[0], arg = parts.count > 1 ? parts[1] : ""
        var delay = 0.35
        let controller = NSApp.keyWindow?.windowController as? BrowserWindowController
            ?? NSApp.windows.compactMap { $0.windowController as? BrowserWindowController }.first
        print("▶ \(step)")
        switch command {
        case "wait": delay = Double(arg) ?? 1
        case "go": controller?.navigate(to: (arg as NSString).expandingTildeInPath)
        case "search": controller?.setSearchText(arg)
        case "mode": controller?.setViewMode(arg == "list" ? .list : .columns, focus: true)
        case "recents": controller?.showRecents()
        case "filter":
            Preferences.shared.filter.categories = FileCategory(rawValue: arg).map { [$0] } ?? []
        case "hidden": Preferences.shared.filter.showHidden = arg == "on"
        case "fileviewer":
            DefaultFileViewer.setEnabled(arg == "on")
            print("  NSFileViewer = \(DefaultFileViewer.current ?? "Finder") enabled \(DefaultFileViewer.isEnabled)")
        case "sort":
            if let key = SortKey(rawValue: arg) { Preferences.shared.sort.select(key) }
        case "sizefilter": Preferences.shared.filter.size = SizeFilter(rawValue: arg) ?? .any
        case "searchsort":
            if let key = SortKey(rawValue: arg) { Preferences.shared.searchSort.select(key) }
        case "focus": controller?.current.focusContent()
        case "appearance": NSApp.appearance = NSAppearance(named: arg == "light" ? .aqua : .darkAqua)
        case "action":
            // Destructive actions only ever run on scratch files under /tmp or /private/tmp.
            let destructive = ["moveToTrash", "pasteMove", "duplicate", "paste", "newFolder"].contains(arg)
            let paths = (controller?.current.selectedItems.map(\.path) ?? []) + [controller?.current.targetDirectory ?? ""]
            if destructive && !paths.allSatisfy({ $0.hasPrefix("/private/tmp/") || $0.hasPrefix("/tmp/") }) {
                print("  refused: \(arg) outside /tmp (\(paths))")
            } else {
                NSApp.sendAction(Selector(arg + ":"), to: nil, from: nil)
            }
        case "type":
            if let editor = controller?.window?.firstResponder as? NSTextView { editor.insertText(arg, replacementRange: editor.selectedRange()) }
        case "select":
            if let path = Optional((arg as NSString).expandingTildeInPath), let c = controller, c.current === c.columns {
                c.navigate(to: path); c.current.focusContent()
            }
        case "recentopen": controller?.sidebar.onSelect?(.recent((arg as NSString).expandingTildeInPath))
        case "recentdump":
            for e in Recents.shared.trail.entries { print("  \(e.pinned ? "*" : " ") \(Format.displayPath(e.path))") }
        case "recentpin": Recents.shared.setPinned(arg, !(Recents.shared.trail.entries.first { $0.path == arg }?.pinned ?? false))
        case "ask": controller?.commandBar.beginEditing(initial: arg)
        case "submit": controller?.commandBar.submit()
        case "askdump":
            for m in controller?.commandBar.state.matches ?? [] { print(String(format: "  %.2f  %@  %@", m.score, m.via ?? "-", Format.displayPath(m.entry.path))) }
        case "focuswho":
            print("  responder \(String(describing: controller?.window?.firstResponder)) key \(controller?.window?.isKeyWindow ?? false) matches \(controller?.commandBar.state.matches.count ?? -1) thinking \(controller?.commandBar.state.thinking ?? false)")
        case "askshot": shot(controller?.commandBar.suggestionWindow, to: arg)
        case "viewoptions": controller?.showViewOptions(nil)
        case "viewshot": shot(controller?.viewCardWindow, to: arg)
        case "click":
            // click <x> <y>: a real mouse click in window coordinates, through hit testing.
            let xy = arg.split(separator: " ").compactMap { Double($0) }
            if xy.count == 2, let window = controller?.window {
                func event(_ type: NSEvent.EventType) -> NSEvent? {
                    NSEvent.mouseEvent(with: type, location: NSPoint(x: xy[0], y: xy[1]), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                }
                if let down = event(.leftMouseDown), let up = event(.leftMouseUp) { NSApp.postEvent(up, atStart: false); NSApp.sendEvent(down) }
            }
        case "sidebar": controller?.toggleSidebarFromScript()
        case "geometry":
            // Where panes start and end inside the window, to check that nothing is cut or misaligned.
            if let c = controller {
                func x(_ v: NSView) -> String { let r = v.convert(v.bounds, to: nil); return String(format: "%.1f…%.1f", r.minX, r.maxX) }
                print("  window \(c.window?.frame.width ?? 0) content \(x(c.current.view)) top bar \(x(c.topBar)) y \(c.topBar.convert(c.topBar.bounds, to: nil).midY)")
                for (name, v) in [("back", c.topBar.back), ("filter", c.topBar.filter), ("view", c.topBar.view), ("columns", c.topBar.columns), ("list", c.topBar.list), ("find", c.topBar.find)] as [(String, NSView)] where !v.isHidden { print("  \(name) \(x(v))") }
                print("  card open \(c.viewCardWindow != nil) filter active \(Preferences.shared.filter.isActive)")
                print("  fitting \(c.topBar.fittingSize) frame \(c.topBar.frame) visible \(c.window?.toolbar?.visibleItems?.map(\.itemIdentifier.rawValue) ?? [])")
                for column in c.columns.columns { print("  \(SidebarViewController.title(for: column.path)): \(x(column.container))") }
            }
        case "hover":
            // hover <x> <y>: pointer in window coordinates; reports how many rows are lit.
            let xy = arg.split(separator: " ").compactMap { Double($0) }
            if xy.count == 2 { HoverTracker.scriptedPointer = NSPoint(x: xy[0], y: xy[1]) }
            if let c = controller {
                for table in tables(in: c.window?.contentView) {
                    (table.headerView as? SortHeaderView)?.hover(at: HoverTracker.scriptedPointer)
                    if let clip = table.enclosingScrollView?.contentView { NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: clip) }
                }
                reportHover(c)
            }
        case "hoverbar":
            // hoverbar <times>: moves in and out of the top bar's words; their size must stay the same.
            for button in [controller?.topBar.view, controller?.topBar.filter].compactMap({ $0 }) {
                let before = button.intrinsicContentSize.width
                for _ in 0..<(Int(arg) ?? 10) {
                    if let e = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) {
                        button.mouseEntered(with: e); button.mouseExited(with: e)
                    }
                }
                print("  \(button.title): \(before) → \(button.intrinsicContentSize.width)")
            }
        case "scroll":
            if let c = controller, let clip = tables(in: c.window?.contentView).last(where: { ($0 is FileTableView || $0 is FileOutlineView) && $0.numberOfRows > 20 })?.enclosingScrollView?.contentView {
                clip.scroll(to: NSPoint(x: 0, y: clip.bounds.minY + (Double(arg) ?? 100)))
                reportHover(c)
            }
        case "sidedrop":
            // Same, but only onto sidebar rows; `sidedrop <folder> pinned` drops between the pinned places.
            let paths = arg.split(separator: " ").map(String.init)
            if paths.count == 2, paths[0].hasPrefix("/private/tmp/"), let outline = descendants(of: controller?.sidebar.view).compactMap({ $0 as? NSOutlineView }).first {
                let info = ScriptedDrag(URL(fileURLWithPath: paths[0]), window: controller?.window)
                let item: Any? = paths[1] == "pinned" ? outline.item(atRow: 0)
                    : (0..<outline.numberOfRows).compactMap { outline.item(atRow: $0) as? SidebarViewController.Node }.first { $0.entry.path == paths[1] }
                let index = paths[1] == "pinned" ? 1 : NSOutlineViewDropOnItemIndex
                let operation = controller!.sidebar.outlineView(outline, validateDrop: info, proposedItem: item, proposedChildIndex: index)
                let accepted = !operation.isEmpty && (paths[1] == "pinned" || paths[1].hasPrefix("/private/tmp/"))
                    && controller!.sidebar.outlineView(outline, acceptDrop: info, item: item, childIndex: index)
                print("  operation \(operation.rawValue) accepted \(accepted) pinned \(Preferences.shared.favorites.map { ($0 as NSString).lastPathComponent })")
            }
        case "drop":
            // drop <source> <target folder>: goes through the real validate/accept of whatever row shows the target.
            let paths = arg.split(separator: " ").map(String.init)
            if paths.count == 2, paths.allSatisfy({ $0.hasPrefix("/private/tmp/") }), let c = controller { drop(paths[0], onto: paths[1], in: c) }
            else { print("  refused: only /private/tmp paths") }
        case "playback":
            for p in descendants(of: controller?.window?.contentView).compactMap({ $0 as? PreviewPane }) { print("  \(p.playbackState)") }
        case "size":
            let wh = arg.split(separator: " ").compactMap { Double($0) }
            if wh.count == 2 { controller?.window?.setContentSize(NSSize(width: wh[0], height: wh[1])) }
        case "key": sendKey(arg, to: controller?.window)
        case "bench":
            let start = CFAbsoluteTimeGetCurrent()
            controller?.navigate(to: (arg as NSString).expandingTildeInPath)
            controller?.window?.contentView?.layoutSubtreeIfNeeded()
            controller?.window?.displayIfNeeded()
            print(String(format: "  navigate + layout + draw: %.1f ms", (CFAbsoluteTimeGetCurrent() - start) * 1000))
        case "index":
            if let manager = (NSApp.delegate as? AppDelegate)?.indexManager {
                let path = (arg as NSString).expandingTildeInPath
                print("  entries \(manager.main.count) building \(manager.main.isBuilding) id(\(path)) = \(String(describing: manager.main.id(forDirectory: path)))")
            }
        case "windows":
            let browsers = NSApp.windows.filter { $0.windowController is BrowserWindowController }
            print("  browser windows: \(browsers.count), tabs in key group: \(NSApp.keyWindow?.tabbedWindows?.count ?? 1)")
        case "dump": dump(controller)
        case "shot": shot(controller?.window, to: arg)
        case "shotwin":
            let parts = arg.split(separator: " ", maxSplits: 1).map(String.init)
            shot(NSApp.windows.first { $0.title.contains(parts[0]) && $0.isVisible }, to: parts.count > 1 ? parts[1] : "/tmp/window.png")
        case "quit": NSApp.terminate(nil); return
        default: print("  unknown command")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { run(rest) }
    }

    private static func descendants(of view: NSView?) -> [NSView] { view.map { v in [v] + v.subviews.flatMap { descendants(of: $0) } } ?? [] }
    private static func tables(in view: NSView?) -> [NSTableView] { descendants(of: view).compactMap { $0 as? NSTableView } }

    private static func reportHover(_ c: BrowserWindowController) {
        let lit = descendants(of: c.window?.contentView).compactMap { $0 as? HoverRow }.filter(\.hovering)
        print("  hovered rows: \(lit.count)")
    }

    private static func drop(_ source: String, onto target: String, in c: BrowserWindowController) {
        let info = ScriptedDrag(URL(fileURLWithPath: source), window: c.window)
        for table in tables(in: c.window?.contentView) {
            for row in 0..<table.numberOfRows {
                if let outline = table as? NSOutlineView, let item = outline.item(atRow: row) {
                    let path = (item as? SidebarViewController.Node)?.entry.path ?? (item as? FileItem)?.path
                    guard path == target else { continue }
                    let operation = outline.dataSource?.outlineView?(outline, validateDrop: info, proposedItem: item, proposedChildIndex: NSOutlineViewDropOnItemIndex) ?? []
                    let accepted = !operation.isEmpty && outline.dataSource?.outlineView?(outline, acceptDrop: info, item: item, childIndex: NSOutlineViewDropOnItemIndex) ?? false
                    print("  \(type(of: outline)) row \(row): operation \(operation.rawValue) accepted \(accepted)")
                    return
                } else if let column = table.dataSource as? DirectoryColumn, row < column.items.count, column.items[row].path == target {
                    let operation = column.tableView(table, validateDrop: info, proposedRow: row, proposedDropOperation: .on)
                    let accepted = !operation.isEmpty && column.tableView(table, acceptDrop: info, row: row, dropOperation: .on)
                    print("  column row \(row): operation \(operation.rawValue) accepted \(accepted)")
                    return
                }
            }
        }
        print("  no row shows \(target)")
    }

    private static func sendKey(_ name: String, to window: NSWindow?) {
        let codes: [String: (UInt16, String)] = [
            "down": (125, "\u{F701}"), "up": (126, "\u{F700}"), "left": (123, "\u{F702}"), "right": (124, "\u{F703}"),
            "return": (36, "\r"), "space": (49, " "), "escape": (53, "\u{1B}"),
        ]
        guard let window, let (code, chars) = codes[name],
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: chars,
                                           charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { return }
        window.sendEvent(event)
    }

    private static func dump(_ c: BrowserWindowController?) {
        guard let c else { print("  no window"); return }
        print("  title: \(c.window?.title ?? "")")
        print("  content: \(type(of: c.current)) · first responder: \(type(of: c.window?.firstResponder as Any))")
        print("  status: \(c.statusBar.status.stringValue)")
        print("  selected: \(c.current.selectedItems.map(\.name))")
        print("  location: \(c.location) back: \(c.back.map { $0.selected ?? $0.root })")
        if c.current === c.columns {
            for column in c.columns.columns {
                let names = column.items.prefix(8).map(\.name).joined(separator: ", ")
                print("  column \(Format.displayPath(column.path)) [\(column.items.count)] sel=\(column.selectedItems.map(\.name)): \(names)")
            }
        }
        if let table = findTable(in: c.current.view) {
            var lines: [String] = []
            for row in 0..<min(table.numberOfRows, 14) {
                let views = (0..<table.numberOfColumns).compactMap { table.view(atColumn: $0, row: row, makeIfNecessary: true) }
                let text = views.flatMap(texts).filter { !$0.isEmpty }.joined(separator: " | ")
                lines.append("    \(row): \(text)")
            }
            print("  rows (\(table.numberOfRows)):\n" + lines.joined(separator: "\n"))
        }
    }

    private static func texts(_ view: NSView) -> [String] {
        if let f = view as? NSTextField, !f.isHidden { return [f.stringValue] }
        if let b = view as? NSButton, !b.isHidden { return ["[\(b.title)]"] }
        return view.subviews.flatMap(texts)
    }

    private static func findTable(in view: NSView) -> NSTableView? {
        if let t = view as? NSTableView, !t.isHiddenOrHasHiddenAncestor { return t }
        for sub in view.subviews { if let t = findTable(in: sub) { return t } }
        return nil
    }

    private static func shot(_ window: NSWindow?, to path: String) {
        guard let frameView = window?.contentView?.superview else { return }
        let bounds = frameView.bounds
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        frameView.cacheDisplay(in: bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("  wrote \(path)")
    }
}

/// A drag of one file, as the table delegates see it.
private final class ScriptedDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard(name: .init("SieveScriptedDrag"))
    let draggingDestinationWindow: NSWindow?
    init(_ url: URL, window: NSWindow?) {
        draggingDestinationWindow = window
        super.init()
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects([url as NSURL])
    }
    let draggingSourceOperationMask: NSDragOperation = [.copy, .move, .link, .generic]
    let draggingLocation = NSPoint.zero, draggedImageLocation = NSPoint.zero
    let draggedImage: NSImage? = nil
    let draggingSource: Any? = nil
    let draggingSequenceNumber = 1
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    let springLoadingHighlight = NSSpringLoadingHighlight.none
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
#endif
