import AppKit
import SieveCore

/// Keys every file table understands. Return renames (as in Finder), ⌘↓ opens, Space previews.
protocol FileTableKeyHandler: AnyObject {
    func fileTableMoveLeft(_ table: NSTableView) -> Bool
    func fileTableMoveRight(_ table: NSTableView) -> Bool
    func fileTableOpen(_ table: NSTableView)
    func fileTableRename(_ table: NSTableView)
    func fileTableQuickLook(_ table: NSTableView)
    func fileTableTrash(_ table: NSTableView)
    func fileTableDidBecomeFirstResponder(_ table: NSTableView)
}

extension FileTableKeyHandler {
    func fileTableMoveLeft(_ table: NSTableView) -> Bool { false }
    func fileTableMoveRight(_ table: NSTableView) -> Bool { false }
    func fileTableDidBecomeFirstResponder(_ table: NSTableView) {}
}

final class FileTableView: NSTableView {
    weak var keyHandler: FileTableKeyHandler?
    /// Shown when the table has no rows ("Empty folder", "No matches").
    var emptyMessage: String? { didSet { needsDisplay = true } }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = flags.contains(.command)
        switch event.keyCode {
        case 123 where !cmd: if keyHandler?.fileTableMoveLeft(self) == true { return }
        case 124 where !cmd: if keyHandler?.fileTableMoveRight(self) == true { return }
        case 125 where cmd: keyHandler?.fileTableOpen(self); return
        case 36, 76:
            if cmd { keyHandler?.fileTableOpen(self) } else { keyHandler?.fileTableRename(self) }
            return
        case 49 where !cmd: keyHandler?.fileTableQuickLook(self); return
        case 51 where cmd, 117 where cmd: keyHandler?.fileTableTrash(self); return
        default: break
        }
        super.keyDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { keyHandler?.fileTableDidBecomeFirstResponder(self) }
        return ok
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        // Right-clicking an unselected row selects it first, like Finder.
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        if row >= 0, !selectedRowIndexes.contains(row) { selectRowIndexes([row], byExtendingSelection: false) }
        return super.menu(for: event)
    }

    override func drawBackground(inClipRect clipRect: NSRect) {
        super.drawBackground(inClipRect: clipRect)
        guard numberOfRows == 0, let emptyMessage else { return }
        drawEmptyMessage(emptyMessage)
    }
}

extension NSTableView {
    /// Centred in what is visible of the table.
    func drawEmptyMessage(_ message: String) {
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.nameFont, .foregroundColor: NSColor.tertiaryLabelColor]
        let size = message.size(withAttributes: attrs)
        let visible = visibleRect
        message.draw(at: NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2), withAttributes: attrs)
    }
}

