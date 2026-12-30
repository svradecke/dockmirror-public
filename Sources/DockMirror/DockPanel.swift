import AppKit

/// Schwebendes Fenster, das nie den Fokus nimmt.
class FloatingPanel: NSPanel {
    let glass = NSGlassEffectView()

    init(level: NSWindow.Level) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        contentView = glass
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Das Dock darf bis an den Rand, ohne dass AppKit es verschiebt.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Inhalt des Dock-Fensters; meldet, wenn die Maus hineinkommt.
private final class BarView: NSView {
    var onEnter: () -> Void = {}
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingAreas.isEmpty {
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
    }
    override func mouseEntered(with event: NSEvent) { onEnter() }
}

/// Das gespiegelte Dock auf einem Bildschirm.
final class DockPanel: FloatingPanel {
    private let label = LabelPanel()
    private let bar = BarView()
    private var tiles: [TileView] = []
    private var orientation = DockOrientation.bottom
    private var area = ScreenArea(id: 0, frame: .zero, top: 0)
    private var layout = DockLayout(items: [], preferredTile: 48, available: 1000)
    /// Lage des Docks auf dem Bildschirm, sichtbar und ohne Vergrößerung.
    private var barFrame = CGRect.zero
    private var hovered: TileView?

    // Bewegung: 0 bis 1, `target` ist das Ziel.
    private var magnification = Magnification(tile: 1, large: 1, start: 0, end: 0, room: 0)
    private var strength: CGFloat = 0
    private var hidden: CGFloat = 0
    private var hiddenTarget: CGFloat = 0
    /// Stelle der stärksten Vergrößerung, gemessen im Dock ohne Vergrößerung.
    private var focus: CGFloat = 0
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0

    // Automatisches Ausblenden
    private var edgeTimer: Timer?
    private var revealDelay = 0.2
    private var waitingSince: Date?

