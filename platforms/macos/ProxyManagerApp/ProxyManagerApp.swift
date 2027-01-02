import SwiftUI
import AppKit
import UserNotifications

extension Notification.Name {
    static let openSettingsTab = Notification.Name("ProxyManagerApp.openSettingsTab")
    static let showAboutSheet = Notification.Name("ProxyManagerApp.showAboutSheet")
    static let showPrivacyHistorySheet = Notification.Name("ProxyManagerApp.showPrivacyHistorySheet")
    static let showDNSLeakCheckSheet = Notification.Name("ProxyManagerApp.showDNSLeakCheckSheet")
    /// Posted when the Settings tab strip selects a different page so Tab key focus can
    /// re-enter the new content's key-view loop.
    static let settingsTabDidChange = Notification.Name("ProxyManagerApp.settingsTabDidChange")
}

/// System Settings scene and the main window share the same UI.
typealias SettingsView = ContentView

@MainActor
final class ProxyManagerAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        KeyboardTabNavigation.install()
    }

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
            // Label is always mounted (unlike MenuBarView content), so register openWindow here
            // for floating-context-menu actions that must open the main settings window cold.
            TrayLabelView(
                tooltip: trayTooltip,
                icon: IconStore.trayIconWithPrivacy(
                    state: manager.iconState,
                    manualContext: manager.usesManualStateIcon,
                    privacyResult: privacyHistory.latestOverallResult
                )
            )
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
            CommandGroup(replacing: .appSettings) {
                Button(L10n.t("settings")) {
                    MainWindowBridge.open(tab: "general")
                }
                .keyboardShortcut(",", modifiers: .command)
                .focusable()
            }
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

// MARK: - Tray label (always alive — holds openWindow for floating menu)

private struct TrayLabelView: View {
    @Environment(\.openWindow) private var openWindow
    let tooltip: String
    let icon: NSImage

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: IconStore.defaultTrayPointSize, height: IconStore.defaultTrayPointSize)
            .help(tooltip)
            .accessibilityLabel(tooltip)
            .onAppear { registerOpener() }
            .onChange(of: tooltip) { _ in registerOpener() }
    }

    private func registerOpener() {
        MainWindowBridge.opener = { tab in
            // Set pendingTab *before* openWindow so ContentView's first frame uses the target tab.
            MainWindowBridge.pendingTab = tab
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
            // Also post immediately for an already-open window (onReceive handles the switch).
            NotificationCenter.default.post(
                name: .openSettingsTab,
                object: nil,
                userInfo: ["tab": tab]
            )
            DispatchQueue.main.async {
                WindowFocus.raiseWindow(identifier: "main", title: AppBrand.name)
            }
        }
    }
}

// MARK: - Tray popover

struct MenuBarView: View {

    @EnvironmentObject var manager: ProxyManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var privacyHistory = PrivacyCheckHistoryStore.shared
    /// Hover-driven Proxy Profiles cascading panel (MenuBarExtra .window cannot host a real NSMenu submenu).
    @State private var profilesMenuPresented = false
    @State private var profilesPanelHovered = false

