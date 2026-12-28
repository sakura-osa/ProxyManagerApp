import SwiftUI
import AppKit
import UserNotifications

extension Notification.Name {
    static let openSettingsTab = Notification.Name("ProxyManagerApp.openSettingsTab")
    static let showAboutSheet = Notification.Name("ProxyManagerApp.showAboutSheet")
    static let showPrivacyHistorySheet = Notification.Name("ProxyManagerApp.showPrivacyHistorySheet")
    static let showDNSLeakCheckSheet = Notification.Name("ProxyManagerApp.showDNSLeakCheckSheet")
}

/// System Settings scene and the main window share the same UI.
typealias SettingsView = ContentView

@MainActor
final class ProxyManagerAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidBecomeActive(_ notification: Notification) {
        AppSettings.shared.refreshLaunchAtLoginStatus()
        AppSettings.shared.refreshPrivilegedHelperStatus()
        WindowFocus.refreshStatusAfterSystemSettings()
    }
}

@main
struct ProxyManagerApp: App {
    @NSApplicationDelegateAdaptor(ProxyManagerAppDelegate.self) private var appDelegate

    init() {
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.delegate = AppNotificationDelegate.shared
        notificationCenter.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Update check must not wait on notification permission (denied/pending would skip it).
        // Silent path respects schedule via isAutoUpdateDue and logs why it ran or skipped.
        Task { @MainActor in
            AppSettings.shared.runLaunchUpdateCheck()
        }
        // Start background DNS leak schedule (no-op when disabled).
        _ = DnsLeakScheduler.shared

        // After an in-app upgrade the helper binary CDHash changes while SMAppService can
        // still report "enabled". Refresh registration once for this app version.
        Task.detached(priority: .utility) {
            PrivilegedHelperClient.ensureRegisteredForCurrentVersion()
            await MainActor.run {
                AppSettings.shared.refreshPrivilegedHelperStatus()
            }
        }
    }

    @StateObject private var manager = ProxyManager()
    @StateObject private var privacyHistory = PrivacyCheckHistoryStore.shared