    init() {
        super.init(level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow))))
        title = "DockMirror"
        glass.style = .clear
        contentView = bar
        bar.addSubview(glass)
        bar.onEnter = { [weak self] in self?.startMoving() }
    }

    func show(items: [DockItem], prefs: DockPrefs, on screen: ScreenArea) {
        label.orderOut(nil)
        hovered = nil
        orientation = prefs.orientation
        area = screen
        let horizontal = orientation == .bottom
        layout = DockLayout(items: items, preferredTile: prefs.tileSize,
                            available: horizontal ? screen.frame.width : screen.top - screen.frame.minY)
        barFrame = layout.barFrame(on: screen.frame, below: screen.top, orientation: orientation)
        let room = horizontal ? min(barFrame.minX - screen.frame.minX, screen.frame.maxX - barFrame.maxX)
            : min(barFrame.minY - screen.frame.minY, screen.top - barFrame.maxY)
        magnification = Magnification(tile: layout.tile, large: prefs.largeSize ?? layout.tile,
                                      start: horizontal ? barFrame.minX : barFrame.minY, end: horizontal ? barFrame.maxX : barFrame.maxY, room: room)
        let isMagnifying = magnification.gain > 0

        tiles.forEach { $0.removeFromSuperview() }
        tiles = zip(items, restFrames()).map { item, frame in
            let tile = TileView(item: item, frame: NSRect(origin: .zero, size: frame.size), orientation: orientation,
                                showIndicator: prefs.showIndicators) { [weak self] in self?.hover($0) }
            tile.tracksHover = !isMagnifying
            tile.largeSide = layout.tile * (1 + magnification.gain)
            tile.restFrame = frame
            tile.hoverFrame = raised(frame)
            // Über den Eintrag statt über die Ansicht, weil das Dock seine Symbole bei jeder Änderung neu aufbaut.
            tile.isUnderMouse = { [weak self] in
                guard let self, let tile = tiles.first(where: { $0.item.openURL == item.openURL && $0.item.title == item.title }) else { return false }
                return currentFrame(tile).insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
            }
            bar.addSubview(tile)
            return tile
        }
        glass.cornerRadius = layout.thickness * 0.36
        // Klares Glas allein ist dunkler als das echte Dock.
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        glass.tintColor = dark ? nil : NSColor.white.withAlphaComponent(0.4)

        setAutohide(prefs.autohide, delay: prefs.autohideDelay)
        arrange()
        if hidden < 1 { orderFrontRegardless() }
        startMoving()
    }

    /// Holt das Dock zurück, falls ein anderes Programm es verschoben hat.
    func keepInPlace() {
        if link == nil, hidden == 0 { arrange() }
    }

    func dismiss() {
        label.orderOut(nil)
        edgeTimer?.invalidate()
        link?.invalidate()
        close()
    }

    // MARK: Anordnung

    private func restFrames() -> [CGRect] {
        var offset = DockLayout.endPadding
        return layout.lengths.map { length in
            defer { offset += length }
            return orientation == .bottom
                ? CGRect(x: barFrame.minX + offset, y: barFrame.minY, width: length, height: layout.thickness)
                : CGRect(x: barFrame.minX, y: barFrame.maxY - offset - length, width: layout.thickness, height: length)
        }
    }

    /// Dehnt eine Fläche auf die Höhe vergrößerter Symbole.
    private func raised(_ frame: CGRect) -> CGRect {
        var frame = frame
        let extra = layout.tile * magnification.gain
        switch orientation {
        case .bottom: frame.size.height += extra
        case .left: frame.size.width += extra
        case .right: frame.origin.x -= extra; frame.size.width += extra
        }
        return frame
    }

    /// Dehnt eine Fläche bis an den Bildschirmrand.
    private func toEdge(_ frame: CGRect) -> CGRect {
        let gap = DockLayout.edgeGap + 1
        return switch orientation {
        case .bottom: CGRect(x: frame.minX, y: frame.minY - gap, width: frame.width, height: frame.height + gap)
        case .left: CGRect(x: frame.minX - gap, y: frame.minY, width: frame.width + gap, height: frame.height)
        case .right: CGRect(x: frame.minX, y: frame.minY, width: frame.width + gap, height: frame.height)
        }
    }

    private var easedStrength: CGFloat { strength * strength * (3 - 2 * strength) }

    /// Strecke entlang des Docks, vom ersten Symbol aus gezählt, mit Vergrößerung.
    private func stretched(_ frame: CGRect) -> CGRect {
        guard strength > 0 else { return frame }
        var frame = frame
        if orientation == .bottom {
            let start = magnification.position(frame.minX, focus: focus, strength: easedStrength)
            frame.size.width = magnification.position(frame.maxX, focus: focus, strength: easedStrength) - start
            frame.origin.x = start
        } else {
            let start = magnification.position(frame.minY, focus: focus, strength: easedStrength)
            frame.size.height = magnification.position(frame.maxY, focus: focus, strength: easedStrength) - start
            frame.origin.y = start
        }
        return frame
    }

    private func currentFrame(_ tile: TileView) -> CGRect {
        var frame = stretched(tile.restFrame)
        guard tile.item.kind != .separator else { return frame }
        // Das Symbol wächst vom Bildschirmrand weg.
        let along = orientation == .bottom ? frame.width / tile.restFrame.width : frame.height / tile.restFrame.height
        let extra = layout.tile * (along - 1)
        switch orientation {
        case .bottom: frame.size.height += extra
        case .left: frame.size.width += extra
        case .right: frame.origin.x -= extra; frame.size.width += extra
        }
        return frame
    }

    /// Setzt Fenster, Glas und Symbole an ihre aktuelle Stelle.
    private func arrange() {
        var canvas = barFrame
        if strength > 0 || hidden > 0 {
            // In Bewegung reicht das Fenster so weit wie nötig, aber nie auf einen Nachbarbildschirm.
            canvas = toEdge(raised(orientation == .bottom ? barFrame.insetBy(dx: -magnification.overhang, dy: 0)
                                                           : barFrame.insetBy(dx: 0, dy: -magnification.overhang)))
            canvas = canvas.intersection(area.frame)
        }
        let eased = hidden * hidden * (3 - 2 * hidden)
        let away = eased * (layout.thickness + DockLayout.edgeGap + 1)
        let shift = switch orientation {
        case .bottom: CGPoint(x: 0, y: -away)
        case .left: CGPoint(x: -away, y: 0)
        case .right: CGPoint(x: away, y: 0)
        }
        func local(_ frame: CGRect) -> CGRect { frame.offsetBy(dx: shift.x - canvas.minX, dy: shift.y - canvas.minY) }
        if self.frame != canvas { setFrame(canvas, display: false) }
        glass.frame = local(stretched(barFrame))
        for tile in tiles {
            let frame = local(currentFrame(tile))
            if tile.frame != frame { tile.frame = frame }
        }
    }

    // MARK: Bewegung

    private func startMoving() {
        guard link == nil, let screen = NSScreen.screens.first(where: {
            $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == area.id
        }) else { return }
        lastTick = 0
        link = screen.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    private var isBusy: Bool { FolderPopup.isOpen || TileView.isMenuOpen }

    private func isInside(_ point: CGPoint) -> Bool {
        toEdge(stretched(barFrame)).contains(point) || (strength > 0 && tiles.contains { currentFrame($0).contains(point) })
    }

    @objc private func tick(_ sender: CADisplayLink) {
        let step = lastTick == 0 ? 1.0 / 60 : min(0.05, sender.timestamp - lastTick)
        lastTick = sender.timestamp
        let position = NSEvent.mouseLocation
        let inside = isInside(position), pressed = NSEvent.pressedMouseButtons != 0
        let old = (strength, hidden, focus)

        if !pressed || isBusy {
            let active = magnification.gain > 0 && inside && !isBusy && hiddenTarget == 0
            strength = active ? min(1, strength + step / 0.15) : max(0, strength - step / 0.15)
            // Beim Verlassen schrumpft das Dock um die letzte Stelle herum.
            if active { focus = magnification.focus(at: orientation == .bottom ? position.x : position.y, strength: easedStrength) }
        }
        hidden = hiddenTarget > hidden ? min(1, hidden + step / 0.25) : max(hiddenTarget, hidden - step / 0.25)
        if old.0 != strength || old.1 != hidden || (strength > 0 && old.2 != focus) { arrange() }

        if magnification.gain > 0, !pressed {
            let tile = inside && !isBusy && hidden == 0 ? tiles.first { toEdge(currentFrame($0)).contains(position) } : nil
            if tile !== hovered { hover(tile) } else if let tile { label.move(beside: currentFrame(tile)) }
        }
        if hidden == 1 { orderOut(nil) }
        if hidden == hiddenTarget, strength == 0, !inside || magnification.gain == 0 {
            link?.invalidate()
            link = nil
        }
    }

    // MARK: Automatisches Ausblenden

    private func setAutohide(_ on: Bool, delay: Double) {
        revealDelay = delay
        guard on != (edgeTimer != nil) else { return }
        edgeTimer?.invalidate()
        edgeTimer = nil
        waitingSince = nil
        guard on else { hidden = min(hidden, 0.999); hiddenTarget = 0; return }
        // Abfragen statt Mitlesen aller Mausbewegungen: kostet fast nichts und klappt auch beim Ziehen von Dateien.
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.checkEdge() }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        edgeTimer = timer
    }

    private func checkEdge() {
        let point = NSEvent.mouseLocation
        let wantsChange: Bool
        if hiddenTarget == 1 {
            let atEdge = switch orientation {
            case .bottom: point.y <= area.frame.minY + 2 && point.y >= area.frame.minY - 1 && point.x >= barFrame.minX && point.x <= barFrame.maxX
            case .left: point.x <= area.frame.minX + 2 && point.x >= area.frame.minX - 1 && point.y >= barFrame.minY && point.y <= barFrame.maxY
            case .right: point.x >= area.frame.maxX - 2 && point.x <= area.frame.maxX + 1 && point.y >= barFrame.minY && point.y <= barFrame.maxY
            }
            wantsChange = atEdge
        } else {
            wantsChange = !isInside(point) && !isBusy && !WindowPreview.shared.isVisible
        }
        guard wantsChange else { waitingSince = nil; return }
        let since = waitingSince ?? Date()
        waitingSince = since
        guard Date().timeIntervalSince(since) >= (hiddenTarget == 1 ? revealDelay : 0.3) else { return }
        waitingSince = nil
        hiddenTarget = 1 - hiddenTarget
        if hiddenTarget == 1 { hover(nil) } else { orderFrontRegardless() }
        startMoving()
    }

    // MARK: Name und Vorschau

    private func hover(_ tile: TileView?) {
        hovered = tile
        guard let tile, !tile.item.title.isEmpty else {
            label.orderOut(nil)
            // Ein wartendes oder offenes Vorschaufenster schließt sich selbst, sobald die Maus weg ist.
            return
        }
        let showLabel = { [weak self, weak tile] (visible: Bool) in
            guard let self, let tile else { return }
            if visible, hovered === tile { label.show(tile.item.title, beside: currentFrame(tile), orientation: orientation, within: area.frame) }
            else if !visible { label.orderOut(nil) }
        }
        if tile.item.kind == .app(running: true), let app = tile.item.openURL, let screen,
           WindowPreview.isEnabled, NSEvent.pressedMouseButtons == 0, AXIsProcessTrusted(), !FolderPopup.isOpen {
            WindowPreview.shared.hover(.init(app: app, tile: tile.hoverFrame, isUnderMouse: tile.isUnderMouse, orientation: orientation, area: screen.visibleFrame, showLabel: showLabel))
        } else {
            WindowPreview.shared.hoverOther(isUnderMouse: tile.isUnderMouse, showLabel: showLabel)
        }
    }
}

