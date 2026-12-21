import AppKit

/// Proxy state used to pick the tray icon. Mirrors Windows `PacState`.
enum ProxyIconState: String, Equatable {
    case enabled    // PAC only
    case manual     // manual proxy only
    case disabled
    case mixed      // PAC and manual proxy both on
    case unknown

    /// Same artwork names as Windows `IconStore.FileName`. A working manual proxy is "on": on Windows it used to
    /// fall through to "unknown" by accident, which made an active manual proxy look broken.
    var fileStem: String {
        switch self {
        case .enabled, .manual: return "pac_on"
        case .disabled: return "pac_off"
        case .mixed: return "pac_warn"
        case .unknown: return "pac_unknown"
        }
    }

    /// Used only when no artwork can be loaded, so the menu bar never goes blank.
    var systemSymbolName: String {
        switch self {
        case .enabled, .manual: return "network"
        case .disabled: return "network.slash"
        case .mixed: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }
}

/// Tray and app icons. Status is differentiated by glyph only (unified shared artwork).
///
/// Artwork lives in `ProxyManagerApp/Resources` and is copied by `build_app.sh` into
/// `<app>/Contents/Resources`:
///
///     icons/pac_on.png                 shared (32 px, used on Retina)
///     icons/pac_on_18.png              shared (18 px, used at 1x)
///     icons/app.png, AppIcon.icns      application icon
///
/// Resources are read from `Bundle.main` only. Never use SwiftPM resources / `Bundle.module` here:
/// its accessor calls `fatalError` at launch when its resource bundle is missing.
/// Every failure falls back to an SF Symbol template instead of crashing.
enum IconStore {
    private static let trayPointSize: CGFloat = 18
    private static let lock = NSLock()
    private static var cache: [String: NSImage] = [:]
    private static var reported: Set<String> = []

    // MARK: Public

    static func trayIcon(state: ProxyIconState) -> NSImage {
        cached("tray|\(state.fileStem)") {
            if let image = loadStatusImage(stem: state.fileStem, pointSize: trayPointSize) {
                return image
            }
            report("no artwork for \(state.fileStem); using a symbol")
            return symbolImage(for: state, pointSize: trayPointSize)
        }
    }

    static func appIcon(pointSize: CGFloat = 32) -> NSImage {
        cached("app|\(Int(pointSize))") {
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

    /// One NSImage holding the 18 px and the 32 px artwork, so AppKit picks the sharper one per display.
    /// Icons are monochrome masks marked as template images so the menu bar tints them like
    /// system status items (adapts to light/dark wallpaper and accent). Status is still
    /// differentiated by glyph shape (filled core / slash / warning triangle / question mark).
    private static func makeImage(directory: URL, stem: String, pointSize: CGFloat) -> NSImage? {
        let size = NSSize(width: pointSize, height: pointSize)
        let image = NSImage(size: size)
        var found = 0
        for name in ["\(stem)_18.png", "\(stem).png"] {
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
        // Keep as template so the menu bar applies the same system tint as other status items.
        // Status differentiation comes from the different SF Symbols (network / network.slash / etc.).
        configured.isTemplate = true
        configured.size = size
        return configured
    }
}
