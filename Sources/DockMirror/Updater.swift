import AppKit
import Sparkle

/// Suche nach Updates (Sparkle). Ohne Adresse oder Schlüssel in der Info.plist bleibt sie aus, etwa in Tests und eigenen Bauten.
final class Updater {
    static let shared = Updater()
    private let controller: SPUStandardUpdaterController?

    var isAvailable: Bool { controller != nil }

    /// Sparkle merkt sich die Wahl und fragt beim zweiten Start einmal nach.
    var checksAutomatically: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    private init() {
        func isSet(_ key: String) -> Bool { (Bundle.main.object(forInfoDictionaryKey: key) as? String)?.isEmpty == false }
        controller = isSet("SUFeedURL") && isSet("SUPublicEDKey")
            ? SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil) : nil
    }

    func start() { controller?.startUpdater() }

    func check() {
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }
}
