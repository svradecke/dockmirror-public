import XCTest
@testable import DockMirror

final class DockBuilderTests: XCTestCase {
    private func tile(_ path: String, id: String? = nil, type: String = "file-tile", extra: [String: Any] = [:]) -> [String: Any] {
        var data: [String: Any] = ["file-data": ["_CFURLString": URL(fileURLWithPath: path).absoluteString, "_CFURLStringType": 15],
                                   "file-label": URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent]
        data["bundle-identifier"] = id
        return ["tile-type": type, "tile-data": data.merging(extra) { $1 }]
    }
    private func app(_ path: String, _ id: String) -> RunningApp {
        RunningApp(url: URL(fileURLWithPath: path), bundleID: id, name: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
    }
    private func build(_ prefs: DockPrefs, _ running: [RunningApp] = []) -> [DockItem] {
        DockBuilder.items(prefs: prefs, running: running, trashFull: false)
    }

    func testOrderAndRunningState() {
        var prefs = DockPrefs()
        prefs.pinned = [tile("/Applications/A.app", id: "a"), tile("/Applications/B.app", id: "b")]
        prefs.others = [tile("/tmp/Ordner", type: "directory-tile", extra: ["arrangement": 2])]
        let items = build(prefs, [app(DockBuilder.finderURL.path, "com.apple.finder"), app("/Applications/C.app", "c"), app("/Applications/B.app", "b")])
        XCTAssertEqual(items.map(\.title), ["Finder", "A", "B", "C", "", "Ordner", L("Papierkorb", "Trash")])
        XCTAssertEqual(items.map(\.kind), [.app(running: true), .app(running: false), .app(running: true), .app(running: true),
                                           .separator, .folder(.dateAdded, stack: true, style: .fan), .trash(full: false)])
    }

    func testMatchesMovedAppByBundleID() {
        var prefs = DockPrefs()
        prefs.pinned = [tile("/Applications/Safari.app", id: "s")]
        let items = build(prefs, [app("/System/Cryptexes/App/Safari.app", "s")])
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(items[1].kind, .app(running: true))
        XCTAssertEqual(items[1].openURL?.path, "/System/Cryptexes/App/Safari.app")
    }

    func testTwoVersionsWithSameBundleID() {
        var prefs = DockPrefs()
        prefs.pinned = [tile("/Applications/X.app", id: "x"), tile("/Applications/X-beta.app", id: "x")]
        let items = build(prefs, [app("/Applications/X-beta.app", "x")])
        XCTAssertEqual(items[1].kind, .app(running: false))
        XCTAssertEqual(items[2].kind, .app(running: true))
    }

    func testRecentsAndOnlyRunning() {
        var prefs = DockPrefs()
        prefs.pinned = [tile("/Applications/A.app", id: "a")]
        prefs.recents = [tile("/Applications/A.app", id: "a"), tile("/Applications/R.app", id: "r")]
        XCTAssertFalse(build(prefs).contains { $0.title == "R" })
        prefs.showRecents = true
        XCTAssertEqual(build(prefs).map(\.title), ["Finder", "A", "", "R", "", L("Papierkorb", "Trash")])
        prefs.onlyRunning = true
        XCTAssertEqual(build(prefs).map(\.title), ["Finder", "", L("Papierkorb", "Trash")])
    }

    func testMinimizedWindowsSitBeforeTrash() {
        var prefs = DockPrefs()
        prefs.others = [tile("/tmp/Ordner", type: "directory-tile")]
        let window = DockItem(kind: .window(id: 7, position: 0, hasImage: false), title: "Fenster")
        let items = DockBuilder.items(prefs: prefs, running: [], windows: [window], trashFull: false)
        XCTAssertEqual(items.map(\.title), ["Finder", "", "Ordner", "Fenster", L("Papierkorb", "Trash")])
    }

    func testBadgesFollowAppPath() {
        var prefs = DockPrefs()
        prefs.pinned = [tile("/Applications/Safari.app", id: "s"), tile("/Applications/B.app", id: "b")]
        prefs.others = [tile("/tmp/Ordner", type: "directory-tile")]
        // Das Dock kann eine App unter dem Pfad melden, von dem sie wirklich läuft.
        let items = DockBuilder.items(prefs: prefs, running: [app("/System/Cryptexes/App/Safari.app", "s"), app("/Applications/C.app", "c")],
                                      badges: ["/System/Cryptexes/App/Safari.app": "3", "/Applications/C.app": "neu", "/tmp/Ordner": "9"],
                                      trashFull: false)
        XCTAssertEqual(items.map(\.badge), [nil, "3", nil, "neu", nil, nil, nil])
    }

    func testPreviewLayoutShowsAllWindowsIfPossible() {
        let room = CGSize(width: 1492, height: 600)
        XCTAssertEqual(PreviewLayout(count: 1, room: room, vertical: false).size.width, 256)
        for count in 1...40 {
            for vertical in [false, true] {
                let layout = PreviewLayout(count: count, room: room, vertical: vertical)
                XCTAssertEqual(layout.shown, count)
                XCTAssertLessThanOrEqual(layout.size.width, room.width)
                XCTAssertLessThanOrEqual(layout.size.height, room.height)
                let bounds = CGRect(origin: .zero, size: layout.size)
                XCTAssertTrue((0..<count).allSatisfy { bounds.contains(layout.frame($0)) })
            }
        }
        let crowded = PreviewLayout(count: 500, room: room, vertical: false)
        XCTAssertEqual(crowded.shown, crowded.columns * crowded.rows)
    }

    func testCalendarIconChangesWithDay() throws {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        func pixels(_ date: Date) throws -> Data {
            let image = try XCTUnwrap(CalendarIcon.image(for: date))
            let copy = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { image.draw(in: $0); return true }
            let bitmap = try XCTUnwrap(copy.tiffRepresentation.flatMap(NSBitmapImageRep.init))
            XCTAssertGreaterThan(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.alphaComponent ?? 0, 0.9)
            return try XCTUnwrap(bitmap.tiffRepresentation)
        }
        XCTAssertNotEqual(try pixels(day), try pixels(day.addingTimeInterval(86_400)))
        XCTAssertEqual(try pixels(day), try pixels(day))
    }

    func testDropActions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = dir.appendingPathComponent("Ziel")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.txt"), inside = folder.appendingPathComponent("b.txt")
        for url in [file, inside] { try "x".write(to: url, atomically: true, encoding: .utf8) }
        let item = DockItem(kind: .folder(.name, stack: true, style: .fan), url: folder, openURL: folder)
        func action(_ files: [URL], _ keys: NSEvent.ModifierFlags = [], _ target: DockItem? = nil) -> FileDrop.Action? {
            FileDrop.action(for: target ?? item, files: files, modifiers: keys)
        }
        XCTAssertEqual(action([file]), .move)
        XCTAssertEqual(action([file], .option), .copy)
        XCTAssertNil(action([inside]))
        XCTAssertEqual(action([inside], .option), .copy)
        XCTAssertNil(action([folder]))
        XCTAssertNil(action([dir], .option))
        XCTAssertNil(action([]))
        // Eigenes Volume, auf jedem Mac vorhanden.
        XCTAssertEqual(action([URL(fileURLWithPath: "/System/Volumes/Preboot")]), .copy)
        XCTAssertEqual(action([file], [], DockItem(kind: .trash(full: false))), .trash)
        XCTAssertNil(action([file], [], DockItem(kind: .separator)))

        let editor = DockItem(kind: .app(running: false), openURL: URL(fileURLWithPath: "/System/Applications/TextEdit.app"))
        XCTAssertEqual(action([file], [], editor), .open)
        let calculator = DockItem(kind: .app(running: false), openURL: URL(fileURLWithPath: "/System/Applications/Calculator.app"))
        XCTAssertNil(action([file], [], calculator))
        XCTAssertEqual(action([file], [.option, .command], calculator), .open)

        XCTAssertEqual(FileDrop.operation(for: .trash, allowed: .copy), [])
        XCTAssertEqual(FileDrop.operation(for: .trash, allowed: [.copy, .generic, .delete]), .generic)
        XCTAssertEqual(FileDrop.freeName(for: "b.txt", in: folder).lastPathComponent, "b 2.txt")
        XCTAssertEqual(FileDrop.freeName(for: "neu.txt", in: folder).lastPathComponent, "neu.txt")
    }

