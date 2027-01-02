import AppKit
import SwiftUI

// MARK: - Shared chrome (tray panel + floating NSMenu)

/// Layout constants shared by tray profile popover and floating AppKit profile submenu.
enum ProxyMenuChrome {
    static let submenuMinWidth: CGFloat = 180
    static let submenuMaxWidth: CGFloat = 280
    static let rowHorizontalPad: CGFloat = 12
    static let rowVerticalPad: CGFloat = 5
    static let checkColumnWidth: CGFloat = 16
    static let rowHeight: CGFloat = 22
    static var checkmarkIdle: Color { Color.primary }
}


// MARK: - Tray-ordered catalog (floating context = configurable subset)

/// Stable ids for every tray menu entry, in tray display order.
/// Floating context menu shows a user-selected subset in this same order.
enum SharedMenuItemId: String, CaseIterable, Identifiable {
    case proxyDetails = "proxy_details"
    case privacy = "privacy"
    case proxyProfiles = "proxy_profiles"
    case toggleProxy = "toggle_proxy"
    case dnsLeak = "dns_leak"
    case webrtc = "webrtc"
    case showFloating = "show_floating"
    case alwaysOnTop = "always_on_top"
    case checkUpdate = "check_update"
    case autoUpdate = "auto_update"
    case settings = "settings"
    case about = "about"
    case quit = "quit"

    var id: String { rawValue }

    /// Defaults when the user has not customized the floating menu.
    static let floatingDefaults: [SharedMenuItemId] = [
        .proxyProfiles, .toggleProxy, .privacy, .dnsLeak, .webrtc, .settings, .showFloating
    ]

    var localizationKey: String {
        switch self {
        case .proxyDetails: return "menu_proxy_details"
        case .privacy: return "privacy_status"
        case .proxyProfiles: return "proxy_profiles"
        case .toggleProxy: return "turn_off_system_proxy" // label is dynamic at runtime
        case .dnsLeak: return "run_dns_test"
        case .webrtc: return "webrtc_menu"
        case .showFloating: return "menu_show_floating"
        case .alwaysOnTop: return "menu_always_on_top"
        case .checkUpdate: return "check_update"
        case .autoUpdate: return "auto_update"
        case .settings: return "settings"
        case .about: return "about"
        case .quit: return "quit"
        }
    }

    /// Label for the settings multi-select (not the live dynamic titles).
    var settingsLabel: String {
        switch self {
        case .toggleProxy:
            return L10n.t("turn_off_system_proxy") + " / " + L10n.t("turn_on_system_proxy")
        case .privacy:
            return L10n.t("privacy_status")
        default:
            return L10n.t(localizationKey)
        }
    }
}


// MARK: - Model

/// One enabled proxy profile as shown in menus.
struct SharedMenuProfile: Identifiable, Equatable {
    let id: String
    let title: String
    let checked: Bool
}

struct SharedMenuProfileSection: Equatable {
    let title: String
    let profiles: [SharedMenuProfile]
}

/// Snapshot of menu content derived from app state.
/// Tray and floating both read this so labels, checks, and sections stay in sync.
struct SharedMenuModel: Equatable {
    var profileSections: [SharedMenuProfileSection]
    var proxyOn: Bool
    var privacyTitle: String
    var privacyAbnormal: Bool
    var activeSummary: String

    /// Profile submenu width: longest title + trailing check column + padding.
    var profileSubmenuWidth: CGFloat {
        let font = NSFont.menuFont(ofSize: 0)
        let titles = profileSections.flatMap(\.profiles).map(\.title)
        let maxTitle = titles
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 80
        let w = maxTitle + ProxyMenuChrome.checkColumnWidth + ProxyMenuChrome.rowHorizontalPad * 2 + 16
        return min(max(w, ProxyMenuChrome.submenuMinWidth), ProxyMenuChrome.submenuMaxWidth)
    }

    @MainActor
    static func build(manager: ProxyManager) -> SharedMenuModel {
        build(manager: manager, privacy: .shared)
    }

