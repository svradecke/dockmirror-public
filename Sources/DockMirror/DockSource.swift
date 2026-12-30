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

    /// Bildschirme ohne echtes Dock.
    static func screensWithoutDock(_ orientation: DockOrientation) -> [NSScreen] {
        let screens = NSScreen.screens
        let owner = screens.first { screen in
            let full = screen.frame, free = screen.visibleFrame
            switch orientation {
            case .bottom: return free.minY - full.minY > 10
            case .left: return free.minX - full.minX > 10
            case .right: return full.maxX - free.maxX > 10
            }
        } ?? screens.first  // ausgeblendetes Dock: Hauptbildschirm
        return screens.filter { $0 != owner }
    }
}
