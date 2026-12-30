import AppKit
import ServiceManagement

struct ScreenArea: Equatable {
    var id: CGDirectDisplayID
    var frame: CGRect
    /// Unterkante der Menüleiste.
    var top: CGFloat
}

/// Alles, wovon die Darstellung abhängt. Neu gezeichnet wird nur, wenn sich etwas davon ändert.
struct Snapshot: Equatable {
    var items: [DockItem]
    var tileSize: CGFloat
    var orientation: DockOrientation
    var showIndicators: Bool
    var largeSize: CGFloat?
    var autohide: Bool
    var autohideDelay: Double
    var screens: [ScreenArea]
    var appearance: String
    /// Das Kalender-Symbol zeigt das Datum.
    var day: Date
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var panels: [CGDirectDisplayID: DockPanel] = [:]
    private var snapshot: Snapshot?
    private var timer: Timer?
    private var statusItem: NSStatusItem?
    private let loginItem = NSMenuItem(title: L("Bei der Anmeldung starten", "Start at Login"), action: #selector(toggleLogin), keyEquivalent: "")

    private let accessItem = NSMenuItem(title: L("Freigaben für Badges und abgelegte Fenster …", "Permissions for Badges and Minimized Windows…"), action: #selector(requestAccess), keyEquivalent: "")

    private let previewItem = NSMenuItem(title: L("Fenstervorschau beim Überfahren", "Window Preview on Hover"), action: #selector(togglePreview), keyEquivalent: "")

    private let magnifyItem = NSMenuItem(title: L("Vergrößerung", "Magnification"), action: nil, keyEquivalent: "")
    private let autohideItem = NSMenuItem(title: L("Automatisch ausblenden", "Hide Automatically"), action: nil, keyEquivalent: "")

    private let updateItem = ActionItem(L("Automatisch nach Updates suchen", "Check for Updates Automatically")) {
        Updater.shared.checksAutomatically.toggle()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        requestAccessOnce()
        Updater.shared.start()
        MinimizedWindows.shared.onChange = { [weak self] in self?.refresh() }
        FolderStacks.shared.onChange = { [weak self] in self?.refresh() }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        workspace.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Für Dock-Einstellungen und Papierkorb gibt es keine öffentliche Benachrichtigung.
        timer = Timer.scheduledTimer(timeInterval: 2, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        timer?.tolerance = 0.5
        refresh()
    }

    /// macOS meldet den Wechsel, bevor er abgeschlossen ist.
    @objc private func spaceChanged() {
        for delay in [0, 0.3, 0.8] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.refresh() } }
    }

    @objc private func refresh() {
        // Nicht mitten im Klick umbauen; der nächste Takt holt es nach.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let prefs = DockSource.prefs()
        let screens = DockSource.screensWithoutDock(prefs.orientation).compactMap { screen -> ScreenArea? in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            return ScreenArea(id: id, frame: screen.frame, top: screen.visibleFrame.maxY)
        }
        let tiles = DockTile.all()
        let new = Snapshot(
            items: FolderStacks.shared.annotate(DockBuilder.items(prefs: prefs, running: DockSource.runningApps(),
                                     windows: MinimizedWindows.shared.items(tiles),
                                     badges: DockTile.badges(tiles), trashFull: DockSource.trashIsFull())),
            tileSize: prefs.tileSize, orientation: prefs.orientation, showIndicators: prefs.showIndicators,
            largeSize: prefs.largeSize, autohide: prefs.autohide, autohideDelay: prefs.autohideDelay,
            screens: screens, appearance: NSApp.effectiveAppearance.name.rawValue,
            day: Calendar.current.startOfDay(for: Date()))
        guard new != snapshot else {
            panels.values.forEach { $0.keepInPlace() }
            return
        }
        snapshot = new

        for (id, panel) in panels where !screens.contains(where: { $0.id == id }) {
            panel.dismiss()
            panels[id] = nil
        }
        for screen in screens {
            let panel = panels[screen.id] ?? DockPanel()
            panels[screen.id] = panel
            panel.show(items: new.items, prefs: prefs, on: screen)
        }
    }

    /// Fragt beim ersten Start nach den Freigaben für Badges und abgelegte Fenster. Ohne sie läuft alles andere weiter.
    private func requestAccessOnce() {
        guard !UserDefaults.standard.bool(forKey: "askedForAccess") else { return }
        UserDefaults.standard.set(true, forKey: "askedForAccess")
        About.welcome()
        requestAccess()
    }

    @objc private func requestAccess() {
        if !AXIsProcessTrusted() {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    }

    /// Laufendes Kopieren erst zu Ende bringen, damit keine halben Dateien liegen bleiben.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard FileDrop.active > 0 else { return .terminateNow }
        FileDrop.onIdle = { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    // MARK: Menüleiste

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "DockMirror")
        let menu = NSMenu()
        menu.delegate = self
        loginItem.target = self
        accessItem.target = self
        previewItem.target = self
        menu.addItem(accessItem)
        menu.addItem(previewItem)
        menu.addItem(magnifyItem)
        menu.addItem(autohideItem)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        if Updater.shared.isAvailable {
            menu.addItem(ActionItem(L("Nach Updates suchen …", "Check for Updates…")) { Updater.shared.check() })
            menu.addItem(updateItem)
        }
        menu.addItem(ActionItem(L("DockMirror-Hilfe", "DockMirror Help")) { HelpWindow.show() })
        menu.addItem(ActionItem(L("Lizenzen", "Licenses")) { About.showLicenses() })
        menu.addItem(ActionItem(L("Über DockMirror", "About DockMirror")) { About.show() })
        menu.addItem(.separator())
        menu.addItem(withTitle: L("DockMirror beenden", "Quit DockMirror"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        accessItem.isHidden = AXIsProcessTrusted() && CGPreflightScreenCaptureAccess()
        for (item, choice) in [(magnifyItem, DockChoice.magnification), (autohideItem, .autohide)] {
            let submenu = NSMenu()
            for (title, value) in [(L("Wie im Dock", "Same as Dock"), nil), (L("Ein", "On"), true), (L("Aus", "Off"), false)] as [(String, Bool?)] {
                submenu.addItem(ActionItem(title, checked: choice.value == value) { [weak self] in
                    choice.value = value
                    self?.refresh()
                })
            }
            item.submenu = submenu
        }
        updateItem.state = Updater.shared.checksAutomatically ? .on : .off
        previewItem.state = WindowPreview.isEnabled ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func togglePreview() { WindowPreview.isEnabled.toggle() }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.mainMenu = HelpWindow.shortcutMenu()
app.run()
