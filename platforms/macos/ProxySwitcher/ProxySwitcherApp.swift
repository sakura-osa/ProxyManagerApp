import SwiftUI
import AppKit
import UserNotifications

extension Notification.Name {
    static let openSettingsTab = Notification.Name("ProxySwitcher.openSettingsTab")
}

/// System Settings scene and the main window share the same UI.
typealias SettingsView = ContentView

@main
struct ProxySwitcherApp: App {
    init() {
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.delegate = AppNotificationDelegate.shared
        let shouldCheckForUpdates = AppSettings.shared.autoCheckUpdates
        notificationCenter.requestAuthorization(options: [.alert, .sound]) { _, _ in
            guard shouldCheckForUpdates else { return }
            Task { @MainActor in
                await AppSettings.shared.checkForUpdates(silent: true)
            }
        }
    }

    @StateObject private var manager = ProxyManager()

    private var proxyEnabled: Bool {
        manager.activePreset != "none"
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(manager)
        } label: {
            // Render the profile-specific status artwork directly; IconStore provides an SF Symbol fallback.
            Image(nsImage: IconStore.trayIcon(
                profileIconFolder: manager.activeIconFolder,
                state: manager.iconState
            ))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: 18, height: 18)
            .help(trayTooltip)
            .accessibilityLabel(trayTooltip)
        }
        .menuBarExtraStyle(.window)

        Window(AppBrand.name, id: "main") {
            ContentView()
                .environmentObject(manager)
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
        // Keep About independent from the transient MenuBarExtra window.
        Window(L10n.t("about"), id: "about") {
            AboutView()
        }
        .windowStyle(.automatic)
        .windowResizability(.contentSize)
        .defaultSize(width: 400, height: 280)

        Settings {
            SettingsView()
                .environmentObject(manager)
                .frame(minWidth: 420, minHeight: 480)
        }
    }

    private var trayTooltip: String {
        if manager.activePreset == "none" {
            return "\(AppBrand.name) — \(L10n.t("no_proxy"))"
        }
        return "\(AppBrand.name) — \(manager.activeSummary)"
    }
}

// MARK: - Tray popover

struct MenuBarView: View {
    @EnvironmentObject var manager: ProxyManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.t("app_name"))
                    .font(.headline)
                Spacer()
                if manager.isBusy {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Text(manager.activeSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)

            Divider()

            // Windows parity: the tray double-click turns the default profile on/off. Off is always listed below.
            if manager.activePreset == "none", let last = manager.lastAppliedProfile {
                Button {
                    manager.applyProfile(id: last.id)
                } label: {
                    menuRow(title: L10n.f("turn_on_format", manager.localizedName(for: last)),
                            systemImage: "power.circle", checked: false)
                }
                .buttonStyle(.plain)

                Divider().padding(.vertical, 4)
            }

            sectionHeader(L10n.t("section_auto"))
            ForEach(manager.profiles.filter { $0.kind == .pac }) { profile in
                profileRow(profile)
            }

            Divider().padding(.vertical, 4)

            sectionHeader(L10n.t("section_manual"))
            ForEach(manager.profiles.filter { $0.kind == .manual }) { profile in
                profileRow(profile)
            }

            Divider().padding(.vertical, 4)

            Button {
                manager.unsetAll()
            } label: {
                menuRow(title: L10n.t("unset_all_proxies"), systemImage: "xmark.circle",
                        checked: manager.activePreset == "none", destructive: true)
            }
            .buttonStyle(.plain)

            Divider().padding(.vertical, 4)

            Button {
                openMain(tab: "status")
            } label: {
                menuRow(title: L10n.t("menu_proxy_details"), systemImage: "list.bullet.rectangle", checked: false)
            }
            .buttonStyle(.plain)

            Button {
                // Windows parity: API check + result card; optional open browser. Do not open Settings tab.
                DnsLeakChecker.runFromTray(proxyActive: manager.activePreset != "none")
            } label: {
                menuRow(title: L10n.t("run_dns_test"), systemImage: "dot.radiowaves.left.and.right", checked: false)
            }
            .buttonStyle(.plain)

            Button {
                settings.floatingAlwaysOnTop.toggle()
            } label: {
                menuRow(title: L10n.t("menu_always_on_top"), systemImage: nil, checked: settings.floatingAlwaysOnTop)
            }
            .buttonStyle(.plain)

            Button {
                settings.showFloatingWindow.toggle()
            } label: {
                menuRow(title: L10n.t("menu_show_floating"), systemImage: nil, checked: settings.showFloatingWindow)
            }
            .buttonStyle(.plain)

            Divider().padding(.vertical, 4)

            Button {
                MenuActions.checkForUpdates()
            } label: {
                menuRow(title: L10n.t("check_update"), systemImage: "arrow.triangle.2.circlepath", checked: false)
            }
            .buttonStyle(.plain)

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
                Task { await manager.refreshStatus() }
            } label: {
                menuRow(title: L10n.t("refresh"), systemImage: "arrow.clockwise", checked: false)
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
    }

    private func menuRow(title: String, systemImage: String?, checked: Bool, destructive: Bool = false) -> some View {
        HStack {
            if let systemImage {
                Image(systemName: systemImage)
                    .frame(width: 16)
            }
            Text(title)
                .foregroundStyle(destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            Spacer()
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

// MARK: - About

struct AboutView: View {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: IconStore.appIcon(pointSize: 36))
                    .resizable()
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("app_name"))
                        .font(.title2.bold())
                    Text("\(L10n.t("current_version")) \(AppSettings.appVersion)")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text(L10n.t("about_description"))
                .font(.callout)
                .foregroundStyle(.secondary)

            UpdateControls(settings: settings)

            HStack {
                Button(L10n.t("check_update")) {
                    Task { await settings.checkForUpdates(silent: false) }
                }
                .disabled(settings.isCheckingUpdate)
                if settings.isCheckingUpdate {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button(L10n.t("ok")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}