    func testMagnificationFollowsMouseToBothEnds() {
        let zoom = Magnification(tile: 40, large: 100, start: 100, end: 900, room: 1000)
        XCTAssertEqual(zoom.gain, 1.5, accuracy: 0.001)
        func edges(_ focus: CGFloat) -> [CGFloat] { (0...20).map { zoom.position(100 + CGFloat($0) * 40, focus: focus, strength: 1) } }
        for focus in stride(from: 100.0, through: 900, by: 37) {
            let points = edges(focus)
            let sizes = zip(points.dropFirst(), points).map { $0 - $1 }
            XCTAssertTrue(sizes.allSatisfy { $0 >= 39.99 && $0 <= 100.01 })
            XCTAssertEqual(points[0] + points[20], 1000, accuracy: 0.01)  // bleibt mittig
            XCTAssertLessThanOrEqual(points[20], 900 + zoom.overhang + 0.01)
            // Jede sichtbare Stelle des vergrößerten Docks lässt sich mit der Maus erreichen.
            let mouse = zoom.position(focus, focus: focus, strength: 1)
            XCTAssertEqual(zoom.focus(at: mouse, strength: 1), focus, accuracy: 0.01)
        }
        // Ganz außen reicht das vergrößerte Symbol bis unter die Maus.
        let outside = edges(100)[0]
        XCTAssertEqual(zoom.focus(at: outside, strength: 1), 100, accuracy: 0.01)
        XCTAssertEqual(zoom.position(100, focus: 80, strength: 0), 100)
        // Kaum Platz bis zum Rand: weniger Vergrößerung statt überstehendem Dock.
        XCTAssertEqual(Magnification(tile: 40, large: 100, start: 0, end: 800, room: 30).overhang, 30, accuracy: 0.001)
        XCTAssertEqual(Magnification(tile: 40, large: 20, start: 0, end: 800, room: 30).gain, 0)
    }

