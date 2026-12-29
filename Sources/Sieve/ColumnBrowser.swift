import AppKit
import SieveCore

/// Column view: one table per folder from the location root down to the selection, then a preview of the
/// selected file. Columns tile the window: a whole number of them always fits, so none is ever cut at the edge. Built from plain view-based tables (not NSBrowser) so rows, keys and drag & drop behave the
/// same as in every other Sieve view.
final class ColumnBrowserViewController: NSViewController, BrowserContent {
    weak var host: BrowserHost?
    private let scrollView = NSScrollView()
    private let strip = FlippedView()
    private(set) var columns: [DirectoryColumn] = []
    private let preview = PreviewPane()
    private var previewVisible = false
    private static let previewWidth: CGFloat = 300
    private var laidOutWidth: CGFloat = 0
    private(set) var rootPath = NSHomeDirectory()
    private weak var focusedColumn: DirectoryColumn?

    override func loadView() {
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.verticalScrollElasticity = .none
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.card
        scrollView.documentView = strip
        view = scrollView
        NotificationCenter.default.addObserver(self, selector: #selector(settleScroll), name: NSScrollView.didEndLiveScrollNotification, object: scrollView)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutColumns()
        if laidOutWidth != scrollView.contentSize.width {
            laidOutWidth = scrollView.contentSize.width
            scrollToEnd(animated: false)
        }
    }

    // MARK: Navigation

    /// Shows `root` as the first column and opens columns down to `selecting` if it lies inside it.
    /// Columns that are already on the way stay as they are, so moving within one tree is nearly free.
    func show(root: String, selecting path: String? = nil, focusSelection: Bool = false) {
        var chain = [root]
        if let path, path != root, path.hasPrefix(root == "/" ? "/" : root + "/") {
            for component in path.dropFirst(root == "/" ? 1 : root.count + 1).split(separator: "/") {
                chain.append(FileIndex.joinPath(chain.last!, String(component)))
            }
        }
        if columns.first?.path != root {
            rootPath = root
            for c in columns { c.container.removeFromSuperview() }
            columns = []
            setPreview(nil)
            addColumn(root)
        }
        for i in 1..<max(1, chain.count) {
            let column = columns[i - 1], next = chain[i]
            // Selecting posts a selection change, which opens the next column. Hidden folders on the way
            // (/private, ~/.config) stay visible because you explicitly went there.
            let alreadySelected = column.selectedItems.count == 1 && column.selectedItems[0].path == next
            if !alreadySelected, !column.reveal(path: next) { break }
            if i < chain.count - 1, columns.count <= i || columns[i].path != next { break }
        }
        // A folder target shows its contents with nothing selected inside it.
        let target = chain.last!
        // Nothing stays selected inside the target folder, so deeper columns from earlier visits close.
        if let column = columns.first(where: { $0.path == target }), !column.selectedItems.isEmpty { column.table.deselectAll(nil) }
        // Opening a folder puts you in its contents; revealing a file (or ⌘↑) puts you on the item itself.
        let opensFolder = columns.contains { $0.path == target } && !focusSelection
        focusedColumn = opensFolder ? columns.last
            : columns.first { $0.selectedItems.contains { $0.path == target } } ?? columns.last { !$0.selectedItems.isEmpty } ?? columns.first
        if view.window?.firstResponder is NSTableView { view.window?.makeFirstResponder(focusedColumn?.table) }
        layoutColumns()
        scrollToEnd(animated: false)
        host?.contentLocationDidChange()
    }

    /// The deepest folder that is open as a column, i.e. "where you are".
    var currentDirectory: String { columns.last?.path ?? rootPath }

    var targetDirectory: String { (focusedColumn ?? columns.last)?.path ?? rootPath }
    var visibleItemCount: Int { columns.last?.items.count ?? 0 }

    /// The path the columns currently lead to: the selected item of the deepest column with a selection.
    var selectedPath: String? {
        for column in columns.reversed() { if let item = column.selectedItems.first { return item.path } }
        return nil
    }

    var selectedItems: [FileItem] { (focusedColumn ?? columns.last)?.selectedItems ?? [] }

    func focusContent() {
        let column = focusedColumn ?? columns.last
        // No automatic selection: it would open a column nobody asked for. ↓ selects the first row.
        view.window?.makeFirstResponder(column?.table)
    }

    func applyViewOptions() {
        for c in columns { c.applyOptions() }
    }

    /// Re-reads a folder now instead of waiting for its watcher (something was just created in it).
    func reload(_ directory: String) {
        for column in columns where column.path == directory { column.reload() }
    }

    func beginRename(_ path: String) {
        for column in columns where column.path == (path as NSString).deletingLastPathComponent {
            column.beginRename(path)
        }
    }

    @discardableResult
    private func addColumn(_ path: String) -> DirectoryColumn {
        let column = DirectoryColumn(path: path)
        column.owner = self
        column.table.menu = host?.makeContextMenu()
        column.load()
        columns.append(column)
        strip.addSubview(column.container)
        return column
    }

    func columnSelectionChanged(_ column: DirectoryColumn) {
        guard let index = columns.firstIndex(where: { $0 === column }) else { return }
        // Close everything to the right of this column.
        // A column or preview that takes an empty place slides in; one that replaces its predecessor just appears,
        // so walking through a list with the arrow keys stays calm.
        let hadNeighbor = columns.count > index + 1 || previewVisible
        for c in columns[(index + 1)...] { c.container.removeFromSuperview() }
        columns.removeSubrange((index + 1)...)
        let selection = column.selectedItems
        if selection.count == 1, let item = selection.first, item.isContainer {
            setPreview(nil)
            addColumn(item.path)
        } else if selection.count == 1, let item = selection.first {
            setPreview([item])
        } else if selection.count > 1 {
            setPreview(selection)
        } else {
            setPreview(nil)
        }
        layoutColumns()
        scrollToEnd(animated: !hadNeighbor)
        if !hadNeighbor {
            if previewVisible { slideIn(preview) } else if columns.count > index + 1 { slideIn(columns[index + 1].container) }
        }
        host?.contentSelectionDidChange()
        host?.contentLocationDidChange()
    }

    private func setPreview(_ items: [FileItem]?) {
        if let items {
            preview.show(items)
            if !previewVisible {
                strip.addSubview(preview)
                previewVisible = true
            }
        } else if previewVisible {
            preview.removeFromSuperview()
            previewVisible = false
        }
    }

    func columnDidFocus(_ column: DirectoryColumn) {
        focusedColumn = column
        markCurrent()
        host?.contentSelectionDidChange()
    }

    func moveFocus(from column: DirectoryColumn, by delta: Int) -> Bool {
        guard let index = columns.firstIndex(where: { $0 === column }) else { return false }
        let target = index + delta
        guard columns.indices.contains(target) else { return false }
        let next = columns[target]
        if delta < 0 {
            // Leaving a column clears its selection, so the view collapses back to the folder you came from.
            column.table.deselectAll(nil)
        } else if next.table.selectedRow < 0 {
            guard next.items.count > 0 else { return false }
            next.table.selectRowIndexes([0], byExtendingSelection: false)
        }
        view.window?.makeFirstResponder(next.table)
        if let row = next.table.selectedRowIndexes.first { next.table.scrollRowToVisible(row) }
        return true
    }

    func resizeColumn(_ column: DirectoryColumn, to width: CGFloat, all: Bool) {
        let w = min(800, max(140, width))
        if all {
            for c in columns { c.customWidth = nil }
            Preferences.shared.columnWidth = Double(w)
        } else {
            column.customWidth = w
        }
        layoutColumns()
    }

    // MARK: Layout

    private func layoutColumns() {
        let size = scrollView.contentSize
        guard size.width > 0 else { return }
        // As many columns of about the preferred width as fit, stretched to fill the window exactly.
        let slot = size.width / max(1, (size.width / CGFloat(Preferences.shared.columnWidth)).rounded(.down))
        var x: CGFloat = 0
        func place(_ pane: NSView, _ width: CGFloat) {
            pane.frame = NSRect(x: x.rounded(), y: 0, width: (x + width).rounded() - x.rounded(), height: size.height)
            x += width
        }
        for column in columns {
            column.width = column.customWidth ?? slot
            place(column.container, column.width)
        }
        // The preview fills what is left; without enough room it takes whole columns, too.
        if previewVisible {
            let rest = size.width - x
            place(preview, rest >= Self.previewWidth ? rest : min(size.width, max(1, (Self.previewWidth / slot).rounded()) * slot))
        }
        // Room to scroll until a column starts exactly at the left edge.
        let end = x.rounded()
        endOffset = end <= size.width ? 0 : columnStarts.first { $0 >= end - size.width - 1 } ?? end - size.width
        strip.frame = NSRect(x: 0, y: 0, width: max(end, endOffset + size.width), height: size.height)
        markCurrent()
    }

    /// Scroll position that shows the deepest column with whole columns before it.
    private var endOffset: CGFloat = 0
    private var columnStarts: [CGFloat] { columns.map(\.container.frame.minX) + (previewVisible ? [preview.frame.minX] : []) }

    /// The folder you are in has the bright title, the ones on the way there step back.
    private func markCurrent() {
        let current = focusedColumn ?? columns.last
        for column in columns { column.isCurrent = column === current }
    }

    /// Scrolling by hand comes to rest on a column, never halfway through one.
    @objc private func settleScroll() {
        let x = scrollView.contentView.bounds.minX
        guard let nearest = (columnStarts.filter { $0 < endOffset } + [endOffset]).min(by: { abs($0 - x) < abs($1 - x) }) else { return }
        scroll(to: nearest, animated: true)
    }

    /// Fades a pane in while it settles the last few points into place.
    private func slideIn(_ pane: NSView) {
        guard !Theme.reduceMotion, view.window != nil else { return }
        pane.wantsLayer = true
        guard let layer = pane.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = -14
        slide.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [fade, slide]
        group.duration = Theme.motion
        group.timingFunction = Theme.easeOut
        layer.add(group, forKey: "slideIn")
    }

    private func scrollToEnd(animated: Bool) { scroll(to: endOffset, animated: animated) }

    private func scroll(to x: CGFloat, animated: Bool) {
        let clip = scrollView.contentView
        guard abs(clip.bounds.origin.x - x) > 0.5 else { return }
        let target = NSPoint(x: x, y: 0)
        if animated && !Theme.reduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Theme.motion
                ctx.timingFunction = Theme.easeOut
                clip.animator().setBoundsOrigin(target)
            }
        } else {
            clip.setBoundsOrigin(target)
        }
        scrollView.reflectScrolledClipView(clip)
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

extension FileIndex {
    static func joinPath(_ dir: String, _ name: String) -> String { dir == "/" ? "/" + name : dir + "/" + name }
}

/// One folder column.
final class DirectoryColumn: NSObject, NSTableViewDataSource, NSTableViewDelegate, FileTableKeyHandler {
    let path: String
    /// What the tiling gave it, or what it was dragged to.
    var width: CGFloat = 0
    var customWidth: CGFloat?
    var isCurrent = false { didSet { header.isCurrent = isCurrent } }
    weak var owner: ColumnBrowserViewController?
    let table = FileTableView()
    let container = NSView()
    private let edge = Rule()
    private let header = ColumnHeader()
    private let scroll: NSScrollView
    private let handle = ColumnResizeHandle()
    private var all: [FileItem] = []
    private(set) var items: [FileItem] = []
    private var watcher: DirectoryWatcher?
    private var error: String?
    /// Rows move when the folder changes or is sorted differently. As long as the same items stay selected, the
    /// columns behind them stay open.
    private var quiet = false

