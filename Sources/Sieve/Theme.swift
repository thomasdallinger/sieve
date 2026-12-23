import AppKit
import SieveCore
import SwiftUI

/// Sieve's visual language: a terminal with the manners of a modern app. Everything is set in the system
/// monospace, panes are thin-ruled cards on an ink canvas, and one amber (the colour of old phosphor screens)
/// marks where you are, what matched and what is active. See DESIGN.md.
enum Theme {
    static let rowHeight: CGFloat = 26
    static let searchRowHeight: CGFloat = 28
    static let nameFont = mono(12)
    static let smallFont = mono(11)
    static let headerFont = mono(12, .semibold)
    static let motion: TimeInterval = 0.18
    static let cardRadius: CGFloat = 8
    static let cardGap: CGFloat = 8
    static let rowRadius: CGFloat = 5
    /// Distance from a pane's edge to its content, shared by headers, rows, bars and the status line.
    static let gutter: CGFloat = 14

    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .monospacedSystemFont(ofSize: size, weight: weight) }

    /// Exact height of a one-line label, so manually laid out text sits on the row's centre.
    static func lineHeight(_ font: NSFont) -> CGFloat {
        if let hit = lineHeights[font] { return hit }
        let label = NSTextField(labelWithString: "Ág")
        label.font = font
        let height = ceil(label.intrinsicContentSize.height)
        lineHeights[font] = height
        return height
    }
    private static var lineHeights: [NSFont: CGFloat] = [:]

    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let easeOut = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)

    private static func dynamic(_ name: String, light: UInt32, dark: UInt32, alpha: CGFloat = 1, darkAlpha: CGFloat? = nil) -> NSColor {
        NSColor(name: name) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return rgb(isDark ? dark : light, isDark ? darkAlpha ?? alpha : alpha)
        }
    }

    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    /// Phosphor amber: the prompt, folders, matches, active places. Darker on paper so it stays readable.
    static let accent = dynamic("SieveAccent", light: 0xA35F00, dark: 0xFFB224)
    /// Solid selection. Text on it is ink, like inverse video.
    static let selection = dynamic("SieveSelection", light: 0xFFB224, dark: 0xFFB224)
    static let onSelection = rgb(0x1A1203)
    /// The accent as a quiet tint: selection trail, match highlights, drop targets.
    static let accentSoft = dynamic("SieveAccentSoft", light: 0xE69100, dark: 0xFFB224, alpha: 0.2, darkAlpha: 0.15)
    /// Text on the accent tint.
    static let accentText = dynamic("SieveAccentText", light: 0x7D4800, dark: 0xFFC95C)
    /// Window background behind the panes.
    static let canvas = dynamic("SieveCanvas", light: 0xEAE9E4, dark: 0x0C0D0F)
    /// Panes: columns, lists, results, preview.
    static let card = dynamic("SieveCard", light: 0xFBFAF7, dark: 0x131518)
    static let cardBorder = dynamic("SieveCardBorder", light: 0x000000, dark: 0xFFFFFF, alpha: 0.1, darkAlpha: 0.085)
    static let hover = dynamic("SieveHover", light: 0x000000, dark: 0xFFFFFF, alpha: 0.05, darkAlpha: 0.055)
    static let sidebar = dynamic("SieveSidebar", light: 0xE2E1DA, dark: 0x090A0B)
    static let live = dynamic("SieveLive", light: 0x2F7D4F, dark: 0x5FD38D)

    static var swiftAccent: Color { Color(nsColor: accent) }

    /// Name with the extension in secondary color and query matches marked in the accent.
    static func name(_ item: FileItem, query: SearchQuery? = nil, font: NSFont = nameFont, dimmed: Bool = false,
                     onSelection: Bool = false) -> NSAttributedString {
        let (stem, ext) = item.displayParts
        let primary: NSColor = onSelection ? Theme.onSelection : dimmed ? .secondaryLabelColor : .labelColor
        let secondary: NSColor = onSelection ? Theme.onSelection.withAlphaComponent(0.68) : .secondaryLabelColor
        let out = NSMutableAttributedString(string: stem, attributes: [.font: font, .foregroundColor: primary])
        if !ext.isEmpty {
            out.append(NSAttributedString(string: ext, attributes: [.font: font, .foregroundColor: secondary]))
        }
        if let query, !query.isEmpty {
            let full = out.string
            let bold = mono(font.pointSize, .semibold)
            for range in query.highlightRanges(in: full) {
                let ns = NSRange(range, in: full)
                if onSelection {
                    out.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .font: bold], range: ns)
                } else {
                    out.addAttributes([.backgroundColor: accentSoft, .foregroundColor: accentText, .font: bold], range: ns)
                }
            }
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        out.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: out.length))
        return out
    }
}

/// A row that can show the pointer is over it. `HoverTracker` decides which one that is.
protocol HoverRow: NSTableRowView {
    var hovering: Bool { get set }
}

/// Keeps exactly one row of a table hovered. Rows can't track the pointer themselves: when the table scrolls
/// under a resting pointer AppKit sends them no exit events, so every row that passes by stays lit.
final class HoverTracker: NSResponder {
    private weak var table: NSTableView?
    private weak var current: NSTableRowView?
    private var area: NSTrackingArea?
    #if DEBUG || SCENARIO
    /// Stands in for the pointer in scripted runs (window coordinates).
    static var scriptedPointer: NSPoint?
    #endif