    func testMatchesDockTitlesToWindows() {
        XCTAssertEqual(MinimizedWindows.match(["Darts", "Arche", "Arche", "Weg"],
                                              to: ["Arche", "Darts - Google Chrome", "Arche"]), [1, 0, 2, nil])
        XCTAssertEqual(MinimizedWindows.match(["A", "A - B"], to: ["A - B", "A"]), [1, 0])
    }

    func testLayoutShrinksToScreen() {
        let items = Array(repeating: DockItem(kind: .app(running: false)), count: 40)
        XCTAssertEqual(DockLayout(items: items, preferredTile: 37, available: 3008).tile, 37)
        let small = DockLayout(items: items, preferredTile: 80, available: 1512)
        XCTAssertLessThanOrEqual(small.length, 1512 - 2 * DockLayout.screenMargin + 0.01)
        let bar = small.barFrame(on: CGRect(x: -1512, y: 100, width: 1512, height: 900), below: 1000, orientation: .bottom)
        XCTAssertEqual(bar.minY, 105)
        XCTAssertEqual(bar.midX, -756, accuracy: 1)
    }

    func testFolderDisplayedAsFolder() {
        var prefs = DockPrefs()
        prefs.others = [tile("/tmp/Ordner", type: "directory-tile", extra: ["displayas": 1])]
        XCTAssertEqual(build(prefs)[2].kind, .folder(.name, stack: false, style: .fan))
    }

    func testFolderStyleFromDock() {
        XCTAssertEqual([nil, 0, 1, 2, 3].map { FolderStyle(showAs: $0) }, [.fan, .fan, .fan, .grid, .list])
        let folder = URL(fileURLWithPath: "/tmp/\(UUID().uuidString)")
        XCTAssertNil(FolderStyleChoice[folder])
        FolderStyleChoice[folder] = .list
        XCTAssertEqual(FolderStyleChoice[folder], .list)
        FolderStyleChoice[folder] = nil
        XCTAssertNil(FolderStyleChoice[folder])
    }

    func testGridFitsScreen() {
        let room = CGSize(width: 2900, height: 1500)
        let some = GridLayout(count: 17, room: room)
        XCTAssertEqual([some.columns, some.rows, some.visibleRows], [5, 4, 4])
        let many = GridLayout(count: 500, room: CGSize(width: 600, height: 500))
        XCTAssertLessThanOrEqual(many.size.width, 600)
        XCTAssertLessThanOrEqual(many.size.height, 500)
        XCTAssertGreaterThanOrEqual(many.columns * many.rows, 500)
        XCTAssertEqual(GridLayout(count: 0, room: room).visibleRows, 1)
    }

