import AppKit

/// Begrüßung, „Über DockMirror“, Hilfe und Lizenzen.
enum About {
    static let website = URL(string: L("https://fu-sion.info/dockmirror/", "https://fu-sion.info/dockmirror/en/"))!
    static let help = URL(string: website.absoluteString + L("#hilfe", "#help"))!
    static let source = URL(string: "https://github.com/svradecke/dockmirror-public")!

    static func show() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                                                   .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
        let text = NSMutableAttributedString(string: L("Kostenlos und Open Source (MIT-Lizenz)\n", "Free and open source (MIT License)\n"), attributes: base)
        for (title, url) in [(L("Website", "Website"), website), (L("Quelltext auf GitHub", "Source code on GitHub"), source)] {
            text.append(NSAttributedString(string: title, attributes: base.merging([.link: url]) { $1 }))
            text.append(NSAttributedString(string: "\n", attributes: base))
        }
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: text])
    }

    static func showLicenses() {
        guard let file = Bundle.main.url(forResource: "Lizenzen", withExtension: "txt") else { return NSSound.beep() }
        NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    /// Erklärt beim ersten Start, wozu die Freigaben da sind, bevor macOS danach fragt.
    static func welcome() {
        let alert = NSAlert()
        alert.messageText = L("Willkommen bei DockMirror", "Welcome to DockMirror")
        alert.informativeText = L("""
            DockMirror zeigt dein Dock auf jedem Bildschirm, der gerade keins hat. Bei nur einem Bildschirm gibt es deshalb nichts zu sehen. Alle Einstellungen stehen im Symbol in der Menüleiste.

            macOS fragt gleich nach zwei Freigaben. Beide sind freiwillig:
            • Bedienungshilfen: für Badges, abgelegte Fenster und die Fensterliste
            • Bildschirmaufnahme: für die kleinen Bilder der Fenster

            Die Bilder bleiben auf deinem Mac.
            """, """
            DockMirror shows your Dock on every display that currently has none. With a single display there is nothing to see. All settings are in the menu bar icon.

            macOS will now ask for two permissions. Both are optional:
            • Accessibility: for badges, minimized windows and the window list
            • Screen Recording: for the small window pictures

            The pictures stay on your Mac.
            """)
        alert.addButton(withTitle: L("Weiter", "Continue"))
        NSApp.activate()
        alert.runModal()
    }
}
