import AppKit

/// Was passiert, wenn Dateien auf einem Symbol losgelassen werden. Überschreibt und löscht nie etwas.
enum FileDrop {
    enum Action: Equatable { case open, move, copy, trash }

    static func files(on pasteboard: NSPasteboard) -> [URL] {
        pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// Wie im echten Dock: Apps öffnen, der Papierkorb sammelt, Ordner verschieben auf demselben Volume und kopieren sonst.
    /// ⌥ kopiert, ⌘ verschiebt, ⌥⌘ öffnet auch Dateien, die eine App nicht als ihre kennt.
    static func action(for item: DockItem, files: [URL], modifiers: NSEvent.ModifierFlags) -> Action? {
        guard !files.isEmpty else { return nil }
        let option = modifiers.contains(.option), command = modifiers.contains(.command)
        switch item.kind {
        case .app:
            guard let app = item.openURL else { return nil }
            return (option && command) || files.allSatisfy { accepts(app, $0) } ? .open : nil
        case .trash:
            return .trash
        case .folder:
            guard let folder = item.openURL?.resolvingSymlinksInPath() else { return nil }
            let target = folder.path + "/"
            guard !files.contains(where: { target.hasPrefix($0.resolvingSymlinksInPath().path + "/") }) else { return nil }
            if option { return .copy }
            let parents = files.map { $0.deletingLastPathComponent().resolvingSymlinksInPath().path }
            if parents.contains(folder.path) { return nil }  // liegt schon dort
            return command || files.allSatisfy { sameVolume($0, folder) } ? .move : .copy
        default:
            return nil
        }
    }

    /// Übersetzt die Aktion in das, was die Quelle erlaubt. `.generic` heißt: Das Ziel erledigt alles selbst.
    static func operation(for action: Action, allowed: NSDragOperation) -> NSDragOperation {
        let choices: [NSDragOperation] = switch action {
        case .open: [.generic, .copy, .link]
        case .copy: [.copy]
        case .move, .trash: [.generic, .move]
        }
        return choices.first { allowed.contains($0) } ?? []
    }

    static func perform(_ action: Action, _ files: [URL], on item: DockItem) {
        switch action {
        case .open:
            guard let app = item.openURL else { return }
            NSWorkspace.shared.open(files, withApplicationAt: app, configuration: .init()) { _, error in
                if let error { report(L("Öffnen mit „\(item.title)“ hat nicht geklappt.", "Couldn’t open with “\(item.title)”."), [error.localizedDescription]) }
            }
        case .trash:
            trash(files)
        case .move, .copy:
            guard let folder = item.openURL else { return }
            transfer(files, to: folder, copy: action == .copy)
        }
    }

    // MARK: Laufende Vorgänge

    private(set) static var active = 0
    /// Wird aufgerufen, sobald nichts mehr läuft.
    static var onIdle: (() -> Void)?

    private static func run(_ failure: String, _ work: @escaping @Sendable () async -> [String]) {
        active += 1
        Task.detached {
            let errors = await work()
            DispatchQueue.main.async {
                active -= 1
                if !errors.isEmpty { report(failure, errors) }
                if active == 0 { onIdle?() }
            }
        }
    }

    private static func trash(_ files: [URL]) {
        run(L("Nicht alles ließ sich in den Papierkorb legen.", "Some items couldn’t be moved to the Trash.")) {
            var errors: [String] = []
            for file in files {
                do {
                    // Volumes wirft der Papierkorb aus, wie im echten Dock.
                    if try file.resourceValues(forKeys: [.isVolumeKey]).isVolume == true {
                        try NSWorkspace.shared.unmountAndEjectDevice(at: file)
                    } else {
                        try FileManager.default.trashItem(at: file, resultingItemURL: nil)
                    }
                } catch { errors.append(error.localizedDescription) }
            }
            return errors
        }
    }

    private static func transfer(_ files: [URL], to folder: URL, copy: Bool) {
        let existing = files.filter { exists(folder.appendingPathComponent($0.lastPathComponent)) }
        var chosen = files
        if !existing.isEmpty {
            let alert = NSAlert()
            alert.messageText = existing.count == 1 ? L("„\(existing[0].lastPathComponent)“ gibt es in „\(folder.lastPathComponent)“ schon.",
                    "“\(existing[0].lastPathComponent)” already exists in “\(folder.lastPathComponent)”.")
                : L("\(existing.count) Objekte gibt es in „\(folder.lastPathComponent)“ schon.",
                    "\(existing.count) items already exist in “\(folder.lastPathComponent)”.")
            alert.informativeText = L("Beide behalten hängt an den neuen Namen eine Nummer an. Ersetzt wird nichts.", "Keep Both adds a number to the new name. Nothing is replaced.")
            alert.addButton(withTitle: L("Beide behalten", "Keep Both"))
            alert.addButton(withTitle: files.count == existing.count ? L("Abbrechen", "Cancel") : L("Überspringen", "Skip")).keyEquivalent = "\u{1b}"
            alert.icon = NSWorkspace.shared.icon(forFile: folder.path)
            NSApp.activate()
            if alert.runModal() != .alertFirstButtonReturn { chosen = files.filter { !existing.contains($0) } }
        }
        guard !chosen.isEmpty else { return }
        let sources = chosen
        run(copy ? L("Nicht alles ließ sich kopieren.", "Some items couldn’t be copied.") : L("Nicht alles ließ sich verschieben.", "Some items couldn’t be moved.")) {
            sources.compactMap { source in
                do {
                    try place(source, in: folder, copy: copy)
                    return nil
                } catch { return error.localizedDescription }
            }
        }
    }

    /// Kopiert oder verschiebt, ohne je etwas zu ersetzen. Auf ein anderes Volume entsteht erst eine Kopie mit
    /// Zwischennamen: Bricht der Vorgang ab, liegt nie eine halbe Datei unter dem richtigen Namen, und das Original bleibt.
    @discardableResult
    static func place(_ source: URL, in folder: URL, copy: Bool) throws -> URL {
        let files = FileManager.default
        if !copy, let target = try rename(source, into: folder, as: source.lastPathComponent) { return target }
        let partial = folder.appendingPathComponent("DockMirror-\(UUID().uuidString.prefix(8)).partial")
        do {
            try files.copyItem(at: source, to: partial)
            guard let target = try rename(partial, into: folder, as: source.lastPathComponent) else { throw POSIXError(.EXDEV) }
            if !copy { try files.removeItem(at: source) }
            return target
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
    }

    /// Prüfen und Umbenennen in einem Schritt; nil heißt anderes Volume.
    private static func rename(_ source: URL, into folder: URL, as name: String) throws -> URL? {
        while true {
            let target = freeName(for: name, in: folder)
            if renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 { return target }
            switch errno {
            case EEXIST: continue  // gerade erst entstanden, nächste Nummer
            case EXDEV: return nil
            case ENOTSUP, EINVAL:  // Netzlaufwerke ohne RENAME_EXCL; moveItem ersetzt ebenfalls nichts
                try FileManager.default.moveItem(at: source, to: target)
                return target
            default:
                throw CocoaError(errno == EACCES || errno == EPERM || errno == EROFS ? .fileWriteNoPermission : .fileWriteUnknown,
                                 userInfo: [NSFilePathErrorKey: source.path,
                                            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(errno))])
            }
        }
    }

    /// "Bild.png", sonst "Bild 2.png", "Bild 3.png" …
    static func freeName(for name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var target = folder.appendingPathComponent(name), number = 2
        while exists(target) {
            target = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
            number += 1
        }
        return target
    }

    /// Zählt auch Aliasse mit, deren Ziel fehlt.
    private static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    private static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        func id(_ url: URL) -> NSObjectProtocol? { try? url.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier }
        guard let first = id(a), let second = id(b) else { return false }
        return first.isEqual(second)
    }

    private static func accepts(_ app: URL, _ file: URL) -> Bool {
        var result: DarwinBoolean = false
        return LSCanURLAcceptURL(file as CFURL, app as CFURL, .all, .acceptDefault, &result) == noErr && result.boolValue
    }

    private static func report(_ title: String, _ errors: [String]) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = title
            alert.informativeText = errors.prefix(5).joined(separator: "\n") + (errors.count > 5 ? "\n…" : "")
            NSApp.activate()
            alert.runModal()
        }
    }
}
