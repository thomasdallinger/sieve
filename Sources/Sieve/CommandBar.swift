import AppKit
import SieveCore

/// The prompt in the top bar. At rest it shows where you are, as clickable breadcrumbs you can also drop files on.
/// Clicked (or ⌘L), it takes a path with Tab completion, `cd`, `mkdir` and `touch`, or a description in plain
/// words ("the invoice pdf from last month") that the finder turns into places.
final class CommandBar: NSView, NSTextFieldDelegate {
    var onNavigate: ((String) -> Void)?
    var onCreate: ((_ path: String, _ folder: Bool) -> Void)?
    var onCancel: (() -> Void)?
    weak var host: BrowserHost?
    /// Folder that relative paths start from.
    var directory: () -> String = { NSHomeDirectory() }
    var finder: PathFinder?

    private let prompt = NSTextField(labelWithString: "❯")
    private let crumbs = NSStackView()
    private let field = NSTextField()
    private var path = NSHomeDirectory()
    private lazy var suggestions = SuggestionPanel { [weak self] match in self?.go(to: match.entry.path) }
    private(set) var state = PathFinder.State()
    /// Return was pressed before there was an answer.
    private var goWhenReady = false
    private var editing = false

    override var intrinsicContentSize: NSSize { NSSize(width: 460, height: 28) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        toolTip = "Type a path, a command or what you are looking for (⌘L)"
        prompt.font = Theme.mono(13, .bold)
        prompt.textColor = Theme.accent
        crumbs.orientation = .horizontal
        crumbs.spacing = 0
        crumbs.setHuggingPriority(.defaultLow, for: .horizontal)
        crumbs.setClippingResistancePriority(.defaultLow, for: .horizontal)
        field.font = Theme.nameFont
        field.placeholderString = "path, mkdir, touch, or describe it: invoice pdf from last month"
        field.isHidden = true
        field.delegate = self
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        for v in [prompt, crumbs, field] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            prompt.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            prompt.centerYAnchor.constraint(equalTo: centerYAnchor),
            crumbs.leadingAnchor.constraint(equalTo: prompt.trailingAnchor, constant: 6),
            crumbs.centerYAnchor.constraint(equalTo: centerYAnchor),
            crumbs.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            field.leadingAnchor.constraint(equalTo: prompt.trailingAnchor, constant: 6),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 28),
        ])
        setContentHuggingPriority(.init(1), for: .horizontal)
        setContentCompressionResistancePriority(.init(1), for: .horizontal)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (editing || hovering ? Theme.hover : .clear).cgColor
        }
    }

    private var hovering = false { didSet { updateColors() } }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    // MARK: Breadcrumbs

    func show(path: String) {
        guard path != self.path || crumbs.arrangedSubviews.isEmpty else { return }
        self.path = path
        // Paths inside home start at ~; everything else at the disk.
        parts = []
        var p = path
        while true {
            parts.insert(p, at: 0)
            if p == "/" || p == NSHomeDirectory() { break }
            p = (p as NSString).deletingLastPathComponent
        }
        shownCount = nil
        fitCrumbs()
    }

    private var parts: [String] = []
    private var shownCount: Int?

    override func layout() {
        super.layout()
        fitCrumbs()
    }

    /// Shows as many folders as there is room for, counted from the end; the others collapse into "…".
    private func fitCrumbs() {
        guard !parts.isEmpty else { return }
        let letter = ("m" as NSString).size(withAttributes: [.font: Theme.nameFont]).width
        let room = Int((max(120, bounds.width) - 40) / letter)
        var count = 0, letters = 0
        for part in parts.reversed() {
            let needed = SidebarViewController.title(for: part).count + 1
            if count > 0, letters + needed + (count + 1 < parts.count ? 2 : 0) > room { break }
            letters += needed
            count += 1
        }
        // A lone "/" in front of everything takes no room worth hiding it for.
        if count == parts.count - 1, parts[0] == "/" { count = parts.count }
        guard count != shownCount else { return }
        shownCount = count
        crumbs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let hidden = parts.count - count, visible = parts.suffix(count)
        func label(_ text: String) {
            let label = NSTextField(labelWithString: text)
            label.font = Theme.nameFont
            label.textColor = .tertiaryLabelColor
            crumbs.addArrangedSubview(label)
        }
        if hidden > 0 { label("…/") }
        for (i, part) in visible.enumerated() {
            // "/" is its own separator.
            if i > 0, !(i == 1 && hidden == 0 && parts[0] == "/") { label("/") }
            let last = i == visible.count - 1
            let crumb = Crumb(path: part, isLast: last, host: { [weak self] in self?.host })
            crumb.target = self
            crumb.action = #selector(crumbClicked(_:))
            crumb.setContentCompressionResistancePriority(last ? .defaultLow : .defaultHigh, for: .horizontal)
            crumbs.addArrangedSubview(crumb)
        }
    }

    @objc private func crumbClicked(_ sender: Crumb) { onNavigate?(sender.path) }

    override func mouseDown(with event: NSEvent) { if !editing { beginEditing() } }

    // MARK: Typing

    /// Starts with the current path selected: typing replaces it, → keeps it for editing.
    func beginEditing(initial: String? = nil) {
        // Focusing the field again would end the edit that is already going on.
        if editing, let editor = field.currentEditor() {
            if let initial { field.stringValue = initial; textChanged() } else { editor.selectAll(nil) }
            return
        }
        editing = true
        crumbs.isHidden = true
        field.isHidden = false
        field.stringValue = initial ?? (Format.displayPath(path) + (path == "/" ? "" : "/"))
        window?.makeFirstResponder(field)
        let length = (field.stringValue as NSString).length
        field.currentEditor()?.selectedRange = initial == nil ? NSRange(location: 0, length: length) : NSRange(location: length, length: 0)
        updateColors()
        if initial != nil { textChanged() }
    }

    private func endEditing() {
        guard editing else { return }
        editing = false
        goWhenReady = false
        finder?.cancel()
        state = PathFinder.State()
        suggestions.close()
        field.isHidden = true
        crumbs.isHidden = false
        updateColors()
    }

    private var input: CommandInput { CommandInput.parse(field.stringValue, directory: directory()) }

    func controlTextDidChange(_ obj: Notification) { textChanged() }

    private func textChanged() {
        goWhenReady = false
        guard case .describe(let text) = input, text.count >= 2 else {
            finder?.cancel()
            state = PathFinder.State()
            suggestions.close()
            return
        }
        state.thinking = true
        finder?.find(text) { [weak self] state in
            guard let self, self.editing else { return }
            self.state = state
            if self.goWhenReady, let best = state.matches.first { self.go(to: best.entry.path); return }
            if self.goWhenReady, !state.thinking { self.goWhenReady = false; NSSound.beep() }
            self.suggestions.show(state, below: self)
        }
    }

    private func go(to path: String) {
        endEditing()
        onNavigate?(path)
    }

    func submit() {
        switch input {
        case .empty: cancel()
        case .path(let target):
            guard FileManager.default.fileExists(atPath: target) else { NSSound.beep(); return }
            go(to: target)
        case .makeFolder(let target): endEditing(); onCreate?(target, true)
        case .makeFile(let target): endEditing(); onCreate?(target, false)
        case .describe:
            if let match = suggestions.selectedMatch ?? state.matches.first { go(to: match.entry.path) }
            else if state.thinking { goWhenReady = true }
            else { NSSound.beep() }
        }
    }

    private func cancel() {
        endEditing()
        onCancel?()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): submit()
        case #selector(NSResponder.cancelOperation(_:)): cancel()
        case #selector(NSResponder.moveDown(_:)): suggestions.move(by: 1)
        case #selector(NSResponder.moveUp(_:)): suggestions.move(by: -1)
        case #selector(NSResponder.insertTab(_:)):
            if case .describe = input, let match = suggestions.selectedMatch {
                // Take the suggested path into the prompt to go on from there.
                setText(Format.displayPath(match.entry.path) + (match.entry.isDirectory && !match.entry.isPackage ? "/" : ""), textView)
            } else { complete(textView) }
        default: return false
        }
        return true
    }

    func controlTextDidEndEditing(_ obj: Notification) { endEditing() }

    private func setText(_ text: String, _ textView: NSTextView) {
        field.stringValue = text
        textView.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        textChanged()
    }

    /// Completes the last path component to the longest prefix shared by the matching entries.
    private func complete(_ textView: NSTextView) {
        var typed = field.stringValue
        var command = ""
        if let space = typed.firstIndex(of: " "), ["cd", "ls", "open", "mkdir", "touch"].contains(String(typed[..<space])) {
            command = String(typed[...space])
            typed = String(typed[typed.index(after: space)...])
        }
        let isRelative = !(typed.hasPrefix("/") || typed.hasPrefix("~"))
        let cut = typed.lastIndex(of: "/").map { typed.index(after: $0) } ?? typed.startIndex
        let head = String(typed[..<cut]), prefix = String(typed[cut...])
        let folder = head.isEmpty && isRelative ? directory() : CommandInput.resolve(head, in: directory())
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { NSSound.beep(); return }
        let matches = names.filter { !$0.hasPrefix(".") || prefix.hasPrefix(".") }
            .filter { $0.lowercased().hasPrefix(prefix.lowercased()) }.sorted()
        guard let first = matches.first else { NSSound.beep(); return }
        var common = first
        for m in matches.dropFirst() {
            while !m.lowercased().hasPrefix(common.lowercased()) { common.removeLast() }
        }
        var isDir: ObjCBool = false
        if matches.count == 1, FileManager.default.fileExists(atPath: (folder as NSString).appendingPathComponent(common), isDirectory: &isDir), isDir.boolValue { common += "/" }
        setText(command + head + common, textView)
        if matches.count > 1 { NSSound.beep() }
    }

    #if DEBUG || SCENARIO
    var suggestionWindow: NSWindow? { suggestions.panel }
    #endif
}

