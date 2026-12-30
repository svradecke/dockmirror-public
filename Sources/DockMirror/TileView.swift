import AppKit
import UniformTypeIdentifiers

/// Ein Symbol im Dock.
final class TileView: NSView {
    let item: DockItem
    private let image: NSImage?
    private let stackImage: NSImage?
    private let orientation: DockOrientation
    private let showIndicator: Bool
    private let onHover: (TileView?) -> Void
    /// Meldungen der Maus; bei Vergrößerung bestimmt stattdessen das Dock selbst, welches Symbol gemeint ist.
    var tracksHover = true
    /// Lage auf dem Bildschirm ohne Vergrößerung. Menüs und Ordner setzen hier an, weil das Symbol dann wieder schrumpft.
    var restFrame = CGRect.zero
    /// Wie `restFrame`, aber so hoch wie das vergrößerte Symbol.
    var hoverFrame = CGRect.zero
    /// Ob die Maus gerade auf diesem Symbol steht, auch nach einem Neuaufbau des Docks.
    var isUnderMouse: () -> Bool = { false }
    /// Größte Kantenlänge bei Vergrößerung.
    var largeSide: CGFloat = 0
    private lazy var largeImage = image?.rasterized(side: Int(largeSide * 2)).map { bitmap in
        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)
        return image
    }
    /// Solange ein Menü offen ist, bleibt das Dock stehen.
    private(set) static var isMenuOpen = false
    private var pressed = false { didSet { needsDisplay = true } }
    private var dropFiles: [URL] = []
    private var dropModifiers: NSEvent.ModifierFlags = []
    private var dropAction: FileDrop.Action? { didSet { if dropAction != oldValue { needsDisplay = true } } }

    init(item: DockItem, frame: NSRect, orientation: DockOrientation, showIndicator: Bool,
         onHover: @escaping (TileView?) -> Void) {
        self.item = item
        self.orientation = orientation
        self.showIndicator = showIndicator
        self.onHover = onHover
        stackImage = FolderStacks.shared.image(for: item)
        image = stackImage ?? Self.icon(for: item)
        super.init(frame: frame)
        guard isClickable else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(item.title)
        setAccessibilityValue(item.badge)
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    private var isClickable: Bool {
        switch item.kind {
        case .separator, .spacer: false
        default: true
        }
    }

    private static func icon(for item: DockItem) -> NSImage? {
        switch item.kind {
        case .separator, .spacer: nil
        case .trash(let full): NSImage(named: full ? NSImage.trashFullName : NSImage.trashEmptyName)
        case .app where CalendarIcon.matches(item.url):
            CalendarIcon.image() ?? NSWorkspace.shared.icon(forFile: item.url!.path)
        case .link: NSWorkspace.shared.icon(for: .internetLocation)
        default: item.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
    }

    private var isMagnified: Bool {
        orientation == .bottom ? bounds.width > restFrame.width + 0.5 : bounds.height > restFrame.height + 0.5
    }

    override func draw(_ dirtyRect: NSRect) {
        if item.kind == .separator { drawSeparator(); return }
        if case .window(let id, _, _) = item.kind { drawWindow(MinimizedWindows.shared.images[id]); return }
        guard let image else { return }

        // Das echte Dock zeichnet Icons etwas kleiner als die Kachel (gemessen).
        let side = (orientation == .bottom ? bounds.width : bounds.height) * (stackImage == nil ? 0.94 : 1)
        let rect = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSGraphicsContext.current?.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
        (isMagnified ? largeImage ?? image : image).draw(in: rect)
        if pressed || dropAction != nil {
            NSColor.black.withAlphaComponent(0.4).setFill()
            rect.fill(using: .sourceAtop)
        }
        NSGraphicsContext.current?.cgContext.endTransparencyLayer()

        if showIndicator, item.kind == .app(running: true) { drawIndicator() }
        if let badge = item.badge { drawBadge(badge) }
    }

    /// Miniaturbild mit kleinem App-Icon unten rechts; ohne Bild nur das App-Icon.
    private func drawWindow(_ thumbnail: NSImage?) {
        let tile = orientation == .bottom ? bounds.width : bounds.height
        let context = NSGraphicsContext.current
        context?.imageInterpolation = .high
        context?.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
        let picture = thumbnail ?? image ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        if let picture, picture.size.width > 0, picture.size.height > 0 {
            let scale = tile * 0.92 / max(picture.size.width, picture.size.height)
            let size = NSSize(width: picture.size.width * scale, height: picture.size.height * scale)
            picture.draw(in: NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                                    width: size.width, height: size.height))
        }
        if thumbnail != nil, let image {
            let side = tile * 0.42
            image.draw(in: NSRect(x: bounds.midX + tile / 2 - side, y: bounds.midY - tile * 0.42, width: side, height: side))
        }
        if pressed || dropAction != nil {
            NSColor.black.withAlphaComponent(0.4).setFill()
            bounds.fill(using: .sourceAtop)
        }
        context?.cgContext.endTransparencyLayer()
    }

    private func drawIndicator() {
        let size: CGFloat = 4, inset: CGFloat = 4
        let origin = switch orientation {
        case .bottom: NSPoint(x: bounds.midX - size / 2, y: inset)
        case .left: NSPoint(x: inset, y: bounds.midY - size / 2)
        case .right: NSPoint(x: bounds.maxX - inset - size, y: bounds.midY - size / 2)
        }
        NSColor.labelColor.setFill()
        NSBezierPath(ovalIn: NSRect(origin: origin, size: NSSize(width: size, height: size))).fill()
    }

    /// Maße am Original gemessen: rechts verankert, wächst nach links, lange Texte in der Mitte gekürzt.
    private func drawBadge(_ badge: String) {
        let tile = orientation == .bottom ? bounds.width : bounds.height
        let height = tile * 0.375
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        style.alignment = .center
        let font = NSFont.systemFont(ofSize: height * 0.52)
        let text = NSAttributedString(string: badge, attributes: [.font: font, .foregroundColor: NSColor.white,
                                                                    .kern: -height * 0.035, .paragraphStyle: style])
        let textWidth = min(ceil(text.size().width), tile * 0.84)
        let width = max(height, textWidth + height * 0.33)
        let rect = NSRect(x: bounds.midX + tile * 0.465 - width, y: bounds.midY + tile * 0.295 - height / 2, width: width, height: height)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = height * 0.3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        NSColor(srgbRed: 1, green: 0.24, blue: 0.2, alpha: 1).setFill()  // etwas wärmer als systemRed
        NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2).fill()
        NSGraphicsContext.restoreGraphicsState()

        // Die Ziffern, nicht die Zeile, sitzen mittig.
        let baseline = rect.midY - font.capHeight / 2
        text.draw(with: NSRect(x: rect.midX - textWidth / 2, y: baseline, width: textWidth, height: 0),
                  options: [.truncatesLastVisibleLine])
    }

    private func drawSeparator() {
        NSColor.tertiaryLabelColor.setFill()
        if orientation == .bottom {
            NSRect(x: bounds.midX.rounded(), y: 7, width: 1, height: bounds.height - 14).fill()
        } else {
            NSRect(x: 7, y: bounds.midY.rounded(), width: bounds.width - 14, height: 1).fill()
        }
    }

    // MARK: Bedienung

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { if tracksHover { onHover(self) } }
    override func mouseExited(with event: NSEvent) { if tracksHover { onHover(nil) } }
    override func mouseDown(with event: NSEvent) {
        guard isClickable else { FolderPopup.closeCurrent(); return }
        if event.modifierFlags.contains(.control) { showContextMenu(); return }
        pressed = true
        // Ordner öffnen sich wie im Dock-Menü schon beim Drücken.
        if case .folder = item.kind { activate(); pressed = false }
    }
    override func mouseDragged(with event: NSEvent) {
        if case .folder = item.kind { return }
        if isClickable { pressed = bounds.contains(convert(event.locationInWindow, from: nil)) }
    }
    override func mouseUp(with event: NSEvent) {
        guard pressed else { return }
        pressed = false
        activate()
    }
    override func accessibilityPerformPress() -> Bool {
        guard isClickable else { return false }
        // Menüs blockieren; der Aufrufer soll seine Antwort sofort bekommen.
        DispatchQueue.main.async { self.activate() }
        return true
    }

    private func activate() {
        onHover(nil)
        WindowPreview.shared.dismiss(afterClickOn: isUnderMouse)
        let closed = FolderPopup.closeCurrent()
        switch item.kind {
        case .separator, .spacer:
            return
        case .app:
            guard let url = item.openURL else { return }
            // Startet die App oder holt sie nach vorn und schickt ihr wie das Dock ein "Reopen".
            NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
                if let error {
                    NSLog("DockMirror: %@ lässt sich nicht öffnen: %@", url.path, error.localizedDescription)
                    DispatchQueue.main.async { NSSound.beep() }
                }
            }
        case .folder(let order, _, let dockStyle):
            // Zweiter Klick auf denselben Ordner schließt den Fächer nur.
            guard let url = item.openURL, url != closed else { return }
            let style = FolderStyleChoice[url] ?? dockStyle
            guard style != .list, let screen = window?.screen else { showFolder(url, order); return }
            // Der Fächer braucht wie im Original ein Dock am unteren Rand.
            FolderPopup.open(url, order: order, style: orientation == .bottom ? style : .grid,
                             tile: restFrame, orientation: orientation, area: screen.visibleFrame)
        case .file, .link:
            if let url = item.openURL, !NSWorkspace.shared.open(url) { NSSound.beep() }
        case .window(_, let position, _):
            if !MinimizedWindows.restore(title: item.title, position: position) { NSSound.beep() }
        case .trash:
            if !NSWorkspace.shared.open(DockSource.trashURL) { NSSound.beep() }
        }
    }

    // MARK: Dateien ablegen

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        onHover(self)
        dropFiles = FileDrop.files(on: sender.draggingPasteboard)
        return updateDrop(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        // Kommt ständig; neu entschieden wird nur, wenn sich die Zusatztasten ändern.
        if NSEvent.modifierFlags.intersection([.option, .command]) != dropModifiers { return updateDrop(sender) }
        return dropAction.map { FileDrop.operation(for: $0, allowed: sender.draggingSourceOperationMask) } ?? []
    }

    private func updateDrop(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dropModifiers = NSEvent.modifierFlags.intersection([.option, .command])
        guard let action = FileDrop.action(for: item, files: dropFiles, modifiers: dropModifiers) else { dropAction = nil; return [] }
        let operation = FileDrop.operation(for: action, allowed: sender.draggingSourceOperationMask)
        dropAction = operation.isEmpty ? nil : action
        return operation
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { endDrop() }
    override func draggingEnded(_ sender: any NSDraggingInfo) { endDrop() }

    private func endDrop() {
        onHover(nil)
        dropAction = nil
        dropFiles = []
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let action = dropAction, !dropFiles.isEmpty else { return false }
        let files = dropFiles, item = item
        // Eine Rückfrage würde die Quelle sonst blockieren, solange sie offen ist.
        DispatchQueue.main.async { FileDrop.perform(action, files, on: item) }
        return true
    }

    // MARK: Menüs

    override func rightMouseDown(with event: NSEvent) { showContextMenu() }
    override func accessibilityPerformShowMenu() -> Bool {
        guard isClickable else { return false }
        DispatchQueue.main.async { self.showContextMenu() }
        return true
    }

    private func showContextMenu() {
        onHover(nil)
        WindowPreview.shared.dismiss(afterClickOn: isUnderMouse)
        FolderPopup.closeCurrent()
        if let menu = ContextMenu.make(for: item, open: { [self] in activate() }) { popUp(menu) }
    }

    private func showFolder(_ url: URL, _ order: FolderOrder) {
        let menu = FolderMenu(folder: url, order: order)
        menu.fill()
        popUp(menu)
    }

    /// Öffnet ein Menü neben dem Dock, ohne es zu verdecken.
    private func popUp(_ menu: NSMenu) {
        let size = ContextMenu.visibleSize(of: menu)
        let tile = restFrame
        let point = switch orientation {
        case .bottom: NSPoint(x: tile.minX, y: tile.maxY + 6 + size.height)
        case .left: NSPoint(x: tile.maxX + 6, y: tile.maxY)
        case .right: NSPoint(x: tile.minX - 6 - size.width, y: tile.maxY)
        }
        Self.isMenuOpen = true
        menu.popUp(positioning: nil, at: point, in: nil)
        Self.isMenuOpen = false
    }
}