    @MainActor
    static func build(
        manager: ProxyManager,
        privacy: PrivacyCheckHistoryStore
    ) -> SharedMenuModel {
        let pac = manager.profiles.filter { $0.kind == .pac && $0.enabled }
        let manual = manager.profiles.filter { $0.kind == .manual && $0.enabled }

        func title(for profile: ProxyProfile) -> String {
            let name = manager.localizedName(for: profile)
            return profile.kind == .manual
                ? "\(name) (\(L10n.t("type_manual")))"
                : name
        }

        func section(_ header: String, _ list: [ProxyProfile]) -> SharedMenuProfileSection? {
            guard !list.isEmpty else { return nil }
            return SharedMenuProfileSection(
                title: header,
                profiles: list.map {
                    SharedMenuProfile(
                        id: $0.id,
                        title: title(for: $0),
                        checked: manager.activePreset == $0.id
                    )
                }
            )
        }

        var sections: [SharedMenuProfileSection] = []
        if let s = section(L10n.t("section_auto"), pac) { sections.append(s) }
        if let s = section(L10n.t("section_manual"), manual) { sections.append(s) }

        let abnormal: Bool = {
            let r = privacy.latestOverallResult
            return r == "failed" || r == "error"
        }()

        let privacyTitle: String = {
            if abnormal {
                return "⚠️ \(L10n.t("privacy_status")): \(privacy.aggregateStatus)"
            }
            return "\(L10n.t("privacy_status")): \(privacy.aggregateStatus)"
        }()

        return SharedMenuModel(
            profileSections: sections,
            proxyOn: manager.activePreset != "none" || manager.externalProxy != nil,
            privacyTitle: privacyTitle,
            privacyAbnormal: abnormal,
            activeSummary: manager.activeSummary
        )
    }
}

// MARK: - Actions (single implementation for tray + floating)

@MainActor
enum SharedMenuAction {
    case applyProfile(String)
    case toggleProxy
    case openProxyDetails
    case openPrivacy
    case runDnsCheck
    case openWebRTC
    case checkUpdate
    case openSettings
    case toggleShowFloating
    case toggleAlwaysOnTop
    case toggleAutoUpdate
    case openAbout
    case quit
}

@MainActor
enum SharedMenuActions {
    static func perform(_ action: SharedMenuAction, manager: ProxyManager) {
        switch action {
        case .applyProfile(let id):
            manager.applyProfile(id: id)

        case .toggleProxy:
            manager.toggleProxy()

        case .openProxyDetails:
            bringMainWindow(tab: "status")

        case .openPrivacy:
            bringMainWindow(tab: "dnsleak")

        case .runDnsCheck:
            let proxyActive = manager.activePreset != "none" || manager.externalProxy != nil
            if proxyActive {
                SharedMenuWindowPresenter.showDNSLeakCheck()
                DnsLeakInteractiveSession.shared.onDialogAppear()
                DnsLeakInteractiveSession.shared.startNewCheckPublic()
            } else {
                DnsLeakChecker.runFromTray(proxyActive: false)
            }

        case .openWebRTC:
            AppSettings.shared.openWebRTCTest()

        case .checkUpdate:
            MenuActions.checkForUpdates()

        case .openSettings:
            bringMainWindow(tab: "general")

        case .toggleShowFloating:
            AppSettings.shared.showFloatingWindow.toggle()

        case .toggleAlwaysOnTop:
            AppSettings.shared.floatingAlwaysOnTop.toggle()

        case .toggleAutoUpdate:
            AppSettings.shared.autoCheckUpdates.toggle()

        case .openAbout:
            SharedMenuWindowPresenter.showAbout(manager: manager)

        case .quit:
            NSApp.terminate(nil)
        }
    }

    private static func bringMainWindow(tab: String = "general") {
        MainWindowBridge.open(tab: tab)
    }
}




// MARK: - Close action for standalone NSWindow dialogs

/// Injected when About / DNS Leak dialogs are presented outside SwiftUI sheets
/// (floating-window context menu path). Sheet presentation leaves this nil so
/// `@Environment(\.dismiss)` continues to work for the tray / Settings path.
private struct StandaloneWindowCloseKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var standaloneWindowClose: (() -> Void)? {
        get { self[StandaloneWindowCloseKey.self] }
        set { self[StandaloneWindowCloseKey.self] = newValue }
    }
}

// MARK: - Dedicated windows opened from AppKit context menus

/// The floating-window NSMenu has no SwiftUI Environment, so it cannot use
/// @Environment(\.openWindow). Present these views directly instead of
/// posting sheet requests to ContentView (which may be hidden or not mounted).
@MainActor
private enum SharedMenuWindowPresenter {
    private static var windows: [String: NSWindow] = [:]