/// Icon + name row used by every file list. The name shows the extension in secondary color and query matches
/// highlighted; the trailing accessory is a chevron (folders in column view) or short secondary text.
final class FileCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("FileCell")
    let icon = NSImageView()
    let name = NSTextField(labelWithString: "")
    let accessory = NSTextField(labelWithString: "")
    let chevron = NSImageView()
    private(set) var item: FileItem?
    var onRenameCommit: ((FileItem, String) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        icon.imageScaling = .scaleProportionallyDown
        name.lineBreakMode = .byTruncatingMiddle
        name.cell?.truncatesLastVisibleLine = true
        name.delegate = self
        accessory.font = Theme.smallFont
        accessory.textColor = .tertiaryLabelColor
        accessory.alignment = .right
        accessory.lineBreakMode = .byTruncatingTail
        name.font = Theme.nameFont
        chevron.image = Icons.image("chevron", points: 12)
        chevron.contentTintColor = .tertiaryLabelColor
        for v in [icon, name, accessory, chevron] as [NSView] { addSubview(v) }
        imageView = icon
        textField = name
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ item: FileItem, query: SearchQuery? = nil, accessoryText: String? = nil, showChevron: Bool = false) {
        self.item = item
        currentQuery = query
        icon.image = IconProvider.shared.icon(for: item, ink: backgroundStyle == .emphasized)
        name.attributedStringValue = Theme.name(item, query: query, dimmed: item.isHidden)
        icon.alphaValue = item.isHidden ? 0.55 : 1
        accessory.stringValue = accessoryText ?? ""
        accessory.isHidden = accessoryText == nil
        chevron.isHidden = !showChevron
        tintIcon(emphasized: backgroundStyle == .emphasized)
        toolTip = item.name
        layoutContents()
    }

    // Manual layout: rows are created by the hundred while scrolling, and Auto Layout per row costs more than
    // everything else in the row together. Re-layout whenever the column is resized.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutContents()
    }

    private func tintIcon(emphasized: Bool) {
        icon.contentTintColor = emphasized ? nil : item?.isContainer == true ? Theme.folder : .secondaryLabelColor
    }

    private func layoutContents() {
        let h = bounds.height, w = bounds.width
        icon.frame = NSRect(x: Theme.gutter - 1, y: (h - 18) / 2, width: 18, height: 18)
        var right = w - Theme.gutter
        if !chevron.isHidden {
            chevron.frame = NSRect(x: right - 10, y: (h - 12) / 2, width: 12, height: 12)
            right -= 16
        }
        if !accessory.isHidden {
            let aw = min(w * 0.42, ceil(accessory.attributedStringValue.size().width) + 4), ah = Theme.lineHeight(Theme.smallFont)
            accessory.frame = NSRect(x: right - aw, y: (h - ah) / 2, width: aw, height: ah)
            right -= aw + 8
        }
        let x = Theme.gutter + 24, line = Theme.lineHeight(Theme.nameFont)
        name.frame = NSRect(x: x, y: (h - line) / 2, width: max(10, right - x), height: line)
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let emphasized = backgroundStyle == .emphasized
            tintIcon(emphasized: emphasized)
            if let item { icon.image = IconProvider.shared.icon(for: item, ink: emphasized) }
            chevron.image = Icons.image("chevron", points: 12, ink: emphasized)
            accessory.textColor = emphasized ? Theme.onSelection.withAlphaComponent(0.75) : Theme.accentText
            if let item, !name.isEditable {
                // Highlights read badly on the accent fill; plain ink text on selection.
                name.attributedStringValue = Theme.name(item, query: currentQuery, dimmed: item.isHidden, onSelection: emphasized)
            }
        }
    }
    var currentQuery: SearchQuery?

    /// Inline rename, selecting only the stem so the extension survives a quick retype.
    func beginRename() {
        guard let item, let window else { return }
        name.isEditable = true
        name.isSelectable = true
        name.drawsBackground = true
        name.backgroundColor = Theme.card
        name.textColor = .labelColor
        name.stringValue = item.name
        window.makeFirstResponder(name)
        let stemLength = (item.displayParts.stem as NSString).length
        name.currentEditor()?.selectedRange = NSRange(location: 0, length: stemLength)
    }

    private func endRename() {
        name.isEditable = false
        name.isSelectable = false
        name.drawsBackground = false
        if let item { name.attributedStringValue = Theme.name(item, query: currentQuery) }
    }
}

extension FileCellView: NSTextFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            endRename()
            window?.makeFirstResponder(enclosingTableView)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard name.isEditable, let item else { return }
        let newName = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        endRename()
        window?.makeFirstResponder(enclosingTableView)
        if !newName.isEmpty, newName != item.name { onRenameCommit?(item, newName) }
    }

    private var enclosingTableView: NSTableView? {
        var v: NSView? = superview
        while let view = v, !(view is NSTableView) { v = view.superview }
        return v as? NSTableView
    }
}

/// Configures a table the way all Sieve file lists look: plain rows, selection drawn by
/// `SieveRowView` (the delegate returns one per row), no grid.
func styleFileTable(_ table: NSTableView, rowHeight: CGFloat = Theme.rowHeight) {
    table.style = .plain
    table.selectionHighlightStyle = .regular
    table.gridStyleMask = []
    table.rowHeight = rowHeight
    table.intercellSpacing = NSSize(width: 0, height: 0)
    table.backgroundColor = .clear
    table.allowsMultipleSelection = true
    table.allowsEmptySelection = true
    table.allowsTypeSelect = true
    table.usesAutomaticRowHeights = false
    table.focusRingType = .none
    table.setDraggingSourceOperationMask([.copy, .move, .link], forLocal: false)
    // .generic is what ⌘ asks for (always move), .link is how the sidebar pins a dropped folder.
    table.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: true)
    table.registerForDraggedTypes([.fileURL])
    table.draggingDestinationFeedbackStyle = .regular
    if let header = table.headerView { header.frame.size.height = 28 }
}