    init(path: String) {
        self.path = path
        table.headerView = nil
        scroll = makeScrollView(for: table)
        super.init()
        let column = NSTableColumn(identifier: .init("name"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        styleFileTable(table)
        table.dataSource = self
        table.delegate = self
        table.keyHandler = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        header.title = SidebarViewController.title(for: path)
        header.onNew = { [weak self] folder in
            guard let self else { return }
            self.owner?.host?.newItem(folder: folder, in: self.path)
        }
        for v in [scroll, header, edge, handle] as [NSView] { container.addSubview(v) }
        handle.onDrag = { [weak self] dx, all in
            guard let self else { return }
            self.owner?.resizeColumn(self, to: self.width + dx, all: all)
        }
        handle.onDoubleClick = { [weak self] in self?.sizeToFit() }
        container.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(containerResized), name: NSView.frameDidChangeNotification, object: container)
        NotificationCenter.default.addObserver(self, selector: #selector(iconLoaded(_:)), name: IconProvider.didLoad, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sizesChanged(_:)), name: PackageSizes.didChange, object: nil)
        watcher = DirectoryWatcher(path: path) { [weak self] in self?.reload() }
    }

    /// Header, rows, and a hairline on the right where the next pane starts.
    @objc private func containerResized() {
        let b = container.bounds, inner = max(0, b.width - 1)
        header.frame = NSRect(x: 0, y: b.height - ColumnHeader.height, width: inner, height: ColumnHeader.height)
        scroll.frame = NSRect(x: 0, y: 0, width: inner, height: max(0, b.height - ColumnHeader.height))
        edge.frame = NSRect(x: inner, y: 0, width: 1, height: b.height)
        handle.frame = NSRect(x: b.width - 5, y: 0, width: 5, height: b.height)
    }

    @objc private func iconLoaded(_ note: Notification) {
        guard let p = note.object as? String, (p as NSString).deletingLastPathComponent == path,
              let row = items.firstIndex(where: { $0.path == p }) else { return }
        table.reloadData(forRowIndexes: [row], columnIndexes: [0])
    }

    /// Columns show no sizes, but their order and filter can depend on them.
    @objc private func sizesChanged(_ note: Notification) {
        let prefs = Preferences.shared
        guard prefs.sort.key == .size || prefs.filter.size != .any, note.userInfo?["idle"] as? Bool == true,
              all.contains(where: \.isPackage) else { return }
        applyOptions()
    }

    func load() {
        do {
            all = try DirectoryListing.load(path)
            error = nil
        } catch let e as DirectoryReader.ReadError {
            all = []
            error = e.isPermissionDenied ? "no permission" : "can’t read this folder"
        } catch {
            all = []
        }
        applyOptions(preserveSelection: false)
    }

    func reload() {
        let selected = Set(selectedItems.map(\.path))
        let focusedRow = table.selectedRow
        quiet = true
        defer { quiet = false; if Set(selectedItems.map(\.path)) != selected { owner?.columnSelectionChanged(self) } }
        do { all = try DirectoryListing.load(path) } catch { all = [] }
        applyOptions(preserveSelection: false)
        let rows = IndexSet(items.indices.filter { selected.contains(items[$0].path) })
        if !rows.isEmpty {
            table.selectRowIndexes(rows, byExtendingSelection: false)
        } else if focusedRow >= 0, !selected.isEmpty {
            // The selected item vanished (deleted, renamed elsewhere): select its neighbor.
            let row = min(focusedRow, items.count - 1)
            if row >= 0 { table.selectRowIndexes([row], byExtendingSelection: false) }
        }
    }

    func applyOptions(preserveSelection: Bool = true) {
        let prefs = Preferences.shared
        let selected = preserveSelection ? Set(selectedItems.map(\.path)) : []
        let wasQuiet = quiet
        quiet = true
        defer {
            quiet = wasQuiet
            if !quiet, preserveSelection, Set(selectedItems.map(\.path)) != selected { owner?.columnSelectionChanged(self) }
        }
        PackageSizes.shared.request(all, for: prefs.sort, prefs.filter)
        let now = Date().timeIntervalSince1970
        items = prefs.sort.sorted(all.filter { prefs.filter.matches($0, browsing: true, now: now) || forcedVisible.contains($0.path) })
        table.emptyMessage = error ?? (all.isEmpty ? "empty" : items.isEmpty ? "filtered out" : nil)
        // "12 of 40" only when filters hide something; hidden files you chose not to see don't count.
        let eligible = prefs.filter.showHidden ? all.count : all.reduce(0) { $0 + ($1.isHidden ? 0 : 1) }
        header.detail = items.count >= eligible ? "\(items.count.formatted())" : "\(items.count.formatted()) of \(eligible.formatted())"
        table.reloadData()
        if !selected.isEmpty {
            let rows = IndexSet(items.indices.filter { selected.contains(items[$0].path) })
            table.selectRowIndexes(rows, byExtendingSelection: false)
        }
    }

    var selectedItems: [FileItem] { table.selectedRowIndexes.compactMap { $0 < items.count ? items[$0] : nil } }

    /// Paths shown even when the filters would hide them (the route to an explicit navigation target).
    private var forcedVisible = Set<String>()

    func reveal(path: String) -> Bool {
        if !items.contains(where: { $0.path == path }), all.contains(where: { $0.path == path }) {
            forcedVisible.insert(path)
            applyOptions()
        }
        return select(path: path)
    }

    @discardableResult
    func select(path: String) -> Bool {
        guard let row = items.firstIndex(where: { $0.path == path }) else { return false }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
        return true
    }

    func beginRename(_ itemPath: String) {
        if !select(path: itemPath) { reload(); select(path: itemPath) }
        let row = table.selectedRow
        guard row >= 0, let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) as? FileCellView else { return }
        cell.beginRename()
    }

    private func sizeToFit() {
        let widest = items.prefix(2000).map { Theme.name($0).size().width }.max() ?? 160
        owner?.resizeColumn(self, to: widest + 78, all: false)
    }

    @objc private func doubleClicked() {
        let clicked = table.clickedRow
        guard clicked >= 0, clicked < items.count else { return }
        let item = items[clicked]
        if !item.isContainer { owner?.host?.openItems([item]) }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: FileCellView.identifier, owner: nil) as? FileCellView ?? FileCellView()
        let item = items[row]
        cell.configure(item, showChevron: item.isContainer)
        cell.onRenameCommit = { [weak self] item, name in
            guard let self, let newPath = self.owner?.host?.renameItem(item, to: name) else { return }
            self.reload()
            self.select(path: newPath)
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? { items[row].name }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { SieveRowView() }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !quiet { owner?.columnSelectionChanged(self) }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { items[row].url as NSURL }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        if op == .on, row < items.count, items[row].isContainer {
            return DropSupport.validate(info, directory: items[row].path)
        }
        tableView.setDropRow(-1, dropOperation: .on)
        return DropSupport.validate(info, directory: path)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let target = row >= 0 && row < items.count && items[row].isContainer && dropOperation == .on ? items[row].path : path
        return DropSupport.accept(info, directory: target, host: owner?.host)
    }

    // MARK: Keys

    func fileTableMoveLeft(_ table: NSTableView) -> Bool { owner?.moveFocus(from: self, by: -1) ?? false }

    func fileTableMoveRight(_ table: NSTableView) -> Bool {
        guard selectedItems.count == 1, selectedItems[0].isContainer else { return false }
        return owner?.moveFocus(from: self, by: 1) ?? false
    }

    func fileTableOpen(_ table: NSTableView) {
        let selection = selectedItems
        if selection.count == 1, selection[0].isContainer { _ = fileTableMoveRight(table) } else { owner?.host?.openItems(selection) }
    }

    func fileTableRename(_ table: NSTableView) {
        if let item = selectedItems.first, selectedItems.count == 1 { beginRename(item.path) }
    }

    func fileTableQuickLook(_ table: NSTableView) { owner?.host?.quickLook() }
    func fileTableTrash(_ table: NSTableView) { owner?.host?.trash(selectedItems) }
    func fileTableDidBecomeFirstResponder(_ table: NSTableView) { owner?.columnDidFocus(self) }
}

/// Invisible drag handle on the hairline between two columns. ⌥-drag resizes every column;
/// double-click fits the column to its longest name.
final class ColumnResizeHandle: NSView {
    var onDrag: ((CGFloat, Bool) -> Void)?
    var onDoubleClick: (() -> Void)?
    private var lastX: CGFloat = 0

    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?(); return }
        lastX = event.locationInWindow.x
    }