    func testContextMenus() {
        func titles(_ item: DockItem) -> [String] { ContextMenu.make(for: item, open: {})?.items.map(\.title) ?? [] }
        let app = URL(fileURLWithPath: "/Applications/Gibt es nicht.app")
        XCTAssertEqual(titles(DockItem(kind: .app(running: false), url: app, openURL: app)), [L("Öffnen", "Open"), "", L("Im Finder anzeigen", "Show in Finder")])
        XCTAssertFalse(titles(DockItem(kind: .app(running: true), url: DockBuilder.finderURL, openURL: DockBuilder.finderURL)).contains(L("Beenden", "Quit")))
        XCTAssertEqual(ContextMenu.make(for: DockItem(kind: .trash(full: false)), open: {})?.items.last?.isEnabled, false)
        XCTAssertNil(ContextMenu.make(for: DockItem(kind: .separator), open: {}))
    }

    func testMenuSizeIgnoresAlternates() {
        let menu = NSMenu()
        menu.addItem(ActionItem("Beenden") {})
        let plain = menu.size
        let force = ActionItem("Sofort beenden") {}
        force.isAlternate = true
        force.keyEquivalentModifierMask = .option
        menu.addItem(force)
        XCTAssertEqual(ContextMenu.visibleSize(of: menu).height, plain.height)
        XCTAssertEqual(menu.items.map(\.title), ["Beenden", "Sofort beenden"])
        XCTAssertEqual(ContextMenu.shortened("kurz"), "kurz")
        XCTAssertEqual(ContextMenu.shortened(String(repeating: "x", count: 200)).count, 60)
    }

    func testFanFitsScreen() {
        XCTAssertEqual(FanLayout.fileCount(total: 17, height: 1600), 10)
        XCTAssertEqual(FanLayout.fileCount(total: 3, height: 1600), 3)
        let few = FanLayout.fileCount(total: 17, height: 500)
        XCTAssertLessThanOrEqual(FanLayout.offset(few).y + FanLayout.icon / 2, 500)
        XCTAssertGreaterThan(few, 4)
    }

    func testStackFollowsFolderContents() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let empty = await FolderStacks.load(dir, order: .name, old: .init(), force: false)
        XCTAssertNil(empty?.image)

        try "Hallo".write(to: dir.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        let one = await FolderStacks.load(dir, order: .name, old: .init(), force: false)
        XCTAssertNotNil(one?.image)
        let unchanged = await FolderStacks.load(dir, order: .name, old: try XCTUnwrap(one), force: false)
        XCTAssertNil(unchanged)

        try "Neu".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let two = await FolderStacks.load(dir, order: .name, old: try XCTUnwrap(one), force: true)
        XCTAssertEqual(two?.signature.count, 2)
        XCTAssertTrue(two?.signature.first?.contains("a.txt") == true)
    }