/// Name über dem Symbol unter dem Mauszeiger.
final class LabelPanel: FloatingPanel {
    private let text = NSTextField(labelWithString: "")
    private var orientation = DockOrientation.bottom
    private var area: NSRect?

    init() {
        super.init(level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1))
        ignoresMouseEvents = true
        text.font = .systemFont(ofSize: 13)
    }

    func show(_ title: String, beside tile: NSRect, orientation: DockOrientation, within area: NSRect?) {
        text.stringValue = title
        text.sizeToFit()
        let size = NSSize(width: ceil(text.frame.width) + 20, height: ceil(text.frame.height) + 8)
        self.orientation = orientation
        self.area = area
        setFrame(NSRect(origin: origin(size, beside: tile), size: size), display: false)

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        text.setFrameOrigin(NSPoint(x: 10, y: 4))
        content.addSubview(text)
        glass.cornerRadius = size.height / 2
        glass.contentView = content
        orderFrontRegardless()
    }

    /// Folgt einem Symbol, das gerade wächst oder schrumpft.
    func move(beside tile: NSRect) {
        if isVisible { setFrameOrigin(origin(frame.size, beside: tile)) }
    }

    private func origin(_ size: NSSize, beside tile: NSRect) -> NSPoint {
        var origin = switch orientation {
        case .bottom: NSPoint(x: tile.midX - size.width / 2, y: tile.maxY + 8)
        case .left: NSPoint(x: tile.maxX + 8, y: tile.midY - size.height / 2)
        case .right: NSPoint(x: tile.minX - 8 - size.width, y: tile.midY - size.height / 2)
        }
        if let area { origin.x = min(max(origin.x, area.minX + 4), area.maxX - size.width - 4) }
        return origin
    }
}
