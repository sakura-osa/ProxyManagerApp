import AppKit

/// Proxy state used to pick the tray icon. Mirrors Windows `PacState`.
enum ProxyIconState: String, Equatable {
    case enabled    // PAC only
    case manual     // manual proxy only
    case disabled
    case mixed      // PAC and manual proxy both on
    case unknown

    /// Artwork stem under `Resources/icons/`.
    /// State artwork uses the active proxy profile type where the state alone is ambiguous.
    func fileStem(manualContext: Bool) -> String {
        switch self {
        case .enabled: return "pac_on"
        case .manual: return "man_on"
        case .disabled: return manualContext ? "man_off" : "pac_off"
        case .mixed: return manualContext ? "man_warn" : "pac_warn"
        case .unknown: return manualContext ? "man_unknown" : "pac_unknown"
        }
    }

    /// Used only when no artwork can be loaded, so the menu bar never goes blank.
    var systemSymbolName: String {
        switch self {
        case .enabled: return "network"
        case .manual: return "server.rack"
        case .disabled: return "network.slash"
        case .mixed: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }
}

/// Tray and app icons. Status (and PAC vs manual) is differentiated by glyph.
///
/// Artwork lives in `ProxyManagerApp/Resources` and is copied by `build_app.sh` into
/// `<app>/Contents/Resources`:
///
///     icons/pac_on_20.png              preferred tray size (default)
///     icons/pac_on_18.png              smaller tray size
///     icons/pac_on.png                 32 px (Retina / fallback)
///     icons/man_on_*.png               manual-proxy “on” (distinct from PAC)
///     icons/man_warn_*.png, man_unknown_*.png for manual mixed / unknown states
///     icons/app.png, AppIcon.icns      application icon
///
/// Resources are read from `Bundle.main` only. Never use SwiftPM resources / `Bundle.module` here:
/// its accessor calls `fatalError` at launch when its resource bundle is missing.
/// Every failure falls back to an SF Symbol template instead of crashing.
enum IconStore {
    /// Default menu-bar icon point size. Change this to switch the preferred asset suffix
    /// (`_20` for 20, `_18` for 18, etc.). Multi-representation images still include other sizes.
    static var defaultTrayPointSize: CGFloat = 20

    private static let lock = NSLock()
    private static var cache: [String: NSImage] = [:]
    private static var reported: Set<String> = []

    // MARK: Public

    static func trayIcon(
        state: ProxyIconState,
        manualContext: Bool = false,
        pointSize: CGFloat = defaultTrayPointSize
    ) -> NSImage {
        let sizeKey = Int(pointSize.rounded())
        let stem = state.fileStem(manualContext: manualContext)
        return cached("tray|\(stem)|\(sizeKey)") {
            if let image = loadStatusImage(stem: stem, pointSize: pointSize) {
                return image
            }
            report("no artwork for \(stem); using a symbol")
            return symbolImage(for: state, pointSize: pointSize)
        }
    }

    /// Composite tray icon: base proxy-status glyph with an optional monochrome privacy badge.
    /// Kept as a **template** image so the menu bar tints it with the system appearance
    /// (light/dark, accent) just like other menu-bar icons.
    static func trayIconWithPrivacy(
        state: ProxyIconState,
        manualContext: Bool = false,
        privacyResult: String,
        pointSize: CGFloat = defaultTrayPointSize
    ) -> NSImage {
        let base = trayIcon(state: state, manualContext: manualContext, pointSize: pointSize)
        let badgeKey: String
        switch privacyResult {
        case "passed": badgeKey = "passed"
        case "failed": badgeKey = "failed"
        case "error": badgeKey = "error"
        default: return base
        }
        let sizeKey = Int(pointSize.rounded())
        let stem = state.fileStem(manualContext: manualContext)
        return cached("tray|\(stem)|\(sizeKey)|privMono|\(badgeKey)") {
            compositeWithPrivacyBadge(base: base, privacyResult: privacyResult, pointSize: pointSize)
        }
    }

