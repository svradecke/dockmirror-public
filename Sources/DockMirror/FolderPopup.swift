import AppKit

/// Schwebendes Fenster, das einen Dock-Ordner als Fächer oder Gitter zeigt.
final class FolderPopup: FloatingPanel {
    private static var current: FolderPopup?
    static var isOpen: Bool { current != nil }

    private let root: URL
    private let order: FolderOrder
    private let style: FolderStyle
    /// Kachel im Dock und Dock-Ausrichtung bestimmen, wo das Fenster ansetzt.
    private let tile: CGRect
    private let orientation: DockOrientation
    private let area: CGRect
    private var path: [URL]
    private var monitor: Any?

    /// Schließt das offene Fenster und meldet, zu welchem Dock-Ordner es gehörte.
    @discardableResult
    static func closeCurrent() -> URL? {
        guard let popup = current else { return nil }
        current = nil
        if let monitor = popup.monitor { NSEvent.removeMonitor(monitor) }
        popup.close()
        return popup.root
    }

    static func open(_ folder: URL, order: FolderOrder, style: FolderStyle, tile: CGRect, orientation: DockOrientation, area: CGRect) {
        closeCurrent()
        let popup = FolderPopup(folder, order, style, tile, orientation, area)
        current = popup
        popup.load()
    }

    private init(_ folder: URL, _ order: FolderOrder, _ style: FolderStyle, _ tile: CGRect, _ orientation: DockOrientation, _ area: CGRect) {
        root = folder
        path = [folder]
        self.order = order
        self.style = style
        self.tile = tile
        self.orientation = orientation
        self.area = area
        super.init(level: .popUpMenu)
        title = folder.lastPathComponent
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        if Self.current === self { Self.closeCurrent() }
    }

    override func cancelOperation(_ sender: Any?) { Self.closeCurrent() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { Self.closeCurrent() } else { super.keyDown(with: event) }
    }

    private func load() {
        let folder = path[path.count - 1], order = order
        Task { @MainActor in
            // Im Hintergrund, weil macOS beim ersten Zugriff nachfragt.
            let files = await Task.detached { try? FolderMenu.contents(of: folder, order: order) }.value
            guard Self.current === self, path.last == folder else { return }  // inzwischen geschlossen oder weitergeblättert
            if style == .grid { showGrid(folder, files) } else { showFan(folder, files) }
            if monitor == nil {
                monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in Self.closeCurrent() }
            }
        }
    }

    private func showFan(_ folder: URL, _ files: [URL]?) {
        let anchor = CGPoint(x: tile.midX, y: tile.maxY)
        let count = FanLayout.fileCount(total: files?.count ?? 0, height: area.maxY - anchor.y)
        let shown = Array((files ?? []).prefix(count))
        var entries = shown.map { FanView.Entry(title: FileManager.default.displayName(atPath: $0.path), url: $0, image: FolderStacks.icon($0)) }
        let more = (files?.count ?? 0) - count
        let title = files == nil ? L("Ordner nicht lesbar, im Finder öffnen", "Folder can’t be read, open in Finder") : more > 0 ? L("\(more) weitere im Finder", "\(more) more in Finder") : L("Im Finder öffnen", "Open in Finder")
        entries.append(FanView.Entry(title: title, url: folder, image: nil))

        let view = FanView(entries: entries)
        var frame = view.requiredBounds.offsetBy(dx: anchor.x, dy: anchor.y)
        view.origin = CGPoint(x: anchor.x - frame.minX, y: anchor.y - frame.minY)
        frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width))
        setFrame(frame, display: false)
        contentView = view
        makeKeyAndOrderFront(nil)
        view.unfold()

        for (index, file) in shown.enumerated() {
            Task { @MainActor in
                let image = await Task.detached { await FolderStacks.thumbnail(file).map(FolderStacks.trimmed) }.value
                if let image { view.setImage(image, at: index) }
            }
        }
    }

    private func showGrid(_ folder: URL, _ files: [URL]?) {
        let gap: CGFloat = 10
        let room = switch orientation {
        case .bottom: CGSize(width: area.width - 20, height: area.maxY - tile.maxY - 2 * gap)
        default: CGSize(width: area.width - tile.width - 3 * gap, height: area.height - 20)
        }
        let layout = GridLayout(count: files?.count ?? 0, room: room)
        let view = GridView(title: FileManager.default.displayName(atPath: folder.path), files: files, layout: layout,
                            onBack: path.count > 1 ? { [weak self] in self?.path.removeLast(); self?.load() } : nil,
                            onFinder: { Self.openAndClose(folder) },
                            onOpen: { [weak self] file in
                                let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                                if values?.isDirectory == true && values?.isPackage != true {
                                    self?.path.append(file)
                                    self?.load()
                                } else {
                                    Self.openAndClose(file)
                                }
                            })
        let size = layout.size
        var origin = switch orientation {
        case .bottom: CGPoint(x: tile.midX - size.width / 2, y: tile.maxY + gap)
        case .left: CGPoint(x: tile.maxX + gap, y: tile.midY - size.height / 2)
        case .right: CGPoint(x: tile.minX - gap - size.width, y: tile.midY - size.height / 2)
        }
        origin.x = max(area.minX + 10, min(origin.x, area.maxX - size.width - 10))
        origin.y = max(area.minY + 10, min(origin.y, area.maxY - size.height - 10))
        setFrame(CGRect(origin: origin, size: size), display: false)
        hasShadow = true
        glass.cornerRadius = 22
        glass.contentView = view
        makeKeyAndOrderFront(nil)
    }

    static func openAndClose(_ url: URL) {
        closeCurrent()
        if !NSWorkspace.shared.open(url) { NSSound.beep() }
    }
}

/// Knopf für Bedienungshilfen in selbst gezeichneten Ansichten.
final class PressElement: NSAccessibilityElement {
    private var press: () -> Void = {}

    convenience init(_ title: String, frame: CGRect, in view: NSView, press: @escaping () -> Void) {
        self.init()
        self.press = press
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        setAccessibilityParent(view)
        setAccessibilityFrame(view.window?.convertToScreen(view.convert(frame, to: nil)) ?? .zero)
    }

    override func accessibilityPerformPress() -> Bool {
        DispatchQueue.main.async { self.press() }
        return true
    }
}
