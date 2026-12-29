import AppKit
import SieveCore

/// The one line on top: back and forward, the prompt, how the content is ordered, columns or list, new, find.
/// Everything else about the view waits in the panel behind the order.
final class TopBar: NSView {
    let back = TextButton("", "Back (⌘[)", icon: "back")
    let forward = TextButton("", "Forward (⌘])", icon: "forward")
    let filter = TextButton("", "Clear all filters (⌥⌘0)", icon: "close", trailing: true)
    let view = TextButton("", "Sort, filter and layout (⌘J)", icon: "sift")
    let columns = TextButton("", "Show as columns (⌘1)", icon: "columns")
    let list = TextButton("", "Show as list (⌘2)", icon: "list")
    let new = TextButton("", "New folder (⇧⌘N) or file (⌥⌘N)", icon: "plus")
    let find = FindField()
    let prompt: CommandBar
    private var width: NSLayoutConstraint!

    init(prompt: CommandBar) {
        self.prompt = prompt
        super.init(frame: .zero)
        filter.tone = Theme.accentText
        let arrows = NSStackView(views: [back, forward]), tools = NSStackView(views: [filter, view, columns, list, new])
        arrows.spacing = 0
        tools.spacing = 0
        tools.detachesHiddenViews = true
        for v in [arrows, prompt, tools, find] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        for v in [arrows, tools] {
            v.setHuggingPriority(.required, for: .horizontal)
            v.setClippingResistancePriority(.required, for: .horizontal)
        }
        width = widthAnchor.constraint(equalToConstant: 640)
        width.priority = .defaultLow
        NSLayoutConstraint.activate([
            width, widthAnchor.constraint(greaterThanOrEqualToConstant: 380), heightAnchor.constraint(equalToConstant: 30),
            arrows.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -4),
            prompt.leadingAnchor.constraint(equalTo: arrows.trailingAnchor, constant: 4),
            tools.leadingAnchor.constraint(equalTo: prompt.trailingAnchor, constant: 8),
            find.leadingAnchor.constraint(equalTo: tools.trailingAnchor, constant: 8),
            find.trailingAnchor.constraint(equalTo: trailingAnchor),
        ] + [arrows, prompt, tools, find].map { $0.centerYAnchor.constraint(equalTo: centerYAnchor) })
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The toolbar gives its items no more room than they ask for, so the window says how much there is. It is a
    /// wish: a bar that insists on a width that doesn't fit disappears into the overflow menu.
    func fit(_ available: CGFloat) {
        if width.constant != available { width.constant = max(380, available) }
        tight = available < 640
    }

    /// In a narrow window the path needs the room more than the name of the order, which stays in the tooltip.
    private var tight = false { didSet { if tight != oldValue { showOrder() } } }
    private var order = ""
    private func showOrder() {
        view.title = tight ? "" : order
        view.toolTip = tight ? "\(order): sort, filter and layout (⌘J)" : "Sort, filter and layout (⌘J)"
    }

    /// Amber marks the layout on screen. Search results have only one, so there is nothing to switch.
    func show(layout: ViewMode, canSwitch: Bool) {
        for (button, mode) in [(columns, ViewMode.columns), (list, .list)] {
            button.tone = mode == layout ? Theme.accentText : .secondaryLabelColor
            button.isEnabled = canSwitch
            button.setAccessibilitySelected(mode == layout)
        }
    }

    /// "newest first", and the active filters as one word group that clears them.
    func show(sort: SortRule, filter options: FilterOptions) {
        order = sort.key.directionLabel(ascending: sort.ascending).lowercased()
        showOrder()
        var parts = FileCategory.allCases.filter(options.categories.contains).map { $0.title.lowercased() }
        if parts.count > 2 { parts = ["\(parts.count) kinds"] }
        if options.date != .any { parts.append(options.date.title.lowercased()) }
        if options.size != .any { parts.append(options.size.title) }
        filter.title = parts.joined(separator: ", ")
        filter.isHidden = parts.isEmpty
    }
}

/// A word, an icon or both that you can click. Amber under the pointer.
final class TextButton: NSButton {
    var tone: NSColor = .secondaryLabelColor { didSet { updateLook() } }
    var onPress: (() -> Void)?
    private var hovering = false { didSet { updateLook() } }
    private var imageEdge = NSControl.ImagePosition.imageLeading

