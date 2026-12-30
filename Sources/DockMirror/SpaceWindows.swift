import AppKit

/// Fenster im Vollbild oder auf einem anderen Space. Die Bedienungshilfen nennen sie nicht, die Fensterliste des Systems schon.
/// Zuordnung und Wechsel sind nicht öffentlich dokumentiert; fehlen die Aufrufe, bleibt es bei den Fenstern des aktuellen Space.
enum SpaceWindows {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias ProcessForPID = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFront = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> Int32

    private typealias Capture = @convention(c) (Int32, UnsafeMutablePointer<CGWindowID>, UInt32, UInt32) -> Unmanaged<CFArray>?
    private typealias ElementFromToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }
    private static let mainConnection = function("CGSMainConnectionID", as: MainConnection.self)
    private static let copyDisplaySpaces = function("CGSCopyManagedDisplaySpaces", as: CopyDisplaySpaces.self)
    private static let copySpaces = function("CGSCopySpacesForWindows", as: CopySpaces.self)
    private static let processForPID = function("GetProcessForPID", as: ProcessForPID.self)
    private static let setFront = function("_SLPSSetFrontProcessWithOptions", as: SetFront.self)
    private static let capture = function("CGSHWCaptureWindowList", as: Capture.self)
    private static let elementFromToken = function("_AXUIElementCreateWithRemoteToken", as: ElementFromToken.self)

    static func list(of pid: pid_t, except known: Set<CGWindowID>) -> [(id: CGWindowID, title: String)] {
        guard let mainConnection, let copySpaces,
              let all = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return all.compactMap { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0,
                  info[kCGWindowIsOnscreen as String] as? Bool != true,
                  let id = info[kCGWindowNumber as String] as? CGWindowID, !known.contains(id),
                  let title = info[kCGWindowName as String] as? String, !title.isEmpty,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width > 60, frame.height > 60 else { return nil }
            // Geschlossene, nur noch vorgehaltene Fenster und verdeckte Tabs gehören zu keinem Space.
            let spaces = copySpaces(mainConnection(), 7, [id] as CFArray)?.takeRetainedValue() as? [Any] ?? []
            return spaces.isEmpty ? nil : (id, title)
        }
    }

    /// Holt das Fenster nach vorn; macOS wechselt dabei auf dessen Space.
    static func show(_ id: CGWindowID, of pid: pid_t) {
        var process = ProcessSerialNumber()
        let fromUser: UInt32 = 0x200
        if let processForPID, let setFront, processForPID(pid, &process) == noErr, setFront(&process, id, fromUser) == 0 {
            // Erst das Anheben löst den Wechsel des Space aus.
            if let element = element(id, of: pid) { AXUIElementPerformAction(element, kAXRaiseAction as CFString) }
            return
        }
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    /// Kennungen der Bildschirme, die gerade eine App im Vollbild oder in Split View zeigen.
    static func fullScreenDisplays() -> Set<String> {
        guard let mainConnection, let copyDisplaySpaces,
              let displays = copyDisplaySpaces(mainConnection())?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(displays.compactMap { display in
            (display["Current Space"] as? [String: Any])?["type"] as? Int == 4 ? display["Display Identifier"] as? String : nil
        })
    }

    /// ScreenCaptureKit scheitert bei Fenstern im Vollbild, die gerade nicht zu sehen sind.
    static func image(of id: CGWindowID) -> CGImage? {
        guard let mainConnection, let capture else { return nil }
        var id = id
        let options: UInt32 = 1 << 11 | 1 << 9  // ganzes Fenster, einfache Auflösung
        return (capture(mainConnection(), &id, 1, options)?.takeRetainedValue() as? [CGImage])?.first
    }

    /// Findet das Fenster über seine laufende Nummer in der App; die normale Fensterliste enthält es nicht.
    private static func element(_ id: CGWindowID, of pid: pid_t) -> AXUIElement? {
        guard let elementFromToken else { return nil }
        let deadline = Date(timeIntervalSinceNow: 0.5)
        for number in UInt64(0)..<2000 where Date() < deadline {
            var token = Data()
            withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: Int32(0x636f_636f)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: number) { token.append(contentsOf: $0) }
            guard let element = elementFromToken(token as CFData)?.takeRetainedValue() else { continue }
            AXUIElementSetMessagingTimeout(element, 0.1)
            if MinimizedWindows.windowID(element) == id,
               MinimizedWindows.attribute(element, kAXRoleAttribute) as? String == kAXWindowRole { return element }
        }
        return nil
    }
}