    /// Draws a black-and-white privacy badge onto the base template glyph.
    /// Uses only black/clear so the composite stays a valid template mask.
    private static func compositeWithPrivacyBadge(base: NSImage, privacyResult: String, pointSize: CGFloat) -> NSImage {
        let size = NSSize(width: pointSize, height: pointSize)
        let image = NSImage(size: size)
        image.lockFocus()
        // Draw base (template artwork / symbol).
        base.draw(in: NSRect(origin: .zero, size: size),
                  from: NSRect(origin: .zero, size: base.size),
                  operation: .sourceOver,
                  fraction: 1.0,
                  respectFlipped: true,
                  hints: [.interpolation: NSImageInterpolation.high])

        let badgeDiameter = max(7.0, pointSize * 0.42)
        let badgeRect = NSRect(
            x: size.width - badgeDiameter + 1,
            y: -1,
            width: badgeDiameter,
            height: badgeDiameter
        )
        // Monochrome filled circle (black = opaque in the template mask).
        NSColor.black.setFill()
        NSBezierPath(ovalIn: badgeRect).fill()
        // Punch a slightly smaller hole / draw a ring via destinationOut for contrast.
        // For template icons a solid disk with a white (cleared) glyph works best:
        // clear the glyph area so the badge reads as a ring-ish mark when tinted.
        let symbolName: String
        switch privacyResult {
        case "passed": symbolName = "checkmark"
        case "failed": symbolName = "exclamationmark"
        default: symbolName = "xmark"
        }
        let config = NSImage.SymbolConfiguration(pointSize: badgeDiameter * 0.55, weight: .black)
        if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            // Draw glyph in white then use sourceIn... simpler: destinationOut on black badge.
            let symbolSize = symbol.size
            let symbolOrigin = NSPoint(
                x: badgeRect.midX - symbolSize.width / 2,
                y: badgeRect.midY - symbolSize.height / 2
            )
            // Invert: black glyph on black badge is invisible; clear glyph through the badge.
            symbol.draw(in: NSRect(origin: symbolOrigin, size: symbolSize),
                        from: .zero,
                        operation: .destinationOut,
                        fraction: 1.0,
                        respectFlipped: true,
                        hints: nil)
        }
        image.unlockFocus()
        // Critical: keep template so menu-bar appearance (light/dark) tints the icon.
        image.isTemplate = true
        return image
    }

    static func appIcon(pointSize: CGFloat = 32) -> NSImage {
        return cached("app|\(Int(pointSize))") {
            let size = NSSize(width: pointSize, height: pointSize)
            // The bundle icon is multi-resolution; prefer it over the 32 px PNG.
            if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
               let image = NSImage(contentsOf: url) {
                image.size = size
                return image
            }
            if let image = loadStatusImage(stem: "app", pointSize: pointSize) {
                return image
            }
            report("no app icon found; using a symbol")
            return symbolImage(for: .enabled, pointSize: pointSize)
        }
    }

    // MARK: Lookup

    private static func loadStatusImage(stem: String, pointSize: CGFloat) -> NSImage? {
        for root in iconRoots() {
            if let image = makeImage(directory: root, stem: stem, pointSize: pointSize) {
                return image
            }
        }
        return nil
    }

    /// File name candidates ordered for the requested point size.
    /// Default tray size 20 prefers `_20.png`, then `_18.png`, then the 32 px base.
    private static func fileNames(stem: String, pointSize: CGFloat) -> [String] {
        let preferred = Int(pointSize.rounded())
        var names: [String] = []
        if preferred > 0 {
            names.append("\(stem)_\(preferred).png")
        }
        for n in [20, 18, 32] where n != preferred {
            if n == 32 {
                names.append("\(stem).png")
            } else {
                names.append("\(stem)_\(n).png")
            }
        }
        // De-dupe while preserving order
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    /// One NSImage holding the preferred size plus fallbacks, so AppKit can pick a sharp representation.
    /// Icons are monochrome masks marked as template images so the menu bar tints them like
    /// system status items. PAC vs manual and on/off/mixed/unknown differ by glyph shape.
    private static func makeImage(directory: URL, stem: String, pointSize: CGFloat) -> NSImage? {
        let size = NSSize(width: pointSize, height: pointSize)
        let image = NSImage(size: size)
        var found = 0
        for name in fileNames(stem: stem, pointSize: pointSize) {
            let url = directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data) else { continue }
            rep.size = size
            image.addRepresentation(rep)
            found += 1
        }
        guard found > 0 else { return nil }
        image.isTemplate = true
        return image
    }

    private static func iconRoots() -> [URL] {
        var roots: [URL] = []
        if let resources = Bundle.main.resourceURL {
            roots.append(resources.appendingPathComponent("icons", isDirectory: true))
        }
        #if DEBUG
        roots.append(contentsOf: sourceTreeIconRoots())
        #endif
        return roots
    }

    #if DEBUG
    /// `swift run` has no .app bundle: look for the icons in the source tree above the executable.
    private static func sourceTreeIconRoots() -> [URL] {
        guard var directory = Bundle.main.executableURL?.deletingLastPathComponent() else { return [] }
        for _ in 0..<8 {
            let candidate = directory.appendingPathComponent("ProxyManagerApp/Resources/icons", isDirectory: true)
            if FileManager.default.fileExists(atPath: candidate.path) { return [candidate] }
            directory.deleteLastPathComponent()
        }
        return []
    }
    #endif

    // MARK: Fallback and caching

    private static func cached(_ key: String, _ make: () -> NSImage) -> NSImage {
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[key] { return hit }
        let image = make()
        cache[key] = image
        return image
    }

    /// Logs each distinct problem once (callers hold the lock through `cached`).
    private static func report(_ message: String) {
        if reported.insert(message).inserted {
            AppLog.warning("IconStore: \(message)")
        }
    }

    private static func symbolImage(for state: ProxyIconState, pointSize: CGFloat) -> NSImage {
        let size = NSSize(width: pointSize, height: pointSize)
        guard let symbol = NSImage(systemSymbolName: state.systemSymbolName, accessibilityDescription: nil) else {
            return NSImage(size: size)
        }
        let configured = symbol.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)) ?? symbol
        configured.isTemplate = true
        configured.size = size
        return configured
    }
}
