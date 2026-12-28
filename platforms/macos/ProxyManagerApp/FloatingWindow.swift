import SwiftUI
import AppKit
import Combine

// Floating status pill: the macOS counterpart of the Windows FloatingForm.
// [status icon] [profile name] on a capsule coloured by state. Drag it anywhere (the position is
// remembered), right-click for the menu, double-click to turn the proxy off / back on.
// Settings and details stay in the menu-bar popover, so this window never needs SwiftUI's openWindow.

enum FloatingMetrics {
    static let height: CGFloat = 28
    static let iconSize: CGFloat = 16
    static let minWidth: CGFloat = 84
    static let maxWidth: CGFloat = 260
    static let padLeft: CGFloat = 11
    static let gap: CGFloat = 7
    static let padRight: CGFloat = 13

    /// Width follows the text, measured with the same font that draws it, so the name is never clipped.
    /// Privacy status is shown as a badge on the status icon (composite), not a separate icon.
    static func width(for text: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12)
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
        return min(max(padLeft + iconSize + gap + textWidth + padRight, minWidth), maxWidth)
    }
}

extension ProxyManager {
    /// Profile name on the pill: the active profile, else the one applied last
    /// (Windows always shows the default profile, even while the proxy is off).
    var floatingTitle: String {
        if iconState == .unknown { return L10n.t("floating_unknown") }
        if let profile = profiles.first(where: { $0.id == activePreset }) { return localizedName(for: profile) }
        if activePreset != "none" { return activeSummary }   // a PAC / proxy set outside this app
        if let last = lastAppliedProfile { return localizedName(for: last) }
        return AppBrand.name
    }

    /// Same colours as the Windows bar (chosen so white text keeps WCAG AA contrast).
    var floatingColor: Color {
        switch iconState {
        case .enabled, .manual: return Color(red: 0, green: 100.0 / 255, blue: 0)
        case .mixed: return Color(red: 153.0 / 255, green: 102.0 / 255, blue: 0)
        case .disabled: return Color(red: 139.0 / 255, green: 0, blue: 0)
        case .unknown: return Color(red: 105.0 / 255, green: 105.0 / 255, blue: 105.0 / 255)
        }
    }

    var floatingStateText: String {
        switch iconState {
        case .enabled: return L10n.t("status_enabled")
        case .manual: return L10n.t("state_manual")
        case .mixed: return L10n.t("state_mixed")
        case .disabled: return L10n.t("status_disabled")
        case .unknown: return L10n.t("floating_unknown")
        }
    }

    /// Windows "double-click the tray icon": proxy off, or back on with the profile applied last.
    func toggleProxy() {
        if activePreset != "none" {
            unsetAll()
        } else if let last = lastAppliedProfile {
            applyProfile(id: last.id)
        }
    }
}

