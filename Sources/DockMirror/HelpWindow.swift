import AppKit
import SwiftUI

/// Das Hilfefenster: Themen links, Text rechts, Suche über alle Themen.
enum HelpWindow {
    private static var window: NSWindow?

    static func show() {
        let window = window ?? make()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private static func make() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: HelpView()))
        window.title = L("DockMirror-Hilfe", "DockMirror Help")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.collectionBehavior = [.moveToActiveSpace]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 820, height: 580))
        window.center()
        window.setFrameAutosaveName("Help")
        return window
    }

    /// Unsichtbar, weil DockMirror keine Menüzeile hat; ohne sie blieben ⌘C, ⌘A, ⌘V und ⌘W wirkungslos.
    static func shortcutMenu() -> NSMenu {
        let menu = NSMenu(), entry = NSMenuItem(), commands = NSMenu()
        for (action, key) in [("cut:", "x"), ("copy:", "c"), ("paste:", "v"), ("selectAll:", "a"), ("undo:", "z"), ("performClose:", "w")] {
            commands.addItem(withTitle: action, action: Selector(action), keyEquivalent: key)
        }
        entry.submenu = commands
        menu.addItem(entry)
        return menu
    }
}

struct HelpView: View {
    @State private var selection: String? = "start"
    @State private var query = ""
    @FocusState private var searching: Bool

    private let all = HelpContent.topics()

    var body: some View {
        let topics = all.filter { $0.matches(query) }
        NavigationSplitView {
            List(topics, selection: $selection) { topic in
                Label(topic.title, systemImage: topic.symbol).tag(topic.id)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            if let topic = topics.first(where: { $0.id == selection }) ?? topics.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(topic.title).font(.title.bold()).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                        ForEach(Array(topic.paragraphs.enumerated()), id: \.offset) { paragraph($0.element) }
                    }
                    .frame(maxWidth: 620, alignment: .leading)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                }
                .id(topic.id)  // jedes Thema beginnt oben
            } else {
                ContentUnavailableView.search(text: query)
            }
        }
        .searchable(text: $query, placement: .sidebar, prompt: L("Hilfe durchsuchen", "Search Help"))
        .searchFocused($searching)
        .background { Button("") { searching = true }.keyboardShortcut("f").hidden() }
        .frame(minWidth: 640, minHeight: 400)
    }

    @ViewBuilder
    private func paragraph(_ text: String) -> some View {
        if text.hasPrefix("• ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").foregroundStyle(.secondary)
                Text(Self.markdown(String(text.dropFirst(2))))
            }
            .accessibilityElement(children: .combine)
        } else if Self.isHeading(text) {
            Text(Self.markdown(text)).font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
        } else {
            Text(Self.markdown(text))
        }
    }

    static func isHeading(_ text: String) -> Bool {
        text.hasPrefix("**") && text.hasSuffix("**") && !text.dropFirst(2).dropLast(2).contains("**")
    }

    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
