import AppKit

/// Liest Einstellungen und Zustand des echten Docks. Schreibt nie etwas.
enum DockSource {
    private static let domain = "com.apple.dock" as CFString

    static func prefs() -> DockPrefs {
        CFPreferencesAppSynchronize(domain)
        func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, domain) }
        func flag(_ key: String, _ fallback: Bool) -> Bool { (value(key) as? NSNumber)?.boolValue ?? fallback }

        var prefs = DockPrefs()
        prefs.pinned = value("persistent-apps") as? [[String: Any]] ?? []
        prefs.others = value("persistent-others") as? [[String: Any]] ?? []
        prefs.recents = value("recent-apps") as? [[String: Any]] ?? []
        prefs.showRecents = flag("show-recents", true)
        prefs.onlyRunning = flag("static-only", false)
        prefs.showIndicators = flag("show-process-indicators", true)
        prefs.tileSize = (value("tilesize") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 48
        if DockChoice.magnification.value ?? flag("magnification", false) {
            prefs.largeSize = (value("largesize") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 128
        }
        prefs.autohide = DockChoice.autohide.value ?? flag("autohide", false)
        prefs.autohideDelay = (value("autohide-delay") as? NSNumber)?.doubleValue ?? 0.2
        prefs.orientation = (value("orientation") as? String).flatMap(DockOrientation.init) ?? .bottom
        return prefs
    }

    static func runningApps() -> [RunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated, let url = app.bundleURL else { return nil }
            return RunningApp(url: url, bundleID: app.bundleIdentifier,
                              name: app.localizedName ?? url.deletingPathExtension().lastPathComponent)
        }
    }

    static let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")

    static func trashIsFull() -> Bool {
        if let names = try? FileManager.default.contentsOfDirectory(atPath: trashURL.path) {
            return names.contains { $0 != ".DS_Store" }
        }
        // Ohne Festplattenvollzugriff ist die Liste gesperrt; APFS zählt die Einträge aber im Link-Zähler (+2).
        var info = stat()
        return stat(trashURL.path, &info) == 0 && info.st_nlink > 2
    }

    private static func isFullScreen(_ screen: NSScreen, _ displays: Set<String>) -> Bool {
        guard !displays.isEmpty,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return false }
        // Teilen sich alle Bildschirme einen Space, heißt er "Main".
        return displays.contains(CFUUIDCreateString(nil, uuid) as String) || displays.contains("Main")
    }

    /// Der Bildschirm, an dessen Dock-Rand das Dock liegt, sichtbar oder knapp dahinter versteckt.
    static func owner(of dock: CGRect, screens: [CGRect], _ orientation: DockOrientation) -> Int? {
        func distance(_ screen: CGRect) -> CGFloat? {
            let edge: CGFloat, range: ClosedRange<CGFloat>
            switch orientation {
            case .bottom:
                guard dock.midX >= screen.minX, dock.midX <= screen.maxX else { return nil }
                (edge, range) = (screen.minY, dock.minY...dock.maxY)
            case .left, .right:
                guard dock.midY >= screen.minY, dock.midY <= screen.maxY else { return nil }
                (edge, range) = (orientation == .left ? screen.minX : screen.maxX, dock.minX...dock.maxX)
            }
            let gap = max(range.lowerBound - edge, edge - range.upperBound, 0)
            return gap <= 40 ? gap : nil
        }
        return screens.indices.compactMap { index in distance(screens[index]).map { (index, $0) } }.min { $0.1 < $1.1 }?.0
    }

    /// Bildschirme, die eine Kopie bekommen: ohne echtes Dock und nicht im Vollbild.
    static func screensWithoutDock(_ orientation: DockOrientation) -> [NSScreen] {
        let screens = NSScreen.screens
        // Im Vollbild auf einem Bildschirm kann das Dock dorthin umziehen, während macOS seinen alten Platz noch freihält.
        // Deshalb zählt zuerst die wirkliche Lage; der freigehaltene Platz ist der Ersatz ohne "Bedienungshilfen".
        let located = DockTile.dockFrame().flatMap { owner(of: $0, screens: screens.map(\.frame), orientation) }.map { screens[$0] }
        let owner = located ?? screens.first { screen in
            let full = screen.frame, free = screen.visibleFrame
            switch orientation {
            case .bottom: return free.minY - full.minY > 10
            case .left: return free.minX - full.minX > 10
            case .right: return full.maxX - free.maxX > 10
            }
        } ?? screens.first  // ausgeblendetes Dock: Hauptbildschirm
        // Im Vollbild blendet macOS auch das echte Dock aus.
        let fullScreen = SpaceWindows.fullScreenDisplays()
        return screens.filter { $0 != owner && !isFullScreen($0, fullScreen) }
    }
}