/// One breadcrumb: click to go there, drop files to move them there.
private final class Crumb: NSButton {
    let path: String
    private let host: () -> BrowserHost?
    private var isTarget = false { didSet { needsDisplay = true } }
    private let isLast: Bool

    init(path: String, isLast: Bool, host: @escaping () -> BrowserHost?) {
        self.path = path
        self.host = host
        self.isLast = isLast
        super.init(frame: .zero)
        isBordered = false
        title = path == "/" ? "/" : SidebarViewController.title(for: path)
        lineBreakMode = .byTruncatingMiddle
        toolTip = path
        color(isLast ? .labelColor : .secondaryLabelColor)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    private func color(_ color: NSColor) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: Theme.mono(12, isLast ? .semibold : .regular), .foregroundColor: color, .paragraphStyle: style])
    }

    /// Buttons pad their title; breadcrumbs should read as one line of text.
    override var intrinsicContentSize: NSSize { NSSize(width: ceil(attributedTitle.size().width) + 1, height: 20) }

    override func mouseEntered(with event: NSEvent) { color(Theme.accent) }
    override func mouseExited(with event: NSEvent) { color(isLast ? .labelColor : .secondaryLabelColor) }

    override func draw(_ dirtyRect: NSRect) {
        if isTarget { drawDropTarget(in: bounds) }
        super.draw(dirtyRect)
    }

    private var isFolder: Bool { FileItem.at(path: path)?.isContainer ?? false }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = isFolder ? DropSupport.validate(sender, directory: path) : []
        isTarget = !operation.isEmpty
        return operation
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { isTarget = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isTarget = false
        return DropSupport.accept(sender, directory: path, host: host())
    }
}