    static func showDNSLeakCheck() {
        show(
            id: "dnsleakcheck",
            title: "DNS Leak Check",
            size: NSSize(width: 520, height: 460)
        ) {
            DNSLeakCheckDialogView()
        }
    }

    static func showAbout(manager: ProxyManager) {
        show(
            id: "about",
            title: "About",
            size: NSSize(width: 500, height: 460)
        ) {
            AboutView(manager: manager)
                .environmentObject(manager)
        }
    }

    private static func show<Content: View>(
        id: String,
        title: String,
        size: NSSize,
        @ViewBuilder content: () -> Content
    ) {
        NSApp.activate(ignoringOtherApps: true)

        // Always rebuild the hosted root so dialogs (especially DNS Leak Check) re-run
        // onAppear and attach to DnsLeakInteractiveSession correctly. Reusing a stale
        // hosting controller left cancelled checks looking "still running" on reopen.
        if let existing = windows[id] ?? NSApp.windows.first(where: { $0.identifier?.rawValue == id }) {
            let root = content()
                .environment(\.standaloneWindowClose, { [weak existing] in
                    existing?.close()
                })
            existing.contentViewController = NSHostingController(rootView: root)
            existing.makeKeyAndOrderFront(nil)
            windows[id] = existing
            return
        }

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.identifier = NSUserInterfaceItemIdentifier(id)
        window.title = title
        // Provide a close action so OK / Cancel work when not presented as a sheet
        // (`@Environment(\.dismiss)` is a no-op for standalone NSHostingController windows).
        let root = content()
            .environment(\.standaloneWindowClose, { [weak window] in
                window?.close()
            })
        window.contentViewController = NSHostingController(rootView: root)
        window.isReleasedWhenClosed = false
        window.center()
        windows[id] = window
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { _ in
            Task { @MainActor in
                windows.removeValue(forKey: id)
                if id == "dnsleakcheck" {
                    // Title-bar close must kill the check the same way Cancel does.
                    DnsLeakInteractiveSession.shared.onDialogDisappear()
                }
            }
        }
        window.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Open main settings window from AppKit (floating menu has no openWindow)

/// MenuBarExtra's SwiftUI `openWindow` is only reachable while a View is alive.
/// Register it from the tray *label* (always mounted) so floating-menu actions can open
/// Settings / Proxy Details / Privacy without requiring Settings to have been opened once.
@MainActor
enum MainWindowBridge {
    /// Set by MenuBarExtra label / MenuBarView: opens Window(id: "main") and selects tab.
    static var opener: ((String) -> Void)?
    static var pendingTab: String?

    static func open(tab: String) {
        // Always stamp pendingTab first so a newly created ContentView opens on the target tab.
        pendingTab = tab
        NSApp.activate(ignoringOtherApps: true)
        if let opener {
            opener(tab)
            return
        }
        // Fallback if registration has not run yet: raise any existing main window, else post.
        if let w = NSApp.windows.first(where: {
            $0.identifier?.rawValue == "main" || $0.title == AppBrand.name
        }) {
            w.collectionBehavior.insert(.moveToActiveSpace)
            w.makeKeyAndOrderFront(nil)
            NotificationCenter.default.post(
                name: .openSettingsTab,
                object: nil,
                userInfo: ["tab": tab]
            )
            return
        }
        NotificationCenter.default.post(
            name: .openSettingsTab,
            object: nil,
            userInfo: ["tab": tab, "open": true]
        )
    }
}

// MARK: - AppKit menu (floating context menu)

@MainActor
enum SharedNSMenu {
    /// Floating window context menu — subset of tray, same profile row layout.
    static func buildFloating(manager: ProxyManager) -> NSMenu {
        let model = SharedMenuModel.build(manager: manager)
        let visible = AppSettings.shared.floatingMenuItemIdSet
        let menu = NSMenu()
        menu.autoenablesItems = false
        let target = SharedNSMenuTarget(manager: manager)
        objc_setAssociatedObject(
            menu,
            &SharedNSMenuTarget.assocKey,
            target,
            .OBJC_ASSOCIATION_RETAIN
        )

        // Tray group boundaries — separator only when the group changes between visible items.
        // 0: details+privacy  1: profiles+toggle  2: dns+webrtc  3: window  4: updates  5: settings+about  6: quit
        func group(of id: SharedMenuItemId) -> Int {
            switch id {
            case .proxyDetails, .privacy: return 0
            case .proxyProfiles, .toggleProxy: return 1
            case .dnsLeak, .webrtc: return 2
            case .showFloating, .alwaysOnTop: return 3
            case .checkUpdate, .autoUpdate: return 4
            case .settings, .about: return 5
            case .quit: return 6
            }
        }

        var lastGroup: Int? = nil

        func addSepIfNeeded(_ id: SharedMenuItemId) {
            let g = group(of: id)
            if let last = lastGroup, last != g {
                menu.addItem(.separator())
            }
            lastGroup = g
        }

        /// Standard AppKit check state. Custom NSMenuItem.view does not receive actions
        /// reliably when the menu is popped up from a nonactivating floating panel.
        func addToggleRow(title: String, checked: Bool, action: Selector, keyEquivalent: String) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
            item.target = target
            item.keyEquivalentModifierMask = [.command, .shift]
            item.state = checked ? .on : .off
            item.isEnabled = true
            menu.addItem(item)
        }

        for id in SharedMenuItemId.allCases where visible.contains(id) {
            switch id {
            case .proxyDetails:
                addSepIfNeeded(id)
                add(menu, title: L10n.t("menu_proxy_details"),
                    action: #selector(SharedNSMenuTarget.openProxyDetails(_:)), target: target,
                    keyEquivalent: "i")
                // Status caption under Proxy Details (same as tray).
                let status = NSMenuItem(title: model.activeSummary, action: nil, keyEquivalent: "")
                status.isEnabled = false
                menu.addItem(status)

            case .privacy:
                addSepIfNeeded(id)
                add(menu, title: model.privacyTitle,
                    action: #selector(SharedNSMenuTarget.openPrivacy(_:)), target: target,
                    keyEquivalent: "d")

            case .proxyProfiles:
                guard !model.profileSections.isEmpty else { break }
                addSepIfNeeded(id)
                let root = NSMenuItem(title: L10n.t("proxy_profiles"), action: nil, keyEquivalent: "")
                root.keyEquivalent = "g"
                root.keyEquivalentModifierMask = [.command, .shift]
                root.submenu = buildProfileSubmenu(model: model, target: target)
                menu.addItem(root)

            case .toggleProxy:
                addSepIfNeeded(id)
                add(menu,
                    title: L10n.t(model.proxyOn ? "turn_off_system_proxy" : "turn_on_system_proxy"),
                    action: #selector(SharedNSMenuTarget.toggleProxy(_:)), target: target,
                    keyEquivalent: "p")

            case .dnsLeak:
                addSepIfNeeded(id)
                add(menu, title: L10n.t("run_dns_test"),
                    action: #selector(SharedNSMenuTarget.runDnsCheck(_:)), target: target,
                    keyEquivalent: "l")

            case .webrtc:
                addSepIfNeeded(id)
                add(menu, title: L10n.t("webrtc_menu"),
                    action: #selector(SharedNSMenuTarget.openWebRTC(_:)), target: target,
                    keyEquivalent: "w")

            case .showFloating:
                addSepIfNeeded(id)
                addToggleRow(
                    title: L10n.t("menu_show_floating"),
                    checked: AppSettings.shared.showFloatingWindow,
                    action: #selector(SharedNSMenuTarget.toggleShowFloating(_:)),
                    keyEquivalent: "f"
                )

            case .alwaysOnTop:
                addSepIfNeeded(id)
                addToggleRow(
                    title: L10n.t("menu_always_on_top"),
                    checked: AppSettings.shared.floatingAlwaysOnTop,
                    action: #selector(SharedNSMenuTarget.toggleAlwaysOnTop(_:)),
                    keyEquivalent: "t"
                )

            case .checkUpdate:
                addSepIfNeeded(id)
                add(menu, title: L10n.t("check_update"),
                    action: #selector(SharedNSMenuTarget.checkUpdate(_:)), target: target,
                    keyEquivalent: "u")

            case .autoUpdate:
                addSepIfNeeded(id)
                addToggleRow(
                    title: L10n.t("auto_update"),
                    checked: AppSettings.shared.autoCheckUpdates,
                    action: #selector(SharedNSMenuTarget.toggleAutoUpdate(_:)),
                    keyEquivalent: "m"
                )

            case .settings:
                addSepIfNeeded(id)
                add(menu, title: L10n.t("settings"),
                    action: #selector(SharedNSMenuTarget.openSettings(_:)), target: target,
                    keyEquivalent: ",",
                    modifiers: .command)

            case .about:
                addSepIfNeeded(id)
                add(menu, title: L10n.t("about"),
                    action: #selector(SharedNSMenuTarget.openAbout(_:)), target: target,
                    keyEquivalent: "a")

            case .quit:
                addSepIfNeeded(id)
                add(menu, title: L10n.t("quit"),
                    action: #selector(SharedNSMenuTarget.quitApp(_:)), target: target,
                    keyEquivalent: "q",
                    modifiers: .command)
            }
        }

        if menu.items.isEmpty {
            add(menu, title: L10n.t("settings"),
                action: #selector(SharedNSMenuTarget.openSettings(_:)), target: target,
                keyEquivalent: ",",
                modifiers: .command)
        }
        return menu
    }

    private static func buildProfileSubmenu(
        model: SharedMenuModel,
        target: SharedNSMenuTarget
    ) -> NSMenu {
        let sub = NSMenu()
        sub.autoenablesItems = false

        for (index, section) in model.profileSections.enumerated() {
            if index > 0 { sub.addItem(.separator()) }
            let header = NSMenuItem(title: section.title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            sub.addItem(header)
            for profile in section.profiles {
                let item = NSMenuItem(
                    title: profile.title,
                    action: #selector(SharedNSMenuTarget.applyProfile(_:)),
                    keyEquivalent: ""
                )
                item.target = target
                item.representedObject = profile.id
                item.state = profile.checked ? .on : .off
                item.isEnabled = true
                sub.addItem(item)
            }
        }
        return sub
    }

    private static func add(
        _ menu: NSMenu,
        title: String,
        action: Selector,
        target: SharedNSMenuTarget,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = [.command, .shift]
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        item.keyEquivalentModifierMask = modifiers
        item.isEnabled = true
        menu.addItem(item)
    }
}

@MainActor
final class SharedNSMenuTarget: NSObject {
    static var assocKey: UInt8 = 0
    /// Strong: the popup is short-lived; weak was nil before actions ran from the nonactivating panel.
    var manager: ProxyManager?

    init(manager: ProxyManager) {
        self.manager = manager
        super.init()
    }

    @objc func applyProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let manager else { return }
        SharedMenuActions.perform(.applyProfile(id), manager: manager)
    }

    @objc func toggleProxy(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.toggleProxy, manager: manager)
    }