    func testFolderOrderNewestFirst() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (name, age) in [("a", 100.0), ("b", 10.0), ("c", 50.0)] {
            let path = dir.appendingPathComponent(name).path
            FileManager.default.createFile(atPath: path, contents: nil)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: path)
        }
        XCTAssertEqual(try FolderMenu.contents(of: dir, order: .dateModified).map(\.lastPathComponent), ["b", "c", "a"])
        XCTAssertEqual(try FolderMenu.contents(of: dir, order: .name).map(\.lastPathComponent), ["a", "b", "c"])
    }

    /// Legt Dateien in einen Ordner und prüft, dass nichts ersetzt wird und kein Zwischenname bleibt.
    func testPlaceNeverReplaces() throws {
        let files = FileManager.default, dir = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = dir.appendingPathComponent("Ziel")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: dir) }
        let source = dir.appendingPathComponent("a.txt"), taken = folder.appendingPathComponent("a.txt")
        try "neu".write(to: source, atomically: true, encoding: .utf8)
        try "alt".write(to: taken, atomically: true, encoding: .utf8)

        XCTAssertEqual(try FileDrop.place(source, in: folder, copy: true).lastPathComponent, "a 2.txt")
        XCTAssertTrue(files.fileExists(atPath: source.path))
        XCTAssertEqual(try FileDrop.place(source, in: folder, copy: false).lastPathComponent, "a 3.txt")
        XCTAssertFalse(files.fileExists(atPath: source.path))
        XCTAssertEqual(try String(contentsOf: taken, encoding: .utf8), "alt")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("a 3.txt"), encoding: .utf8), "neu")
        XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).sorted(), ["a 2.txt", "a 3.txt", "a.txt"])
    }

    func testFailedTransferKeepsOriginal() throws {
        let files = FileManager.default, dir = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let locked = dir.appendingPathComponent("Gesperrt"), open = dir.appendingPathComponent("Offen")
        for folder in [locked, open] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer {
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? files.removeItem(at: dir)
        }
        let source = dir.appendingPathComponent("a.txt")
        try "x".write(to: source, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        for copy in [true, false] {
            XCTAssertThrowsError(try FileDrop.place(source, in: locked, copy: copy))
            XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "x")
        }
        XCTAssertEqual(try files.contentsOfDirectory(atPath: locked.path), [])

        // Ordner mit einer unlesbaren Datei: Die Kopie scheitert mittendrin und hinterlässt nichts.
        let mixed = dir.appendingPathComponent("Gemischt")
        try files.createDirectory(at: mixed, withIntermediateDirectories: true)
        for name in ["1", "2"] { try name.write(to: mixed.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        try files.setAttributes([.posixPermissions: 0o000], ofItemAtPath: mixed.appendingPathComponent("2").path)
        XCTAssertThrowsError(try FileDrop.place(mixed, in: open, copy: true))
        XCTAssertEqual(try files.contentsOfDirectory(atPath: open.path), [])
        XCTAssertEqual(try files.contentsOfDirectory(atPath: mixed.path).sorted(), ["1", "2"])
    }

    func testFindsScreenOfRealDock() {
        let mac = CGRect(x: 0, y: 0, width: 1512, height: 982), left = CGRect(x: -3008, y: 0, width: 3008, height: 1692)
        let above = CGRect(x: 0, y: 982, width: 1512, height: 982)
        func owner(_ dock: CGRect, _ orientation: DockOrientation = .bottom) -> Int? {
            DockSource.owner(of: dock, screens: [mac, left, above], orientation)
        }
        XCTAssertEqual(owner(CGRect(x: 20, y: 4, width: 1470, height: 45)), 0)
        XCTAssertEqual(owner(CGRect(x: 20, y: -50, width: 1470, height: 45)), 0)  // im Vollbild versteckt
        XCTAssertEqual(owner(CGRect(x: -2300, y: 4, width: 1600, height: 45)), 1)
        XCTAssertEqual(owner(CGRect(x: 20, y: 932, width: 1470, height: 45)), 2)  // versteckt, liegt schon im unteren Bildschirm
        XCTAssertEqual(owner(CGRect(x: -3004, y: 100, width: 45, height: 1400), .left), 1)
        XCTAssertNil(owner(CGRect(x: 20, y: 400, width: 1470, height: 45)))
    }

    func testHelpTopics() {
        let topics = HelpContent.topics(updates: true)
        XCTAssertEqual(Set(topics.map(\.id)).count, topics.count)
        XCTAssertFalse(HelpContent.topics(updates: false).contains { $0.id == "updates" })
        for topic in topics {
            XCTAssertNotNil(NSImage(systemSymbolName: topic.symbol, accessibilityDescription: nil), topic.symbol)
            for text in topic.paragraphs {
                let shown = HelpView.markdown(text)
                XCTAssertFalse(String(shown.characters).contains("**") || String(shown.characters).contains("]("), text)
                XCTAssertEqual(shown.runs.filter { $0.link != nil }.count, text.components(separatedBy: "](").count - 1, text)
            }
        }
        // Suche: mehrere Wörter, ohne Rücksicht auf Groß- und Kleinschreibung, auch über Fettdruck hinweg
        XCTAssertEqual(topics.filter { $0.matches("PARTIAL dockmirror") }.map(\.id), ["trouble"])
        XCTAssertTrue(topics.filter { $0.matches("gibtesnicht") }.isEmpty)
        XCTAssertEqual(topics.filter { $0.matches(" ") }.count, topics.count)
        XCTAssertTrue(HelpView.isHeading("**A**"))
        XCTAssertFalse(HelpView.isHeading("**A:** b **C**"))
    }
}
