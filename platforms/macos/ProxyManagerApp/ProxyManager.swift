import Foundation
import AppKit
import UserNotifications

/// A user-managed proxy entry. Initial presets are ordinary editable profiles.
struct ProxyProfile: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case manual, pac
        var id: String { rawValue }
        var title: String { self == .manual ? L10n.t("type_manual") : L10n.t("type_pac") }
    }
    var id: String
    var name: String
    var kind: Kind
    var endpoint: String
    var dnsServer: String
    /// Optional icon folder name matching Windows resources (`auto_hosted`, `auto_paid`, `auto_mixed`, …).
    /// Empty / nil uses the shared default status icons.
    var icon: String?
    static func make() -> ProxyProfile {
        ProxyProfile(id: UUID().uuidString, name: "", kind: .manual, endpoint: "", dnsServer: "", icon: nil)
    }
}

/// Core logic that mirrors proxy_mgr.sh using networksetup.
@MainActor
final class ProxyManager: ObservableObject {
    @Published var statusLines: [String] = [L10n.t("status_loading")]
    @Published var isBusy = false
    @Published var lastMessage = ""
    private var statusGeneration = 0
    @Published var bypassDomains: [String] = ProxyManager.defaultBypassDomains {
        didSet { saveBypass() }
    }
    @Published var activePreset: String = "none"
    @Published var activeSummary: String = L10n.t("no_proxy")
    /// Tray icon state (Windows PacState parity).
    @Published var iconState: ProxyIconState = .unknown
    @Published var profiles: [ProxyProfile] = [] {
        didSet { saveProfiles() }
    }

    func localizedName(for profile: ProxyProfile) -> String {
        let defaults: [String: (String, String)] = [
            "builtin-auto-mixed": ("Mixed", "profile_mixed"),
            "builtin-manual-mixed": ("Mixed", "profile_mixed"),
            "builtin-auto-hosted": ("Hosted", "profile_hosted"),
            "builtin-manual-hosted": ("Hosted", "profile_hosted"),
            "builtin-auto-hosted-mac": ("Hosted Mac", "profile_hosted_mac"),
            "builtin-manual-hosted-mac": ("Hosted Mac", "profile_hosted_mac"),
            "builtin-auto-paid": ("Paid", "profile_paid"),
            "builtin-manual-paid": ("Paid", "profile_paid"),
            "builtin-auto-tun": ("TUN", "profile_tun"),
            "builtin-manual-tun": ("TUN", "profile_tun")
        ]
        guard let (defaultName, key) = defaults[profile.id], profile.name == defaultName else {
            return profile.name
        }
        return L10n.t(key)
    }

    /// Icon folders of the built-in profiles (same artwork names as Windows `Profile.Icon`).
    /// Used to backfill profiles.json files that were written before the `icon` field existed.
    static let builtinIconFolders: [String: String] = [
        "builtin-auto-mixed": "auto_mixed",
        "builtin-auto-hosted": "auto_hosted",
        "builtin-auto-paid": "auto_paid"
    ]

    /// The profile applied last: what the quick "Turn On" menu row enables (Windows "default profile").
    var lastAppliedProfile: ProxyProfile? {
        guard let id = UserDefaults.standard.string(forKey: "lastAppliedProfileId") else { return nil }
        return profiles.first(where: { $0.id == id })
    }

    /// Icon folder for the tray (Windows `Profile.Icon`): the active profile's, or while the proxy is
    /// off the profile applied last, so the artwork stays recognisable like on Windows.
    var activeIconFolder: String? {
        let activeId = activePreset
        var icon = profiles.first(where: { $0.id == activeId })?.icon
        if (icon ?? "").isEmpty, activeId == "none",
           let lastId = UserDefaults.standard.string(forKey: "lastAppliedProfileId") {
            icon = profiles.first(where: { $0.id == lastId })?.icon
        }
        guard let folder = icon, !folder.isEmpty else { return nil }
        return folder
    }

    struct Config: Codable {
        var PROXY_PORT: String = "7890"
        var SERVER_DXP4800: String = "192.168.79.1"
        var PROXY_HOSTED: String = ""
        var PROXY_PAID: String = ""
        var PROXY_MIXED: String = ""
        var PROXY_FALLBACK: String = ""
        /// Deprecated: no longer used. Turning the proxy off restores the DNS recorded before it was changed.
        var DEFAULT_DNS_IP: String = "192.168.79.1"
    }