/// The answers under the prompt: "best match", then "could also be".
final class SuggestionPanel {
    private(set) var panel: NSPanel?
    private let list: SuggestionList

    init(onPick: @escaping (Description.Match) -> Void) {
        list = SuggestionList()
        list.onPick = onPick
    }

    var selectedMatch: Description.Match? { panel == nil ? nil : list.selectedMatch }
    func move(by delta: Int) { list.move(by: delta) }

    func show(_ state: PathFinder.State, below anchor: NSView) {
        guard let parent = anchor.window else { return }
        list.update(state)
        let isNew = panel == nil
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let bar = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let size = NSSize(width: max(440, bar.width), height: list.preferredHeight)
        panel.setFrame(NSRect(x: bar.minX, y: bar.minY - 6 - size.height, width: size.width, height: size.height), display: true)
        panel.appearance = parent.effectiveAppearance
        guard isNew else { return }
        parent.addChildWindow(panel, ordered: .above)
        if !Theme.reduceMotion {
            panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
    }

    func close() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        self.panel = nil
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Suggestions"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        let card = CardView()
        list.frame = card.contentView.bounds
        list.autoresizingMask = [.width, .height]
        card.contentView.addSubview(list)
        panel.contentView = card
        return panel
    }
}

private final class SuggestionList: NSView {
    var onPick: ((Description.Match) -> Void)?
    private var state = PathFinder.State()
    private var selected = 0
    private static let rowHeight: CGFloat = 42, labelHeight: CGFloat = 26, footerHeight: CGFloat = 28

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    var selectedMatch: Description.Match? { state.matches.indices.contains(selected) ? state.matches[selected] : nil }