func makeScrollView(for table: NSTableView) -> NSScrollView {
    let scroll = TableScrollView(table: table)
    scroll.automaticallyAdjustsContentInsets = false
    // Above a header the inset would be a gap that rows show through while scrolling.
    scroll.contentInsets = NSEdgeInsets(top: table.headerView == nil ? 4 : 0, left: 0, bottom: 4, right: 0)
    return scroll
}

/// Column title in the app's type, lined up with the cells below it.
final class HeaderCell: NSTableHeaderCell {
    var leading: CGFloat = 8
    var trailing: CGFloat = 8

    convenience init(_ title: String, alignment: NSTextAlignment = .left, leading: CGFloat = 8) {
        self.init(textCell: title.lowercased())
        self.alignment = alignment
        self.leading = leading
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        Theme.card.setFill()
        cellFrame.fill()
        Theme.cardBorder.setFill()
        NSRect(x: cellFrame.minX, y: cellFrame.maxY - 1, width: cellFrame.width, height: 1).fill()
        drawInterior(withFrame: cellFrame, in: controlView)
    }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) { draw(withFrame: cellFrame, in: controlView) }

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        let sorted = sortSymbol != nil
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        let color: NSColor = sorted ? Theme.accentText : hoverSymbol != nil ? .labelColor : .secondaryLabelColor
        let attributes: [NSAttributedString.Key: Any] = [.font: Theme.mono(10.5, .medium), .foregroundColor: color, .paragraphStyle: style]
        let text = NSMutableAttributedString(string: stringValue, attributes: attributes)
        if let symbol = sortSymbol ?? hoverSymbol {
            // On the free side of the word, so the word stays where it is when the arrow appears.
            let before = alignment == .right
            let arrow = NSMutableAttributedString(string: before ? symbol + " " : " " + symbol, attributes: attributes)
            if !sorted { arrow.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: NSRange(location: 0, length: arrow.length)) }
            text.insert(arrow, at: before ? 0 : text.length)
        }
        let height = ceil(text.size().height)
        text.draw(in: NSRect(x: cellFrame.minX + leading, y: cellFrame.midY - height / 2, width: max(0, cellFrame.width - leading - trailing), height: height))
    }

    /// "↑" or "↓" on the column that sorts.
    var sortSymbol: String?
    /// The arrow a click would bring, while the pointer is on a column that doesn't sort yet.
    var hoverSymbol: String?
    override func drawSortIndicator(withFrame cellFrame: NSRect, in controlView: NSView, ascending: Bool, priority: Int) {}
}

/// A header whose columns answer the pointer: the name gets brighter and shows, in soft grey, the arrow it would sort by.
final class SortHeaderView: NSTableHeaderView {
    /// The arrow for a column's first click.
    var symbol: ((NSTableColumn) -> String?)?
    private var hovered: NSTableColumn?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); hover(at: event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); hover(at: event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); hover(at: nil) }

    func hover(at pointer: NSPoint?) {
        let index = pointer.map { convert($0, from: nil) }.map { visibleRect.contains($0) ? self.column(at: $0) : -1 } ?? -1
        let column = index >= 0 ? tableView?.tableColumns[index] : nil
        guard column !== hovered else { return }
        (hovered?.headerCell as? HeaderCell)?.hoverSymbol = nil
        hovered = column
        if let column { (column.headerCell as? HeaderCell)?.hoverSymbol = symbol?(column) }
        needsDisplay = true
    }
}

/// Single-line secondary text cell (dates, sizes, kinds, locations), vertically centered with side padding.
final class TextCell: NSTableCellView {
    let label = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier, font: NSFont, alignment: NSTextAlignment, truncation: NSLineBreakMode) {
        super.init(frame: .zero)
        self.identifier = identifier
        label.font = font
        label.textColor = .secondaryLabelColor
        label.alignment = alignment
        label.lineBreakMode = truncation
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { label.textColor = backgroundStyle == .emphasized ? Theme.onSelection.withAlphaComponent(0.8) : .secondaryLabelColor }
    }
}
