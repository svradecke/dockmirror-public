import AppKit

/// Zeigt den Inhalt eines Dock-Ordners als Menü; Unterordner werden erst beim Aufklappen gelesen.
final class FolderMenu: NSMenu, NSMenuDelegate {
    private static let limit = 100
    private let folder: URL
    private let order: FolderOrder

    init(folder: URL, order: FolderOrder) {
        self.folder = folder
        self.order = order
        super.init(title: folder.lastPathComponent)
        autoenablesItems = false
        delegate = self
    }

    required init(coder: NSCoder) { fatalError("nicht unterstützt") }

    func menuNeedsUpdate(_ menu: NSMenu) { fill() }

    func fill() {
        removeAllItems()
        add(L("Im Finder öffnen", "Open in Finder"), url: folder)
        addItem(.separator())
        do {
            let entries = try Self.contents(of: folder, order: order)
            for entry in entries.prefix(Self.limit) {
                let item = add(FileManager.default.displayName(atPath: entry.path), url: entry)
                let icon = NSWorkspace.shared.icon(forFile: entry.path)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
                let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                if values?.isDirectory == true && values?.isPackage != true {
                    item.submenu = FolderMenu(folder: entry, order: order)
                }
            }
            if entries.isEmpty { addNote(L("Leer", "Empty")) }
            if entries.count > Self.limit { addNote(L("\(entries.count - Self.limit) weitere im Finder", "\(entries.count - Self.limit) more in Finder")) }
        } catch {
            addNote(L("Ordner nicht lesbar: \(error.localizedDescription)", "Folder can’t be read: \(error.localizedDescription)"))
        }
    }

    static func contents(of folder: URL, order: FolderOrder) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .creationDateKey, .localizedTypeDescriptionKey]
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        let entries = urls.map { url -> (url: URL, date: Date, kind: String) in
            let values = try? url.resourceValues(forKeys: keys)
            let date = switch order {
            case .dateAdded: values?.addedToDirectoryDate
            case .dateModified: values?.contentModificationDate
            case .dateCreated: values?.creationDate
            case .name, .kind: Date?.none
            }
            return (url, date ?? .distantPast, order == .kind ? values?.localizedTypeDescription ?? "" : "")
        }
        return entries.sorted { a, b in
            if a.date != b.date { return a.date > b.date }
            if a.kind != b.kind { return a.kind.localizedStandardCompare(b.kind) == .orderedAscending }
            return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
        }.map(\.url)
    }

    @discardableResult
    private func add(_ title: String, url: URL) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(open(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = url
        addItem(item)
        return item
    }

    private func addNote(_ text: String) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        addItem(item)
    }

    @objc private func open(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        if !NSWorkspace.shared.open(url) { NSSound.beep() }
    }
}
