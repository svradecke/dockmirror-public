import AppKit
import ApplicationServices

// Einzige Möglichkeit, ein Bedienungshilfen-Fenster seinem Bild zuzuordnen; nicht öffentlich dokumentiert.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Die im echten Dock abgelegten Fenster samt Miniaturbildern.
/// Braucht die Freigabe "Bedienungshilfen", für die Bilder zusätzlich "Bildschirmaufnahme".
final class MinimizedWindows {
    static let shared = MinimizedWindows()

    var onChange: () -> Void = {}
    private(set) var images: [CGWindowID: NSImage] = [:]

    private struct Window { var title: String; var id: CGWindowID; var app: URL? }
    private var titles: [String] = []
    private var matches: [Window?] = []
    private var searchUntil = Date.distantPast
    private var requested: Set<CGWindowID> = []

    func items(_ tiles: [DockTile]) -> [DockItem] {
        let current = Self.windowTiles(tiles).map(\.title)
        if current != titles {
            titles = current
            matches = Array(repeating: nil, count: current.count)
            searchUntil = Date(timeIntervalSinceNow: 15)
        }
        if matches.contains(where: { $0 == nil }), Date() < searchUntil {
            // Fenster aller Apps nur bei Änderungen abfragen; während der Animation fehlt manchmal noch eins.
            let windows = Self.minimizedWindows()
            matches = Self.match(titles, to: windows.map(\.title)).map { $0.map { windows[$0] } }
        }
        let ids = Set(matches.compactMap { $0?.id })
        images = images.filter { ids.contains($0.key) }
        requested.formIntersection(ids)
        capture(ids.subtracting(requested))
        return zip(titles, matches).enumerated().map { index, pair in
            let id = pair.1?.id ?? 0
            return DockItem(kind: .window(id: id, position: index, hasImage: images[id] != nil),
                            title: pair.0, url: pair.1?.app)
        }
    }

    /// Holt das Fenster zurück, indem das zugehörige Symbol im echten Dock gedrückt wird.
    static func restore(title: String, position: Int) -> Bool {
        let tiles = windowTiles(DockTile.all())
        let tile = tiles.indices.contains(position) && tiles[position].title == title
            ? tiles[position] : tiles.first { $0.title == title }
        guard let tile else { return false }
        return AXUIElementPerformAction(tile.element, kAXPressAction as CFString) == .success
    }

    /// Ordnet Dock-Titel Fenstertiteln zu: erst exakt, dann als Anfang (Chrome hängt " - Google Chrome" an).
    static func match(_ dockTitles: [String], to windowTitles: [String]) -> [Int?] {
        var free = Set(windowTitles.indices)
        var result = [Int?](repeating: nil, count: dockTitles.count)
        for fits in [{ $0 == $1 }, { !$1.isEmpty && $0.hasPrefix($1) }] as [(String, String) -> Bool] {
            for (index, title) in dockTitles.enumerated() where result[index] == nil {
                guard let hit = free.sorted().first(where: { fits(windowTitles[$0], title) }) else { continue }
                result[index] = hit
                free.remove(hit)
            }
        }
        return result
    }

    // MARK: Bedienungshilfen

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    static func windowID(_ window: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(window, &id) == .success ? id : nil
    }

    private static func windowTiles(_ tiles: [DockTile]) -> [DockTile] {
        tiles.filter { $0.subrole == "AXMinimizedWindowDockItem" }
    }

    private static func minimizedWindows() -> [Window] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.flatMap { app -> [Window] in
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.25)  // hängende Apps nicht abwarten
            let windows = attribute(element, kAXWindowsAttribute) as? [AXUIElement] ?? []
            return windows.compactMap { window in
                guard attribute(window, kAXMinimizedAttribute) as? Bool == true else { return nil }
                guard let id = windowID(window) else { return nil }
                return Window(title: attribute(window, kAXTitleAttribute) as? String ?? "", id: id, app: app.bundleURL)
            }
        }
    }

    // MARK: Miniaturbilder

    private func capture(_ ids: Set<CGWindowID>) {
        guard !ids.isEmpty, CGPreflightScreenCaptureAccess() else { return }
        requested.formUnion(ids)
        Task { @MainActor in
            let listed = await WindowCapture.images(of: Array(ids), side: 128) { [self] image, id in
                if requested.contains(id) { images[id] = image }
            }
            if !listed { requested.subtract(ids) }
            onChange()
        }
    }
}