    override func mouseDragged(with event: NSEvent) {
        let x = event.locationInWindow.x
        onDrag?(x - lastX, event.modifierFlags.contains(.option))
        lastX = x
    }
}

/// Top of a column: the folder's name and how many items it shows (or "12 of 40" when filtered). Under the
/// pointer the count makes room for "+".
final class ColumnHeader: NSView {
    static let height: CGFloat = 36
    /// New folder (true) or new file (false) in this column's folder.
    var onNew: ((Bool) -> Void)?
    private let titleLabel = NSTextField(labelWithString: "")
    var isCurrent = false { didSet { titleLabel.textColor = isCurrent ? .labelColor : .secondaryLabelColor } }
    private lazy var add = TextButton("", "New folder or file here", icon: "plus") { [weak self] in self?.showNewMenu() }
    private let detailLabel = NSTextField(labelWithString: "")

    var title: String {
        get { titleLabel.stringValue }
        set { titleLabel.stringValue = newValue; titleLabel.toolTip = newValue }
    }
    var detail: String {
        get { detailLabel.stringValue }
        set { detailLabel.stringValue = newValue; setFrameSize(frame.size) }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.headerFont
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.font = Theme.smallFont
        detailLabel.textColor = .tertiaryLabelColor
        detailLabel.alignment = .right
        addSubview(titleLabel)
        addSubview(detailLabel)
        addSubview(add)
        add.isHidden = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { add.isHidden = false; detailLabel.isHidden = true }
    override func mouseExited(with event: NSEvent) { add.isHidden = true; detailLabel.isHidden = false }

    private func showNewMenu() {
        let menu = NSMenu()
        for (title, icon, tag) in [("New Folder", "folder", 1), ("New File", "file", 0)] {
            let item = NSMenuItem(title: title, action: #selector(newPicked(_:)), keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.image = Icons.image(icon)
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: add.frame.minX, y: add.frame.minY - 4), in: self)
    }

    @objc private func newPicked(_ sender: NSMenuItem) { onNew?(sender.tag == 1) }

    required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let dw = min(newSize.width * 0.4, ceil(detailLabel.intrinsicContentSize.width) + 2)
        let dh = Theme.lineHeight(Theme.smallFont), th = Theme.lineHeight(Theme.headerFont), edge = Theme.gutter
        add.frame = NSRect(x: newSize.width - edge - 21, y: (newSize.height - 24) / 2, width: 28, height: 24)
        detailLabel.frame = NSRect(x: newSize.width - edge - dw, y: (newSize.height - dh) / 2, width: dw, height: dh)
        titleLabel.frame = NSRect(x: edge, y: (newSize.height - th) / 2, width: max(0, detailLabel.frame.minX - edge - 8), height: th)
    }
}
