import AppKit
import AVKit
import ImageIO
import Quartz
import SieveCore

/// Preview plus the facts people actually look for (kind, size, dates, dimensions, location).
/// Used as the last column in column view and as the side pane in list and search views.
final class PreviewPane: NSView {
    private let quickLook: QLPreviewView
    /// Video and sound get a plain player that waits for its play button. Quick Look starts them on its own.
    private let player = AVPlayerView()
    private let iconView = NSImageView()
    private let title = NSTextField(wrappingLabelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private let grid = NSGridView()
    private lazy var openButton = PillButton(title: "open", target: self, action: #selector(openItem))
    private lazy var copyButton = PillButton(title: "copy path", target: self, action: #selector(copyPath))
    private let placeholder = NSTextField(labelWithString: "select a file to preview it")
    private var items: [FileItem] = []
    /// What the preview area shows now, so refreshing the list doesn't restart it.
    private var shown: (path: String, modified: Double)?
    private var pendingUpdate: DispatchWorkItem?
    private var metadataGeneration = 0

    override init(frame: NSRect) {
        quickLook = QLPreviewView(frame: .zero, style: .compact)!
        super.init(frame: frame)
        quickLook.autostarts = false
        quickLook.shouldCloseWithWindow = false
        player.controlsStyle = .inline
        player.showsFullScreenToggleButton = true
        player.wantsLayer = true
        player.layer?.cornerRadius = Theme.rowRadius
        player.layer?.masksToBounds = true
        iconView.imageScaling = .scaleProportionallyUpOrDown
        title.font = Theme.mono(13, .semibold)
        title.maximumNumberOfLines = 3
        title.lineBreakMode = .byCharWrapping
        title.cell?.truncatesLastVisibleLine = true
        title.isSelectable = true
        subtitle.font = Theme.smallFont
        subtitle.textColor = .secondaryLabelColor
        subtitle.lineBreakMode = .byTruncatingTail
        grid.rowSpacing = 6
        grid.columnSpacing = 14
        openButton.isOn = true
        placeholder.font = Theme.nameFont
        placeholder.textColor = .tertiaryLabelColor
        placeholder.alignment = .center
        for v in [quickLook, player, iconView, title, subtitle, grid, openButton, copyButton, placeholder] as [NSView] {
            addSubview(v)
        }
        showPlaceholder()
        NotificationCenter.default.addObserver(self, selector: #selector(sizesChanged(_:)), name: PackageSizes.didChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Leaving the window (another column opens, search ends) stops whatever is playing.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { player.player?.pause() }
    }

    func show(_ items: [FileItem]) {
        pendingUpdate?.cancel()
        self.items = items
        // Holding an arrow key flies through rows; only preview where the selection comes to rest.
        let work = DispatchWorkItem { [weak self] in self?.update() }
        pendingUpdate = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    func clear() {
        pendingUpdate?.cancel()
        items = []
        metadataGeneration += 1
        showPlaceholder()
    }

    private func clearMedia() {
        shown = nil
        quickLook.previewItem = nil
        player.player?.pause()
        player.player = nil
        quickLook.isHidden = true
        player.isHidden = true
    }

    private func showPlaceholder() {
        clearMedia()
        for v in [iconView, title, subtitle, grid, openButton, copyButton] as [NSView] { v.isHidden = true }
        placeholder.isHidden = false
        needsLayout = true
    }

    /// Formats the system player opens; anything else falls back to Quick Look, which doesn't autostart either.
    private static let playable: Set<String> = ["mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav", "aif", "aiff", "caf", "flac"]

    private func showMedia(_ item: FileItem) {
        if let shown, shown.path == item.path, shown.modified == item.modified { return }
        clearMedia()
        if Self.playable.contains(item.ext) {
            let media = AVPlayer(url: item.url)
            media.automaticallyWaitsToMinimizeStalling = false
            player.player = media
            player.isHidden = false
        } else {
            quickLook.previewItem = item.url as NSURL
            quickLook.isHidden = false
        }
        shown = (item.path, item.modified)
    }

    private func update() {
        guard !items.isEmpty else { showPlaceholder(); return }
        placeholder.isHidden = true
        for v in [title, subtitle, grid, openButton, copyButton] as [NSView] { v.isHidden = false }
        metadataGeneration += 1
        if items.count == 1, let item = items.first {
            iconView.isHidden = !item.isContainer
            if item.isContainer {
                clearMedia()
                iconView.image = Icons.image("folder", points: 56)
                iconView.contentTintColor = Theme.folder
            } else {
                showMedia(item)
            }
            title.stringValue = item.name
            showSummary()
            var rows: [(String, String)] = [
                ("modified", Format.longDate(item.modified)),
                ("created", Format.longDate(item.created)),
            ]
            if let added = item.addedDate { rows.append(("added", Format.longDate(added.timeIntervalSince1970))) }
            rows.append(("where", Format.displayPath(item.parentPath)))
            setRows(rows)
            loadDimensions(item, generation: metadataGeneration, rows: rows)
        } else {
            clearMedia()
            iconView.isHidden = false
            iconView.image = Icons.image("stack", points: 52)
            iconView.contentTintColor = .tertiaryLabelColor
            title.stringValue = Format.count(items.count, "item")
            showSummary()
            setRows([])
        }
        needsLayout = true
    }

    /// The line below the name: kind and size, or what a selection of several adds up to.
    private func showSummary() {
        if items.count == 1, let item = items.first {
            // A size that is still being added up is left out until it is there.
            let size = Format.size(item)
            subtitle.stringValue = item.isContainer ? "folder" : Format.kind(item) + (item.knownSize == nil ? "" : " · " + size)
        } else {
            for item in items where item.isPackage { PackageSizes.shared.request(item.path, modified: item.modified) }
            let bytes = items.reduce(Int64(0)) { $0 + $1.size }
            let folders = items.filter(\.isContainer).count
            subtitle.stringValue = [folders > 0 ? Format.count(folders, "folder") : nil, bytes > 0 ? Format.size(bytes) : nil]
                .compactMap { $0 }.joined(separator: " · ")
        }
    }

    @objc private func sizesChanged(_ note: Notification) {
        guard let paths = note.object as? Set<String>, items.contains(where: { paths.contains($0.path) }) else { return }
        showSummary()
    }

    private func loadDimensions(_ item: FileItem, generation: Int, rows: [(String, String)]) {
        guard item.categories.contains(.image) || item.categories.contains(.pdf) else { return }
        let url = item.url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var extra: (String, String)?
            if item.categories.contains(.pdf), let doc = CGPDFDocument(url as CFURL) {
                extra = ("pages", "\(doc.numberOfPages)")
            } else if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                      let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
                extra = ("pixels", "\(w) × \(h)")
            }
            guard let extra else { return }
            DispatchQueue.main.async {
                guard let self, self.metadataGeneration == generation else { return }
                self.setRows([extra] + rows)
                self.needsLayout = true
            }
        }
    }

    private func setRows(_ rows: [(String, String)]) {
        // removeRow keeps the cell views around, so remove them explicitly.
        grid.subviews.forEach { $0.removeFromSuperview() }
        while grid.numberOfRows > 0 { grid.removeRow(at: 0) }
        for (label, value) in rows {
            let l = NSTextField(labelWithString: label)
            l.font = Theme.smallFont
            l.textColor = .tertiaryLabelColor
            let v = NSTextField(labelWithString: value)
            v.font = Theme.smallFont
            v.textColor = .labelColor
            v.lineBreakMode = .byTruncatingMiddle
            v.isSelectable = true
            v.toolTip = value
            v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            grid.addRow(with: [l, v])
        }
        if grid.numberOfColumns > 0 { grid.column(at: 0).width = 60 }
    }

    override func layout() {
        super.layout()
        let inset: CGFloat = 16
        let width = max(0, bounds.width - inset * 2)
        let line = Theme.lineHeight(Theme.nameFont)
        placeholder.frame = NSRect(x: inset, y: (bounds.height - line) / 2, width: width, height: line)
        var y = inset
        let previewHeight = min(max(160, bounds.height * 0.5), width * 1.1)
        if !quickLook.isHidden || !player.isHidden {
            quickLook.frame = NSRect(x: inset, y: y, width: width, height: previewHeight)
            player.frame = quickLook.frame
            y += previewHeight + 16
        } else if !iconView.isHidden {
            let s: CGFloat = 96
            iconView.frame = NSRect(x: (bounds.width - s) / 2, y: y + 20, width: s, height: s)
            y += s + 48
        }
        title.preferredMaxLayoutWidth = width
        let titleHeight = min(56, title.intrinsicContentSize.height)
        title.frame = NSRect(x: inset - 2, y: y, width: width + 4, height: titleHeight)
        y += titleHeight + 4
        subtitle.frame = NSRect(x: inset - 2, y: y, width: width + 4, height: Theme.lineHeight(Theme.smallFont))
        y += Theme.lineHeight(Theme.smallFont) + 14
        var x = inset
        for button in [openButton, copyButton] {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: x, y: y, width: size.width, height: size.height)
            x += size.width + 6
        }
        y += 22 + 18
        grid.frame = NSRect(x: inset, y: y, width: width, height: grid.fittingSize.height)
    }

    @objc private func openItem() {
        player.player?.pause()
        FileActions.open(items)
    }
    @objc private func copyPath() { FileActions.copyPaths(items) }

    #if DEBUG || SCENARIO
    var playbackState: String {
        if let p = player.player { return "player rate \(p.rate) at \(p.currentTime().seconds)" }
        return shown == nil ? "nothing" : "quick look, autostarts \(quickLook.autostarts)"
    }
    #endif
}
