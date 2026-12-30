import Foundation

enum DockOrientation: String { case bottom, left, right }

/// Sortierung eines Ordners im Dock (Schlüssel "arrangement").
enum FolderOrder: Int { case name = 1, dateAdded, dateModified, dateCreated, kind }

/// Wie sich ein Ordner beim Klick öffnet.
enum FolderStyle: String, CaseIterable {
    case fan, grid, list
    var title: String {
        switch self {
        case .fan: L("Fächer", "Fan")
        case .grid: L("Gitter", "Grid")
        case .list: L("Liste", "List")
        }
    }

    /// Schlüssel "showas": 0 automatisch, 1 Fächer, 2 Gitter, 3 Liste.
    init(showAs: Int?) {
        switch showAs {
        case 2: self = .grid
        case 3: self = .list
        default: self = .fan
        }
    }
}

/// Eigene Auswahl je Ordner; ohne Eintrag gilt die Einstellung des echten Docks.
enum FolderStyleChoice {
    private static let key = "folderStyles"
    static subscript(folder: URL) -> FolderStyle? {
        get { (UserDefaults.standard.dictionary(forKey: key)?[folder.path] as? String).flatMap(FolderStyle.init) }
        set {
            var all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
            all[folder.path] = newValue?.rawValue
            UserDefaults.standard.set(all, forKey: key)
        }
    }
}

struct DockItem: Equatable {
    enum Kind: Equatable {
        case app(running: Bool)
        /// `stack`: als Stapel mit Dateivorschau statt als Ordnersymbol.
        /// `style`: Ansicht laut echtem Dock.
        case folder(FolderOrder, stack: Bool, style: FolderStyle)
        case file
        case link
        case spacer(small: Bool)
        case separator
        /// Minimiertes Fenster; `position` zählt innerhalb der abgelegten Fenster.
        case window(id: UInt32, position: Int, hasImage: Bool)
        case trash(full: Bool)
    }
    var kind: Kind
    var title = ""
    /// Woher das Icon kommt.
    var url: URL?
    /// Was ein Klick öffnet; weicht ab, wenn die App von einem anderen Pfad läuft.
    var openURL: URL?
    /// Text des roten Badges.
    var badge: String?
    /// Zählt hoch, wenn sich ein selbst erzeugtes Icon ändert.
    var iconVersion = 0
}

struct RunningApp: Equatable {
    var url: URL
    var bundleID: String?
    var name: String
}

struct DockPrefs {
    var pinned: [[String: Any]] = []
    var others: [[String: Any]] = []
    var recents: [[String: Any]] = []
    var showRecents = false
    var onlyRunning = false
    var showIndicators = true
    var tileSize: CGFloat = 48
    /// Größe unter der Maus; nil ohne Vergrößerung.
    var largeSize: CGFloat?
    var autohide = false
    /// So lange muss die Maus am Rand stehen, bis das Dock erscheint.
    var autohideDelay = 0.2
    var orientation = DockOrientation.bottom
}

enum DockBuilder {
    static let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

