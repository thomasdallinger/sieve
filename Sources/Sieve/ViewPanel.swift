import AppKit
import SieveCore
import SwiftUI

/// Everything about how files are shown, on one card that stays out of sight until asked for (⌘J). Each line is a
/// plain choice between words; amber marks what is on.
struct ViewPanel: View {
    @ObservedObject var prefs: Preferences
    /// Search results have their own order (best first).
    var searching: Bool
    var setLayout: (ViewMode) -> Void
    var toggleSidebar: () -> Void
    @State var sidebarShown: Bool

    private var order: Binding<SortRule> { searching ? $prefs.searchSort : $prefs.sort }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            line("sort by") {
                ForEach(searching ? [.relevance, .modified, .name, .kind, .size] : [SortKey.modified, .created, .added, .name, .kind, .size], id: \.self) { key in
                    Choice(Self.word(key), isOn: order.wrappedValue.key == key) { if order.wrappedValue.key != key { order.wrappedValue.select(key) } }
                }
            }
            if order.wrappedValue.key != .relevance {
                line("order") {
                    ForEach([order.wrappedValue.key.naturalAscending, !order.wrappedValue.key.naturalAscending], id: \.self) { ascending in
                        Choice(order.wrappedValue.key.directionLabel(ascending: ascending).lowercased(), isOn: order.wrappedValue.ascending == ascending) {
                            order.wrappedValue.ascending = ascending
                        }
                    }
                }
            }
            rule
            line("only") {
                ForEach(FileCategory.allCases, id: \.self) { category in
                    Choice(category.title.lowercased(), icon: category.rawValue, isOn: prefs.filter.categories.contains(category)) { pick(category) }
                        .help("⌘-click to combine kinds")
                }
            }
            line("changed") {
                ForEach(DateFilter.allCases, id: \.self) { date in
                    Choice(date.title.lowercased(), isOn: prefs.filter.date == date) { prefs.filter.date = date }
                }
            }
            line("size") {
                ForEach(SizeFilter.allCases, id: \.self) { size in
                    Choice(size == .any ? "any size" : size.title.replacingOccurrences(of: "Under", with: "<").replacingOccurrences(of: "Over", with: ">"),
                           isOn: prefs.filter.size == size) { prefs.filter.size = size }
                }
            }
            rule
            line("layout") {
                ForEach(ViewMode.allCases, id: \.self) { mode in
                    Choice(mode.title.lowercased(), icon: mode.rawValue, isOn: prefs.viewMode == mode) { setLayout(mode) }
                }
            }
            line("show") {
                Choice("sidebar", isOn: sidebarShown) { toggleSidebar(); sidebarShown.toggle() }.help("⌃⌘S")
                Choice("preview", isOn: prefs.showPreview) { prefs.showPreview.toggle() }.help("In the list and in search results (⌥⌘P)")
                Choice("hidden files", isOn: prefs.filter.showHidden) { prefs.filter.showHidden.toggle() }.help("⇧⌘.")
                Choice("folders on top", isOn: order.wrappedValue.foldersFirst) { order.wrappedValue.foldersFirst.toggle() }
            }
        }
        .padding(Theme.gutter)
        .frame(width: 468, alignment: .leading)
        .font(.system(size: 12, design: .monospaced))
    }

    private var rule: some View { Rectangle().fill(Color(nsColor: Theme.cardBorder)).frame(height: 1).padding(.horizontal, -Theme.gutter) }

    private func line<Content: View>(_ label: String, @ViewBuilder _ choices: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label).foregroundStyle(.tertiary).frame(width: 72, height: 22, alignment: .leading)
            Flow { choices() }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func word(_ key: SortKey) -> String {
        switch key {
        case .relevance: return "best match"
        case .modified: return "modified"
        case .created: return "created"
        case .added: return "added"
        default: return key.title.lowercased()
        }
    }

    /// A click picks one kind, ⌘-click adds to it.
    private func pick(_ category: FileCategory) {
        if NSEvent.modifierFlags.contains(.command) {
            if prefs.filter.categories.remove(category) == nil { prefs.filter.categories.insert(category) }
        } else {
            prefs.filter.categories = prefs.filter.categories == [category] ? [] : [category]
        }
    }
}

private struct Choice: View {
    let title: String
    let icon: String?
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, icon: String? = nil, isOn: Bool, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.isOn = isOn; self.action = action }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(nsImage: Icons.image(icon, points: 14)).renderingMode(.template) }
                Text(title).fixedSize()
            }
                .padding(.horizontal, 7)
                .frame(height: 22)
                .foregroundStyle(isOn ? Color(nsColor: Theme.accentText) : hovering ? Theme.swiftAccent : Color.primary.opacity(0.8))
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(isOn ? Color(nsColor: Theme.accentSoft) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Words in a row that continue on the next line when it is full.
private struct Flow: Layout {
    private func place(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, widest: CGFloat = 0
        for size in subviews.map({ $0.sizeThatFits(.unspecified) }) {
            if x > 0, x + size.width > width { x = 0; y += height + 2; height = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + 2
            height = max(height, size.height)
            widest = max(widest, x)
        }
        return (points, CGSize(width: widest, height: y + height))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, place(bounds.width, subviews).points) { view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }
}

/// Holds the view panel under its button. A click elsewhere, Esc or leaving the window closes it.
final class DropCard {
    private(set) var panel: NSPanel?
    private var monitor: Any?
    private var observer: NSObjectProtocol?
    private weak var anchor: NSView?

    private final class Host<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        /// Lines come and go ("order"), so the card follows its content, keeping its top edge.
        var onResize: ((NSSize) -> Void)?
        override func invalidateIntrinsicContentSize() {
            super.invalidateIntrinsicContentSize()
            DispatchQueue.main.async { [weak self] in if let self { self.onResize?(self.fittingSize) } }
        }
    }

    func toggle<Content: View>(_ content: Content, under anchor: NSView) {
        if panel != nil { close(); return }
        guard let parent = anchor.window else { return }
        self.anchor = anchor
        let host = Host(rootView: content)
        let size = host.fittingSize
        let button = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let x = min(button.maxX - size.width, parent.frame.maxX - size.width - Theme.gutter)
        let panel = NSPanel(contentRect: NSRect(x: max(parent.frame.minX + Theme.gutter, x), y: button.minY - 8 - size.height, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "View Options"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.appearance = parent.effectiveAppearance
        let card = CardView()
        host.frame = card.contentView.bounds
        host.autoresizingMask = [.width, .height]
        card.contentView.addSubview(host)
        panel.contentView = card
        host.onResize = { [weak panel] size in
            guard let panel, abs(panel.frame.height - size.height) > 0.5 else { return }
            panel.setFrame(NSRect(x: panel.frame.minX, y: panel.frame.maxY - size.height, width: size.width, height: size.height), display: true)
        }
        self.panel = panel
        parent.addChildWindow(panel, ordered: .above)
        if !Theme.reduceMotion {
            panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.12; panel.animator().alphaValue = 1 }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, let panel = self.panel, event.window !== panel || event.type == .keyDown else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53 else { return event }
                self.close()
                return nil
            }
            // Its own button closes the card by itself.
            if let anchor = self.anchor, event.window === anchor.window, anchor.bounds.contains(anchor.convert(event.locationInWindow, from: nil)) { return event }
            self.close()
            return event
        }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: parent, queue: .main) { [weak self] _ in self?.close() }
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        monitor = nil
        observer = nil
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        self.panel = nil
    }
}