    private var proxyEnabled: Bool {
        manager.activePreset != "none"
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(manager)
                .onOpenURL { url in
                    manager.handleDeepLink(url)
                }
        } label: {
            // Composite tray artwork: proxy status + privacy badge (non-template so colours stay visible).
            Image(nsImage: IconStore.trayIconWithPrivacy(
                state: manager.iconState,
                manualContext: manager.usesManualStateIcon,
                privacyResult: privacyHistory.latestOverallResult
            ))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: IconStore.defaultTrayPointSize, height: IconStore.defaultTrayPointSize)
            .help(trayTooltip)
            .accessibilityLabel(trayTooltip)
        }
        .menuBarExtraStyle(.window)

        Window(AppBrand.name, id: "main") {
            ContentView()
                .environmentObject(manager)
                .onOpenURL { url in manager.handleDeepLink(url) }
                .onAppear {
                    NSApp.activate(ignoringOtherApps: true)
                    for window in NSApp.windows where window.title == AppBrand.name {
                        window.collectionBehavior.insert(.moveToActiveSpace)
                        window.makeKeyAndOrderFront(nil)
                        window.level = .floating
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            window.level = .normal
                        }
                    }
                }
        }
        .windowStyle(.automatic)
        .windowResizability(.contentSize)
        .defaultSize(width: 560, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        Window("About", id: "about") {
            AboutView(manager: manager)
                .environmentObject(manager)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 460, height: 520)

        Window("DNS Leak Check", id: "dnsleakcheck") {
            DNSLeakCheckDialogView()
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 520, height: 460)

        Settings {
            SettingsView()
                .environmentObject(manager)
                .frame(minWidth: 420, minHeight: 480)
        }
    }

    private var trayTooltip: String {
        var lines: [String] = ["\(AppBrand.name) — \(manager.activeSummary)"]
        if let external = manager.externalProxy {
            lines.append(external.detail ?? external.primary)
        } else if let profile = manager.profiles.first(where: { $0.id == manager.activePreset }) {
            let ep = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ep.isEmpty { lines.append(ep) }
        }
        lines.append(manager.currentDnsHintLine)
        lines.append("\(L10n.t("privacy_dns_leak")): \(privacyHistory.status(for: "dns_leak")) | \(L10n.t("privacy_webrtc")): \(privacyHistory.status(for: "webrtc"))")
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm:ss"
        let lastCheck = privacyHistory.lastCheckAt.map { timeFormatter.string(from: $0) } ?? L10n.t("privacy_never")
        lines.append("\(L10n.t("privacy_last_check")): \(lastCheck)")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Tray popover

struct MenuBarView: View {
    @EnvironmentObject var manager: ProxyManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var privacyHistory = PrivacyCheckHistoryStore.shared

    var body: some View {
        let pacProfiles = manager.profiles.filter { $0.kind == .pac && $0.enabled }
        let manualProfiles = manager.profiles.filter { $0.kind == .manual && $0.enabled }

        VStack(alignment: .leading, spacing: 0) {
            // Proxy Details... (primary) + status caption as sub-line
            Button {
                openMain(tab: "status")
            } label: {
                HStack {
                    Text(L10n.t("menu_proxy_details"))
                        .font(.headline)
                    Spacer()
                    if manager.isBusy {
                        ProgressView().controlSize(.small)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("i", modifiers: [.command, .shift])

            // Status is a sub-item of Proxy Details (caption only, not a separate menu entry).
            Text(manager.activeSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 2)

            // Privacy: xxx — same menu level as Proxy Details... (not nested under it).
            // Abnormal results use colour + emoji so the user notices and can fix the issue.
            Button {
                openMain(tab: "dnsleak")
            } label: {
                privacyMenuLabel
            }
            .buttonStyle(.plain)
            .help(privacyHistory.tooltipDetails)

            Divider()

            if !pacProfiles.isEmpty || !manualProfiles.isEmpty {
                // Cascading NSMenu submenu (hover or click), not in-place collapsible Menu.
                // Hover matches standard submenu trigger; cascade anchors to trailing edge of tray popover.
                HStack {
                    Image(systemName: "network")
                        .frame(width: 16)
                    Text(L10n.t("proxy_profiles"))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .onHover { hovering in
                    if hovering {
                        ProfileNSMenu.present(
                            pac: pacProfiles,
                            manual: manualProfiles,
                            activeId: manager.activePreset,
                            localizedName: { manager.localizedName(for: $0) },
                            apply: { manager.applyProfile(id: $0) }
                        )
                    }
                }
                .onTapGesture {
                    ProfileNSMenu.present(
                        pac: pacProfiles,
                        manual: manualProfiles,
                        activeId: manager.activePreset,
                        localizedName: { manager.localizedName(for: $0) },
                        apply: { manager.applyProfile(id: $0) }
                    )
                }
            }
            if let external = manager.externalProxy {
                // Two-line layout:
                //   ✓ EXTERNAL · AUTO|MANUAL
                //     Check DNS (not managed)
                //   endpoint detail (caption)
                //   Save as profile
                Button {} label: {
                    VStack(alignment: .leading, spacing: 2) {
                        menuRow(
                            title: external.displayTitle,
                            systemImage: "exclamationmark.triangle",
                            checked: true
                        )
                        Text(L10n.t("external_proxy_dns_hint"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                            .padding(.leading, 28)
                        Text(external.detail ?? external.primary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .padding(.leading, 28)
                            .help(L10n.t("external_proxy_dns_warning"))
                    }
                }
                .buttonStyle(.plain)
                .disabled(true)
                .help(L10n.t("external_proxy_dns_warning") + "\n" + (external.detail ?? external.primary))
                Button {
                    _ = manager.saveExternalAsProfile()
                } label: {
                    menuRow(
                        title: L10n.t("save_external_as_profile"),
                        systemImage: "plus.circle",
                        checked: false
                    )
                }
                .buttonStyle(.plain)
            }

            Divider().padding(.vertical, 4)

            Button {
                manager.toggleProxy()
            } label: {
                let proxyOn = manager.activePreset != "none" || manager.externalProxy != nil
                menuRow(
                    title: L10n.t(proxyOn ? "turn_off_system_proxy" : "turn_on_system_proxy"),
                    systemImage: proxyOn ? "xmark.circle" : "checkmark.circle",
                    checked: false,
                    destructive: proxyOn,
                    shortcut: L10n.t("shortcut_toggle_proxy")
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .help(manager.currentDnsHintLine)

            if manager.endpointReachable == false {
                Text(manager.reachabilityDetail.isEmpty
                     ? L10n.t("reachability_failed")
                     : "\(L10n.t("reachability_failed")): \(manager.reachabilityDetail)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }

            Divider().padding(.vertical, 4)

            Button {
                // Open dedicated DNS Leak Check window (do not open Settings).
                let proxyActive = manager.activePreset != "none" || manager.externalProxy != nil
                dismiss()
                DispatchQueue.main.async {
                    NSApp.activate(ignoringOtherApps: true)
                    if proxyActive {
                        openWindow(id: "dnsleakcheck")
                    } else {
                        DnsLeakChecker.runFromTray(proxyActive: false)
                    }
                }
            } label: {
                menuRow(title: L10n.t("run_dns_test"), systemImage: "dot.radiowaves.left.and.right", checked: false,
                        shortcut: L10n.t("shortcut_dns_leak"))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("l", modifiers: [.command, .shift])

            Button {
                dismiss()
                DispatchQueue.main.async {
                    AppSettings.shared.openWebRTCTest()
                }
            } label: {
                menuRow(title: L10n.t("webrtc_menu"), systemImage: "globe", checked: false, shortcut: nil)
            }
            .buttonStyle(.plain)


            Divider().padding(.vertical, 4)

            Button {
                settings.showFloatingWindow.toggle()
            } label: {
                menuRow(title: L10n.t("menu_show_floating"), systemImage: nil, checked: settings.showFloatingWindow)
            }
            .buttonStyle(.plain)

            Button {
                settings.floatingAlwaysOnTop.toggle()
            } label: {
                menuRow(title: L10n.t("menu_always_on_top"), systemImage: nil, checked: settings.floatingAlwaysOnTop)
            }
            .buttonStyle(.plain)

            Divider().padding(.vertical, 4)

            Button {
                dismiss()
                DispatchQueue.main.async {
                    MenuActions.checkForUpdates()
                }
            } label: {
                menuRow(title: L10n.t("check_update"), systemImage: "arrow.triangle.2.circlepath", checked: false,
                        shortcut: L10n.t("shortcut_check_updates"))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("u", modifiers: [.command, .shift])

            Button {
                settings.autoCheckUpdates.toggle()
            } label: {
                menuRow(title: L10n.t("auto_update"), systemImage: nil, checked: settings.autoCheckUpdates)
            }
            .buttonStyle(.plain)

            Divider().padding(.vertical, 4)

            Button {
                openMain(tab: nil)
            } label: {
                menuRow(title: L10n.t("settings"), systemImage: "gearshape", checked: false)
            }
            .buttonStyle(.plain)

            Button {
                dismiss()
                DispatchQueue.main.async {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "about")
                }
            } label: {
                menuRow(title: L10n.t("about"), systemImage: "info.circle", checked: false)
            }
            .buttonStyle(.plain)

            Divider().padding(.vertical, 4)

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                menuRow(title: L10n.t("quit"), systemImage: "power", checked: false)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
        }
        .padding(.vertical, 6)
        .frame(width: 260)
        .id(settings.language)
        .onAppear {
            Task { await manager.refreshStatus() }
        }
    }

    private func openMain(tab: String?) {
        dismiss()
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
            if let tab {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    NotificationCenter.default.post(
                        name: .openSettingsTab,
                        object: nil,
                        userInfo: ["tab": tab]
                    )
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }

    private func profileRow(_ profile: ProxyProfile) -> some View {
        Button {
            manager.applyProfile(id: profile.id)
        } label: {
            menuRow(title: manager.localizedName(for: profile), systemImage: nil, checked: manager.activePreset == profile.id)
        }
        .buttonStyle(.plain)
        .help(manager.endpointDnsHint(for: profile))
    }

    /// Standard hierarchical menu item (for Menu submenu): title + trailing checkmark.
    private func profileMenuItem(_ profile: ProxyProfile) -> some View {
        Button {
            manager.applyProfile(id: profile.id)
        } label: {
            HStack {
                Text(manager.localizedName(for: profile))
                Spacer(minLength: 16)
                if manager.activePreset == profile.id {
                    Image(systemName: "checkmark")
                }
            }
        }
        .help(manager.endpointDnsHint(for: profile))
    }

    private var privacyIsAbnormal: Bool {
        let r = privacyHistory.latestOverallResult
        return r == "failed" || r == "error"
    }

    private var privacyMenuLabel: some View {
        HStack {
            Text(privacyIsAbnormal
                 ? "⚠️ \(L10n.t("privacy_status")): \(privacyHistory.aggregateStatus)"
                 : "\(L10n.t("privacy_status")): \(privacyHistory.aggregateStatus)")
                .font(privacyIsAbnormal ? .body.weight(.semibold) : .body)
                .foregroundStyle(privacyIsAbnormal ? Color.orange : Color.primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func menuRow(title: String, systemImage: String?, checked: Bool, destructive: Bool = false, shortcut: String? = nil) -> some View {
        HStack {
            if let systemImage {
                Image(systemName: systemImage)
                    .frame(width: 16)
            }
            Text(title)
                .foregroundStyle(destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            Spacer()
            if let shortcut {
                Text(shortcut)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if checked {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.blue)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .background(checked ? Color.accentColor.opacity(0.12) : Color.clear)
    }
}


// MARK: - Profile submenu (AppKit NSMenu cascading from MenuBarExtra window)

/// Cascading profile submenu for MenuBarExtra `.window` style, which cannot host a real
/// SwiftUI hierarchical Menu (those expand in-place). Positioned like a standard submenu
/// to the trailing edge of the tray popover; checkmark is trailing to match parent rows.
@MainActor
enum ProfileNSMenu {
    private static var isTracking = false

    static func present(
        pac: [ProxyProfile],
        manual: [ProxyProfile],
        activeId: String,
        localizedName: (ProxyProfile) -> String,
        apply: @escaping (String) -> Void
    ) {
        // Avoid re-entry while an NSMenu is already tracking (hover can re-fire).
        guard !isTracking else { return }
        isTracking = true
        defer {
            // popUp is modal for the tracking run loop; clear when it returns.
            isTracking = false
        }

        let menu = NSMenu()
        menu.autoenablesItems = false

        func addSection(title: String, profiles: [ProxyProfile]) {
            guard !profiles.isEmpty else { return }
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for p in profiles {
                let item = NSMenuItem(
                    title: "",
                    action: #selector(ProfileNSMenuTarget.applyProfile(_:)),
                    keyEquivalent: ""
                )
                item.target = ProfileNSMenuTarget.shared
                item.representedObject = p.id
                // Custom row: title leading, checkmark trailing (matches parent menuRow).
                item.view = ProfileMenuItemView(
                    title: localizedName(p),
                    checked: p.id == activeId,
                    item: item
                )
                menu.addItem(item)
            }
        }

        ProfileNSMenuTarget.shared.applyHandler = apply
        addSection(title: L10n.t("section_auto"), profiles: pac)
        if !pac.isEmpty && !manual.isEmpty {
            menu.addItem(.separator())
        }
        addSection(title: L10n.t("section_manual"), profiles: manual)

        // Cascade to the trailing side of the MenuBarExtra window (submenu location),
        // not under the cursor — same relative placement as a standard NSMenu submenu.
        let anchor = cascadeAnchorPoint()
        menu.popUp(positioning: nil, at: anchor, in: nil)
    }

    /// Screen point at the trailing edge of the visible MenuBarExtra popover, vertically near the cursor.
    private static func cascadeAnchorPoint() -> NSPoint {
        let mouse = NSEvent.mouseLocation
        // Prefer the MenuBarExtra window (borderless / utility near menu bar).
        let candidates = NSApp.windows.filter { win in
            win.isVisible && win.frame.width > 0 && win.frame.height > 0
                && (win.level.rawValue >= NSWindow.Level.statusBar.rawValue
                    || win.styleMask.contains(.borderless))
        }
        // Fall back to any key window if needed.
        let host = candidates.first(where: { $0.frame.contains(mouse) })
            ?? candidates.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
            ?? NSApp.keyWindow
        guard let frame = host?.frame else { return mouse }
        // Open just outside the trailing edge (submenu cascade).
        let x = frame.maxX + 2
        let y = min(max(mouse.y, frame.minY + 8), frame.maxY - 8)
        return NSPoint(x: x, y: y)
    }
}

@MainActor
final class ProfileNSMenuTarget: NSObject {
    static let shared = ProfileNSMenuTarget()
    var applyHandler: ((String) -> Void)?
    @objc func applyProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        applyHandler?(id)
    }
}

/// Custom NSMenuItem view matching parent tray menuRow: title leading, check trailing, hover highlight.
@MainActor
final class ProfileMenuItemView: NSView {
    private let item: NSMenuItem
    private let titleLabel = NSTextField(labelWithString: "")
    private let checkView = NSImageView()
    private var tracking: NSTrackingArea?
    private var highlighted = false

    init(title: String, checked: Bool, item: NSMenuItem) {
        self.item = item
        // Width aligned with typical tray popover (~260); height matches menuRow vertical padding.
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 26))
        wantsLayer = true

        titleLabel.stringValue = title
        titleLabel.font = NSFont.menuFont(ofSize: NSFont.systemFontSize)
        titleLabel.textColor = .labelColor
        titleLabel.backgroundColor = .clear
        titleLabel.isBordered = false
        titleLabel.isEditable = false
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        if let img = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg) {
            checkView.image = img
            checkView.contentTintColor = .controlAccentColor
            checkView.imageScaling = .scaleProportionallyUpOrDown
        }
        checkView.isHidden = !checked
        addSubview(checkView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        highlighted = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        highlighted = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if highlighted {
            // System menu selection colour
            NSColor.selectedContentBackgroundColor.setFill()
            bounds.fill()
            titleLabel.textColor = .selectedMenuItemTextColor
            checkView.contentTintColor = .selectedMenuItemTextColor
        } else {
            titleLabel.textColor = .labelColor
            checkView.contentTintColor = .controlAccentColor
        }
    }

    override func layout() {
        super.layout()
        // Match parent menuRow horizontal padding (12).
        let pad: CGFloat = 12
        let checkW: CGFloat = 14
        titleLabel.frame = NSRect(
            x: pad, y: 3,
            width: max(0, bounds.width - pad * 2 - checkW - 8),
            height: bounds.height - 6
        )
        checkView.frame = NSRect(
            x: bounds.width - pad - checkW,
            y: (bounds.height - checkW) / 2,
            width: checkW, height: checkW
        )
    }

    override func mouseUp(with event: NSEvent) {
        guard let menu = item.menu else { return }
        menu.cancelTracking()
        if let action = item.action, let target = item.target {
            NSApp.sendAction(action, to: target, from: item)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}


// MARK: - About

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject var manager: ProxyManager
    @State private var isOpenErrorPresented = false
    @State private var openErrorTitle = ""
    @State private var openErrorMessage = ""

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Image(nsImage: IconStore.appIcon(pointSize: 64))
                    .resizable()
                    .frame(width: 64, height: 64)
                Text(L10n.t("app_name"))
                    .font(.title2.bold())
                Text("\(L10n.t("current_version")) \(AppSettings.appVersion)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)

            Text(L10n.t("about_description"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            Divider()

            HStack(spacing: 16) {
                Button(L10n.t("release_notes"), action: openReleaseNotes)
                    .buttonStyle(.link)
            }
            .frame(maxWidth: .infinity, alignment: .center)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                UpdateControls(settings: settings) {
                    Task { await settings.checkForUpdates(silent: false) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                Spacer()
                Button(L10n.t("ok")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .alert(openErrorTitle, isPresented: $isOpenErrorPresented) {
            Button(L10n.t("ok"), role: .cancel) {}
        } message: {
            Text(openErrorMessage)
        }
    }

    private func openReleaseNotes() {
        guard let url = releaseNotesURL(),
              NSWorkspace.shared.open(url) else {
            presentOpenError(
                title: "release_notes_open_error_title",
                message: "release_notes_open_error_message"
            )
            return
        }
    }

    private func releaseNotesURL() -> URL? {
        if let bundledURL = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md") {
            return bundledURL
        }

        // SwiftPM debug runs do not bundle resources; open the repository's shared source file instead.
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourceURL = repositoryRoot.appendingPathComponent("CHANGELOG.md")
        return FileManager.default.fileExists(atPath: sourceURL.path) ? sourceURL : nil
    }

    private func presentOpenError(title: String, message: String) {
        openErrorTitle = L10n.t(title)
        openErrorMessage = L10n.t(message)
        isOpenErrorPresented = true
    }
}