    init(_ title: String, _ help: String, icon: String? = nil, trailing: Bool = false, onPress: (() -> Void)? = nil) {
        super.init(frame: .zero)
        self.onPress = onPress
        isBordered = false
        font = Theme.nameFont
        if let icon { image = Icons.image(icon, points: trailing ? 12 : 16) }
        imageHugsTitle = true
        imageEdge = trailing ? .imageTrailing : .imageLeading
        self.title = title
        toolTip = help
        setAccessibilityLabel(help)
        target = self
        action = #selector(pressed)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        updateLook()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func pressed() { onPress?() }
    /// Kept apart from what is drawn, which has a space next to the icon. Reading the title back from the button
    /// would add one more space on every redraw.
    private var word = ""
    override var title: String { get { word } set { word = newValue; updateLook() } }
    override var font: NSFont? { didSet { updateLook() } }
    override var isEnabled: Bool { didSet { updateLook() } }
    override var isHidden: Bool { didSet { if isHidden { hovering = false } } }
    override var intrinsicContentSize: NSSize {
        let text = title.isEmpty ? 0 : ceil(attributedTitle.size().width)
        return NSSize(width: text + (image?.size.width ?? 0) + (image != nil && text > 0 ? 2 : 0) + (text > 0 ? 14 : 12), height: 24)
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    private func updateLook() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let color: NSColor = !isEnabled ? .quaternaryLabelColor : hovering ? Theme.accent : tone
        imagePosition = image == nil ? .noImage : title.isEmpty ? .imageOnly : imageEdge
        contentTintColor = color
        let text = NSMutableAttributedString(string: title, attributes: [
            .font: font ?? Theme.nameFont, .paragraphStyle: style, .foregroundColor: color])
        // AppKit sets the icon right against the word; a small space keeps them apart.
        if image != nil, !title.isEmpty {
            text.insert(NSAttributedString(string: " ", attributes: [.font: Theme.mono(7), .paragraphStyle: style]), at: imageEdge == .imageTrailing ? text.length : 0)
        }
        attributedTitle = text
        invalidateIntrinsicContentSize()
    }
}

/// "find in Documents": a line to type on, without a box. As wide as its words until it is used, then the lens
/// turns amber and there is room to type.
final class FindField: NSView {
    let field = Field()
    private let sign = NSImageView(image: Icons.image("find"))
    private lazy var clear = TextButton("", "Clear (esc)", icon: "close") { [weak self] in self?.onClear?() }
    var onClear: (() -> Void)?
    private var width: NSLayoutConstraint!

    final class Field: NSTextField {
        var onFocus: (() -> Void)?
        override func becomeFirstResponder() -> Bool {
            let ok = super.becomeFirstResponder()
            if ok { onFocus?() }
            return ok
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        field.font = Theme.nameFont
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.toolTip = "Find by name (⌘F)"
        field.setAccessibilityLabel("Find by name")
        field.onFocus = { [weak self] in self?.update(focused: true) }
        for v in [sign, field, clear] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        width = widthAnchor.constraint(equalToConstant: 120)
        NSLayoutConstraint.activate([
            width, heightAnchor.constraint(equalToConstant: 28),
            sign.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            field.leadingAnchor.constraint(equalTo: sign.trailingAnchor, constant: 5),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            clear.trailingAnchor.constraint(equalTo: trailingAnchor),
        ] + [sign, field, clear].map { $0.centerYAnchor.constraint(equalTo: centerYAnchor) })
        update(focused: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }

    var placeholder: String = "" {
        didSet {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
                .font: Theme.nameFont, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style])
            fit()
        }
    }

    func update(focused: Bool) {
        clear.isHidden = field.stringValue.isEmpty
        inUse = focused || !field.stringValue.isEmpty
        sign.contentTintColor = inUse ? Theme.accent : .secondaryLabelColor
        fit()
    }

    private var inUse = false
    private func fit() {
        let words = ceil(field.placeholderAttributedString?.size().width ?? 80) + 40
        width.constant = inUse ? 220 : min(190, words)
    }
}