    @Published var config = Config() {
        didSet { saveConfig() }
    }

    var HOSTED_MAC_HTTP_PROXY: String { "192.168.79.5:\(config.PROXY_PORT)" }
    var HOSTED_MAC_AUTO_PROXY: String { "http://\(config.SERVER_DXP4800)/m.pac" }
    var HOSTED_HTTP_PROXY: String { "\(config.PROXY_HOSTED):\(config.PROXY_PORT)" }
    var HOSTED_AUTO_PROXY: String { "http://\(config.SERVER_DXP4800)/h.pac" }
    var PAID_HTTP_PROXY: String { "\(config.PROXY_PAID):\(config.PROXY_PORT)" }
    var PAID_AUTO_PROXY: String { "http://\(config.SERVER_DXP4800)/p.pac" }
    var MIXED_HTTP_PROXY: String { "\(config.PROXY_MIXED):\(config.PROXY_PORT)" }
    var MIXED_AUTO_PROXY: String { "http://\(config.SERVER_DXP4800)/x.pac" }
    var TUN_WIN_HTTP_PROXY: String { "\(config.PROXY_FALLBACK):\(config.PROXY_PORT)" }
    var TUN_WIN_AUTO_PROXY: String { "http://\(config.SERVER_DXP4800)/tun.pac" }
    var DEFAULT_HTTP_PROXY: String { MIXED_HTTP_PROXY }
    var DEFAULT_AUTO_PROXY: String { MIXED_AUTO_PROXY }

    static let defaultBypassDomains: [String] = [
        "localhost", "127.0.0.1", "::1",
        "*.local", "*.lan", "*.home.arpa", "*.internal",
        "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16",
        "169.254.0.0/16", "100.64.0.0/10"
    ]

    private var isLoading = false

    init() {
        AppLog.info("Application started; version \(AppSettings.appVersion)")
        ConfigStore.beginStartup()
        loadConfig()
        loadProfiles()
        loadBypass()
        ConfigStore.markStartedCleanly()
        for n in ConfigStore.takeNotices() {
            lastMessage = n
        }
        Task { await refreshStatus() }
        // Show or hide the floating status pill according to the settings.
        Task { @MainActor in FloatingStatusController.shared.attach(manager: self) }
    }

    private func loadConfig() {
        isLoading = true
        defer { isLoading = false }
        if let decoded = ConfigStore.loadPayload(Config.self, from: ConfigStore.configURL) {
            config = decoded
        }
    }

    private func saveConfig() {
        if isLoading { return }
        ConfigStore.savePayload(config, to: ConfigStore.configURL)
    }

    func saveConfigNow() {
        saveConfig()
        saveProfiles()
        saveBypass()
    }

    private func loadBypass() {
        isLoading = true
        defer { isLoading = false }
        if let decoded = ConfigStore.loadPayload([String].self, from: ConfigStore.bypassURL) {
            bypassDomains = decoded
        }
    }

    private func saveBypass() {
        if isLoading { return }
        ConfigStore.savePayload(bypassDomains, to: ConfigStore.bypassURL)
    }

