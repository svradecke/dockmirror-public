import Foundation

/// Ein Hilfethema. Absätze mit "• " am Anfang werden Aufzählungen, ganz fett gesetzte (`**…**`) Zwischenüberschriften.
struct HelpTopic: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let paragraphs: [String]

    /// Alle Wörter der Suche müssen vorkommen, egal wo im Thema.
    func matches(_ query: String) -> Bool {
        let text = ([title] + paragraphs).joined(separator: "\n").replacingOccurrences(of: "**", with: "")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
    }
}

/// Texte der Hilfe. Bei jeder Änderung am Verhalten mitpflegen, ebenso die Hilfe auf der Website.
enum HelpContent {
    static let accessibilitySettings = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    static let recordingSettings = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    static let automationSettings = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"

    static func topics(updates: Bool = Updater.shared.isAvailable) -> [HelpTopic] {
        [
            HelpTopic(id: "start", title: L("Erste Schritte", "Getting Started"), symbol: "sparkles", paragraphs: [
                L("macOS zeigt das Dock immer nur auf einem Bildschirm. DockMirror zeigt auf jedem anderen Bildschirm eine Kopie davon, mit denselben Apps, Ordnern und dem Papierkorb.",
                  "macOS only ever shows the Dock on one display. DockMirror shows a copy of it on every other display, with the same apps, folders and the Trash."),
                L("**So geht es los**", "**How to begin**"),
                L("• Schließ einen zweiten Bildschirm an. Bei nur einem Bildschirm gibt es nichts zu sehen, weil dort schon das echte Dock steht.",
                  "• Connect a second display. With a single display there is nothing to see, because the real Dock is already there."),
                L("• Klick auf das Dock-Symbol in der Menüleiste. Dort stehen alle Einstellungen; ein eigenes Einstellungsfenster gibt es nicht.",
                  "• Click the Dock icon in the menu bar. It holds all settings; there is no separate settings window."),
                L("• Schalte dort **Bei der Anmeldung starten** ein, damit DockMirror immer da ist.",
                  "• Turn on **Start at Login** there so that DockMirror is always available."),
                L("• Erteile die beiden Freigaben, wenn du Badges, abgelegte Fenster und Vorschaubilder sehen möchtest. Mehr dazu unter „Freigaben“.",
                  "• Grant the two permissions if you want to see badges, minimized windows and preview pictures. See “Permissions”."),
                L("**Dein echtes Dock**", "**Your real Dock**"),
                L("DockMirror liest das echte Dock nur und verändert es nie. Apps hinzufügen, entfernen oder umsortieren kannst du deshalb nur im echten Dock. Die Kopie übernimmt es nach wenigen Sekunden.",
                  "DockMirror only reads the real Dock and never changes it. You can therefore add, remove or rearrange apps only in the real Dock. The copy follows within a few seconds."),
            ]),
            HelpTopic(id: "apps", title: L("Apps und Symbole", "Apps and Icons"), symbol: "square.grid.3x3", paragraphs: [
                L("• **Klick** startet eine App oder holt sie nach vorn.", "• **Click** opens an app or brings it to the front."),
                L("• **Rechtsklick** (oder ⌃-Klick) auf eine laufende App zeigt ihre Fenster sowie Im Finder anzeigen, Ausblenden und Beenden.",
                  "• **Right-click** (or ⌃-click) a running app to see its windows as well as Show in Finder, Hide and Quit."),
                L("• **⌥ im Rechtsklick-Menü** macht aus Beenden **Sofort beenden**. Die App kann dann nichts mehr sichern.",
                  "• **⌥ in the right-click menu** turns Quit into **Force Quit**. The app then has no chance to save anything."),
                L("• **Der Punkt** unter einem Symbol heißt: Die App läuft.", "• **The dot** below an icon means the app is running."),
                L("• **Rote Badges**, etwa die Zahl ungelesener Mails, erscheinen wie im echten Dock. Dafür braucht DockMirror die Freigabe Bedienungshilfen.",
                  "• **Red badges**, such as the number of unread messages, appear as in the real Dock. DockMirror needs the Accessibility permission for this."),
                L("Eigene Menüeinträge von Apps, etwa zuletzt benutzte Dokumente, zeigt nur das echte Dock.",
                  "Menu items added by the apps themselves, such as recent documents, are only shown by the real Dock."),
            ]),
            HelpTopic(id: "windows", title: L("Fenster und Vorschau", "Windows and Previews"), symbol: "macwindow.on.rectangle", paragraphs: [
                L("Bleib mit der Maus kurz auf einer laufenden App stehen. Dann erscheinen ihre Fenster als kleine Bilder.",
                  "Rest the pointer on a running app for a moment. Its windows then appear as small pictures."),
                L("• **Klick auf ein Bild** holt das Fenster nach vorn, auch wenn es abgelegt ist, im Vollbild läuft oder auf einem anderen Space liegt.",
                  "• **Click a picture** to bring that window to the front, even if it is minimized, in full screen or in another space."),
                L("• **↓ vor dem Titel** heißt: Das Fenster ist im Dock abgelegt.", "• **↓ before the title** means the window is minimized to the Dock."),
                L("• **Abgelegte Fenster** stehen auch rechts im Dock neben dem Papierkorb. Ein Klick blendet sie wieder ein.",
                  "• **Minimized windows** are also shown at the right of the Dock next to the Trash. Click one to restore it."),
                L("**Vorschau ausschalten:** Dock-Symbol in der Menüleiste, dann **Fenstervorschau beim Überfahren**.",
                  "**Turn off previews:** Dock icon in the menu bar, then **Window Preview on Hover**."),
                L("Die Fensterliste braucht die Freigabe Bedienungshilfen, die Bilder brauchen zusätzlich Bildschirmaufnahme. Ohne Bilder siehst du das Symbol der App.",
                  "The window list needs the Accessibility permission, the pictures also need Screen Recording. Without pictures you see the app’s icon."),
            ]),
            HelpTopic(id: "folders", title: L("Ordner", "Folders"), symbol: "folder", paragraphs: [
                L("Ein Klick auf einen Ordner zeigt seinen Inhalt. Mit einem Rechtsklick wählst du unter **Inhalt anzeigen als**, wie:",
                  "Click a folder to show its contents. Right-click it and use **View content as** to choose how:"),
                L("• **Fächer** zeigt die ersten Dateien als Bogen über dem Dock, den Rest öffnest du im Finder.",
                  "• **Fan** shows the first files as an arc above the Dock; open the rest in Finder."),
                L("• **Gitter** zeigt alle Dateien mit Vorschaubild. Unterordner öffnen sich im selben Fenster.",
                  "• **Grid** shows all files with a preview picture. Subfolders open in the same window."),
                L("• **Liste** zeigt ein Menü, in dem du auch Unterordner aufklappen kannst.",
                  "• **List** shows a menu in which you can also open subfolders."),
                L("• **Wie im Dock** übernimmt die Einstellung deines echten Docks.", "• **Same as Dock** uses the setting of your real Dock."),
                L("Schließen kannst du Fächer und Gitter mit **esc** oder einem Klick daneben. Steht das Dock links oder rechts, erscheint statt des Fächers das Gitter.",
                  "Close the fan or grid with **esc** or by clicking elsewhere. If the Dock is on the left or right, the grid appears instead of the fan."),
                L("Beim ersten Öffnen fragt macOS vielleicht, ob DockMirror auf Downloads, Dokumente oder den Schreibtisch zugreifen darf. Ohne diese Erlaubnis bleibt der Ordner in DockMirror leer oder nicht lesbar.",
                  "The first time, macOS may ask whether DockMirror may access Downloads, Documents or the Desktop. Without this permission the folder stays empty or unreadable in DockMirror."),
                L("Die Sortierung übernimmt DockMirror vom echten Dock.", "DockMirror takes the sort order from the real Dock."),
            ]),
            HelpTopic(id: "drop", title: L("Dateien ziehen", "Dragging Files"), symbol: "arrow.down.doc", paragraphs: [
                L("Zieh Dateien auf ein Symbol. Wird es dunkel, kannst du loslassen.", "Drag files onto an icon. When it turns dark, you can let go."),
                L("• **Auf eine App:** öffnet die Dateien damit. Halte **⌥⌘** gedrückt, wenn die App die Dateiart nicht als ihre kennt.",
                  "• **Onto an app:** opens the files with it. Hold **⌥⌘** if the app does not recognize the file type as its own."),
                L("• **Auf einen Ordner:** verschiebt die Dateien dorthin. Liegen sie auf einem anderen Laufwerk, werden sie kopiert.",
                  "• **Onto a folder:** moves the files there. If they are on another drive, they are copied."),
                L("• **Auf den Papierkorb:** legt sie in den Papierkorb. Laufwerke werden ausgeworfen.",
                  "• **Onto the Trash:** moves them to the Trash. Drives are ejected."),
                L("**Zusatztasten bei Ordnern**", "**Modifier keys for folders**"),
                L("• **⌥** kopiert immer.", "• **⌥** always copies."),
                L("• **⌘** verschiebt immer.", "• **⌘** always moves."),
                L("**Vorhandene Dateien ersetzt DockMirror nie.** Gibt es den Namen im Ordner schon, kannst du beide behalten. Die neue Datei bekommt dann eine Nummer.",
                  "**DockMirror never replaces existing files.** If the name is already taken in the folder, you can keep both. The new file then gets a number."),
                L("Beendest du DockMirror während einer Kopie, wartet es, bis sie fertig ist.", "If you quit DockMirror while it is copying, it waits until the copy is complete."),
            ]),
            HelpTopic(id: "trash", title: L("Papierkorb", "Trash"), symbol: "trash", paragraphs: [
                L("• **Klick** öffnet den Papierkorb im Finder.", "• **Click** opens the Trash in Finder."),
                L("• **Rechtsklick** und **Papierkorb entleeren …** löscht nach einer Rückfrage alles darin.",
                  "• **Right-click** and **Empty Trash…** erases everything in it after asking you."),
                L("**Achtung:** Entleeren löscht endgültig, auch auf angeschlossenen externen Laufwerken. Es lässt sich nicht rückgängig machen.",
                  "**Caution:** Emptying is permanent, also on connected external drives. It cannot be undone."),
                L("Das Entleeren übernimmt der Finder. macOS fragt deshalb beim ersten Mal, ob DockMirror den Finder steuern darf. Hast du das abgelehnt, erlaube es in den [Systemeinstellungen unter Automation](\(automationSettings)).",
                  "Finder does the emptying. macOS therefore asks the first time whether DockMirror may control Finder. If you declined, allow it in [System Settings under Automation](\(automationSettings))."),
            ]),
            HelpTopic(id: "look", title: L("Größe, Lage und Ausblenden", "Size, Position and Hiding"), symbol: "slider.horizontal.3", paragraphs: [
                L("Größe, Lage (unten, links oder rechts) und Reihenfolge der Symbole kommen immer vom echten Dock. Du änderst sie in den Systemeinstellungen unter „Schreibtisch & Dock“.",
                  "Size, position (bottom, left or right) and order of the icons always come from the real Dock. Change them in System Settings under “Desktop & Dock”."),
                L("Zwei Dinge kannst du für die Kopie eigens festlegen, im Dock-Symbol in der Menüleiste:",
                  "Two things can be set separately for the copy, using the Dock icon in the menu bar:"),
                L("• **Vergrößerung** vergrößert die Symbole unter der Maus.", "• **Magnification** enlarges the icons under the pointer."),
                L("• **Automatisch ausblenden** versteckt die Kopie, bis du die Maus an den Bildschirmrand bewegst.",
                  "• **Hide Automatically** hides the copy until you move the pointer to the edge of the display."),
                L("Beide kennen **Wie im Dock**, **Ein** und **Aus**.", "Both offer **Same as Dock**, **On** and **Off**."),
            ]),
            HelpTopic(id: "displays", title: L("Bildschirme und Vollbild", "Displays and Full Screen"), symbol: "display.2", paragraphs: [
                L("Die Kopie erscheint auf jedem Bildschirm, auf dem das echte Dock gerade nicht steht. Schließt du einen Bildschirm an oder ab, passt DockMirror sich von selbst an.",
                  "The copy appears on every display that does not currently have the real Dock. When you connect or disconnect a display, DockMirror adapts by itself."),
                L("**Das echte Dock springt auf einen anderen Bildschirm**", "**The real Dock jumps to another display**"),
                L("Das macht macOS selbst: Drückst du die Maus an den unteren Rand eines Bildschirms, holt es das Dock dorthin. Die Kopie erscheint dann auf dem anderen. Zurück geht es genauso: Drück die Maus dort an den unteren Rand, wo das echte Dock stehen soll.",
                  "macOS does this: when you push the pointer against the bottom edge of a display, it brings the Dock there. The copy then appears on the other one. To move it back, push the pointer against the bottom edge of the display where you want the real Dock."),
                L("**Vollbild**", "**Full screen**"),
                L("Läuft auf einem Bildschirm eine App im Vollbild, verschwindet die Kopie dort und kommt danach sofort zurück. Brauchst du das Dock im Vollbild, drück die Maus an den unteren Rand. Dann holt macOS das echte hervor.",
                  "When an app is in full screen on a display, the copy disappears there and returns right afterwards. If you need the Dock in full screen, push the pointer against the bottom edge. macOS then brings up the real one."),
            ]),
            HelpTopic(id: "permissions", title: L("Freigaben", "Permissions"), symbol: "lock.shield", paragraphs: [
                L("Beide Freigaben sind freiwillig. Ohne sie funktionieren Symbole, Ordner, Papierkorb und das Ziehen von Dateien trotzdem.",
                  "Both permissions are optional. Without them, icons, folders, the Trash and dragging files still work."),
                L("• **Bedienungshilfen** liefern Badges, abgelegte Fenster und die Fensterliste. [In den Systemeinstellungen öffnen](\(accessibilitySettings))",
                  "• **Accessibility** provides badges, minimized windows and the window list. [Open in System Settings](\(accessibilitySettings))"),
                L("• **Bildschirmaufnahme** liefert die kleinen Bilder der Fenster. [In den Systemeinstellungen öffnen](\(recordingSettings))",
                  "• **Screen Recording** provides the small window pictures. [Open in System Settings](\(recordingSettings))"),
                L("Schalte dort DockMirror ein. Wirkt es nicht gleich, beende DockMirror und öffne es neu. Solange etwas fehlt, steht im Menü der Eintrag **Freigaben für Badges und abgelegte Fenster …**",
                  "Turn on DockMirror there. If it has no effect right away, quit DockMirror and open it again. As long as something is missing, the menu shows **Permissions for Badges and Minimized Windows…**"),
                L("**Deine Daten:** Die Fensterbilder liegen nur im Arbeitsspeicher. Sie werden weder gespeichert noch verschickt.",
                  "**Your data:** The window pictures are only kept in memory. They are neither stored nor sent anywhere."),
            ]),
            HelpTopic(id: "trouble", title: L("Wenn etwas nicht klappt", "Troubleshooting"), symbol: "wrench.and.screwdriver", paragraphs: [
                L("**Ich sehe keine Kopie des Docks**", "**I don’t see a copy of the Dock**"),
                L("• Ist mehr als ein Bildschirm angeschlossen, und sind sie nicht auf „Synchronisieren“ gestellt?",
                  "• Is more than one display connected, and are they not set to mirror each other?"),
                L("• Läuft auf dem Bildschirm eine App im Vollbild? Dann ist die Kopie absichtlich weg.", "• Is an app in full screen on that display? Then the copy is hidden on purpose."),
                L("• Ist Ausblenden eingeschaltet? Beweg die Maus an den Bildschirmrand oder stell **Automatisch ausblenden** auf **Aus**.",
                  "• Is hiding turned on? Move the pointer to the edge of the display or set **Hide Automatically** to **Off**."),
                L("**Badges, abgelegte Fenster oder Vorschau fehlen**", "**Badges, minimized windows or previews are missing**"),
                L("Prüfe die Freigaben. Ist DockMirror dort eingeschaltet und es fehlt trotzdem etwas, schalte es einmal aus und wieder ein und starte DockMirror neu.",
                  "Check the permissions. If DockMirror is turned on there and something is still missing, turn it off and on again and restart DockMirror."),
                L("**Eine Datei mit der Endung .partial liegt im Ordner**", "**A file ending in .partial is in the folder**"),
                L("Sie heißt „DockMirror-….partial“ und stammt von einer abgebrochenen Kopie, etwa nach einem Stromausfall. Das Original liegt noch am alten Platz. Vergewissere dich davon, dann kannst du sie löschen.",
                  "It is called “DockMirror-….partial” and comes from an interrupted copy, for example after a power failure. The original is still in its old place. Make sure of that, then you can delete it."),
                L("**Nach einem macOS-Update fehlt etwas**", "**Something is missing after a macOS update**"),
                L("Für einige Funktionen gibt es von Apple keine offizielle Schnittstelle, etwa für Fenster auf anderen Spaces. Ein macOS-Update kann sie stören. Sieh nach, ob es ein Update für DockMirror gibt.",
                  "Apple offers no official interface for some functions, such as windows in other spaces. A macOS update can break them. Check whether there is an update for DockMirror."),
            ]),
        ] + (updates ? [
            HelpTopic(id: "updates", title: L("Updates", "Updates"), symbol: "arrow.triangle.2.circlepath", paragraphs: [
                L("• **Nach Updates suchen …** im Menü sieht sofort nach.", "• **Check for Updates…** in the menu checks right away."),
                L("• **Automatisch nach Updates suchen** sieht regelmäßig von selbst nach. Beim zweiten Start fragt DockMirror einmal, ob du das möchtest.",
                  "• **Check for Updates Automatically** checks regularly by itself. DockMirror asks once, on the second launch, whether you want this."),
                L("Abgerufen wird nur die Versionsliste von fu-sion.info. Angaben zu deinen Fenstern oder Dateien werden nicht gesendet. Jedes Update wird vor der Installation auf seine Signatur geprüft.",
                  "Only the version list on fu-sion.info is fetched. No details about your windows or files are sent. Every update’s signature is verified before it is installed."),
            ]),
        ] : []) + [
            HelpTopic(id: "about", title: L("Entfernen und Kontakt", "Removal and Contact"), symbol: "envelope", paragraphs: [
                L("**DockMirror entfernen**", "**Remove DockMirror**"),
                L("Schalte **Bei der Anmeldung starten** aus, beende DockMirror über das Menü und zieh die App aus dem Ordner „Programme“ in den Papierkorb. An deinem echten Dock ändert sich nichts.",
                  "Turn off **Start at Login**, quit DockMirror from the menu and drag the app from the Applications folder to the Trash. Your real Dock stays as it is."),
                L("**Voraussetzungen**", "**Requirements**"),
                L("Ein Mac mit Apple-Chip (M1 oder neuer), macOS 26 oder neuer und mindestens zwei Bildschirme.",
                  "A Mac with Apple silicon (M1 or later), macOS 26 or later and at least two displays."),
                L("**Fehler oder Wunsch melden**", "**Report a problem or a wish**"),
                L("Schreib an [info@fu-sion.info](mailto:info@fu-sion.info). Hilfreich sind die Version (im Menü unter **Über DockMirror**), deine macOS-Version und wie deine Bildschirme angeordnet sind.",
                  "Write to [info@fu-sion.info](mailto:info@fu-sion.info). Helpful details are the version (in the menu under **About DockMirror**), your macOS version and how your displays are arranged."),
                L("DockMirror ist kostenlos und Open Source (MIT-Lizenz): [Website](\(About.website)) · [Quelltext auf GitHub](\(About.source))",
                  "DockMirror is free and open source (MIT License): [Website](\(About.website)) · [Source code on GitHub](\(About.source))"),
            ]),
        ]
    }
}
