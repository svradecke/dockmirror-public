import AppKit

struct GridLayout: Equatable {
    static let cell = CGSize(width: 116, height: 126)
    static let header: CGFloat = 40
    static let footer: CGFloat = 40
    static let padding: CGFloat = 12

    var columns: Int
    var rows: Int
    var visibleRows: Int

    init(count: Int, room: CGSize) {
        let widest = max(1, Int((room.width - 2 * Self.padding) / Self.cell.width))
        let highest = max(1, Int((room.height - Self.header - Self.footer) / Self.cell.height))
        columns = min(widest, max(3, min(7, Int(Double(count).squareRoot().rounded(.up)))))
        rows = max(1, (count + columns - 1) / columns)
        visibleRows = min(rows, highest, 6)
    }

    var size: CGSize {
        CGSize(width: CGFloat(columns) * Self.cell.width + 2 * Self.padding,
               height: CGFloat(visibleRows) * Self.cell.height + Self.header + Self.footer)
    }
}

/// Kopfzeile, scrollbares Gitter und Finder-Knopf.
final class GridView: NSView {
    private let onBack: (() -> Void)?
    private let onFinder: () -> Void

    init(title: String, files: [URL]?, layout: GridLayout, onBack: (() -> Void)?, onFinder: @escaping () -> Void, onOpen: @escaping (URL) -> Void) {
        self.onBack = onBack
        self.onFinder = onFinder
        super.init(frame: CGRect(origin: .zero, size: layout.size))

        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.alignment = .center
        heading.lineBreakMode = .byTruncatingMiddle
        heading.frame = CGRect(x: 50, y: bounds.maxY - 29, width: bounds.width - 100, height: 18)
        addSubview(heading)

        if onBack != nil, let arrow = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: L("Zurück", "Back")) {
            let back = NSButton(image: arrow, target: self, action: #selector(goBack))
            back.isBordered = false
            back.frame = CGRect(x: 12, y: bounds.maxY - 34, width: 28, height: 28)
            addSubview(back)
        }

        let finder = NSButton(title: L("Im Finder öffnen", "Open in Finder"), target: self, action: #selector(openFinder))
        finder.isBordered = false
        finder.frame = CGRect(x: bounds.midX - 80, y: 8, width: 160, height: 24)
        addSubview(finder)

        let middle = CGRect(x: GridLayout.padding, y: GridLayout.footer, width: bounds.width - 2 * GridLayout.padding,
                            height: bounds.height - GridLayout.header - GridLayout.footer)
        guard let files, !files.isEmpty else {
            let note = NSTextField(labelWithString: files == nil ? L("Ordner nicht lesbar", "Folder can’t be read") : L("Leer", "Empty"))
            note.textColor = .secondaryLabelColor
            note.alignment = .center
            note.frame = CGRect(x: middle.minX, y: middle.midY - 9, width: middle.width, height: 18)
            addSubview(note)
            return
        }
        let scroll = NSScrollView(frame: middle)
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = layout.rows > layout.visibleRows
        scroll.verticalScrollElasticity = scroll.hasVerticalScroller ? .automatic : .none
        scroll.documentView = GridContent(files: files, layout: layout, onOpen: onOpen)
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    @objc private func goBack() { onBack?() }
    @objc private func openFinder() { onFinder() }
}

/// Zeichnet die Dateien. Vorschaubilder werden erst geladen, wenn eine Zelle sichtbar wird.
private final class GridContent: NSView {
    private let files: [URL]
    private let titles: [String]
    private let layout: GridLayout
    private let onOpen: (URL) -> Void
    private var images: [Int: NSImage] = [:]
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var pressed: Int? { didSet { if pressed != oldValue { needsDisplay = true } } }

    init(files: [URL], layout: GridLayout, onOpen: @escaping (URL) -> Void) {
        self.files = files
        self.layout = layout
        self.onOpen = onOpen
        titles = files.map { FileManager.default.displayName(atPath: $0.path) }
        super.init(frame: CGRect(x: 0, y: 0, width: CGFloat(layout.columns) * GridLayout.cell.width,
                                 height: CGFloat(layout.rows) * GridLayout.cell.height))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    override var isFlipped: Bool { true }

    private func cell(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index % layout.columns) * GridLayout.cell.width, y: CGFloat(index / layout.columns) * GridLayout.cell.height,
               width: GridLayout.cell.width, height: GridLayout.cell.height)
    }

    private func image(_ index: Int) -> NSImage? {
        if let image = images[index] { return image }
        let file = files[index]
        let placeholder = FolderStacks.icon(file).map { NSImage(cgImage: $0, size: .zero) }
        images[index] = placeholder ?? NSImage()
        Task { @MainActor [weak self] in
            let image = await Task.detached { await FolderStacks.thumbnail(file).map(FolderStacks.trimmed) }.value
            guard let self, let image else { return }
            images[index] = NSImage(cgImage: image, size: .zero)
            setNeedsDisplay(cell(index))
        }
        return placeholder
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current else { return }
        context.imageInterpolation = .high
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        for index in files.indices where cell(index).intersects(dirtyRect) {
            let cell = cell(index)
            if index == pressed || index == hovered {
                NSColor.labelColor.withAlphaComponent(index == pressed ? 0.2 : 0.09).setFill()
                NSBezierPath(roundedRect: cell.insetBy(dx: 4, dy: 3), xRadius: 12, yRadius: 12).fill()
            }
            if let image = image(index), image.size.width > 0, image.size.height > 0 {
                let scale = 64 / max(image.size.width, image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                context.cgContext.saveGState()
                context.cgContext.setShadow(offset: CGSize(width: 0, height: -1), blur: 4, color: CGColor(gray: 0, alpha: 0.3))
                image.draw(in: CGRect(x: cell.midX - size.width / 2, y: cell.minY + 44 - size.height / 2, width: size.width, height: size.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                context.cgContext.restoreGState()
            }
            NSAttributedString(string: titles[index], attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor,
                                                                   .paragraphStyle: style])
                .draw(with: CGRect(x: cell.minX + 8, y: cell.minY + 84, width: cell.width - 16, height: 32),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    // MARK: Bedienung

    private func index(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return files.indices.first { cell($0).contains(point) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { hovered = index(at: event) }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func mouseDown(with event: NSEvent) { pressed = index(at: event) }
    override func mouseUp(with event: NSEvent) {
        guard let index = pressed else { return }
        pressed = nil
        if self.index(at: event) == index { onOpen(files[index]) }
    }

    override func accessibilityChildren() -> [Any]? {
        files.indices.map { index in
            PressElement(titles[index], frame: cell(index), in: self) { [weak self] in
                guard let self else { return }
                onOpen(files[index])
            }
        }
    }
}
