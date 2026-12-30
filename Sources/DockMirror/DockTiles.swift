import AppKit
import ApplicationServices

/// Was das echte Dock über die Bedienungshilfen preisgibt: abgelegte Fenster und Badges.
struct DockTile {
    var subrole: String
    var title: String
    /// Text des roten Badges, z. B. "3".
    var badge: String?
    var url: URL?
    var element: AXUIElement

    /// Leer ohne die Freigabe "Bedienungshilfen".
    static func all() -> [DockTile] {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [] }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let list = (MinimizedWindows.attribute(app, kAXChildrenAttribute) as? [AXUIElement])?.first,
              let tiles = MinimizedWindows.attribute(list, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        let names = [kAXSubroleAttribute, kAXTitleAttribute, "AXStatusLabel", kAXURLAttribute] as CFArray
        return tiles.compactMap { tile in
            // Alles in einer Anfrage; fehlende Werte kommen als Fehlerobjekt und fallen beim Umwandeln weg.
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(tile, names, [], &values) == .success,
                  let values = values as? [Any], values.count == 4, let subrole = values[0] as? String else { return nil }
            return DockTile(subrole: subrole, title: values[1] as? String ?? "", badge: values[2] as? String,
                            url: values[3] as? URL, element: tile)
        }
    }

    static func badges(_ tiles: [DockTile]) -> [String: String] {
        var result: [String: String] = [:]
        for tile in tiles where tile.subrole == "AXApplicationDockItem" {
            if let badge = tile.badge, !badge.isEmpty, let url = tile.url { result[url.standardizedFileURL.path] = badge }
        }
        return result
    }
}
