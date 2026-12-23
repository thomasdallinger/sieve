import AppKit
import SieveCore

/// The one line on top, all of it type: back and forward, the prompt, how the content is ordered, new, find.
/// Everything else about the view waits in the panel behind the order.
final class TopBar: NSView {
    let back = TextButton("←", "Back (⌘[)")
    let forward = TextButton("→", "Forward (⌘])")
    let filter = TextButton("", "Clear all filters (⌥⌘0)")
    let view = TextButton("", "Sort, filter and layout (⌘J)")
    let new = TextButton("new", "New folder (⇧⌘N) or file (⌥⌘N)")
    let find = FindField()
    let prompt: CommandBar
    private var width: NSLayoutConstraint!

    init(prompt: CommandBar) {
        self.prompt = prompt
        super.init(frame: .zero)
        filter.tone = Theme.accentText
        let arrows = NSStackView(views: [back, forward]), tools = NSStackView(views: [filter, view, new])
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
    func fit(_ available: CGFloat) { if width.constant != available { width.constant = max(380, available) } }

    /// "newest first ▾", and the active filters as one word group that clears them.
    func show(sort: SortRule, filter options: FilterOptions) {
        view.title = sort.key.directionLabel(ascending: sort.ascending).lowercased() + " ▾"
        var parts = FileCategory.allCases.filter(options.categories.contains).map { $0.title.lowercased() }
        if parts.count > 2 { parts = ["\(parts.count) kinds"] }
        if options.date != .any { parts.append(options.date.title.lowercased()) }
        if options.size != .any { parts.append(options.size.title) }
        filter.title = parts.joined(separator: ", ") + " ×"
        filter.isHidden = parts.isEmpty
    }
}

/// A word (or a sign) you can click. Amber under the pointer.
final class TextButton: NSButton {
    var tone: NSColor = .secondaryLabelColor { didSet { updateLook() } }
    var onPress: (() -> Void)?
    private var hovering = false { didSet { updateLook() } }

    init(_ title: String, _ help: String, onPress: (() -> Void)? = nil) {
        super.init(frame: .zero)
        self.onPress = onPress
        isBordered = false
        font = Theme.nameFont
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
    override var title: String { didSet { updateLook() } }
    override var font: NSFont? { didSet { updateLook() } }
    override var isEnabled: Bool { didSet { updateLook() } }
    override var isHidden: Bool { didSet { if isHidden { hovering = false } } }
    override var intrinsicContentSize: NSSize { NSSize(width: ceil(attributedTitle.size().width) + 14, height: 24) }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    private func updateLook() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font ?? Theme.nameFont, .paragraphStyle: style,
            .foregroundColor: !isEnabled ? .quaternaryLabelColor : hovering ? Theme.accent : tone])
        invalidateIntrinsicContentSize()
    }
}

/// "/ find in Documents": a line to type on, without a box. As wide as its words until it is used, then the sign
/// turns amber and there is room to type.
final class FindField: NSView {
    let field = Field()
    private let sign = NSTextField(labelWithString: "/")
    private lazy var clear = TextButton("×", "Clear (esc)") { [weak self] in self?.onClear?() }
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
        sign.font = Theme.mono(13, .bold)
        sign.textColor = .tertiaryLabelColor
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
            sign.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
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
        sign.textColor = inUse ? Theme.accent : .tertiaryLabelColor
        fit()
    }

    private var inUse = false
    private func fit() {
        let words = ceil(field.placeholderAttributedString?.size().width ?? 80) + 30
        width.constant = inUse ? 220 : min(180, words)
    }
}