    /// Baut die Dock-Reihenfolge: Finder, feste Apps, laufende Apps, zuletzt benutzte, Trennlinie, Ordner, abgelegte Fenster, Papierkorb.
    static func items(prefs: DockPrefs, running: [RunningApp], windows: [DockItem] = [],
                      badges: [String: String] = [:], trashFull: Bool) -> [DockItem] {
        var remaining = running

        func take(url: URL, bundleID: String?, reserved: Set<String>) -> RunningApp? {
            let path = key(url)
            let index = remaining.firstIndex { key($0.url) == path }
                ?? remaining.firstIndex {
                    // Gleiche App unter anderem Pfad (z. B. Safari), aber nicht die eines anderen Dock-Eintrags.
                    bundleID != nil && $0.bundleID == bundleID && !reserved.contains(key($0.url))
                }
            guard let index else { return nil }
            let match = remaining.remove(at: index)
            remaining.removeAll { key($0.url) == key(match.url) }  // weitere Instanzen
            return match
        }

        let finder = take(url: finderURL, bundleID: "com.apple.finder", reserved: [])
        var result = [DockItem(kind: .app(running: finder != nil), title: "Finder", url: finderURL, openURL: finderURL)]

        let reserved = Set(prefs.pinned.compactMap { fileURL($0).map(key) })
        for tile in prefs.pinned {
            if let spacer = spacer(tile) {
                if !prefs.onlyRunning { result.append(spacer) }
                continue
            }
            guard let url = fileURL(tile) else { continue }
            let match = take(url: url, bundleID: data(tile)["bundle-identifier"] as? String, reserved: reserved)
            if prefs.onlyRunning && match == nil { continue }
            result.append(DockItem(kind: .app(running: match != nil), title: label(tile, url),
                                   url: url, openURL: match?.url ?? url))
        }

        var extra: [DockItem] = []
        var seen = Set<String>()
        for app in remaining where seen.insert(key(app.url)).inserted {
            extra.append(DockItem(kind: .app(running: true), title: app.name, url: app.url, openURL: app.url))
        }
        if prefs.showRecents && !prefs.onlyRunning {
            for tile in prefs.recents {
                guard let url = fileURL(tile), !reserved.contains(key(url)),
                      seen.insert(key(url)).inserted else { continue }
                extra.append(DockItem(kind: .app(running: false), title: label(tile, url), url: url, openURL: url))
            }
            if !extra.isEmpty { result.append(DockItem(kind: .separator)) }
        }
        result += extra
        result.append(DockItem(kind: .separator))

        for tile in prefs.others {
            if let spacer = spacer(tile) { result.append(spacer); continue }
            let info = data(tile)
            switch tile["tile-type"] as? String {
            case "directory-tile":
                guard let url = fileURL(tile) else { continue }
                let order = FolderOrder(rawValue: info["arrangement"] as? Int ?? 1) ?? .name
                result.append(DockItem(kind: .folder(order, stack: info["displayas"] as? Int != 1,
                                                      style: FolderStyle(showAs: info["showas"] as? Int)), title: label(tile, url), url: url, openURL: url))
            case "url-tile":
                guard let text = (info["url"] as? [String: Any])?["_CFURLString"] as? String,
                      let url = URL(string: text) else { continue }
                result.append(DockItem(kind: .link, title: info["label"] as? String ?? text, openURL: url))
            default:
                guard let url = fileURL(tile) else { continue }
                result.append(DockItem(kind: .file, title: label(tile, url), url: url, openURL: url))
            }
        }
        for index in result.indices {
            guard case .app = result[index].kind else { continue }
            result[index].badge = [result[index].url, result[index].openURL].compactMap { $0 }
                .lazy.compactMap { badges[key($0)] }.first
        }
        result += windows
        result.append(DockItem(kind: .trash(full: trashFull), title: L("Papierkorb", "Trash")))
        return result
    }

    private static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    private static func data(_ tile: [String: Any]) -> [String: Any] {
        tile["tile-data"] as? [String: Any] ?? [:]
    }

    private static func fileURL(_ tile: [String: Any]) -> URL? {
        guard let file = data(tile)["file-data"] as? [String: Any],
              let text = file["_CFURLString"] as? String, !text.isEmpty else { return nil }
        // Typ 0 ist ein reiner Pfad, sonst eine file://-URL.
        return text.hasPrefix("/") ? URL(fileURLWithPath: text) : URL(string: text)
    }

    private static func label(_ tile: [String: Any], _ url: URL) -> String {
        data(tile)["file-label"] as? String ?? url.deletingPathExtension().lastPathComponent
    }

    private static func spacer(_ tile: [String: Any]) -> DockItem? {
        switch tile["tile-type"] as? String {
        case "spacer-tile": DockItem(kind: .spacer(small: false))
        case "small-spacer-tile": DockItem(kind: .spacer(small: true))
        default: nil
        }
    }
}

/// Maße des Docks, am Original unter macOS 27 gemessen.
struct DockLayout: Equatable {
    static let edgeGap: CGFloat = 5
    static let thicknessPadding: CGFloat = 12
    static let endPadding: CGFloat = 3
    static let screenMargin: CGFloat = 28

    var tile: CGFloat
    var lengths: [CGFloat]
    var length: CGFloat { lengths.reduce(0, +) + 2 * Self.endPadding }
    var thickness: CGFloat { tile + Self.thicknessPadding }

    /// Verkleinert die Kacheln, falls sie sonst nicht auf den Bildschirm passen.
    init(items: [DockItem], preferredTile: CGFloat, available: CGFloat) {
        let units = items.map { item -> CGFloat in
            switch item.kind {
            case .separator: 0.45
            case .spacer(let small): small ? 0.5 : 1
            default: 1
            }
        }
        let usable = available - 2 * Self.screenMargin - 2 * Self.endPadding
        tile = max(8, min(preferredTile, usable / max(1, units.reduce(0, +))))
        let size = tile
        lengths = units.map { $0 * size }
    }

    func barFrame(on screen: CGRect, below menuBarTop: CGFloat, orientation: DockOrientation) -> CGRect {
        let midY = (screen.minY + menuBarTop) / 2
        switch orientation {
        case .bottom:
            return CGRect(x: (screen.midX - length / 2).rounded(), y: screen.minY + Self.edgeGap, width: length, height: thickness)
        case .left:
            return CGRect(x: screen.minX + Self.edgeGap, y: (midY - length / 2).rounded(), width: thickness, height: length)
        case .right:
            return CGRect(x: screen.maxX - Self.edgeGap - thickness, y: (midY - length / 2).rounded(), width: thickness, height: length)
        }
    }
}
