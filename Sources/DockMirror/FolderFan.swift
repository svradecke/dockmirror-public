import AppKit

/// Maße des Fächers, am echten Dock gemessen. Eintrag 0 liegt direkt über dem Dock.
enum FanLayout {
    static let pitch: CGFloat = 64
    static let icon: CGFloat = 56
    static let labelGap: CGFloat = 37
    static let labelHeight: CGFloat = 26
    static let firstCenter: CGFloat = 40
    static let maxFiles = 10

    static func offset(_ index: Int) -> CGPoint {
        let n = CGFloat(index)
        return CGPoint(x: 1.1 * n + 0.74 * n * n, y: firstCenter + pitch * n)
    }

    /// Neigung im Uhrzeigersinn, passend zur Krümmung.
    static func angle(_ index: Int) -> CGFloat { atan((1.1 + 1.48 * CGFloat(index)) / pitch) }

    /// So viele Dateien passen über das Dock; ein Platz bleibt für den Finder-Eintrag.
    static func fileCount(total: Int, height: CGFloat) -> Int {
        max(0, min(total, maxFiles, Int((height - firstCenter - icon / 2) / pitch)))
    }
}

final class FanView: NSView {
    struct Entry {
        var title: String
        var url: URL
        /// nil: runder Finder-Pfeil
        var image: CGImage?
    }

    /// Punkt der Dock-Oberkante in Koordinaten dieser Ansicht.
    var origin = CGPoint.zero
    private var entries: [Entry]
    private let labels: [NSAttributedString]
    private var progress: CGFloat = 1
    private var started: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var pressed: Int? { didSet { if pressed != oldValue { needsDisplay = true } } }

    init(entries: [Entry]) {
        self.entries = entries
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        labels = entries.map {
            NSAttributedString(string: $0.title, attributes: [.font: NSFont.systemFont(ofSize: 13), .paragraphStyle: style,
                                                              .foregroundColor: NSColor.labelColor])
        }
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    // MARK: Geometrie

    private func labelRect(_ index: Int) -> CGRect {
        let width = min(320, ceil(labels[index].size().width)) + 24
        return CGRect(x: -FanLayout.labelGap - width, y: -FanLayout.labelHeight / 2, width: width, height: FanLayout.labelHeight)
    }

    private var iconRect: CGRect {
        CGRect(x: -FanLayout.icon / 2, y: -FanLayout.icon / 2, width: FanLayout.icon, height: FanLayout.icon)
    }

    /// Von den Koordinaten eines Eintrags (Mitte des Icons ist 0,0) zur Ansicht.
    private func transform(_ index: Int, progress: CGFloat = 1) -> CGAffineTransform {
        let offset = FanLayout.offset(index)
        return CGAffineTransform(translationX: origin.x + offset.x * progress, y: origin.y + offset.y * progress)
            .rotated(by: -FanLayout.angle(index) * progress)
    }

    /// Platzbedarf relativ zu `origin`, mit Rand für Schatten.
    var requiredBounds: CGRect {
        entries.indices.reduce(CGRect(x: -FanLayout.icon / 2, y: 0, width: FanLayout.icon, height: 1)) { result, index in
            let relative = transform(index).concatenating(CGAffineTransform(translationX: -origin.x, y: -origin.y))
            return result.union(labelRect(index).union(iconRect).applying(relative))
        }.insetBy(dx: -12, dy: -12).integral
    }

    private func entry(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return entries.indices.first { index in
            let local = point.applying(transform(index).inverted())
            return labelRect(index).contains(local) || iconRect.contains(local)
        }
    }

    // MARK: Darstellung

    func setImage(_ image: CGImage, at index: Int) {
        entries[index].image = image
        needsDisplay = true
    }

    /// Klappt den Fächer aus dem Dock heraus auf.
    func unfold() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        progress = 0
        started = CACurrentMediaTime()
        link = displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func step() {
        let t = min(1, (CACurrentMediaTime() - started) / 0.18)
        progress = 1 - pow(1 - t, 3)
        needsDisplay = true
        if t >= 1 || window == nil { link?.invalidate(); link = nil }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .high
        context.setAlpha(progress)
        for index in entries.indices.reversed() {
            context.saveGState()
            context.concatenate(transform(index, progress: progress))
            context.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: CGColor(gray: 0, alpha: 0.35))
            drawIcon(index, context)
            drawLabel(index, context)
            context.restoreGState()
        }
    }

    private func drawIcon(_ index: Int, _ context: CGContext) {
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        if let image = entries[index].image {
            let scale = FanLayout.icon / CGFloat(max(image.width, image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            context.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        } else {
            NSColor(white: 0.9, alpha: 1).setFill()
            NSBezierPath(ovalIn: iconRect).fill()
            let config = NSImage.SymbolConfiguration(pointSize: 24, weight: .regular)
                .applying(.init(paletteColors: [NSColor(white: 0.4, alpha: 1)]))
            if let arrow = NSImage(systemSymbolName: "arrowshape.turn.up.right.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                arrow.draw(in: CGRect(x: -arrow.size.width / 2, y: -arrow.size.height / 2, width: arrow.size.width, height: arrow.size.height))
            }
        }
        if pressed == index {
            NSColor.black.withAlphaComponent(0.4).setFill()
            iconRect.insetBy(dx: -2, dy: -2).fill(using: .sourceAtop)
        }
        context.endTransparencyLayer()
    }

    private func drawLabel(_ index: Int, _ context: CGContext) {
        let rect = labelRect(index), active = hovered == index
        (active ? NSColor.controlAccentColor : .windowBackgroundColor).setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        let text = NSMutableAttributedString(attributedString: labels[index])
        if active { text.addAttribute(.foregroundColor, value: NSColor.white, range: NSRange(location: 0, length: text.length)) }
        let height = ceil(text.size().height)
        text.draw(with: CGRect(x: rect.minX + 12, y: rect.midY - height / 2, width: rect.width - 24, height: height),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    // MARK: Bedienung

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { hovered = entry(at: event) }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func mouseDown(with event: NSEvent) {
        pressed = entry(at: event)
        if pressed == nil { FolderPopup.closeCurrent() }
    }
    override func mouseUp(with event: NSEvent) {
        guard let index = pressed else { return }
        pressed = nil
        if entry(at: event) == index { open(index) }
    }

    private func open(_ index: Int) {
        FolderPopup.openAndClose(entries[index].url)
    }

    override func accessibilityChildren() -> [Any]? {
        entries.indices.map { index in
            PressElement(entries[index].title, frame: labelRect(index).union(iconRect).applying(transform(index)), in: self) { [weak self] in
                self?.open(index)
            }
        }
    }
}