    init(table: NSTableView, scrollView: NSScrollView) {
        self.table = table
        super.init()
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        table.addTrackingArea(area)
        self.area = area
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { update() }
    override func mouseMoved(with event: NSEvent) { update() }
    override func mouseExited(with event: NSEvent) { set(nil) }

    /// Lights the row under the pointer, wherever the pointer or the content just moved.
    @objc func update() {
        guard let table, let window = table.window else { set(nil); return }
        var pointer = window.mouseLocationOutsideOfEventStream
        var active = window.isKeyWindow
        #if DEBUG || SCENARIO
        if let scripted = Self.scriptedPointer { pointer = scripted; active = true }
        #endif
        let point = table.convert(pointer, from: nil)
        guard active, table.visibleRect.contains(point) else { set(nil); return }
        let row = table.row(at: point)
        set(row >= 0 ? table.rowView(atRow: row, makeIfNecessary: false) : nil)
    }

    private func set(_ row: NSTableRowView?) {
        guard row !== current else { return }
        (current as? HoverRow)?.hovering = false
        current = row
        (row as? HoverRow)?.hovering = true
    }
}

/// Scroll view of a table with `HoverTracker` attached.
final class TableScrollView: NSScrollView {
    private var hover: HoverTracker?

    convenience init(table: NSTableView) {
        self.init()
        documentView = table
        hasVerticalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        drawsBackground = false
        borderType = .noBorder
        hover = HoverTracker(table: table, scrollView: self)
    }
}

/// Row with Sieve's selection: a solid amber block where the keyboard is, a tinted one for the trail of folders
/// behind it, a faint hover, and an outline while something is dragged onto it.
final class SieveRowView: NSTableRowView, HoverRow {
    var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }

    private var pill: NSBezierPath {
        NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 1), xRadius: Theme.rowRadius, yRadius: Theme.rowRadius)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard hovering, !isSelected, !isGroupRowStyle else { return }
        Theme.hover.setFill()
        pill.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        (isEmphasized ? Theme.selection : Theme.accentSoft).setFill()
        pill.fill()
    }

    override func drawDraggingDestinationFeedback(in dirtyRect: NSRect) { drawDropTarget(in: bounds.insetBy(dx: 5, dy: 1)) }

    /// The outline triangle, too, is ink on the amber block instead of white.
    override func layout() {
        super.layout()
        tintTriangle()
    }
    override var isEmphasized: Bool { didSet { tintTriangle() } }
    override var isSelected: Bool { didSet { tintTriangle() } }
    private func tintTriangle() {
        for case let button as NSButton in subviews {
            button.cell?.backgroundStyle = .normal
            button.contentTintColor = isSelected && isEmphasized ? Theme.onSelection : .tertiaryLabelColor
        }
    }

    /// Text on the soft trail pill stays as it is; only the solid block turns it to ink.
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        isSelected && isEmphasized ? .emphasized : .normal
    }
}

/// The one look for "drop it here", used by rows, the sidebar and the breadcrumbs.
func drawDropTarget(in rect: NSRect) {
    let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), xRadius: Theme.rowRadius, yRadius: Theme.rowRadius)
    Theme.accentSoft.setFill()
    path.fill()
    Theme.accent.setStroke()
    path.lineWidth = 1.5
    path.stroke()
}

/// Rounded, thin-ruled pane on the canvas. Content added to `contentView` is clipped to the rounded corners.
final class CardView: NSView {
    let contentView = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Theme.cardRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        contentView.autoresizingMask = [.width, .height]
        contentView.frame = bounds
        addSubview(contentView)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Theme.card.cgColor
            layer?.borderColor = Theme.cardBorder.cgColor
        }
    }
}

/// Plain view filled with a theme color (canvas, sidebar), following light and dark mode.
final class FillView: NSView {
    var color: NSColor { didSet { needsDisplay = true } }

    init(_ color: NSColor) {
        self.color = color
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        dirtyRect.fill()
    }
}

/// Small text button: amber block when on, quiet tint otherwise.
final class PillButton: NSButton {
    var isOn = false { didSet { updateLook() } }
    private var hovering = false { didSet { updateLook() } }

    convenience init(title: String, target: AnyObject?, action: Selector) {
        self.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = Theme.rowRadius
        layer?.cornerCurve = .continuous
        font = Theme.mono(11, .medium)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        updateLook()
    }

    override var title: String { didSet { updateLook() } }

    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil(attributedTitle.size().width) + 20, height: 22)
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLook()
    }

    private func updateLook() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let quiet = hovering ? NSColor.labelColor.withAlphaComponent(0.13) : Theme.hover
            layer?.backgroundColor = (isOn ? Theme.selection : quiet).cgColor
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font ?? Theme.smallFont, .foregroundColor: isOn ? Theme.onSelection : NSColor.labelColor, .paragraphStyle: style,
        ])
    }
}

/// Borderless symbol button that appears in amber under the pointer (pin, remove, new item …).
final class GlyphButton: NSButton {
    private var onPress: (() -> Void)?

    convenience init(_ symbol: String, _ label: String, size: CGFloat = 10, onPress: @escaping () -> Void) {
        self.init(frame: .zero)
        self.onPress = onPress
        set(symbol, label, size: size)
        isBordered = false
        imagePosition = .imageOnly
        contentTintColor = .secondaryLabelColor
        target = self
        action = #selector(pressed)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    func set(_ symbol: String, _ label: String, size: CGFloat = 10) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
        toolTip = label
    }

    @objc private func pressed() { onPress?() }
    override func mouseEntered(with event: NSEvent) { contentTintColor = Theme.accent }
    override func mouseExited(with event: NSEvent) { contentTintColor = .secondaryLabelColor }
}
