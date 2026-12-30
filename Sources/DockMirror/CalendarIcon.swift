import AppKit

/// Kalender-Symbol mit dem heutigen Datum. Das echte Dock lässt es vom System zeichnen; derselbe Aufruf ist
/// nicht öffentlich dokumentiert. Fehlt er in einer künftigen macOS-Version, bleibt das normale App-Symbol.
enum CalendarIcon {
    private static var cache: (day: Date, image: NSImage)?

    private static let loaded = ["IconServices", "CalendarUIKit"].allSatisfy {
        dlopen("/System/Library/PrivateFrameworks/\($0).framework/\($0)", RTLD_NOW) != nil
    }

    static func matches(_ url: URL?) -> Bool { url?.path == "/System/Applications/Calendar.app" }

    static func image(for date: Date = Date()) -> NSImage? {
        let day = Calendar.current.startOfDay(for: date)
        if let cache, cache.day == day { return cache.image }
        guard loaded, let image = make(day).flatMap(rasterized) else { return nil }
        cache = (day, image)
        return image
    }

    private static func make(_ day: Date) -> NSImage? {
        typealias InitIcon = @convention(c) (AnyObject, Selector, NSDate, NSCalendar, Int) -> Unmanaged<AnyObject>?
        typealias InitImage = @convention(c) (AnyObject, Selector, AnyObject, Bool, Bool) -> Unmanaged<AnyObject>?
        let initIcon = NSSelectorFromString("initWithDate:calendar:format:")
        let initImage = NSSelectorFromString("initWithISIcon:allowingPlaceholder:allowTranslucency:")
        guard let iconClass = NSClassFromString("ISIcon"),
              let blankIcon = allocate(iconClass), blankIcon.responds(to: initIcon),
              let icon = unsafeBitCast(blankIcon.method(for: initIcon), to: InitIcon.self)(
                blankIcon, initIcon, day as NSDate, Calendar.current as NSCalendar, 0)?.takeUnretainedValue(),
              let blankImage = allocate(NSImage.self), blankImage.responds(to: initImage) else { return nil }
        // Ohne Platzhalter (das Bild ist beim ersten Zeichnen schon fertig) und ohne Transparenzeffekte.
        return unsafeBitCast(blankImage.method(for: initImage), to: InitImage.self)(
            blankImage, initImage, icon, false, false)?.takeUnretainedValue() as? NSImage
    }

    /// Das Systembild bleibt leer, wenn es direkt in ein Fenster gezeichnet wird; als festes Bild klappt es.
    private static func rasterized(_ image: NSImage) -> NSImage? {
        let side = 256
        guard let bitmap = image.rasterized(side: side) else { return nil }
        // Leer geblieben: lieber das normale App-Symbol.
        guard (bitmap.colorAt(x: side / 2, y: side / 6)?.alphaComponent ?? 0) > 0.5, let result = bitmap.cgImage else { return nil }
        return NSImage(cgImage: result, size: NSSize(width: side / 2, height: side / 2))
    }

    private static func allocate(_ type: AnyClass) -> NSObject? {
        (type as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject
    }
}