    var body: some View {
        let pacProfiles = manager.profiles.filter { $0.kind == .pac && $0.enabled }
        let manualProfiles = manager.profiles.filter { $0.kind == .manual && $0.enabled }

        VStack(alignment: .leading, spacing: 0) {
            // Proxy Details... (primary) + status caption as sub-line
            Button {
                openMain(tab: "status")
            } label: {
                TrayHoverableRow(verticalPadding: 8) { hovering in
                    HStack(spacing: 8) {
                        Image(systemName: "list.bullet.rectangle")
                            .frame(width: 16)
                            .foregroundStyle(hovering ? TrayMenuSelection.foreground : Color.primary)
                        Text(L10n.t("menu_proxy_details"))
                            .font(.headline)
                            .foregroundStyle(hovering ? TrayMenuSelection.foreground : Color.primary)
                        Spacer()
                        if manager.isBusy {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .focusable()

            // Status is a sub-item of Proxy Details (caption only, not a separate menu entry).
            // Indent past the leading icon column (12 pad + 16 icon + 8 spacing).
            Text(manager.activeSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 36)
                .padding(.trailing, 12)
                .padding(.bottom, 2)

            // Privacy: xxx — same menu level as Proxy Details... (not nested under it).
            // Abnormal results use colour + emoji so the user notices and can fix the issue.
            Button {
                openMain(tab: "dnsleak")
            } label: {
                privacyMenuLabel
            }
            .buttonStyle(.plain)
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .help(privacyHistory.tooltipDetails)
            .focusable()

            Divider()

            if !pacProfiles.isEmpty || !manualProfiles.isEmpty {
                // Cascading panel (hover to show / leave to hide), not in-place collapsible Menu.
                // Width is content-driven like a standard NSMenu / floating context submenu.
                Button {
                    profilesMenuPresented.toggle()
                } label: {
                    TrayHoverableRow(verticalPadding: 5) { hovering in
                        HStack {
                            Image(systemName: "network")
                                .frame(width: 16)
                            Text(L10n.t("proxy_profiles"))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(hovering ? TrayMenuSelection.foreground.opacity(0.85) : Color.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("proxy_profiles"))
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .focusable()
                .onHover { hovering in
                    if hovering {
                        profilesMenuPresented = true
                    } else {
                        // Allow a short grace period to move into the cascading panel.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                            if !profilesPanelHovered {
                                profilesMenuPresented = false
                            }
                        }
                    }
                }
                .popover(isPresented: $profilesMenuPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .trailing) {
                    SharedProfileSubmenuPanel(
                        model: SharedMenuModel.build(manager: manager, privacy: privacyHistory),
                        onSelect: { id in
                            SharedMenuActions.perform(.applyProfile(id), manager: manager)
                            profilesMenuPresented = false
                        },
                        onHoverChange: { hovering in
                            profilesPanelHovered = hovering
                            if !hovering {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                                    if !profilesPanelHovered {
                                        profilesMenuPresented = false
                                    }
                                }
                            }
                        }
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
                .focusable()
            }

            Divider().padding(.vertical, 4)

            Button {
                SharedMenuActions.perform(.toggleProxy, manager: manager)
            } label: {
                let model = SharedMenuModel.build(manager: manager, privacy: privacyHistory)
                // Same style as other rows — no destructive/red tint when proxy is on.
                menuRow(
                    title: L10n.t(model.proxyOn ? "turn_off_system_proxy" : "turn_on_system_proxy"),
                    systemImage: model.proxyOn ? "xmark.circle" : "checkmark.circle",
                    checked: false,
                    destructive: false,
                    shortcut: L10n.t("shortcut_toggle_proxy")
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .help(manager.currentDnsHintLine)
            .focusable()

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
                        DispatchQueue.main.async {
                            WindowFocus.raiseWindow(identifier: "dnsleakcheck", title: "DNS Leak Check")
                            // Window reuse may skip onAppear; attach/start via shared session.
                            DnsLeakInteractiveSession.shared.onDialogAppear()
                            DnsLeakInteractiveSession.shared.startNewCheckPublic()
                        }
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
            .focusable()

            Button {
                dismiss()
                DispatchQueue.main.async {
                    AppSettings.shared.openWebRTCTest()
                }
            } label: {
                menuRow(title: L10n.t("webrtc_menu"), systemImage: "globe", checked: false, shortcut: nil)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("w", modifiers: [.command, .shift])
            .focusable()


            Divider().padding(.vertical, 4)

            Button {
                settings.showFloatingWindow.toggle()
            } label: {
                menuRow(title: L10n.t("menu_show_floating"), systemImage: nil, checked: settings.showFloatingWindow)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .focusable()

            Button {
                settings.floatingAlwaysOnTop.toggle()
            } label: {
                menuRow(title: L10n.t("menu_always_on_top"), systemImage: nil, checked: settings.floatingAlwaysOnTop)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .focusable()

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
            .focusable()

            Button {
                settings.autoCheckUpdates.toggle()
            } label: {
                menuRow(title: L10n.t("auto_update"), systemImage: nil, checked: settings.autoCheckUpdates)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .focusable()

            Divider().padding(.vertical, 4)

            Button {
                openMain(tab: nil)
            } label: {
                menuRow(title: L10n.t("settings"), systemImage: "gearshape", checked: false)
            }
            .buttonStyle(.plain)
            .focusable()

            Button {
                dismiss()
                DispatchQueue.main.async {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "about")
                    DispatchQueue.main.async {
                        WindowFocus.raiseWindow(identifier: "about", title: "About")
                    }
                }
            } label: {
                menuRow(title: L10n.t("about"), systemImage: "info.circle", checked: false)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .focusable()

            Divider().padding(.vertical, 4)

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                menuRow(title: L10n.t("quit"), systemImage: "power", checked: false)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
            .focusable()
        }
        .padding(.vertical, 6)
        .frame(width: 260)
        .id(settings.language)
        .onAppear {
            Task { await manager.refreshStatus() }
        }
        // Floating AppKit context menu cannot use openWindow; it posts openSettingsTab with open=true.
        .onReceive(NotificationCenter.default.publisher(for: .openSettingsTab)) { note in
            guard note.userInfo?["open"] as? Bool == true else { return }
            if let tab = note.userInfo?["tab"] as? String {
                MainWindowBridge.pendingTab = tab
            }
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
            if let tab = note.userInfo?["tab"] as? String {
                // Immediate post for already-mounted ContentView; pendingTab covers first create.
                NotificationCenter.default.post(
                    name: .openSettingsTab,
                    object: nil,
                    userInfo: ["tab": tab]
                )
            }
        }
    }

    private func openMain(tab: String?) {
        dismiss()
        DispatchQueue.main.async {
            if let tab {
                MainWindowBridge.pendingTab = tab
            }
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
            if let tab {
                NotificationCenter.default.post(
                    name: .openSettingsTab,
                    object: nil,
                    userInfo: ["tab": tab]
                )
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
        .focusable()
    }

    private var privacyIsAbnormal: Bool {
        let r = privacyHistory.latestOverallResult
        return r == "failed" || r == "error"
    }

    private var privacyMenuLabel: some View {
        // Opens Settings → Privacy; not a submenu — no trailing chevron.
        // lock.shield = privacy; abnormal keeps orange + warning glyph in the title.
        TrayHoverableRow(verticalPadding: 6, forcePrimaryWhenIdle: !privacyIsAbnormal) { hovering in
            HStack(spacing: 8) {
                Image(systemName: privacyIsAbnormal ? "exclamationmark.shield.fill" : "lock.shield")
                    .frame(width: 16)
                    .foregroundStyle(
                        hovering ? TrayMenuSelection.foreground
                        : (privacyIsAbnormal ? Color.orange : Color.primary)
                    )
                Text(privacyIsAbnormal
                     ? "⚠️ \(L10n.t("privacy_status")): \(privacyHistory.aggregateStatus)"
                     : "\(L10n.t("privacy_status")): \(privacyHistory.aggregateStatus)")
                    .font(privacyIsAbnormal ? .body.weight(.semibold) : .body)
                    .foregroundStyle(hovering ? TrayMenuSelection.foreground : (privacyIsAbnormal ? Color.orange : Color.primary))
                Spacer(minLength: 0)
            }
        }
    }

    private func menuRow(title: String, systemImage: String?, checked: Bool, destructive: Bool = false, shortcut: String? = nil) -> some View {
        TrayMenuRowLabel(
            title: title,
            systemImage: systemImage,
            checked: checked,
            destructive: destructive,
            shortcut: shortcut
        )
    }
}

/// Generic tray row: system accent hover fill + callback with hover state for label colours.
private struct TrayHoverableRow<Content: View>: View {
    var verticalPadding: CGFloat = 5
    var forcePrimaryWhenIdle: Bool = true
    @ViewBuilder var content: (Bool) -> Content
    @State private var hovering = false

    init(verticalPadding: CGFloat = 5, forcePrimaryWhenIdle: Bool = true, @ViewBuilder content: @escaping (Bool) -> Content) {
        self.verticalPadding = verticalPadding
        self.forcePrimaryWhenIdle = forcePrimaryWhenIdle
        self.content = content
    }

    /// Convenience when content ignores hover flag.
    init(verticalPadding: CGFloat = 5, @ViewBuilder content: @escaping () -> Content) {
        self.verticalPadding = verticalPadding
        self.forcePrimaryWhenIdle = true
        self.content = { _ in content() }
    }

    var body: some View {
        content(hovering)
            .padding(.horizontal, 12)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(hovering ? TrayMenuSelection.background : Color.clear)
            )
            .foregroundStyle(hovering ? TrayMenuSelection.foreground : Color.primary)
            .onHover { hovering = $0 }
    }
}

/// System menu selection colours (same as AppKit / floating `contextMenu` highlight).
private enum TrayMenuSelection {
    /// System control accent — same solid blue used by AppKit menus / floating contextMenu.
    static var background: Color { Color(nsColor: .controlAccentColor) }
    /// Text on the selected menu row (system selected-menu item text).
    static var foreground: Color { Color(nsColor: .selectedMenuItemTextColor) }
}

/// Hover highlight for MenuBarExtra `.window` rows — system selected-menu colours only while hovering.
/// Checked state alone does not paint a permanent blue row (matches floating context menu).
private struct TrayMenuHoverBackground: ViewModifier {
    @State private var hovering = false
    var onHoverChange: ((Bool) -> Void)? = nil

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(hovering ? TrayMenuSelection.background : Color.clear)
            )
            .onHover { isHovering in
                hovering = isHovering
                onHoverChange?(isHovering)
            }
            .environment(\.trayMenuRowHovering, hovering)
    }
}

private struct TrayMenuRowHoveringKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var trayMenuRowHovering: Bool {
        get { self[TrayMenuRowHoveringKey.self] }
        set { self[TrayMenuRowHoveringKey.self] = newValue }
    }
}

private struct TrayMenuRowLabel: View {
    let title: String
    let systemImage: String?
    let checked: Bool
    var destructive: Bool = false
    var shortcut: String? = nil
    @State private var hovering = false

    var body: some View {
        HStack {
            if let systemImage {
                Image(systemName: systemImage)
                    .frame(width: 16)
                    .foregroundStyle(iconColor)
            }
            Text(title)
                .foregroundStyle(titleColor)
            Spacer()
            if let shortcut {
                Text(shortcut)
                    .font(.caption)
                    .foregroundStyle(hovering ? TrayMenuSelection.foreground.opacity(0.85) : Color.secondary)
            }
            // Trailing check column — same alignment as profile submenu / floating menu.
            Image(systemName: "checkmark")
                .font(.body.weight(.medium))
                .foregroundStyle(hovering ? TrayMenuSelection.foreground : ProxyMenuChrome.checkmarkIdle)
                .opacity(checked ? 1 : 0)
                .frame(width: ProxyMenuChrome.checkColumnWidth, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(hovering ? TrayMenuSelection.background : Color.clear)
        )
        .onHover { hovering = $0 }
    }

    private var titleColor: AnyShapeStyle {
        if hovering { return AnyShapeStyle(TrayMenuSelection.foreground) }
        if destructive { return AnyShapeStyle(.red) }
        return AnyShapeStyle(.primary)
    }

    private var iconColor: AnyShapeStyle {
        if hovering { return AnyShapeStyle(TrayMenuSelection.foreground) }
        if destructive { return AnyShapeStyle(.red) }
        return AnyShapeStyle(.primary)
    }
}


// MARK: - About

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    /// Set when presented in a standalone NSWindow (floating context menu); nil for sheets.
    @Environment(\.standaloneWindowClose) private var standaloneWindowClose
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
                    .focusable()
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
                Button(L10n.t("ok")) { closeAbout() }
                    .keyboardShortcut(.defaultAction)
                    .focusable()
            }
        }
        .padding(24)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .alert(openErrorTitle, isPresented: $isOpenErrorPresented) {
            Button(L10n.t("ok"), role: .cancel) {}
                .keyboardShortcut(.defaultAction)
                .focusable()
        } message: {
            Text(openErrorMessage)
        }
        .onExitCommand { closeAbout() }
    }

    private func closeAbout() {
        dismiss()
        standaloneWindowClose?()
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
