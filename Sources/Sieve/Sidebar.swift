import AppKit
import SieveCore

/// Sidebar: Pinned folders, Recent (what you opened today, in place of window tabs) and mounted Drives.
/// Files dropped on a place move there; folders dropped between the pinned ones are pinned.
final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    enum Entry: Equatable {
        case folder(String)
        case recent(String)

        var path: String { switch self { case .folder(let p), .recent(let p): return p } }
    }

    final class Section {
        let title: String
        var nodes: [Node] = []
        init(_ title: String) { self.title = title }
    }

    final class Node {
        let entry: Entry
        var pinned = false
        init(_ entry: Entry, pinned: Bool = false) { self.entry = entry; self.pinned = pinned }
    }

    weak var host: BrowserHost?
    var onSelect: ((Entry) -> Void)?
    var onOpenRecentPage: (() -> Void)?
    /// The remove button or menu item of a Recent row.
    var onRemoveRecent: ((String) -> Void)?
    private let outline = NSOutlineView()
    private let pinned = Section("pinned"), recent = Section("recent"), drives = Section("drives")
    private var sections: [Section] { [pinned, recent, drives] }
    private var suppressSelection = false
    private var selectedByClick = false

    override func loadView() {
        let column = NSTableColumn(identifier: .init("main"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .plain
        outline.backgroundColor = .clear
        outline.indentationPerLevel = 0
        outline.intercellSpacing = NSSize(width: 0, height: 1)
        outline.focusRingType = .none
        outline.floatsGroupRows = false
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        outline.registerForDraggedTypes([.fileURL])
        outline.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: true)
        outline.setDraggingSourceOperationMask([.copy, .link], forLocal: false)
        let menu = NSMenu()
        menu.delegate = self
        outline.menu = menu
        let scroll = TableScrollView(table: outline)
        // A solid panel instead of the translucent system sidebar.
        let panel = FillView(Theme.sidebar)
        scroll.frame = panel.bounds
        scroll.autoresizingMask = [.width, .height]
        panel.addSubview(scroll)
        view = panel
        reloadSections()
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(volumesChanged), name: NSWorkspace.didMountNotification, object: nil)
        ws.addObserver(self, selector: #selector(volumesChanged), name: NSWorkspace.didUnmountNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(recentsChanged), name: Recents.didChange, object: nil)
    }

    @objc private func volumesChanged() { reloadSections() }

    func reloadSections() {
        let volumes = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsBrowsableKey], options: [.skipHiddenVolumes]) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.volumeIsBrowsableKey]))?.volumeIsBrowsable ?? true }
            .map(\.path)
        let selected = selectedEntry
        pinned.nodes = Preferences.shared.favorites.filter { FileManager.default.fileExists(atPath: $0) }.map { Node(.folder($0)) }
        recent.nodes = Recents.shared.trail.entries.map { Node(.recent($0.path), pinned: $0.pinned) }
        drives.nodes = volumes.map { Node(.folder($0)) }
        suppressSelection = true
        outline.reloadData()
        for s in sections { outline.expandItem(s) }
        suppressSelection = false
        if let selected { highlight(selected) }
    }

    /// Slides rows in, out and up instead of redrawing the list.
    @objc private func recentsChanged() {
        let entries = Recents.shared.trail.entries
        let selected = selectedEntry
        let old = recent.nodes.map(\.entry.path), new = entries.map(\.path)
        let changes = new.difference(from: old)
        let animation: NSTableView.AnimationOptions = Theme.reduceMotion ? [] : [.effectFade, .slideDown]
        let emptyBefore = old.isEmpty, emptyAfter = new.isEmpty
        suppressSelection = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = Theme.reduceMotion ? 0 : Theme.motion
            ctx.timingFunction = Theme.easeOut
            outline.beginUpdates()
            for change in changes {
                switch change {
                case .remove(let offset, _, _):
                    recent.nodes.remove(at: offset)
                    outline.removeItems(at: [offset], inParent: recent, withAnimation: animation)
                case .insert(let offset, let path, _):
                    recent.nodes.insert(Node(.recent(path)), at: offset)
                    outline.insertItems(at: [offset], inParent: recent, withAnimation: animation)
                }
            }
            outline.endUpdates()
        }
        for (node, entry) in zip(recent.nodes, entries) where node.pinned != entry.pinned { node.pinned = entry.pinned }
        for node in recent.nodes {
            let row = outline.row(forItem: node)
            if row >= 0, let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? SidebarCell { cell.isPinned = node.pinned }
        }
        if emptyBefore != emptyAfter {
            outline.reloadItem(recent)
            outline.noteHeightOfRows(withIndexesChanged: [outline.row(forItem: recent)])
        }
        suppressSelection = false
        if let selected { highlight(selected) }
    }

    private var selectedEntry: Entry? { (outline.item(atRow: outline.selectedRow) as? Node)?.entry }

    /// Marks an entry without navigating (used when the location changes elsewhere).
    func highlight(_ entry: Entry?) {
        suppressSelection = true
        defer { suppressSelection = false; refreshSelectionColors() }
        guard let entry else { outline.deselectAll(nil); return }
        for row in 0..<outline.numberOfRows where (outline.item(atRow: row) as? Node)?.entry == entry {
            if outline.selectedRow != row { outline.selectRowIndexes([row], byExtendingSelection: false) }
            return
        }
        outline.deselectAll(nil)
    }

    // MARK: Outline

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        item == nil ? sections.count : (item as? Section)?.nodes.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? Section)?.nodes[index] ?? sections[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { item is Section }
    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { item is Section }
    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { item is Node }
    func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool { false }
    func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let section = item as? Section {
            let header = SidebarHeader(section.title, hint: section === recent && recent.nodes.isEmpty ? "what you open today lines up here" : nil)
            if section === recent {
                header.addButton(GlyphButton("arrow.up.right", "Recently modified files (⇧⌘F)") { [weak self] in self?.onOpenRecentPage?() })
            }
            return header
        }
        guard let node = item as? Node else { return nil }
        let cell = outlineView.makeView(withIdentifier: SidebarCell.identifier, owner: nil) as? SidebarCell ?? SidebarCell()
        let path = node.entry.path
        cell.isRecent = if case .recent = node.entry { true } else { false }
        cell.isPinned = node.pinned
        cell.label.stringValue = Self.title(for: path)
        cell.toolTip = Format.displayPath(path)
        cell.icon.image = IconProvider.glyph(cell.isRecent && !Self.isFolder(path) ? IconProvider.symbol(forFileAt: path) : Self.symbol(for: path))
        cell.onPin = { [weak node] in if let node { Recents.shared.setPinned(path, !node.pinned) } }
        cell.onRemove = { [weak self] in self?.onRemoveRecent?(path) }
        cell.isSelected = outlineView.row(forItem: item) == outlineView.selectedRow
        return cell
    }

    private static func isFolder(_ path: String) -> Bool { FileItem.at(path: path)?.isContainer ?? false }

    static func title(for path: String) -> String {
        if path == "/" { return (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD" }
        if path == NSHomeDirectory() { return "~" }
        return (path as NSString).lastPathComponent
    }

    static func symbol(for path: String) -> String {
        let home = NSHomeDirectory()
        switch path {
        case home: return "house"
        case home + "/Desktop": return "menubar.dock.rectangle"
        case home + "/Documents": return "doc"
        case home + "/Downloads": return "arrow.down.circle"
        case home + "/Pictures": return "photo"
        case home + "/Movies": return "film"
        case home + "/Music": return "music.note"
        case "/Applications": return "square.grid.2x2"
        case "/": return "internaldrive"
        default: return path.hasPrefix("/Volumes/") ? "externaldrive" : "folder"
        }
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        item is Section ? SidebarHeaderRowView() : SidebarRowView()
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        guard let section = item as? Section else { return 28 }
        if section === recent && recent.nodes.isEmpty { return 72 }
        return section === pinned ? 28 : 38
    }

    private func refreshSelectionColors() {
        for row in 0..<outline.numberOfRows {
            (outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? SidebarCell)?.isSelected = row == outline.selectedRow
        }
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        refreshSelectionColors()
        guard !suppressSelection, let entry = selectedEntry else { return }
        if NSApp.currentEvent.map({ [.leftMouseDown, .leftMouseUp].contains($0.type) }) ?? false { selectedByClick = true }
        onSelect?(entry)
    }

    /// Clicking the place that is already marked goes back to its top (no selection change happens then).
    @objc private func clicked() {
        defer { selectedByClick = false }
        guard !selectedByClick, let node = outline.item(atRow: outline.clickedRow) as? Node else { return }
        onSelect?(node.entry)
    }

    // MARK: Drag and drop

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        (item as? Node).map { URL(fileURLWithPath: $0.entry.path) as NSURL }
    }

    private static func isFolderURL(_ url: URL) -> Bool { FileItem.at(path: url.path)?.isContainer ?? false }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        let urls = DropSupport.urls(info)
        guard !urls.isEmpty else { return [] }
        if let node = item as? Node { return validate(info, onto: node) }
        // Between the pinned places: folders are pinned there.
        if item as? Section === pinned, urls.allSatisfy(Self.isFolderURL) {
            if index == NSOutlineViewDropOnItemIndex { outlineView.setDropItem(pinned, dropChildIndex: pinned.nodes.count) }
            return .link
        }
        // Files can't go between places, so the gap belongs to the nearest one.
        let row = outlineView.row(at: outlineView.convert(info.draggingLocation, from: nil))
        guard row >= 0, let node = outlineView.item(atRow: row) as? Node else { return [] }
        let operation = validate(info, onto: node)
        if !operation.isEmpty { outlineView.setDropItem(node, dropChildIndex: NSOutlineViewDropOnItemIndex) }
        return operation
    }

    private func validate(_ info: NSDraggingInfo, onto node: Node) -> NSDragOperation {
        if case .recent(let path) = node.entry, !Self.isFolder(path) { return [] }
        return DropSupport.validate(info, directory: node.entry.path)
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        if let node = item as? Node { return DropSupport.accept(info, directory: node.entry.path, host: host) }
        let folders = DropSupport.urls(info).filter(Self.isFolderURL).map(\.path)
        guard item as? Section === pinned, !folders.isEmpty else { return false }
        addFavorites(folders, at: index)
        return true
    }

    /// Pins folders, or moves ones that are already pinned to the new position.
    func addFavorites(_ paths: [String], at index: Int? = nil) {
        // Rows leave out pinned folders that are missing right now, so find the position by path.
        let anchor = index.flatMap { pinned.nodes.indices.contains($0) ? pinned.nodes[$0...].first { !paths.contains($0.entry.path) }?.entry.path : nil }
        var favorites = Preferences.shared.favorites
        if index != nil { favorites.removeAll { paths.contains($0) } }
        let new = paths.filter { !favorites.contains($0) }
        favorites.insert(contentsOf: new, at: anchor.flatMap { favorites.firstIndex(of: $0) } ?? favorites.count)
        Preferences.shared.favorites = favorites
        reloadSections()
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let node = outline.item(atRow: outline.clickedRow) as? Node else { return }
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = node
            menu.addItem(item)
        }
        switch node.entry {
        case .folder(let path):
            if Preferences.shared.favorites.contains(path) { add("Unpin", #selector(removeFavorite(_:))) }
        case .recent:
            add(node.pinned ? "Unpin" : "Keep in Recent", #selector(togglePinned(_:)))
            add("Remove from Recent", #selector(removeRecent(_:)))
        }
    }

    @objc private func removeFavorite(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? Node else { return }
        Preferences.shared.favorites.removeAll { $0 == node.entry.path }
        reloadSections()
    }

    @objc private func togglePinned(_ sender: NSMenuItem) {
        if let node = sender.representedObject as? Node { Recents.shared.setPinned(node.entry.path, !node.pinned) }
    }

    @objc private func removeRecent(_ sender: NSMenuItem) {
        if let node = sender.representedObject as? Node { onRemoveRecent?(node.entry.path) }
    }
}

/// Section label, with an optional button at the end and a hint for an empty section.
private final class SidebarHeader: NSTableCellView {
    private let label = NSTextField(labelWithString: "")
    private let hint = NSTextField(wrappingLabelWithString: "")
    private var button: NSButton?

    init(_ title: String, hint text: String?) {
        super.init(frame: .zero)
        label.attributedStringValue = NSAttributedString(string: title, attributes: [
            .font: Theme.mono(10.5, .medium), .kern: 0.4, .foregroundColor: NSColor.tertiaryLabelColor,
        ])
        hint.stringValue = text ?? ""
        hint.font = Theme.smallFont
        hint.textColor = .tertiaryLabelColor
        hint.isHidden = text == nil
        addSubview(label)
        addSubview(hint)
    }

    required init?(coder: NSCoder) { fatalError() }

    func addButton(_ button: NSButton) { self.button = button; addSubview(button) }

    override func layout() {
        super.layout()
        let base: CGFloat = hint.isHidden ? 6 : 38
        label.frame = NSRect(x: 18, y: base, width: bounds.width - 52, height: 15)
        button?.frame = NSRect(x: bounds.width - 32, y: base - 2, width: 20, height: 20)
        hint.frame = NSRect(x: 18, y: 2, width: bounds.width - 32, height: 32)
    }
}

/// One place: glyph and name. Recent rows show pin and remove buttons under the pointer.
final class SidebarCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("SidebarCell")
    let icon = NSImageView()
    let label = NSTextField(labelWithString: "")
    var onPin: (() -> Void)?
    var onRemove: (() -> Void)?
    var isRecent = false { didSet { needsLayout = true } }
    var isPinned = false { didSet { pin.set(isPinned ? "pin.slash" : "pin", isPinned ? "Unpin: leaves Recent tonight" : "Keep in Recent"); needsLayout = true } }
    var isSelected = false { didSet { updateColors() } }
    var hovering = false { didSet { needsLayout = true } }
    private lazy var pin = GlyphButton("pin", "Keep in Recent") { [weak self] in self?.onPin?() }
    private lazy var remove = GlyphButton("xmark", "Remove from Recent (⌘W)") { [weak self] in self?.onRemove?() }
    private let pinMark = NSImageView()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        label.font = Theme.nameFont
        label.lineBreakMode = .byTruncatingMiddle
        pinMark.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned")?.withSymbolConfiguration(.init(pointSize: 8, weight: .semibold))
        pinMark.contentTintColor = .tertiaryLabelColor
        for v in [icon, label, pinMark, pin, remove] as [NSView] { addSubview(v) }
        textField = label
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateColors() {
        icon.contentTintColor = isSelected ? Theme.accent : .secondaryLabelColor
        label.textColor = isSelected ? Theme.accentText : .labelColor
    }

    override func layout() {
        super.layout()
        let h = bounds.height, line = Theme.lineHeight(Theme.nameFont)
        let tools = isRecent && hovering
        pin.isHidden = !tools
        remove.isHidden = !tools
        pinMark.isHidden = !(isRecent && isPinned && !hovering)
        icon.frame = NSRect(x: 16, y: (h - 18) / 2, width: 18, height: 18)
        remove.frame = NSRect(x: bounds.width - 32, y: (h - 20) / 2, width: 20, height: 20)
        pin.frame = NSRect(x: bounds.width - 52, y: (h - 20) / 2, width: 20, height: 20)
        pinMark.frame = NSRect(x: bounds.width - 28, y: (h - 12) / 2, width: 12, height: 12)
        let right: CGFloat = tools ? 54 : pinMark.isHidden ? 16 : 32
        label.frame = NSRect(x: 42, y: (h - line) / 2, width: max(0, bounds.width - 42 - right), height: line)
    }
}

/// Sidebar selection: always the soft tint, wherever the keyboard focus is.
final class SidebarRowView: NSTableRowView, HoverRow {
    var hovering = false {
        didSet {
            guard hovering != oldValue else { return }
            needsDisplay = true
            if numberOfColumns > 0 { (view(atColumn: 0) as? SidebarCell)?.hovering = hovering }
        }
    }

    private var pill: NSRect { bounds.insetBy(dx: 8, dy: 0) }

    private func fill(_ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: pill, xRadius: Theme.rowRadius, yRadius: Theme.rowRadius).fill()
    }

    override func drawBackground(in dirtyRect: NSRect) { if hovering, !isSelected { fill(Theme.hover) } }
    override func drawSelection(in dirtyRect: NSRect) { fill(Theme.accentSoft) }
    override func drawDraggingDestinationFeedback(in dirtyRect: NSRect) { drawDropTarget(in: pill) }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

/// Section labels sit on the bare sidebar (no group row shading).
private final class SidebarHeaderRowView: NSTableRowView {
    override func drawBackground(in dirtyRect: NSRect) {}
    override func drawSeparator(in dirtyRect: NSRect) {}
}
