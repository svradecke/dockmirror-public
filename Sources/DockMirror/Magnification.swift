import AppKit

/// Eigene Wahl für eine Dock-Eigenschaft; ohne Eintrag gilt die Einstellung des echten Docks.
enum DockChoice: String {
    case magnification = "magnificationChoice", autohide = "autohideChoice"

    var value: Bool? {
        get { UserDefaults.standard.object(forKey: rawValue) as? Bool }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue) }
    }
}

/// Vergrößerung entlang des Docks. Das Dock wächst wie das Original nach beiden Seiten gleich weit.
struct Magnification: Equatable {
    /// Zusätzliche Größe unter der Maus: 1 heißt doppelt so groß.
    var gain: CGFloat
    /// So weit neben der Maus wirkt die Vergrößerung noch.
    var reach: CGFloat
    /// Anfang und Ende des Docks ohne Vergrößerung.
    var start: CGFloat
    var end: CGFloat

    /// `room`: Platz zwischen Dock-Ende und Bildschirmrand.
    init(tile: CGFloat, large: CGFloat, start: CGFloat, end: CGFloat, room: CGFloat) {
        reach = tile * 3
        gain = max(0, min(large / tile - 1, 2 * room / reach))
        self.start = start
        self.end = end
    }

    /// Um so viel wächst das Dock höchstens an jedem Ende.
    var overhang: CGFloat { gain * reach / 2 }

    private func push(_ point: CGFloat, _ focus: CGFloat) -> CGFloat {
        let distance = min(max(point - focus, -reach), reach)
        return gain * (distance / 2 + reach / (2 * .pi) * sin(.pi * distance / reach))
    }

    /// Neue Stelle eines Punktes, der ohne Vergrößerung bei `point` liegt. `focus` ist die größte Stelle, ebenfalls ohne Vergrößerung.
    func position(_ point: CGFloat, focus: CGFloat, strength: CGFloat) -> CGFloat {
        point + strength * (push(point, focus) - (push(start, focus) + push(end, focus)) / 2)
    }

    /// Die Stelle im Dock, die vergrößert genau unter der Maus liegt.
    func focus(at mouse: CGFloat, strength: CGFloat) -> CGFloat {
        var low = start, high = end
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if position(middle, focus: middle, strength: strength) < mouse { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }
}

extension NSImage {
    /// Festes Bild in der Größe `side` x `side` Pixel; schneller zu skalieren als ein Systemsymbol.
    func rasterized(side: Int) -> NSBitmapImageRep? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .displayP3),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }
}
