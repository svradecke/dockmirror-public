import AppKit
import ScreenCaptureKit

/// Fenstervorschau über einer laufenden App, solange der Mauszeiger auf ihrem Symbol oder der Vorschau steht.
final class WindowPreview: FloatingPanel {
    static let shared = WindowPreview()

    private static let key = "windowPreview"
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            if !newValue { shared.dismiss() }
        }
    }

    struct Target {
        var app: URL
        var tile: CGRect
        var isUnderMouse: () -> Bool
        var orientation: DockOrientation
        var area: CGRect
        /// Schaltet den Namen über dem Symbol ein oder aus; Name und Vorschau stünden sonst übereinander.
        var showLabel: (Bool) -> Void
    }

    private var target: Target?
    /// Nach einem Klick auf das Symbol erst wieder zeigen, wenn die Maus es verlassen hat.
    private var suppressed: (() -> Bool)?
    private var pending: Task<Void, Never>?
    private var watch: Timer?
    private var outsideSince: Date?

    private init() {
        super.init(level: .popUpMenu)
        title = L("Fenstervorschau", "Window Preview")
        hasShadow = true
    }

    /// Der Mauszeiger steht jetzt auf dem Symbol einer laufenden App.
    func hover(_ new: Target) {
        if let suppressed, suppressed() { new.showLabel(true); return }
        suppressed = nil
        if isVisible, target?.app == new.app { target = new; return }
        new.showLabel(!isVisible)
        pending?.cancel()
        let delay = isVisible ? 150 : 400
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled, new.isUnderMouse() else { return }
            await load(new)
        }
    }

    /// Der Mauszeiger steht auf einem Symbol ohne Vorschau. Beim bloßen Überqueren auf dem Weg in die Vorschau bleibt sie offen.
    func hoverOther(isUnderMouse: @escaping () -> Bool, showLabel: @escaping (Bool) -> Void) {
        pending?.cancel()
        guard isVisible else { showLabel(true); return }
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, isUnderMouse() else { return }
            dismiss()
            showLabel(true)
        }
    }

    func dismiss(afterClickOn tile: (() -> Bool)? = nil) {
        if let tile { suppressed = tile }
        pending?.cancel()
        watch?.invalidate()
        watch = nil
        target = nil
        outsideSince = nil
        orderOut(nil)
    }

    private func load(_ new: Target) async {
        let app = new.app
        // Im Hintergrund, damit eine hängende App das Dock nicht anhält.
        let windows = await Task.detached { ContextMenu.instances(of: app).flatMap { AppWindow.list(of: $0) } }.value
        guard !Task.isCancelled else { return }
        guard !windows.isEmpty else {
            dismiss()
            new.showLabel(true)
            return
        }
        let room = switch new.orientation {
        case .bottom: CGSize(width: new.area.width - 20, height: (new.area.maxY - new.tile.maxY - 20) * 0.7)
        default: CGSize(width: (new.area.width - 20) * 0.5, height: new.area.height - 20)
        }
        let layout = PreviewLayout(count: windows.count, room: room, vertical: new.orientation != .bottom)
        let shown = Array(windows.prefix(layout.shown))
        let view = PreviewView(windows: shown, icon: NSWorkspace.shared.icon(forFile: app.path), layout: layout) { [weak self] window in
            self?.dismiss()
            // Bedienungshilfen antworten bei hängenden Apps spät.
            Task.detached { window.show() }
        }
        // Kurz auf die Bilder warten, damit nicht erst Platzhalter aufblitzen; Nachzügler kommen später dazu.
        let captures = Task { @MainActor in
            await WindowCapture.images(of: shown.map(\.id), side: layout.picture.width) { view.setImage($0, for: $1) }
        }
        let limit = Date(timeIntervalSinceNow: 0.3)
        while view.missing > 0, Date() < limit, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
        guard !Task.isCancelled, new.isUnderMouse() else { captures.cancel(); return }
        present(view, new)
    }

    private func present(_ view: PreviewView, _ new: Target) {
        let size = view.frame.size, gap: CGFloat = 8
        var origin = switch new.orientation {
        case .bottom: CGPoint(x: new.tile.midX - size.width / 2, y: new.tile.maxY + gap)
        case .left: CGPoint(x: new.tile.maxX + gap, y: new.tile.midY - size.height / 2)
        case .right: CGPoint(x: new.tile.minX - gap - size.width, y: new.tile.midY - size.height / 2)
        }
        origin.x = max(new.area.minX + 10, min(origin.x, new.area.maxX - size.width - 10))
        origin.y = max(new.area.minY + 10, min(origin.y, new.area.maxY - size.height - 10))
        target = new
        outsideSince = nil
        new.showLabel(false)
        setFrame(CGRect(origin: origin, size: size), display: false)
        glass.cornerRadius = 18
        glass.contentView = view
        orderFrontRegardless()
        guard watch == nil else { return }
        // Zuverlässiger als mouseExited, weil das Dock seine Symbole bei jeder Änderung neu aufbaut.
        watch = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.closeIfLeft() }
    }

    private func closeIfLeft() {
        guard let target else { return }
        let mouse = NSEvent.mouseLocation
        // Der Rand überbrückt die Lücke zwischen Symbol und Vorschau.
        if target.isUnderMouse() || frame.insetBy(dx: -10, dy: -10).contains(mouse) {
            outsideSince = nil
        } else if let since = outsideSince {
            if Date().timeIntervalSince(since) > 0.25 { dismiss() }
        } else {
            outsideSince = Date()
        }
    }
}

