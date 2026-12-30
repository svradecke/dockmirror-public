# DockMirror

Zeigt dein macOS-Dock auf jedem Bildschirm, der gerade keins hat. Das echte Dock wird nur gelesen, nie verändert. Im Vollbild verschwindet die Kopie.

*Shows your macOS Dock on every display that currently has none. Free, open source, English and German: <https://fu-sion.info/dockmirror/en/>*

Die Hilfe steht in der App: Symbol in der Menüleiste, „DockMirror-Hilfe“.

**Download, Hilfe, Datenschutz und Nutzungsbedingungen:** <https://fu-sion.info/dockmirror/> – kostenlos, von Apple beglaubigt. Benötigt macOS 26 oder neuer und einen Mac mit Apple-Chip.

Badges und abgelegte (minimierte) Fenster brauchen die Freigabe „Bedienungshilfen“, Miniaturbilder der Fenster zusätzlich „Bildschirmaufnahme“.

Rechtsklick auf einen Ordner wählt, ob er sich als Fächer, Gitter oder Liste öffnet. Ohne Auswahl gilt die Einstellung des echten Docks. Apps zeigen per Rechtsklick ihre Fenster sowie Ausblenden und Beenden (mit ⌥: Sofort beenden).

Beim Überfahren einer laufenden App erscheint eine Vorschau ihrer Fenster, ein Klick holt das Fenster nach vorn, auch abgelegte Fenster und solche im Vollbild oder auf einem anderen Space. Abschaltbar über das Symbol in der Menüleiste.

Dateien lassen sich auf Apps (öffnen), Ordner (verschieben, auf anderen Volumes kopieren; ⌥ kopiert, ⌘ verschiebt) und den Papierkorb ziehen. Vorhandene Dateien werden nie ersetzt.

    ./build.sh                    # baut build/DockMirror.app
    open build/DockMirror.app     # Beenden und Autostart über das Symbol in der Menüleiste
    swift test

Vergrößerung und automatisches Ausblenden folgen dem echten Dock oder lassen sich über das Symbol in der Menüleiste eigens ein- und ausschalten.

Eigene Bauten sind mit deinem Zertifikat signiert, sonst nur lokal. Mit `FEED_URL= ./build.sh` entsteht eine Fassung ohne Suche nach Updates.

DockMirror nutzt einige nicht dokumentierte Funktionen von macOS (Fenster anderer Spaces, Kalendersymbol). Ein macOS-Update kann sie stören.

## Lizenz

MIT, siehe `LICENSE`. Enthaltene Software Dritter: `THIRD-PARTY-NOTICES.md`.