    var preferredHeight: CGFloat {
        let n = CGFloat(state.matches.count)
        let labels: CGFloat = n == 0 ? 0 : n == 1 ? 1 : 2
        return 6 + (n == 0 ? 44 : labels * Self.labelHeight + n * Self.rowHeight) + 6 + Self.footerHeight
    }

    /// Keeps the selection on the same file when refined results come in.
    func update(_ new: PathFinder.State) {
        let path = selected > 0 ? selectedMatch?.entry.path : nil
        state = new
        selected = path.flatMap { p in new.matches.firstIndex { $0.entry.path == p } } ?? 0
        needsDisplay = true
    }

    func move(by delta: Int) {
        guard !state.matches.isEmpty else { return }
        selected = (selected + delta + state.matches.count) % state.matches.count
        needsDisplay = true
    }

    private func rowRect(_ i: Int) -> NSRect {
        let y = 6 + Self.labelHeight * (i == 0 ? 1 : 2) + CGFloat(i) * Self.rowHeight
        return NSRect(x: 0, y: y, width: bounds.width, height: Self.rowHeight)
    }

    private func row(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return state.matches.indices.first { rowRect($0).contains(point) }
    }

    override func mouseMoved(with event: NSEvent) {
        if let row = row(at: event), row != selected { selected = row; needsDisplay = true }
    }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if let row = row(at: event) { onPick?(state.matches[row]) } }

    override func draw(_ dirtyRect: NSRect) {
        func text(_ string: NSAttributedString, x: CGFloat, midY: CGFloat, width: CGFloat) {
            let height = ceil(string.size().height)
            string.draw(with: NSRect(x: x, y: midY - height / 2, width: width, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        func plain(_ s: String, _ font: NSFont, _ color: NSColor, _ mode: NSLineBreakMode = .byTruncatingMiddle) -> NSAttributedString {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = mode
            return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        }
        let edge = Theme.gutter
        if state.matches.isEmpty {
            text(plain(state.thinking ? "looking…" : "nothing fits that description", Theme.nameFont, .secondaryLabelColor), x: edge, midY: 28, width: bounds.width - edge * 2)
        } else {
            text(plain("best match", Theme.mono(10.5, .medium), Theme.accentText), x: edge, midY: 6 + Self.labelHeight / 2, width: 200)
            if state.matches.count > 1 {
                text(plain("could also be", Theme.mono(10.5, .medium), .tertiaryLabelColor), x: edge,
                     midY: 6 + Self.labelHeight * 1.5 + Self.rowHeight, width: 200)
            }
        }
        for (i, match) in state.matches.enumerated() {
            let rect = rowRect(i), on = i == selected
            if on {
                Theme.selection.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: 6, dy: 1), xRadius: Theme.rowRadius, yRadius: Theme.rowRadius).fill()
            }
            let entry = match.entry, isFolder = entry.isDirectory && !entry.isPackage
            let item = FileItem(path: entry.path, name: entry.name, type: entry.isDirectory ? .directory : .file, isContainer: isFolder,
                                isPackage: entry.isPackage, isHidden: false, size: entry.size, created: 0, modified: entry.modified, added: 0)
            let glyph = IconProvider.glyph(IconProvider.symbol(for: item), points: 13)
                .withSymbolConfiguration(.init(paletteColors: [on ? Theme.onSelection : isFolder ? Theme.folder : .secondaryLabelColor]))
            if let glyph {
                let s = glyph.size
                glyph.draw(in: NSRect(x: edge + 10 - s.width / 2, y: rect.midY - s.height / 2, width: s.width, height: s.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            let faint = on ? Theme.onSelection.withAlphaComponent(0.72) : NSColor.secondaryLabelColor
            let detail = plain([match.via.map { "≈ \($0)" }, Format.date(entry.modified)].compactMap { $0 }.joined(separator: "  "), Theme.smallFont, faint, .byTruncatingTail)
            let detailWidth = min(bounds.width * 0.4, ceil(detail.size().width) + 2), x = edge + 30
            text(detail, x: bounds.width - edge - detailWidth, midY: rect.midY, width: detailWidth)
            let width = bounds.width - x - edge - detailWidth - 12
            text(Theme.name(item, query: match.via.map(SearchQuery.init), onSelection: on), x: x, midY: rect.midY - 8, width: width)
            text(plain(Format.displayPath((entry.path as NSString).deletingLastPathComponent), Theme.smallFont, faint, .byTruncatingHead), x: x, midY: rect.midY + 9, width: width)
        }
        let footer = NSRect(x: 0, y: bounds.height - Self.footerHeight, width: bounds.width, height: Self.footerHeight)
        Theme.cardBorder.setFill()
        NSRect(x: 0, y: footer.minY, width: bounds.width, height: 1).fill()
        let model = Preferences.shared.modelName.split(separator: ":").first.map(String.init) ?? "the local model"
        let status = state.note ?? (state.thinking ? "\(model) is thinking of other words…" : "")
        text(plain(status, Theme.mono(10.5), .tertiaryLabelColor, .byTruncatingTail), x: edge, midY: footer.midY, width: bounds.width - 220)
        let keys = plain("↑↓ choose  ↵ go  ⇥ edit", Theme.mono(10.5), .tertiaryLabelColor)
        text(keys, x: bounds.width - edge - ceil(keys.size().width), midY: footer.midY, width: ceil(keys.size().width) + 2)
    }
}

/// Bottom strip: what the current folder or search shows, and the free space. The index only speaks up while it is
/// being built; how many names it holds is in Settings.
final class StatusBar: NSView {
    let status = NSTextField(labelWithString: "")
    private let right = NSTextField(labelWithString: "")
    private var free = "", indexing: String?

    override init(frame: NSRect) {
        super.init(frame: frame)
        for label in [status, right] {
            label.font = Theme.mono(10.5)
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        status.textColor = .secondaryLabelColor
        right.textColor = .tertiaryLabelColor
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            status.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.gutter),
            status.centerYAnchor.constraint(equalTo: centerYAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -16),
            right.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.gutter),
            right.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        Theme.cardBorder.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    func show(status text: String, free: String) {
        status.stringValue = text
        self.free = free
        update()
    }

    func showIndex(names: Int, building: Bool) {
        indexing = building ? "indexing · \(names.formatted()) names" : nil
        update()
    }

    private func update() {
        right.stringValue = indexing ?? free
        right.textColor = indexing == nil ? .tertiaryLabelColor : Theme.accentText
    }
}