    @objc func openPrivacy(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.openPrivacy, manager: manager)
    }

    @objc func runDnsCheck(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.runDnsCheck, manager: manager)
    }

    @objc func openWebRTC(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.openWebRTC, manager: manager)
    }

    @objc func checkUpdate(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.checkUpdate, manager: manager)
    }

    @objc func openSettings(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.openSettings, manager: manager)
    }

    @objc func openProxyDetails(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.openProxyDetails, manager: manager)
    }

    @objc func toggleShowFloating(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.toggleShowFloating, manager: manager)
    }

    @objc func toggleAlwaysOnTop(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.toggleAlwaysOnTop, manager: manager)
    }

    @objc func toggleAutoUpdate(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.toggleAutoUpdate, manager: manager)
    }

    @objc func openAbout(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.openAbout, manager: manager)
    }

    @objc func quitApp(_ sender: NSMenuItem) {
        guard let manager else { return }
        SharedMenuActions.perform(.quit, manager: manager)
    }
}

// MARK: - Shared profile row (AppKit) — floating NSMenuItem.view

/// Title leading, checkmark on the far trailing edge. Used by floating context submenu.
///
/// Custom `NSMenuItem.view` does not reliably receive the menu item's action when the menu is
/// shown via `NSMenu.popUpContextMenu` from a nonactivating panel. We accept mouse hits and
/// invoke the item action ourselves on mouse-up (while still drawing the highlight state).
final class SharedProfileMenuItemView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let checkView = NSImageView()
    private let rowWidth: CGFloat

    init(title: String, checked: Bool, width: CGFloat) {
        self.rowWidth = width
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: ProxyMenuChrome.rowHeight))
        wantsLayer = true

        titleLabel.stringValue = title
        titleLabel.isEditable = false
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.font = NSFont.menuFont(ofSize: 0)
        titleLabel.textColor = .labelColor
        titleLabel.isSelectable = false
        addSubview(titleLabel)

        let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        checkView.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        checkView.contentTintColor = .labelColor
        checkView.imageScaling = .scaleProportionallyUpOrDown
        checkView.isHidden = !checked
        addSubview(checkView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: rowWidth, height: ProxyMenuChrome.rowHeight)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        // autoenablesItems is false on these menus; keep the item explicitly enabled.
        enclosingMenuItem?.isEnabled = true
    }

    override func layout() {
        super.layout()
        let hPad = ProxyMenuChrome.rowHorizontalPad
        let checkW = ProxyMenuChrome.checkColumnWidth
        let h = bounds.height
        if abs(bounds.width - rowWidth) > 0.5 {
            setFrameSize(NSSize(width: rowWidth, height: max(h, ProxyMenuChrome.rowHeight)))
        }
        let w = max(bounds.width, rowWidth)
        titleLabel.frame = NSRect(
            x: hPad,
            y: 2,
            width: max(0, w - hPad * 2 - checkW - 4),
            height: max(h - 4, 16)
        )
        checkView.frame = NSRect(
            x: w - hPad - checkW,
            y: (h - checkW) / 2,
            width: checkW,
            height: checkW
        )
    }

    /// Accept hits so we can invoke the menu item action ourselves (see class comment).
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func mouseUp(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard bounds.contains(local), let item = enclosingMenuItem, item.isEnabled else {
            super.mouseUp(with: event)
            return
        }
        // Dismiss the menu first, then send the action (matches AppKit menu item behaviour).
        item.menu?.cancelTracking()
        if let action = item.action {
            let target: Any? = item.target ?? NSApp.target(forAction: action, to: nil, from: item)
            _ = NSApp.sendAction(action, to: target, from: item)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if enclosingMenuItem?.isHighlighted == true {
            NSColor.selectedContentBackgroundColor.setFill()
            bounds.fill()
            titleLabel.textColor = .selectedMenuItemTextColor
            checkView.contentTintColor = .selectedMenuItemTextColor
        } else {
            titleLabel.textColor = .labelColor
            checkView.contentTintColor = .labelColor
        }
        super.draw(dirtyRect)
    }
}