struct FloatingStatusView: View {
    @ObservedObject var manager: ProxyManager
    @ObservedObject private var settings = AppSettings.shared   // re-render when the language changes
    @ObservedObject private var privacyHistory = PrivacyCheckHistoryStore.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let title = manager.floatingTitle
        HStack(spacing: FloatingMetrics.gap) {
            // Single composite status icon (proxy state + privacy badge), same approach as the tray.
            Button {
                openPrivacySettings()
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: IconStore.trayIcon(
                        state: manager.iconState,
                        manualContext: manager.usesManualStateIcon
                    ))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: FloatingMetrics.iconSize, height: FloatingMetrics.iconSize)
                    if let badge = privacyBadge {
                        Image(systemName: badge.symbol)
                            .font(.system(size: 6, weight: .black))
                            .foregroundStyle(Color.black.opacity(0.75))
                            .frame(width: 8, height: 8)
                            .background(Color.white.opacity(0.9), in: Circle())
                            .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5))
                            .offset(x: 1, y: 1)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(privacyTooltip)
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.white)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.leading, FloatingMetrics.padLeft)
        .padding(.trailing, FloatingMetrics.padRight)
        .frame(width: FloatingMetrics.width(for: title), height: FloatingMetrics.height, alignment: .leading)
        .background(Capsule().fill(manager.floatingColor))
        .help({
            var lines = ["\(title): \(manager.floatingStateText)"]
            if let profile = manager.profiles.first(where: { $0.id == manager.activePreset }) {
                let ep = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                if !ep.isEmpty { lines.append(ep) }
            } else if let external = manager.externalProxy {
                lines.append(external.detail ?? external.primary)
            }
            lines.append(manager.currentDnsHintLine)
            lines.append(privacyTooltip)
            return lines.joined(separator: "\n")
        }())
        .contextMenu {
            let pacProfiles = manager.profiles.filter { $0.kind == .pac && $0.enabled }
            let manualProfiles = manager.profiles.filter { $0.kind == .manual && $0.enabled }

            if !pacProfiles.isEmpty || !manualProfiles.isEmpty {
                Menu(L10n.t("proxy_profiles")) {
                    if !pacProfiles.isEmpty {
                        Section(L10n.t("section_auto")) {
                            ForEach(pacProfiles) { profile in
                                profileToggle(profile)
                            }
                        }
                    }
                    if !manualProfiles.isEmpty {
                        Section(L10n.t("section_manual")) {
                            ForEach(manualProfiles) { profile in
                                profileToggle(profile)
                            }
                        }
                    }
                }
            }
            Divider()
            Button(
                (manager.activePreset != "none" || manager.externalProxy != nil)
                    ? L10n.t("turn_off_system_proxy")
                    : L10n.t("turn_on_system_proxy")
            ) {
                manager.toggleProxy()
            }
            Divider()
            Button((privacyHistory.latestOverallResult == "failed" || privacyHistory.latestOverallResult == "error")
                   ? "⚠️ \(L10n.t("privacy_status")): \(privacyHistory.aggregateStatus)"
                   : "\(L10n.t("privacy_status")): \(privacyHistory.aggregateStatus)") {
                openPrivacySettings()
            }
            .help(privacyHistory.tooltipDetails)
            Divider()
            Button(L10n.t("run_dns_test")) {
                let proxyActive = manager.activePreset != "none" || manager.externalProxy != nil
                if !proxyActive {
                    DnsLeakChecker.runFromTray(proxyActive: false)
                } else {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "dnsleakcheck")
                }
            }
            Button(L10n.t("webrtc_menu")) {
                AppSettings.shared.openWebRTCTest()
            }
            Divider()
            Button(L10n.t("check_update")) {
                MenuActions.checkForUpdates()
            }
            Button(L10n.t("settings")) {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Divider()
            Button(L10n.t("floating_hide")) {
                AppSettings.shared.showFloatingWindow = false
            }
        }
    }

    /// Privacy badge overlay on the status icon — monochrome to match system style / tray template.
    private var privacyBadge: (symbol: String, color: Color)? {
        switch privacyHistory.latestOverallResult {
        case "passed": return ("checkmark", Color.white.opacity(0.95))
        case "failed": return ("exclamationmark", Color.white.opacity(0.95))
        case "error": return ("xmark", Color.white.opacity(0.85))
        default: return nil
        }
    }

    private var privacyTooltip: String {
        let last = privacyHistory.lastCheckAt?.formatted(date: .omitted, time: .standard) ?? "Never"
        return "\(L10n.t("privacy_dns_leak")): \(privacyHistory.status(for: "dns_leak")) • \(L10n.t("privacy_webrtc")): \(privacyHistory.status(for: "webrtc")) • \(last)"
    }

    private func openPrivacySettings() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "main")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NotificationCenter.default.post(name: .openSettingsTab, object: nil, userInfo: ["tab": "dnsleak"])
        }
    }

    private func profileToggle(_ profile: ProxyProfile) -> some View {
        // Match tray submenu: trailing check only for the active profile (not opacity tricks —
        // AppKit context menus can still render SF Symbols at opacity 0).
        let checked = manager.activePreset == profile.id
        let title = profileTitle(profile)
        return Button {
            manager.applyProfile(id: profile.id)
        } label: {
            HStack(spacing: 0) {
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 16)
                if checked {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.medium))
                        .foregroundStyle(ProxyMenuChrome.checkmarkIdle)
                        .frame(width: ProxyMenuChrome.checkColumnWidth, alignment: .trailing)
                } else {
                    Color.clear
                        .frame(width: ProxyMenuChrome.checkColumnWidth, height: 1)
                }
            }
            .frame(minWidth: ProxyMenuChrome.submenuMinWidth - ProxyMenuChrome.rowHorizontalPad * 2,
                   maxWidth: ProxyMenuChrome.submenuMaxWidth - ProxyMenuChrome.rowHorizontalPad * 2,
                   alignment: .leading)
        }
    }

    private func profileTitle(_ profile: ProxyProfile) -> String {
        let name = manager.localizedName(for: profile)
        return profile.kind == .manual ? "\(name) (\(L10n.t("type_manual")))" : name
    }
}