/// Anordnung der Vorschaubilder: so groß wie möglich, bei vielen Fenstern kleiner und mehrzeilig.
struct PreviewLayout: Equatable {
    static let padding: CGFloat = 10
    static let inset: CGFloat = 8
    static let titleHeight: CGFloat = 22

    var picture: CGSize
    var columns: Int
    var rows: Int
    var shown: Int

    var cell: CGSize { CGSize(width: picture.width + 2 * Self.inset, height: picture.height + Self.titleHeight + 2 * Self.inset) }
    var size: CGSize {
        CGSize(width: CGFloat(columns) * cell.width + 2 * Self.padding, height: CGFloat(rows) * cell.height + 2 * Self.padding)
    }

    init(count: Int, room: CGSize, vertical: Bool) {
        picture = .zero
        columns = 1
        rows = 1
        shown = 1
        for width in [220, 180, 140, 110] as [CGFloat] {
            picture = CGSize(width: width, height: (width * 0.64).rounded())
            let maxColumns = max(1, Int((room.width - 2 * Self.padding) / cell.width))
            let maxRows = max(1, Int((room.height - 2 * Self.padding) / cell.height))
            if vertical {
                rows = min(count, maxRows)
                columns = min(maxColumns, (count + rows - 1) / rows)
            } else {
                columns = min(count, maxColumns)
                rows = min(maxRows, (count + columns - 1) / columns)
            }
            shown = min(count, columns * rows)
            if shown == count { return }
        }
    }

    /// Zelle von oben links gezählt, in einer gespiegelten (flipped) Ansicht.
    func frame(_ index: Int) -> CGRect {
        CGRect(x: Self.padding + CGFloat(index % columns) * cell.width, y: Self.padding + CGFloat(index / columns) * cell.height,
               width: cell.width, height: cell.height)
    }
}

