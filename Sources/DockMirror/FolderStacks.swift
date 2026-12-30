import AppKit
import QuickLookThumbnailing

/// Stapelbilder für Dock-Ordner: die ersten drei Dateien hintereinander, wie im echten Dock.
final class FolderStacks {
    static let shared = FolderStacks()

    var onChange: () -> Void = {}

    struct Stack {
        var modified: Date?
        var signature: [String] = []
        var image: CGImage?
    }
    private struct Entry {
        var stack = Stack()
        var version = 0
        var checked = Date.distantPast
        var busy = false
    }
    private var entries: [String: Entry] = [:]

    /// Stößt bei Bedarf eine Aktualisierung an und vermerkt den Bildstand, damit das Dock Änderungen erkennt.
    func annotate(_ items: [DockItem]) -> [DockItem] {
        items.map { item in
            guard case .folder(let order, stack: true, _) = item.kind, let url = item.url else { return item }
            update(url, order)
            var item = item
            item.iconVersion = entries[Self.key(url, order)]?.version ?? 0
            return item
        }
    }

    func image(for item: DockItem) -> NSImage? {
        guard case .folder(let order, stack: true, _) = item.kind, let url = item.url,
              let image = entries[Self.key(url, order)]?.stack.image else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }

    private static func key(_ url: URL, _ order: FolderOrder) -> String { "\(order.rawValue):\(url.path)" }

    private func update(_ url: URL, _ order: FolderOrder) {
        let key = Self.key(url, order)
        var entry = entries[key] ?? Entry()
        guard !entry.busy else { return }
        entry.busy = true
        entries[key] = entry
        let old = entry.stack
        // Geänderte Dateiinhalte ändern das Datum des Ordners nicht, deshalb jede Minute trotzdem nachsehen.
        let force = entry.checked.timeIntervalSinceNow < -60

        // Im Hintergrund, weil externe Platten und die Rückfrage nach Zugriff lange blockieren können.
        Task.detached(priority: .utility) {
            let new = await Self.load(url, order: order, old: old, force: force)
            await MainActor.run {
                self.entries[key]?.busy = false
                if force { self.entries[key]?.checked = Date() }
                guard let new else { return }
                self.entries[key]?.stack = new
                if new.signature != old.signature {
                    self.entries[key]?.version += 1
                    self.onChange()
                }
            }
        }
    }

    /// Liefert nil, wenn sich nichts geändert hat. Leere oder nicht lesbare Ordner haben kein Bild.
    static func load(_ folder: URL, order: FolderOrder, old: Stack, force: Bool) async -> Stack? {
        let modified = try? FileManager.default.attributesOfItem(atPath: folder.path)[.modificationDate] as? Date
        if !force, modified != nil, modified == old.modified { return nil }
        guard let files = try? FolderMenu.contents(of: folder, order: order).prefix(3), !files.isEmpty else {
            return Stack()
        }
        var stack = old
        stack.modified = modified
        stack.signature = files.map { file in
            let date = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
            return "\(file.path)|\(date?.timeIntervalSince1970 ?? 0)"
        }
        guard stack.signature != old.signature else { return stack }
        var pictures: [CGImage] = []
        for file in files { if let picture = await thumbnail(file) { pictures.append(trimmed(picture)) } }
        stack.image = compose(pictures)
        return stack
    }

    // MARK: Zeichnen

    private static let side = 256

    static func thumbnail(_ file: URL) async -> CGImage? {
        let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: side, height: side), scale: 1,
                                                   representationTypes: .thumbnail)
        request.iconMode = true  // mit Eselsohr wie im Dock
        if let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { return result.cgImage }
        return finderIcon(file)
    }

    private static func finderIcon(_ file: URL) -> CGImage? {
        var rect = CGRect(x: 0, y: 0, width: side, height: side)
        return NSWorkspace.shared.icon(forFile: file.path).cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// Sofort verfügbares Symbol, bis die Vorschau geladen ist.
    static func icon(_ file: URL) -> CGImage? { finderIcon(file).map(trimmed) }

    private static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        return context
    }

    /// Schneidet durchsichtige Ränder ab, damit alle Dateien gleich groß im Stapel liegen.
    static func trimmed(_ image: CGImage) -> CGImage {
        let width = image.width, height = image.height
        guard let context = canvas(width, height) else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return image }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 127 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX else { return image }
        return image.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) ?? image
    }

    /// Vorderstes Bild zuerst. Verhältnisse am echten Dock gemessen, bezogen auf die Kachelbreite.
    static func compose(_ pictures: [CGImage]) -> CGImage? {
        guard !pictures.isEmpty, let context = canvas(side, side) else { return nil }
        let tile = CGFloat(side)
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: CGColor(gray: 0, alpha: 0.35))
        for (index, picture) in pictures.enumerated().reversed() {
            let depth = CGFloat(index)
            let box = tile * 0.765 * (1 - 0.1 * depth)
            let scale = box / CGFloat(max(picture.width, picture.height))
            let size = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
            let midY = tile * (0.5 - 0.044 + 0.086 * depth)
            context.draw(picture, in: CGRect(x: (tile - size.width) / 2, y: midY - size.height / 2,
                                             width: size.width, height: size.height))
        }
        return context.makeImage()
    }
}