    private func loadProfiles() {
        isLoading = true
        defer { isLoading = false }
        if let decoded = ConfigStore.loadPayload([ProxyProfile].self, from: ConfigStore.profilesURL) {
            // Files written before profiles had an `icon` never get per-profile artwork otherwise,
            // because the built-in list is only seeded once.
            var list = decoded
            var migrated = false
            for index in list.indices where (list[index].icon ?? "").isEmpty {
                if let folder = ProxyManager.builtinIconFolders[list[index].id] {
                    list[index].icon = folder
                    migrated = true
                }
            }
            profiles = list
            if migrated { ConfigStore.savePayload(list, to: ConfigStore.profilesURL) }
            return
        }
        profiles = [
            .init(id: "builtin-auto-mixed", name: "Mixed", kind: .pac, endpoint: MIXED_AUTO_PROXY, dnsServer: config.PROXY_MIXED, icon: "auto_mixed"),
            .init(id: "builtin-auto-hosted", name: "Hosted", kind: .pac, endpoint: HOSTED_AUTO_PROXY, dnsServer: config.PROXY_HOSTED, icon: "auto_hosted"),
            .init(id: "builtin-auto-hosted-mac", name: "Hosted Mac", kind: .pac, endpoint: HOSTED_MAC_AUTO_PROXY, dnsServer: "192.168.79.5"),
            .init(id: "builtin-auto-paid", name: "Paid", kind: .pac, endpoint: PAID_AUTO_PROXY, dnsServer: config.PROXY_PAID, icon: "auto_paid"),
            .init(id: "builtin-auto-tun", name: "TUN", kind: .pac, endpoint: TUN_WIN_AUTO_PROXY, dnsServer: config.PROXY_FALLBACK),
            .init(id: "builtin-manual-mixed", name: "Mixed", kind: .manual, endpoint: MIXED_HTTP_PROXY, dnsServer: ""),
            .init(id: "builtin-manual-hosted", name: "Hosted", kind: .manual, endpoint: HOSTED_HTTP_PROXY, dnsServer: ""),
            .init(id: "builtin-manual-hosted-mac", name: "Hosted Mac", kind: .manual, endpoint: HOSTED_MAC_HTTP_PROXY, dnsServer: ""),
            .init(id: "builtin-manual-paid", name: "Paid", kind: .manual, endpoint: PAID_HTTP_PROXY, dnsServer: ""),
            .init(id: "builtin-manual-tun", name: "TUN", kind: .manual, endpoint: TUN_WIN_HTTP_PROXY, dnsServer: "")
        ]
        // saveProfiles() returns early while loading, which left the seeded list unsaved.
        ConfigStore.savePayload(profiles, to: ConfigStore.profilesURL)
    }

    private func saveProfiles() {
        if isLoading { return }
        ConfigStore.savePayload(profiles, to: ConfigStore.profilesURL)
    }

    func addProfile(_ profile: ProxyProfile) { profiles.append(profile) }

    func updateProfile(_ profile: ProxyProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
    }

    func deleteProfile(id: String) {
        profiles.removeAll { $0.id == id }
        if activePreset == id {
            activePreset = "custom"
            activeSummary = L10n.t("profile_deleted_summary")
        }
    }

