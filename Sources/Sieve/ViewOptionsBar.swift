import SieveCore
import SwiftUI

/// The bar under the toolbar: filters on the left, sorting on the right, always visible. Every option is one
/// click away and states itself in words ("Date Modified · Newest first"), unlike Finder's View Options panel.
struct ViewOptionsBar: View {
    @ObservedObject var prefs: Preferences
    /// Search results sort by relevance by default, independently from folders.
    var searching: Bool

    var body: some View {
        HStack(spacing: 10) {
            // Kind chips drop their labels before anything gets cut off; scrolling is the last resort.
            ViewThatFits(in: .horizontal) {
                filters(compact: false)
                filters(compact: true)
                ScrollView(.horizontal, showsIndicators: false) { filters(compact: true) }
            }
            Spacer(minLength: 0)
            sortControls.padding(.trailing, Theme.gutter)
        }
        .frame(maxHeight: .infinity)
        .font(.system(size: 11, design: .monospaced))
        .tint(Theme.swiftAccent)
    }

    private func filters(compact: Bool) -> some View {
        HStack(spacing: 2) {
            kindChips(compact: compact)
            Rectangle().fill(Color(nsColor: Theme.cardBorder)).frame(width: 1, height: 14).padding(.horizontal, 4)
            dateMenu
            sizeMenu
            hiddenToggle(compact: compact)
            if prefs.filter.isActive {
                Button("clear") { prefs.filter.clear() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.swiftAccent)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .help("Remove all filters")
            }
        }
        .padding(.leading, Theme.cardGap)
        .fixedSize()
    }

    private func kindChips(compact: Bool) -> some View {
        ForEach(FileCategory.allCases, id: \.self) { category in
            Chip(title: category.title, symbol: category.symbol, isOn: prefs.filter.categories.contains(category),
                 showsTitle: !compact || prefs.filter.categories.contains(category)) {
                // Plain click picks one kind; ⌘-click adds to the selection.
                if NSEvent.modifierFlags.contains(.command) {
                    if prefs.filter.categories.contains(category) { prefs.filter.categories.remove(category) } else { prefs.filter.categories.insert(category) }
                } else {
                    prefs.filter.categories = prefs.filter.categories == [category] ? [] : [category]
                }
            }
            .help(category == .folder ? "Only folders (\u{2318}-click to combine kinds)" : "Only \(category.title.lowercased()) (\u{2318}-click to combine kinds)")
        }
    }

    private var dateMenu: some View {
        Menu {
            Picker("Modified", selection: $prefs.filter.date) {
                ForEach(DateFilter.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            MenuLabel(prefs.filter.date == .any ? "modified" : prefs.filter.date.title.lowercased(), isOn: prefs.filter.date != .any)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(prefs.filter.date == .any ? Color.secondary : Theme.swiftAccent)
        .help("Filter by modification date")
    }

    private var sizeMenu: some View {
        Menu {
            Picker("Size", selection: $prefs.filter.size) {
                ForEach(SizeFilter.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            MenuLabel(prefs.filter.size == .any ? "size" : prefs.filter.size.title, isOn: prefs.filter.size != .any)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(prefs.filter.size == .any ? Color.secondary : Theme.swiftAccent)
        .help("Filter by file size")
    }

    private func hiddenToggle(compact: Bool) -> some View {
        Chip(title: "Hidden", symbol: prefs.filter.showHidden ? "eye" : "eye.slash", isOn: prefs.filter.showHidden, showsTitle: !compact) {
            prefs.filter.showHidden.toggle()
        }
        .help("Show hidden files (\u{21E7}\u{2318}.)")
    }

    private var order: Binding<SortRule> { searching ? $prefs.searchSort : $prefs.sort }

    private var sortControls: some View {
        HStack(spacing: 8) {
            Menu {
                let keys = searching ? [SortKey.relevance] + SortKey.browsingKeys.filter { $0 != .created } : SortKey.browsingKeys
                ForEach(keys, id: \.self) { key in
                    Button {
                        order.wrappedValue.select(key)
                    } label: {
                        if key == order.wrappedValue.key { Label(key.title, systemImage: "checkmark") } else { Text(key.title) }
                    }
                }
                Divider()
                Toggle("Folders Above Files", isOn: order.foldersFirst)
            } label: {
                MenuLabel("sort: \(order.wrappedValue.key.title.lowercased())")
            }
            .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
            .fixedSize()
            .tint(.primary)
            .help("Choose what to sort by. Picking the current key again reverses it.")

            if order.wrappedValue.key != .relevance {
                Button {
                    order.wrappedValue.ascending.toggle()
                } label: {
                    Text(order.wrappedValue.key.directionLabel(ascending: order.wrappedValue.ascending).lowercased())
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous).fill(Color(nsColor: Theme.hover)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Reverse the order")
            }
        }
    }
}

/// Label of a pull-down menu: words and a small chevron, on a tint under the pointer.
private struct MenuLabel: View {
    let title: String
    var isOn = false
    @State private var hovering = false

    init(_ title: String, isOn: Bool = false) { self.title = title; self.isOn = isOn }

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
            Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).opacity(0.6)
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .foregroundStyle(isOn ? Color(nsColor: Theme.accentText) : Color.primary.opacity(hovering ? 1 : 0.7))
        .background(RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
            .fill(isOn ? Color(nsColor: Theme.accentSoft) : Color.primary.opacity(hovering ? 0.09 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

private struct Chip: View {
    let title: String
    let symbol: String
    let isOn: Bool
    var showsTitle = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .medium)).frame(width: 14)
                if showsTitle { Text(title.lowercased()) }
            }
            .padding(.horizontal, showsTitle ? 8 : 6)
            .frame(height: 22)
            .foregroundStyle(isOn ? Color(nsColor: Theme.onSelection) : Color.primary.opacity(hovering ? 1 : 0.7))
            .background(
                RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                    .fill(isOn ? Color(nsColor: Theme.selection) : Color.primary.opacity(hovering ? 0.09 : 0))
            )
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.reduceMotion ? nil : .easeOut(duration: 0.12), value: isOn)
        .animation(Theme.reduceMotion ? nil : .easeOut(duration: 0.1), value: hovering)
    }
}