// MARK: - Shared profile row (SwiftUI) — tray popover

/// Same layout contract as `SharedProfileMenuItemView`: name leading, check trailing.
struct SharedProfileMenuRow: View {
    let profileID: String
    let title: String
    let checked: Bool
    let action: () -> Void
    @State private var hovering = false
    @FocusState.Binding var focusedProfileID: String?

    private var isHighlighted: Bool {
        hovering || focusedProfileID == profileID
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Text(title)
                    .foregroundStyle(isHighlighted ? Color(nsColor: .selectedMenuItemTextColor) : Color.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark")
                    .font(.body.weight(.medium))
                    .foregroundStyle(
                        isHighlighted
                            ? Color(nsColor: .selectedMenuItemTextColor)
                            : ProxyMenuChrome.checkmarkIdle
                    )
                    .opacity(checked ? 1 : 0)
                    .frame(width: ProxyMenuChrome.checkColumnWidth, alignment: .trailing)
            }
            .padding(.horizontal, ProxyMenuChrome.rowHorizontalPad)
            .padding(.vertical, ProxyMenuChrome.rowVerticalPad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isHighlighted ? Color(nsColor: .controlAccentColor) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .focused($focusedProfileID, equals: profileID)
        .focusable()
        .onHover { hovering = $0 }
    }
}

/// Tray cascading profile panel driven by `SharedMenuModel`.
struct SharedProfileSubmenuPanel: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedProfileID: String?
    let model: SharedMenuModel
    let onSelect: (String) -> Void
    let onHoverChange: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(model.profileSections.enumerated()), id: \.offset) { index, section in
                if index > 0 {
                    Divider().padding(.vertical, 4)
                }
                Text(section.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, ProxyMenuChrome.rowHorizontalPad)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
                ForEach(section.profiles) { profile in
                    SharedProfileMenuRow(
                        profileID: profile.id,
                        title: profile.title,
                        checked: profile.checked,
                        action: { onSelect(profile.id) },
                        focusedProfileID: $focusedProfileID
                    )
                }
            }
        }
        .padding(.vertical, 4)
        .frame(width: model.profileSubmenuWidth, alignment: .leading)
        .onHover(perform: onHoverChange)
        .onAppear {
            focusedProfileID = model.profileSections.flatMap { $0.profiles }.first?.id
        }
        .onExitCommand { dismiss() }
    }
}
