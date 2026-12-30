import AppKit
import ApplicationServices

/// Menüeintrag mit Closure statt Target/Action.
final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, checked: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("nicht unterstützt") }

    @objc private func run() { handler() }
}

/// Rechtsklick-Menüs. Einträge, die das echte Dock verändern würden, fehlen absichtlich.
enum ContextMenu {
    static func make(for item: DockItem, open: @escaping () -> Void) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        switch item.kind {
        case .separator, .spacer:
            return nil
        case .app(let running):
            guard let url = item.openURL else { return nil }
            addApp(url, running: running, to: menu, open: open)
        case .folder(_, _, let dockStyle):
            guard let url = item.openURL else { return nil }
            addStyles(url, dockStyle: dockStyle, to: menu)
            menu.addItem(.separator())
            menu.addItem(ActionItem(L("„\(item.title)“ im Finder öffnen", "Open “\(item.title)” in Finder")) { FolderPopup.openAndClose(url) })
        case .file:
            guard let url = item.openURL else { return nil }
            menu.addItem(ActionItem(L("Öffnen", "Open"), handler: open))
            menu.addItem(reveal(url))
        case .link:
            menu.addItem(ActionItem(L("Öffnen", "Open"), handler: open))
        case .window:
            menu.addItem(ActionItem(L("Fenster einblenden", "Show Window"), handler: open))
            if let app = item.url {
                menu.addItem(.separator())
                addQuit(instances(of: app), to: menu)
            }
        case .trash(let full):
            menu.addItem(ActionItem(L("Öffnen", "Open"), handler: open))
            menu.addItem(.separator())
            let empty = ActionItem(L("Papierkorb entleeren …", "Empty Trash…")) { emptyTrash() }
            empty.isEnabled = full
            menu.addItem(empty)
        }
        return menu
    }

    /// `NSMenu.size` zählt auch Alternativen mit, die erst mit gedrückter ⌥-Taste erscheinen.
    static func visibleSize(of menu: NSMenu) -> CGSize {
        let hidden = menu.items.enumerated().filter(\.element.isAlternate)
        hidden.reversed().forEach { menu.removeItem($0.element) }
        let size = menu.size
        hidden.forEach { menu.insertItem($0.element, at: $0.offset) }
        return size
    }

    /// Kürzt in der Mitte, damit lange Webseitentitel das Menü nicht aufblähen.
    static func shortened(_ title: String, to limit: Int = 60) -> String {
        title.count <= limit ? title : "\(title.prefix(limit * 2 / 3))…\(title.suffix(limit / 3 - 1))"
    }

    // MARK: Apps

    static func instances(of url: URL) -> [NSRunningApplication] {
        let path = url.standardizedFileURL.path
        return NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleURL?.standardizedFileURL.path == path
        }
    }

    private static func reveal(_ url: URL) -> NSMenuItem {
        ActionItem(L("Im Finder anzeigen", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    private static func addApp(_ url: URL, running: Bool, to menu: NSMenu, open: @escaping () -> Void) {
        let apps = running ? instances(of: url) : []
        guard !apps.isEmpty else {
            menu.addItem(ActionItem(L("Öffnen", "Open"), handler: open))
            menu.addItem(.separator())
            menu.addItem(reveal(url))
            return
        }
        let windows = apps.flatMap { AppWindow.list(of: $0) }
        for window in windows.prefix(30) {
            let entry = ActionItem(shortened(window.title), checked: window.isMain) { window.show() }
            if window.isMinimized {
                entry.image = NSImage(systemSymbolName: "arrow.down.right.and.arrow.up.left", accessibilityDescription: L("Abgelegt", "Minimized"))
            }
            menu.addItem(entry)
        }
        if !windows.isEmpty { menu.addItem(.separator()) }
        menu.addItem(reveal(url))
        menu.addItem(.separator())
        let hidden = apps.allSatisfy(\.isHidden)
        menu.addItem(ActionItem(hidden ? L("Einblenden", "Show") : L("Ausblenden", "Hide")) {
            if hidden { open() } else { apps.forEach { $0.hide() } }
        })
        addQuit(apps, to: menu)
    }

    private static func addQuit(_ apps: [NSRunningApplication], to menu: NSMenu) {
        // Der Finder läuft immer, wie im echten Dock ohne "Beenden".
        guard !apps.isEmpty, apps.first?.bundleIdentifier != "com.apple.finder" else { return }
        menu.addItem(ActionItem(L("Beenden", "Quit")) { apps.forEach { $0.terminate() } })
        let force = ActionItem(L("Sofort beenden", "Force Quit")) { apps.forEach { $0.forceTerminate() } }
        force.isAlternate = true
        force.keyEquivalentModifierMask = .option
        menu.addItem(force)
    }

    // MARK: Ordner

    private static func addStyles(_ url: URL, dockStyle: FolderStyle, to menu: NSMenu) {
        menu.addItem(.sectionHeader(title: L("Inhalt anzeigen als", "View content as")))
        let choice = FolderStyleChoice[url]
        menu.addItem(ActionItem(L("Wie im Dock (\(dockStyle.title))", "Same as Dock (\(dockStyle.title))"), checked: choice == nil) { FolderStyleChoice[url] = nil })
        for style in FolderStyle.allCases {
            menu.addItem(ActionItem(style.title, checked: choice == style) { FolderStyleChoice[url] = style })
        }
    }

    // MARK: Papierkorb

    /// Wortlaut, Symbol und Knöpfe wie im Dialog des Finders.
    static func emptyTrashAlert() -> NSAlert {
        let alert = NSAlert()
        alert.icon = NSImage(named: NSImage.trashFullName)
        alert.messageText = L("Möchtest du die Objekte im Papierkorb wirklich endgültig löschen?", "Are you sure you want to permanently erase the items in the Trash?")
        alert.informativeText = L("Diese Aktion kann nicht widerrufen werden.", "You can’t undo this action.")
        alert.addButton(withTitle: L("Papierkorb entleeren", "Empty Trash"))
        alert.addButton(withTitle: L("Abbrechen", "Cancel")).keyEquivalent = "\u{1b}"
        return alert
    }

    private static func emptyTrash() {
        let alert = emptyTrashAlert()
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // Der Finder leert auch die Papierkörbe externer Platten. Eigener Prozess, damit das Dock bedienbar bleibt.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "tell application \"Finder\" to empty trash"]
        process.terminationHandler = { process in
            guard process.terminationStatus != 0 else { return }
            NSLog("DockMirror: Papierkorb entleeren endete mit Status %d", process.terminationStatus)
            DispatchQueue.main.async { NSSound.beep() }
        }
        do { try process.run() } catch { NSSound.beep() }
    }
}

/// Fenster einer laufenden App, gelesen über die Bedienungshilfen.
struct AppWindow {
    let id: CGWindowID
    let title: String
    let isMain: Bool
    let isMinimized: Bool
    /// Fehlt bei Fenstern auf einem anderen Space.
    private let element: AXUIElement?
    private let pid: pid_t
    private let app: AXUIElement

    static func list(of application: NSRunningApplication) -> [AppWindow] {
        guard AXIsProcessTrusted() else { return [] }
        let app = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)  // hängende Apps nicht abwarten
        let windows = MinimizedWindows.attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let here = windows.compactMap { window -> AppWindow? in
            guard let title = MinimizedWindows.attribute(window, kAXTitleAttribute) as? String, !title.isEmpty else { return nil }
            return AppWindow(id: MinimizedWindows.windowID(window) ?? 0, title: title, isMain: MinimizedWindows.attribute(window, kAXMainAttribute) as? Bool ?? false,
                             isMinimized: MinimizedWindows.attribute(window, kAXMinimizedAttribute) as? Bool ?? false,
                             element: window, pid: application.processIdentifier, app: app)
        }
        let known = Set(windows.compactMap { MinimizedWindows.windowID($0) })
        return here + SpaceWindows.list(of: application.processIdentifier, except: known).map {
            AppWindow(id: $0.id, title: $0.title, isMain: false, isMinimized: false,
                      element: nil, pid: application.processIdentifier, app: app)
        }
    }

    func show() {
        guard let element else { SpaceWindows.show(id, of: pid); return }
        if isMinimized { AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }
}