    func applyProfile(id: String) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        if let problem = ProfileValidator.validate(profile) {
            notify(L10n.t("error"), "\(localizedName(for: profile)): \(problem)")
            return
        }
        let applied: Bool
        switch profile.kind {
        case .manual:
            applied = setHTTPProxy(profile.endpoint, dnsIP: profile.dnsServer.isEmpty ? nil : profile.dnsServer)
        case .pac:
            applied = setAutoProxy(profile.endpoint, dnsIP: profile.dnsServer.isEmpty ? nil : profile.dnsServer)
        }
        // A cancelled or failed apply must not become the "last profile" (Turn On row, floating pill, icon folder).
        if applied {
            UserDefaults.standard.set(profile.id, forKey: "lastAppliedProfileId")
        }
    }

    func activeServices() -> [String] {
        NetworkSetup.activeServices()
    }

    @discardableResult
    private func run(_ launchPath: String, _ args: [String]) -> String {
        NetworkSetup.run(launchPath, args)
    }

    private func shellEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "$", with: "\\$")
            .replacingOccurrences(of: "`", with: "\\`")
    }

    /// Runs a shell script with administrator rights. Returns nil on success, otherwise the error text
    /// (osascript reports "User canceled. (-128)" when the authorization prompt is dismissed).
    private func runElevatedScript(_ script: String) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        let escaped = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        process.arguments = ["-e", "do shell script \"\(escaped)\" with administrator privileges"]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return error.localizedDescription
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        WindowFocus.retainSettingsWindow()
        guard process.terminationStatus == 0 else {
            let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return output.isEmpty ? "osascript exited with status \(process.terminationStatus)." : output
        }
        return nil
    }

    /// Runs the commands as one `&&` chain: the first failing command stops the rest and is reported, so an
    /// early failure can no longer hide behind a later command that succeeded. On failure the user is told
    /// (cancelling the prompt gets its own short message) and the status is re-read, because part of the
    /// change may have been applied. Returns false so callers never announce a switch that did not happen.
    private func runElevatedCommands(_ commands: [String]) -> Bool {
        guard let error = runElevatedScript(commands.joined(separator: " && ")) else {
            return true
        }
        let detail = error.trimmingCharacters(in: .whitespacesAndNewlines)
        AppLog.error("Proxy change failed: \(detail)")
        if detail.contains("(-128)") {   // errAEUserCanceled: the authorization prompt was dismissed
            notify(L10n.t("error"), L10n.t("proxy_error_cancelled"))
        } else {
            notify(
                L10n.t("error"),
                detail.isEmpty ? L10n.t("proxy_error_apply_failed") : "\(L10n.t("proxy_error_apply_failed"))\n\(detail)"
            )
        }
        Task { await refreshStatus() }
        return false
    }

    // MARK: DNS backup / restore (same contract as the Windows DnsManager)
    //
    // Before this app changes the DNS of a service for the first time, the original servers are recorded
    // (an empty list means "automatic"). Turning the proxy off puts exactly that back. Nothing is restored
    // that this app did not change, and no address is hardcoded.

    private func backupDNSIfNeeded(for services: [String]) {
        var state = ConfigStore.loadState()
        var backup = state.dnsBackup ?? [:]
        var changed = false
        for service in services where backup[service] == nil {
            backup[service] = NetworkSetup.dnsServers(for: service)
            changed = true
        }
        if changed {
            state.dnsBackup = backup
            ConfigStore.saveState(state)   // on disk before any change is made
        }
    }

    private func restoreDNSCommands(for services: [String]) -> [String] {
        let backup = ConfigStore.loadState().dnsBackup ?? [:]
        return services.compactMap { service -> String? in
            guard let original = backup[service] else { return nil }
            let svc = shellEscape(service)
            let servers = original.isEmpty
                ? "Empty"
                : original.map { server -> String in "\"" + shellEscape(server) + "\"" }.joined(separator: " ")
            return "/usr/sbin/networksetup -setdnsservers \"" + svc + "\" " + servers
        }
    }

    /// Forget the recorded originals once they have been restored.
    private func clearDNSBackup(for services: [String]) {
        var state = ConfigStore.loadState()
        guard var backup = state.dnsBackup else { return }
        for service in services { backup.removeValue(forKey: service) }
        state.dnsBackup = backup.isEmpty ? nil : backup
        ConfigStore.saveState(state)
    }

    private func notify(_ title: String, _ message: String) {
        lastMessage = "\(title): \(message)"
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    private func bypassCommands(for services: [String]) -> [String] {
        let domains = bypassDomains
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { shellEscape($0) }
        guard !domains.isEmpty else { return [] }
        return services.map { service in
            let svc = shellEscape(service)
            return "/usr/sbin/networksetup -setproxybypassdomains \"\(svc)\" \(domains.map { "\"\($0)\"" }.joined(separator: " "))"
        }
    }

    private func unsetManualCommands(for services: [String]) -> [String] {
        services.flatMap { service -> [String] in
            let svc = shellEscape(service)
            return [
                "/usr/sbin/networksetup -setwebproxystate \"\(svc)\" off",
                "/usr/sbin/networksetup -setsecurewebproxystate \"\(svc)\" off",
                "/usr/sbin/networksetup -setsocksfirewallproxystate \"\(svc)\" off"
            ]
        }
    }

    private func unsetAutoCommands(for services: [String]) -> [String] {
        services.flatMap { service -> [String] in
            let svc = shellEscape(service)
            return [
                "/usr/sbin/networksetup -setautoproxystate \"\(svc)\" off",
                "/usr/sbin/networksetup -setproxyautodiscovery \"\(svc)\" off"
            ]
        }
    }

    private func setDNSCommands(for services: [String], ip: String) -> [String] {
        let ipEsc = shellEscape(ip)
        return services.map { service in
            let svc = shellEscape(service)
            return "/usr/sbin/networksetup -setdnsservers \"\(svc)\" \"\(ipEsc)\""
        }
    }

    /// `dnsIP` is the profile's DNS server; when nil the proxy host doubles as DNS (legacy macOS behavior).
    @discardableResult
    func setHTTPProxy(_ hostPort: String, dnsIP: String? = nil) -> Bool {
        guard ProfileValidator.isHostPort(hostPort), let colon = hostPort.lastIndex(of: ":") else {
            notify(L10n.t("error"), L10n.t("proxy_error_invalid_address"))
            return false
        }
        let host = String(hostPort[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let port = String(hostPort[hostPort.index(after: colon)...])
        isBusy = true
        defer { isBusy = false }
        let services = activeServices()
        guard !services.isEmpty else {
            notify(L10n.t("error"), L10n.t("proxy_error_no_services"))
            return false
        }
        let hostEsc = shellEscape(host)
        let portEsc = shellEscape(port)
        var cmds: [String] = []
        cmds += bypassCommands(for: services)
        cmds += unsetAutoCommands(for: services)
        for service in services {
            let svc = shellEscape(service)
            cmds += [
                "/usr/sbin/networksetup -setwebproxy \"\(svc)\" \"\(hostEsc)\" \"\(portEsc)\"",
                "/usr/sbin/networksetup -setwebproxystate \"\(svc)\" on",
                "/usr/sbin/networksetup -setsecurewebproxy \"\(svc)\" \"\(hostEsc)\" \"\(portEsc)\"",
                "/usr/sbin/networksetup -setsecurewebproxystate \"\(svc)\" on",
                "/usr/sbin/networksetup -setsocksfirewallproxy \"\(svc)\" \"\(hostEsc)\" \"\(portEsc)\"",
                "/usr/sbin/networksetup -setsocksfirewallproxystate \"\(svc)\" on"
            ]
        }
        backupDNSIfNeeded(for: services)
        cmds += setDNSCommands(for: services, ip: dnsIP ?? host)
        guard runElevatedCommands(cmds) else { return false }
        AppLog.info("Enabled manual proxy on \(services.count) network service(s)")
        let hp = "\(host):\(port)"
        if let profile = profiles.first(where: { $0.kind == .manual && $0.endpoint == hp }) {
            activePreset = profile.id
            activeSummary = "\(localizedName(for: profile)) (\(L10n.t("type_manual")))"
        } else {
            activePreset = "manual_custom"
            activeSummary = "\(L10n.t("type_manual")) \(hp)"
        }
        notify(L10n.t("proxy_switched"), "HTTP/HTTPS/SOCKS → \(host):\(port)")
        Task { await refreshStatus() }
        return true
    }

    @discardableResult
    func setAutoProxy(_ pacURL: String, dnsIP: String? = nil) -> Bool {
        guard !pacURL.isEmpty else {
            notify(L10n.t("error"), L10n.t("proxy_error_empty_pac"))
            return false
        }
        isBusy = true
        defer { isBusy = false }
        let services = activeServices()
        guard !services.isEmpty else {
            notify(L10n.t("error"), L10n.t("proxy_error_no_services"))
            return false
        }
        let pacEsc = shellEscape(pacURL)
        var cmds: [String] = []
        cmds += bypassCommands(for: services)
        cmds += unsetManualCommands(for: services)
        for service in services {
            let svc = shellEscape(service)
            cmds += [
                "/usr/sbin/networksetup -setautoproxyurl \"\(svc)\" \"\(pacEsc)\"",
                "/usr/sbin/networksetup -setautoproxystate \"\(svc)\" on"
            ]
        }
        if let dns = dnsIP {
            backupDNSIfNeeded(for: services)
            cmds += setDNSCommands(for: services, ip: dns)
        }
        guard runElevatedCommands(cmds) else { return false }
        AppLog.info("Enabled PAC proxy on \(services.count) network service(s)")
        if let profile = profiles.first(where: { $0.kind == .pac && $0.endpoint == pacURL }) {
            activePreset = profile.id
            activeSummary = "\(localizedName(for: profile)) (\(L10n.t("type_pac")))"
        } else {
            activePreset = "pac_custom"
            activeSummary = "\(L10n.t("type_pac")) \(pacURL)"
        }
        notify(L10n.t("proxy_switched"), "PAC → \(pacURL)")
        Task { await refreshStatus() }
        return true
    }

    func unsetHTTPProxy(resetDNS: Bool = true) {
        isBusy = true
        defer { isBusy = false }
        let services = activeServices()
        var cmds = unsetManualCommands(for: services)
        if resetDNS { cmds += restoreDNSCommands(for: services) }
        guard !cmds.isEmpty, runElevatedCommands(cmds) else { return }
        if resetDNS { clearDNSBackup(for: services) }
        Task { await refreshStatus() }
    }

    func unsetAutoProxy(resetDNS: Bool = true) {
        isBusy = true
        defer { isBusy = false }
        let services = activeServices()
        var cmds = unsetAutoCommands(for: services)
        if resetDNS { cmds += restoreDNSCommands(for: services) }
        guard !cmds.isEmpty, runElevatedCommands(cmds) else { return }
        if resetDNS { clearDNSBackup(for: services) }
        Task { await refreshStatus() }
    }

    func unsetAll() {
        isBusy = true
        defer { isBusy = false }
        let services = activeServices()
        var cmds: [String] = []
        cmds += unsetAutoCommands(for: services)
        cmds += unsetManualCommands(for: services)
        cmds += restoreDNSCommands(for: services)
        guard !cmds.isEmpty, runElevatedCommands(cmds) else { return }
        clearDNSBackup(for: services)
        AppLog.info("Disabled proxy settings on \(services.count) network service(s)")
        activePreset = "none"
        activeSummary = L10n.t("no_proxy")
        iconState = .disabled
        notify(L10n.t("proxy_cleared"), L10n.t("proxy_all_disabled"))
        Task { await refreshStatus() }
    }

    func unsetAllProxies() { unsetAll() }

    func applyBypass() {
        isBusy = true
        defer { isBusy = false }
        let services = activeServices()
        let cmds = bypassCommands(for: services)
        guard !cmds.isEmpty, runElevatedCommands(cmds) else { return }
        Task { await refreshStatus() }
    }

    /// Reads the system state on a background thread, then publishes it on the main actor.
    func refreshStatus() async {
        statusGeneration += 1
        let generation = statusGeneration
        let snapshot = await Task.detached(priority: .userInitiated) { NetworkSetup.readStatus() }.value
        // A newer refresh started meanwhile: let that one publish instead of overwriting it with older data.
        guard generation == statusGeneration else { return }
        statusLines = renderStatusLines(snapshot)
        updateActive(from: snapshot)
    }

    /// Display lines for the Status tab. Display only: decisions are made from the structured snapshot.
    /// Prefixes must match what StatusTab filters: [Auto], [http]/[https]/[socks], [Bypass], [DNS].
    private func renderStatusLines(_ snapshot: [NetworkServiceStatus]) -> [String] {
        if snapshot.isEmpty { return [L10n.t("status_no_network")] }
        var lines: [String] = []
        for service in snapshot {
            let name = service.name
            let auto = "[\(L10n.t("status_auto"))] [\(name)]"
            if service.autoEnabled {
                lines.append("\(auto) \(L10n.t("status_enabled")) | \(service.autoURL)")
            } else {
                lines.append("\(auto) \(L10n.t("status_disabled"))")
            }
            for proxy in service.manual {
                let prefix = "[\(proxy.label)] [\(name)]"
                if proxy.enabled {
                    lines.append("\(prefix) \(L10n.t("status_enabled")) | \(proxy.server):\(proxy.port)")
                } else {
                    lines.append("\(prefix) \(L10n.t("status_disabled"))")
                }
            }
            lines.append("[\(L10n.t("status_bypass"))] [\(name)]")
            if service.bypass.isEmpty {
                lines.append("  \(L10n.t("status_empty"))")
            } else {
                for domain in service.bypass { lines.append("  \(domain)") }
            }
            let dns = service.dns.isEmpty ? L10n.t("status_dns_automatic") : service.dns
            lines.append("[\(L10n.t("status_dns"))] [\(name)] \(dns)")
        }
        return lines
    }

    /// Icon state and active profile, derived from structured data (never from localized text).
    private func updateActive(from snapshot: [NetworkServiceStatus]) {
        let autoService = snapshot.first(where: { $0.autoEnabled })
        let httpProxy = snapshot
            .compactMap { service in service.manual.first(where: { $0.label == "http" && $0.enabled }) }
            .first
        let hasAuto = autoService != nil
        let hasManual = snapshot.contains(where: { service in service.manual.contains(where: { $0.enabled }) })

        // Same states as Windows PacState: Mixed = PAC and manual both on, Manual = manual only.
        if hasAuto && hasManual {
            iconState = .mixed
        } else if hasAuto {
            iconState = .enabled
        } else if hasManual {
            iconState = .manual
        } else if snapshot.isEmpty {
            iconState = .unknown
        } else {
            iconState = .disabled
        }

        if let url = autoService?.autoURL {
            if let profile = profiles.first(where: { $0.kind == .pac && $0.endpoint == url }) {
                activePreset = profile.id
                activeSummary = "\(localizedName(for: profile)) (\(L10n.t("type_pac")))"
            } else {
                activePreset = "pac_custom"
                activeSummary = "\(L10n.t("type_pac")) \(url)"
            }
            return
        }
        if let http = httpProxy {
            let hp = "\(http.server):\(http.port)"
            if let profile = profiles.first(where: { $0.kind == .manual && $0.endpoint == hp }) {
                activePreset = profile.id
                activeSummary = "\(localizedName(for: profile)) (\(L10n.t("type_manual")))"
            } else {
                activePreset = "manual_custom"
                activeSummary = "\(L10n.t("type_manual")) \(hp)"
            }
            return
        }
        if activePreset != "none" && !hasAuto && !hasManual {
            activePreset = "none"
            activeSummary = L10n.t("no_proxy")
        }
    }
}

// MARK: - networksetup access (stateless, safe to call from any thread)

/// What `networksetup` reports for one network service. Plain data, so it can be built on a background
/// thread and so decisions never depend on the localized text shown in the UI.
struct NetworkServiceStatus: Sendable {
    struct ManualProxy: Sendable {
        let label: String      // "http", "https" or "socks"
        let enabled: Bool
        let server: String
        let port: String
    }

    let name: String
    let autoEnabled: Bool
    let autoURL: String
    let manual: [ManualProxy]
    let bypass: [String]       // empty = none
    let dns: String            // "" = automatic
}

enum NetworkSetup {
    private static let networksetup = "/usr/sbin/networksetup"

    /// Runs a command and returns its combined output. The pipe is drained before waiting,
    /// so large outputs cannot block the child process.
    static func run(_ launchPath: String, _ args: [String]) -> String {
        let process = Process()
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args
        do {
            try process.run()
        } catch {
            return "ERROR: \(error.localizedDescription)"
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Network services that currently have an address.
    static func activeServices() -> [String] {
        let order = run(networksetup, ["-listnetworkserviceorder"])
        var serviceMap: [String: String] = [:]
        for line in order.components(separatedBy: .newlines) {
            guard let range = line.range(of: #"Hardware Port: (.+), Device: (.+)\)"#, options: .regularExpression) else { continue }
            let match = String(line[range])
            let parts = match
                .replacingOccurrences(of: "Hardware Port: ", with: "")
                .replacingOccurrences(of: ")", with: "")
                .components(separatedBy: ", Device: ")
            if parts.count == 2 {
                serviceMap[parts[0]] = parts[1]
            }
        }

        let all = run(networksetup, ["-listallnetworkservices"])
            .components(separatedBy: .newlines)
            .dropFirst()
            .filter { !$0.hasPrefix("*") && !$0.isEmpty }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var active: [String] = []
        for service in all {
            guard let device = serviceMap[service] else { continue }
            let ip = run("/usr/sbin/ipconfig", ["getifaddr", device]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !ip.isEmpty {
                active.append(service)
                continue
            }
            let ifc = run("/sbin/ifconfig", [device])
            if ifc.contains("inet ") || ifc.contains("inet6 ") {
                active.append(service)
            }
        }
        return active
    }

    static func readStatus() -> [NetworkServiceStatus] {
        activeServices().map { readServiceStatus($0) }
    }

    static func readServiceStatus(_ service: String) -> NetworkServiceStatus {
        let autoInfo = run(networksetup, ["-getautoproxyurl", service])
        var manual: [NetworkServiceStatus.ManualProxy] = []
        for (label, flag) in [("http", "-getwebproxy"), ("https", "-getsecurewebproxy"), ("socks", "-getsocksfirewallproxy")] {
            let info = run(networksetup, [flag, service])
            manual.append(NetworkServiceStatus.ManualProxy(
                label: label,
                enabled: info.contains("Enabled: Yes"),
                server: value(after: "Server:", in: info) ?? "?",
                port: value(after: "Port:", in: info) ?? "?"))
        }

        let bypassOutput = run(networksetup, ["-getproxybypassdomains", service])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let bypass: [String] = (bypassOutput.isEmpty || bypassOutput.contains("There aren't any"))
            ? []
            : bypassOutput.components(separatedBy: .newlines).filter { !$0.isEmpty }

        return NetworkServiceStatus(
            name: service,
            autoEnabled: autoInfo.contains("Enabled: Yes"),
            autoURL: value(after: "URL:", in: autoInfo) ?? "?",
            manual: manual,
            bypass: bypass,
            dns: dnsServers(for: service).joined(separator: ", "))
    }

    /// DNS servers configured for a service; an empty list means "automatic".
    static func dnsServers(for service: String) -> [String] {
        run(networksetup, ["-getdnsservers", service])
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { ProfileValidator.isIPAddress($0) }
    }

    private static func value(after prefix: String, in text: String) -> String? {
        guard let line = text.components(separatedBy: .newlines).first(where: { $0.hasPrefix(prefix) }) else { return nil }
        return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }
}