final class PreviewView: NSView {
    private let windows: [AppWindow]
    private let icon: NSImage
    private let layout: PreviewLayout
    private let onSelect: (AppWindow) -> Void
    private var images: [CGWindowID: NSImage] = [:]
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }

    init(windows: [AppWindow], icon: NSImage, layout: PreviewLayout, onSelect: @escaping (AppWindow) -> Void) {
        self.windows = windows
        self.icon = icon
        self.layout = layout
        self.onSelect = onSelect
        super.init(frame: CGRect(origin: .zero, size: layout.size))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    var missing: Int { windows.count - images.count }

    func setImage(_ image: NSImage, for id: CGWindowID) {
        images[id] = image
        needsDisplay = true
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .high
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor,
                                                         .paragraphStyle: style]
        for (index, window) in windows.enumerated() {
            let cell = layout.frame(index)
            if index == hovered {
                NSColor.labelColor.withAlphaComponent(0.14).setFill()
                NSBezierPath(roundedRect: cell, xRadius: 10, yRadius: 10).fill()
            }
            let box = CGRect(origin: CGPoint(x: cell.minX + PreviewLayout.inset, y: cell.minY + PreviewLayout.inset), size: layout.picture)
            if let image = images[window.id] {
                draw(image, in: box, rounded: true)
            } else {
                draw(icon, in: box.insetBy(dx: box.width * 0.3, dy: box.height * 0.2), rounded: false)
            }
            let line = CGRect(x: box.minX, y: box.maxY + 6, width: box.width, height: 16)
            (((window.isMinimized ? "↓ " : "") + window.title) as NSString).draw(in: line, withAttributes: attributes)
        }
    }

    private func draw(_ image: NSImage, in box: CGRect, rounded: Bool) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let rect = CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height)
        NSGraphicsContext.saveGraphicsState()
        if rounded { NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).addClip() }
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        guard rounded else { return }
        // Feine Kontur, damit weiße Fenster nicht im hellen Hintergrund verschwinden.
        NSColor.labelColor.withAlphaComponent(0.2).setStroke()
        NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 6, yRadius: 6).stroke(width: 0.5)
    }

    // MARK: Bedienung

    private func index(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return windows.indices.first { layout.frame($0).contains(point) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovered = index(at: event) }
    override func mouseMoved(with event: NSEvent) { hovered = index(at: event) }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func mouseDown(with event: NSEvent) { hovered = index(at: event) }
    override func mouseUp(with event: NSEvent) {
        if let index = index(at: event), index == hovered { onSelect(windows[index]) }
    }

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? {
        windows.enumerated().map { index, window in
            PressElement(window.title, frame: layout.frame(index), in: self) { [weak self] in self?.onSelect(window) }
        }
    }
}

/// Verkleinerte Bilder einzelner Fenster. Braucht die Freigabe "Bildschirmaufnahme".
enum WindowCapture {
    /// Nimmt die Fenster gleichzeitig auf und meldet jedes Bild, sobald es da ist. `side` in Punkten.
    /// Ergebnis: ob die Fensterliste gelesen werden konnte.
    @MainActor @discardableResult
    static func images(of ids: [CGWindowID], side: CGFloat, found: @escaping @MainActor (NSImage, CGWindowID) -> Void) async -> Bool {
        guard !ids.isEmpty, CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return false }
        await withTaskGroup(of: Void.self) { group in
            for window in content.windows where ids.contains(window.windowID) {
                group.addTask { @MainActor in
                    if !Task.isCancelled, let image = await image(of: window, side: side) { found(image, window.windowID) }
                }
            }
        }
        return true
    }

    private static func image(of window: SCWindow, side: CGFloat) async -> NSImage? {
        let size = window.frame.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, side / max(size.width, size.height)) * 2  // Retina
        let config = SCStreamConfiguration()
        config.width = max(1, Int(size.width * scale))
        config.height = max(1, Int(size.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
            return NSImage(cgImage: image, size: .zero)
        }
        let id = window.windowID
        return await Task.detached { SpaceWindows.image(of: id) }.value.map { NSImage(cgImage: $0, size: .zero) }
    }
}

private extension NSBezierPath {
    func stroke(width: CGFloat) {
        lineWidth = width
        stroke()
    }
}