/// Starts a window drag on mouse down (so the pill moves from anywhere) and reports double clicks.
private final class PillHostingView<Content: View>: NSHostingView<Content> {
    var onDoubleClick: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        if point.x >= 30 && point.x <= 52 {
            super.mouseDown(with: event)
            return
        }
        window?.performDrag(with: event)
    }
}

@MainActor
final class FloatingStatusController {
    static let shared = FloatingStatusController()

    private var panel: NSPanel?
    private weak var manager: ProxyManager?
    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private let originKey = "floatingWindowOrigin"

    /// Called once by ProxyManager; keeps the pill in sync with the settings and the proxy state.
    func attach(manager: ProxyManager) {
        guard self.manager == nil else { return }
        self.manager = manager
        let settings = AppSettings.shared

        // Use the published value directly (do not re-read settings in a deferred way —
        // that could race and re-show the panel after the user hid it).
        settings.$showFloatingWindow
            .receive(on: DispatchQueue.main)
            .sink { [weak self] show in self?.sync(show: show) }
            .store(in: &cancellables)
        settings.$floatingAlwaysOnTop
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Level only; never force-show from this path.
                self?.applyAlwaysOnTop()
            }
            .store(in: &cancellables)
        // The pill's width depends on the name, which changes with the state and the language.
        manager.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resizeToFit() }
            .store(in: &cancellables)
        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resizeToFit() }
            .store(in: &cancellables)
        sync(show: settings.showFloatingWindow)   // apply the saved "show" setting at launch
    }

    private func sync(show: Bool) {
        guard let manager else {
            panel?.orderOut(nil)
            return
        }
        if !show {
            // Hide only — do not recreate or orderFront.
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? makePanel(manager: manager)
        self.panel = panel
        applyAlwaysOnTop()
        resizeToFit()
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private func applyAlwaysOnTop() {
        guard let panel, AppSettings.shared.showFloatingWindow else { return }
        panel.level = AppSettings.shared.floatingAlwaysOnTop ? .floating : .normal
    }

    private func makePanel(manager: ProxyManager) -> NSPanel {
        let size = NSSize(width: FloatingMetrics.width(for: manager.floatingTitle), height: FloatingMetrics.height)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        let content = PillHostingView(rootView: FloatingStatusView(manager: manager))
        content.onDoubleClick = { [weak manager] in manager?.toggleProxy() }
        panel.contentView = content
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.alphaValue = 0.85
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]   // visible on every Space

        panel.setFrameOrigin(savedOrigin() ?? defaultOrigin(for: size))
        ensureOnScreen(panel)

        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.saveOrigin() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                if let panel = self?.panel { self?.ensureOnScreen(panel) }
            }
        })
        return panel
    }

    private func resizeToFit() {
        // Never touch geometry while hidden — avoids side effects that can re-surface the panel.
        guard AppSettings.shared.showFloatingWindow,
              let panel, panel.isVisible,
              let manager else { return }
        let size = NSSize(width: FloatingMetrics.width(for: manager.floatingTitle), height: FloatingMetrics.height)
        guard panel.frame.size != size else { return }
        var frame = panel.frame
        frame.origin.y += frame.height - size.height   // keep the top edge where it is
        frame.size = size
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    // MARK: Position

    private func savedOrigin() -> NSPoint? {
        guard let text = UserDefaults.standard.string(forKey: originKey) else { return nil }
        let point = NSPointFromString(text)
        return (point.x != 0 || point.y != 0) ? point : nil
    }

    private func saveOrigin() {
        guard let panel else { return }
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: originKey)
    }

    private func defaultOrigin(for size: NSSize) -> NSPoint {
        let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        return NSPoint(x: max(area.minX, area.maxX - size.width - 10), y: area.minY + 10)
    }

    /// A saved position may now be off-screen (monitor removed, resolution change).
    private func ensureOnScreen(_ panel: NSPanel) {
        let visible = NSScreen.screens.contains { screen in
            let overlap = screen.visibleFrame.intersection(panel.frame)
            return overlap.width >= 40 && overlap.height >= 20
        }
        if !visible {
            panel.setFrameOrigin(defaultOrigin(for: panel.frame.size))
        }
    }
}
