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
    /// When true, DNS is set to the proxy host (field is filled in the editor). Uncheck to leave system DNS unchanged.
    var useProxyHostAsDNS: Bool = true
    /// When false, profile is hidden from the tray/menu (still editable in Settings).
    var enabled: Bool = true
    /// Deprecated: ignored. Kept so older profiles.json files still decode.
    var icon: String? = nil
    static func make() -> ProxyProfile {
        ProxyProfile(id: UUID().uuidString, name: "", kind: .manual, endpoint: "", dnsServer: "", useProxyHostAsDNS: true, enabled: true, icon: nil)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, endpoint, dnsServer, useProxyHostAsDNS, enabled, icon
    }

    init(id: String, name: String, kind: Kind, endpoint: String, dnsServer: String,
         useProxyHostAsDNS: Bool = true, enabled: Bool = true, icon: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.endpoint = endpoint
        self.dnsServer = dnsServer
        self.useProxyHostAsDNS = useProxyHostAsDNS
        self.enabled = enabled
        self.icon = icon
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(Kind.self, forKey: .kind)
        endpoint = try c.decode(String.self, forKey: .endpoint)
        dnsServer = try c.decodeIfPresent(String.self, forKey: .dnsServer) ?? ""
        useProxyHostAsDNS = try c.decodeIfPresent(Bool.self, forKey: .useProxyHostAsDNS) ?? true
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(kind, forKey: .kind)
        try c.encode(endpoint, forKey: .endpoint)
        try c.encode(dnsServer, forKey: .dnsServer)
        try c.encode(useProxyHostAsDNS, forKey: .useProxyHostAsDNS)
        try c.encode(enabled, forKey: .enabled)
        try c.encodeIfPresent(icon, forKey: .icon)
    }

    /// DNS to apply: explicit server, optional proxy-host fallback, or nil = leave system DNS unchanged.
    func resolvedDNSIP() -> String? {
        let trimmed = dnsServer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if useProxyHostAsDNS, kind == .manual {
            guard let colon = endpoint.lastIndex(of: ":") else { return nil }
            let host = String(endpoint[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            return host.isEmpty ? nil : host
        }
        return nil
    }
}

/// System proxy that does not match any saved profile (Clash, System Settings, etc.).
struct ExternalProxyInfo: Equatable {
    enum Kind: Equatable {
        case manual
        case pac
        case mixed
    }
    var kind: Kind
    /// Primary label endpoint (host:port or PAC URL).
    var primary: String
    /// When HTTP/HTTPS/SOCKS endpoints differ, list them.
    var detail: String?
    var displayTitle: String {
        let type = kind == .pac ? "AUTO" : kind == .manual ? "MANUAL" : "AUTO + MANUAL"
        return "EXTERNAL · \(type)"
    }
}

/// Core logic that mirrors proxy_mgr.sh using networksetup.
@MainActor
final class ProxyManager: ObservableObject {
    @Published var statusLines: [String] = [L10n.t("status_loading")]
    @Published var isBusy = false
    @Published var lastMessage = ""
    @Published var proxyChangeMessage = ""
    @Published var proxyChangeFailed = false
    @Published var detectedSystemManualProxy: String?
    @Published var externalProxy: ExternalProxyInfo?
    /// nil = not checked / n/a; false = endpoint did not respond (icon shows warn).
    @Published var endpointReachable: Bool? = nil
    @Published var reachabilityDetail: String = ""
    private var lastNotifiedExternalKey: String?
    private var reachabilityGeneration = 0
    private var statusGeneration = 0
    @Published var bypassDomains: [String] = ProxyManager.defaultBypassDomains {
        didSet { saveBypass() }
    }
    @Published var activePreset: String = "none"
    @Published var activeSummary: String = L10n.t("no_proxy")
    /// Tray icon state (Windows PacState parity).
    @Published var iconState: ProxyIconState = .unknown
    @Published var usesManualStateIcon = false
    @Published var profiles: [ProxyProfile] = [] {
        didSet { saveProfiles() }
    }

    /// Cached from the last status snapshot — never probe networksetup on the UI path.
    @Published private(set) var currentDnsSummary: String = ""

    /// "DNS: …" line for tooltips / menu hints (uses cache only).
    var currentDnsHintLine: String {
        let summary = currentDnsSummary.isEmpty ? L10n.t("dns_automatic") : currentDnsSummary
        return "\(L10n.t("dns_label")): \(summary)"
    }

    /// Endpoint + DNS for a profile (menu/tooltip). Prefer profile DNS; else cached system DNS.
    func endpointDnsHint(for profile: ProxyProfile) -> String {
        let endpoint = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let line1 = endpoint.isEmpty ? L10n.t("not_configured") : endpoint
        let profileDns = profile.resolvedDNSIP()
        let dnsLine: String
        if let profileDns, !profileDns.isEmpty {
            dnsLine = "\(L10n.t("dns_label")): \(profileDns)"
        } else {
            dnsLine = currentDnsHintLine
        }
        return "\(line1)\n\(dnsLine)"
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

    /// The profile applied last: what the quick Enable menu row applies (Windows "default profile").
    var lastAppliedProfile: ProxyProfile? {
        guard let id = UserDefaults.standard.string(forKey: "lastAppliedProfileId") else { return nil }
        return profiles.first(where: { $0.id == id })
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
            // `icon` on profiles is deprecated and ignored; leave existing values untouched for
            // forward/backward compatibility with older builds that still read the field.
            profiles = decoded
            return
        }
        profiles = [
            .init(id: "builtin-auto-mixed", name: "Mixed", kind: .pac, endpoint: MIXED_AUTO_PROXY, dnsServer: config.PROXY_MIXED),
            .init(id: "builtin-auto-hosted", name: "Hosted", kind: .pac, endpoint: HOSTED_AUTO_PROXY, dnsServer: config.PROXY_HOSTED),
            .init(id: "builtin-auto-hosted-mac", name: "Hosted Mac", kind: .pac, endpoint: HOSTED_MAC_AUTO_PROXY, dnsServer: "192.168.79.5"),
            .init(id: "builtin-auto-paid", name: "Paid", kind: .pac, endpoint: PAID_AUTO_PROXY, dnsServer: config.PROXY_PAID),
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

    /// Copy the live external system proxy into a normal saved profile.
    @discardableResult
    func saveExternalAsProfile() -> ProxyProfile? {
        guard let ext = externalProxy else { return nil }
        var profile = ProxyProfile.make()
        switch ext.kind {
        case .manual:
            profile.kind = .manual
            profile.endpoint = ext.primary
            profile.name = "External \(ext.primary)"
        case .pac, .mixed:
            profile.kind = .pac
            profile.endpoint = ext.primary
            profile.name = ext.kind == .mixed ? "External Auto" : "External PAC"
        }
        // Deduplicate name
        let base = profile.name
        var n = 2
        while profiles.contains(where: { $0.name == profile.name }) {
            profile.name = "\(base) (\(n))"
            n += 1
        }
        addProfile(profile)
        AppLog.info("Saved external proxy as profile: \(profile.name) \(profile.endpoint)")
        externalProxy = nil
        detectedSystemManualProxy = nil
        lastNotifiedExternalKey = nil
        return profile
    }

    func moveProfile(id: String, offset: Int) {
        guard let from = profiles.firstIndex(where: { $0.id == id }) else { return }
        let to = from + offset
        guard profiles.indices.contains(to) else { return }
        profiles.swapAt(from, to)
    }

    @discardableResult
    func duplicateProfile(id: String) -> ProxyProfile? {
        guard let original = profiles.first(where: { $0.id == id }) else { return nil }
        var copy = original
        copy.id = UUID().uuidString
        let base = original.name.isEmpty ? L10n.t("type_manual") : original.name
        copy.name = "\(base) (copy)"
        var n = 2
        while profiles.contains(where: { $0.name == copy.name }) {
            copy.name = "\(base) (copy \(n))"
            n += 1
        }
        // Insert after original
        if let idx = profiles.firstIndex(where: { $0.id == id }) {
            profiles.insert(copy, at: idx + 1)
        } else {
            addProfile(copy)
        }
        return copy
    }

        func deleteProfile(id: String) {
        let wasActive = activePreset == id
        profiles.removeAll { $0.id == id }
        if wasActive {
            // System proxy would otherwise stay on with no matching profile.
            AppLog.info("Active profile deleted; disabling system proxy")
            unsetAll()
        }
    }

    func applyProfile(id: String) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        if let problem = ProfileValidator.validate(profile) {
            notify(L10n.t("error"), "\(localizedName(for: profile)): \(problem)")
            return
        }
        let request: ProxyChangeRequest
        switch profile.kind {
        case .manual:
            request = .manual(profile.endpoint, dnsIP: profile.resolvedDNSIP())
        case .pac:
            request = .pac(profile.endpoint, dnsIP: profile.resolvedDNSIP())
        }
        startProxyChange(request, appliedProfileID: profile.id)
    }

    func activeServices() -> [String] {
        NetworkSetup.activeServices()
    }

    private func startProxyChange(_ request: ProxyChangeRequest, appliedProfileID: String? = nil) {
        guard !isBusy else { return }
        isBusy = true
        proxyChangeFailed = false
        proxyChangeMessage = L10n.t("proxy_change_in_progress")
        Task { [weak self] in
            guard let self else { return }
            let bypassDomains = self.bypassDomains
            let result = await Task.detached(priority: .userInitiated) {
                ProxyChangeExecutor.execute(request, bypassDomains: bypassDomains)
            }.value
            self.statusGeneration += 1
            self.applyStatus(result.snapshots)
            self.isBusy = false

            if let error = result.error {
                self.proxyChangeFailed = true
                self.proxyChangeMessage = "\(L10n.t("proxy_error_apply_failed")) \(error)"
                AppLog.error("Proxy change failed verification: \(error)")
                self.notify(
                    L10n.t("error"),
                    "\(L10n.t("proxy_error_apply_failed"))\n\(error)"
                )
                return
            }

            if let appliedProfileID {
                UserDefaults.standard.set(appliedProfileID, forKey: "lastAppliedProfileId")
            }
            self.proxyChangeMessage = request.successMessage
            // Success: update menu bar / floating UI only — no user notification toast.
            AppLog.info("Proxy change applied successfully: \(request.successMessage)")
            if let appliedProfileID,
               let profile = self.profiles.first(where: { $0.id == appliedProfileID }) {
                self.scheduleReachabilityCheck(for: profile)
                // Background DNS leak check after a successful profile switch (async, non-blocking).
                DnsLeakScheduler.shared.onProxySwitched()
            } else {
                self.endpointReachable = nil
                self.reachabilityDetail = ""
            }
        }
    }

    private func scheduleReachabilityCheck(for profile: ProxyProfile) {
        reachabilityGeneration += 1
        let gen = reachabilityGeneration
        endpointReachable = nil
        reachabilityDetail = ""
        Task { [weak self] in
            let result = await ProxyReachability.check(profile: profile)
            await MainActor.run {
                guard let self, gen == self.reachabilityGeneration else { return }
                self.endpointReachable = result.isOK
                self.reachabilityDetail = result.detail
                if !result.isOK {
                    // Prefer warn artwork over a healthy green icon for a dead endpoint.
                    if self.iconState == .enabled || self.iconState == .manual {
                        self.iconState = .mixed
                    }
                    AppLog.warning("Reachability failed for \(profile.endpoint): \(result.detail)")
                } else {
                    AppLog.info("Reachability OK for \(profile.endpoint)")
                }
            }
        }
    }

    /// Toggle last applied profile on/off (hotkey / deep link).
    func toggleLastProfile() {
        if activePreset == "none" {
            if let last = lastAppliedProfile {
                applyProfile(id: last.id)
            }
        } else {
            unsetAll()
        }
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "proxymanager" else { return }
        let host = (url.host ?? "").lowercased()
        let pathId = url.path.split(separator: "/").map(String.init).first { !$0.isEmpty }

        switch host {
        case "enable":
            let id = pathId ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !id.isEmpty, profiles.contains(where: { $0.id == id }) else {
                AppLog.warning("Deep link enable: unknown profile id \(id)")
                return
            }
            applyProfile(id: id)
        case "disable":
            unsetAll()
        case "toggle":
            // "Toggle last profile" is suppressed; deep link falls through to disable.
            unsetAll()
        default:
            // proxymanager://enable/<id> sometimes parsed with host empty and path /enable/id
            let parts = url.path.split(separator: "/").map(String.init)
            if parts.first == "enable", let id = parts.dropFirst().first,
               profiles.contains(where: { $0.id == id }) {
                applyProfile(id: id)
            } else if parts.first == "disable" {
                unsetAll()
            } else if parts.first == "toggle" {
                unsetAll()
            } else {
                AppLog.debug("Unhandled deep link: \(url.absoluteString)")
            }
        }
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

    /// `dnsIP` is the profile's DNS server; when nil, system DNS is left unchanged.
    func setHTTPProxy(_ hostPort: String, dnsIP: String? = nil) {
        guard ProfileValidator.isHostPort(hostPort) else {
            notify(L10n.t("error"), L10n.t("proxy_error_invalid_address"))
            return
        }
        startProxyChange(.manual(hostPort, dnsIP: dnsIP))
    }

    func setAutoProxy(_ pacURL: String, dnsIP: String? = nil) {
        guard !pacURL.isEmpty else {
            notify(L10n.t("error"), L10n.t("proxy_error_empty_pac"))
            return
        }
        startProxyChange(.pac(pacURL, dnsIP: dnsIP))
    }

    func unsetHTTPProxy(resetDNS: Bool = true) {
        startProxyChange(.disableManual(resetDNS: resetDNS))
    }

    func unsetAutoProxy(resetDNS: Bool = true) {
        startProxyChange(.disableAuto(resetDNS: resetDNS))
    }

    func unsetAll() {
        endpointReachable = nil
        reachabilityDetail = ""
        startProxyChange(.disableAll)
    }

    func unsetAllProxies() { unsetAll() }

    func applyBypass() {
        guard !bypassDomains.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return }
        startProxyChange(.setBypass)
    }

    /// Reads the system state on a background thread, then publishes it on the main actor.
    func refreshStatus() async {
        statusGeneration += 1
        let generation = statusGeneration
        let snapshot = await Task.detached(priority: .userInitiated) { NetworkSetup.readStatus() }.value
        // A newer refresh started meanwhile: let that one publish instead of overwriting it with older data.
        guard generation == statusGeneration else { return }
        applyStatus(snapshot)
    }

    private func applyStatus(_ snapshot: [NetworkServiceStatus]) {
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
        detectedSystemManualProxy = nil
        externalProxy = nil
        // Refresh DNS cache from the same snapshot used for proxy state (no extra networksetup).
        var dnsSeen = Set<String>()
        var dnsList: [String] = []
        for service in snapshot {
            for part in service.dns.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            where !part.isEmpty && dnsSeen.insert(part).inserted {
                dnsList.append(part)
            }
        }
        currentDnsSummary = dnsList.joined(separator: ", ")
        let autoServices = snapshot.filter { $0.autoEnabled && !$0.autoURL.isEmpty && $0.autoURL != "?" }
        let manualServices = snapshot.filter { $0.manual.contains(where: \.enabled) }
        let autoService = autoServices.first
        let httpProxy = manualServices
            .flatMap { $0.manual }
            .first(where: { $0.label == "http" && $0.enabled })
        let externalAuto = autoServices.first { auto in
            !profiles.contains(where: { $0.kind == .pac && $0.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == auto.autoURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        }
        let externalManual = manualServices.first { service in
            let enabled = service.manual.filter(\.enabled)
            return !enabled.isEmpty && !profiles.contains(where: { profile in
                guard profile.kind == .manual else { return false }
                let expected = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return enabled.allSatisfy { "\($0.server):\($0.port)".lowercased() == expected }
            })
        }
        if let auto = externalAuto, let manual = externalManual {
            let endpoints = manual.manual.filter(\.enabled).map { "\($0.label) \($0.server):\($0.port)" }
            externalProxy = ExternalProxyInfo(kind: .mixed, primary: auto.autoURL, detail: ([auto.autoURL] + endpoints).joined(separator: " · "))
        } else if let auto = externalAuto {
            externalProxy = ExternalProxyInfo(kind: .pac, primary: auto.autoURL, detail: nil)
        } else if let service = externalManual, let first = service.manual.first(where: \.enabled) {
            let endpoints = service.manual.filter(\.enabled).map { "\($0.label) \($0.server):\($0.port)" }
            let unique = Set(endpoints)
            let primary = "\(first.server):\(first.port)"
            externalProxy = ExternalProxyInfo(kind: .manual, primary: primary, detail: unique.count > 1 ? endpoints.joined(separator: " · ") : nil)
            let addresses = Set(snapshot.flatMap(\.localAddresses))
            if NetworkSetup.isLocalProxyHost(first.server, localAddresses: addresses) {
                detectedSystemManualProxy = primary
            }
        }

        if let ext = externalProxy {
            let key = "\(ext.kind)==\(ext.primary)==\(ext.detail ?? "")"
            if lastNotifiedExternalKey != key {
                lastNotifiedExternalKey = key
                notify(L10n.t("external_proxy_detected_title"), "\(ext.displayTitle). " + L10n.t("external_proxy_dns_warning"))
            }
        } else {
            lastNotifiedExternalKey = nil
        }
        let hasAuto = autoService != nil
        let hasManual = snapshot.contains(where: { service in service.manual.contains(where: { $0.enabled }) })
        if hasManual {
            let endpoints = snapshot.flatMap { service in
                service.manual
                    .filter(\.enabled)
                    .map { "\($0.server):\($0.port)" }
            }
            usesManualStateIcon = detectedSystemManualProxy != nil
                || profiles.contains(where: { profile in
                    profile.kind == .manual && endpoints.contains {
                        profile.endpoint.caseInsensitiveCompare($0) == .orderedSame
                    }
                })
                || lastAppliedProfile?.kind == .manual
        } else {
            usesManualStateIcon = lastAppliedProfile?.kind == .manual
                || profiles.first(where: { $0.id == activePreset })?.kind == .manual
        }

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
        // Dead endpoint: keep warn icon while proxy is notionally on.
        if endpointReachable == false, iconState == .enabled || iconState == .manual {
            iconState = .mixed
        }
        // External proxy is outside app DNS management — use warn icon while it is live.
        if externalProxy != nil, iconState == .enabled || iconState == .manual {
            iconState = .mixed
        }

        // External system proxy (not in Settings → Proxies) owns the selection.
        // Do not also mark a saved profile as active (multi-service machines can
        // otherwise show both EXTERNAL and a profile checked).
        if let ext = externalProxy {
            activePreset = "external"
            activeSummary = ext.displayTitle
            return
        }

        if let url = autoService?.autoURL {
            if let profile = profiles.first(where: {
                $0.kind == .pac
                    && $0.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                        .caseInsensitiveCompare(url.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
            }) {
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
            if let profile = profiles.first(where: {
                $0.kind == .manual
                    && $0.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                        .caseInsensitiveCompare(hp) == .orderedSame
            }) {
                activePreset = profile.id
                activeSummary = "\(localizedName(for: profile)) (\(L10n.t("type_manual")))"
            } else if detectedSystemManualProxy == hp {
                activePreset = "system_manual"
                activeSummary = "\(L10n.t("type_manual")) \(hp)"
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
    let localAddresses: Set<String>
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
    static func activeServices(includeVirtual: Bool = true) -> [String] {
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
            if !includeVirtual {
                let lowerDevice = device.lowercased()
                let lowerService = service.lowercased()
                let virtualPrefixes = ["utun", "tun", "tap", "bridge", "vmnet", "vmenet", "awdl", "llw", "gif", "stf", "ipsec", "ppp"]
                if virtualPrefixes.contains(where: { lowerDevice.hasPrefix($0) }) ||
                    ["vpn", "virtual", "tunnel", "tailscale", "wireguard"].contains(where: { lowerService.contains($0) }) {
                    continue
                }
            }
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
        let addresses = localAddresses()
        return activeServices().map { readServiceStatus($0, localAddresses: addresses) }
    }

    static func readServiceStatus(_ service: String) -> NetworkServiceStatus {
        readServiceStatus(service, localAddresses: localAddresses())
    }

    static func readServiceStatus(_ service: String, localAddresses: Set<String>) -> NetworkServiceStatus {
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
            dns: dnsServers(for: service).joined(separator: ", "),
            localAddresses: localAddresses)
    }

    static func isLocalProxyHost(_ host: String, localAddresses: Set<String>) -> Bool {
        let unwrapped = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let address = String(unwrapped.split(separator: "%", maxSplits: 1).first ?? Substring(unwrapped))
        let normalized = address.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return normalized == "localhost"
            || normalized == "::1"
            || (normalized.hasPrefix("127.") && ProfileValidator.isIPAddress(normalized))
            || localAddresses.contains(normalized)
    }

    private static func localAddresses() -> Set<String> {
        run("/sbin/ifconfig", ["-a"])
            .components(separatedBy: .newlines)
            .reduce(into: Set<String>()) { addresses, line in
                let fields = line.split(whereSeparator: \.isWhitespace)
                guard fields.count > 1, fields[0] == "inet" || fields[0] == "inet6" else { return }
                let address = String(fields[1].split(separator: "%", maxSplits: 1).first ?? fields[1]).lowercased()
                if ProfileValidator.isIPAddress(address) {
                    addresses.insert(address)
                }
            }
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

private enum ProxyChangeRequest: Sendable {
    case manual(String, dnsIP: String?)
    case pac(String, dnsIP: String?)
    case disableManual(resetDNS: Bool)
    case disableAuto(resetDNS: Bool)
    case disableAll
    case setBypass

    var successMessage: String {
        switch self {
        case .manual, .pac:
            return L10n.t("proxy_verified")
        case .disableAll:
            return L10n.t("proxy_disable_verified")
        case .disableManual, .disableAuto, .setBypass:
            return L10n.t("proxy_verified")
        }
    }
}

private struct ProxyChangeExecution: Sendable {
    let error: String?
    let snapshots: [NetworkServiceStatus]
}

private enum ProxyChangeExecutor {
    static func execute(_ request: ProxyChangeRequest, bypassDomains: [String]) -> ProxyChangeExecution {
        let services = NetworkSetup.activeServices()
        let dnsServices = NetworkSetup.activeServices(includeVirtual: false)
        guard !services.isEmpty else {
            return ProxyChangeExecution(error: "No active network services were found.", snapshots: [])
        }

        var commands: [[String]] = []
        var state = ConfigStore.loadState()
        var dnsToRestore: [String: [String]] = [:]
        var clearsDNSBackup = false

        func backupDNSIfNeeded(_ targetDNS: String) {
            var backup = state.dnsBackup ?? [:]
            var changed = false
            for service in dnsServices where backup[service] == nil && NetworkSetup.dnsServers(for: service) != [targetDNS] {
                backup[service] = NetworkSetup.dnsServers(for: service)
                changed = true
            }
            if changed {
                state.dnsBackup = backup
                ConfigStore.saveState(state)
            }
        }

        func restoreDNSCommands() -> [[String]] {
            let backup = state.dnsBackup ?? [:]
            dnsToRestore = backup.filter { dnsServices.contains($0.key) }
            return dnsToRestore.map { entry in
                ["-setdnsservers", entry.key] + (entry.value.isEmpty ? ["Empty"] : entry.value)
            }
        }

        let domains = bypassDomains.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        switch request {
        case .manual(let endpoint, let dnsIP):
            guard ProfileValidator.isHostPort(endpoint), let colon = endpoint.lastIndex(of: ":") else {
                return result(error: L10n.t("proxy_error_invalid_address"), services: services)
            }
            let host = String(endpoint[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let port = String(endpoint[endpoint.index(after: colon)...])
            if !domains.isEmpty {
                commands += services.map { ["-setproxybypassdomains", $0] + domains }
            }
            for service in services {
                commands += [
                    ["-setautoproxystate", service, "off"],
                    ["-setproxyautodiscovery", service, "off"],
                    ["-setwebproxy", service, host, port],
                    ["-setwebproxystate", service, "on"],
                    ["-setsecurewebproxy", service, host, port],
                    ["-setsecurewebproxystate", service, "on"],
                    ["-setsocksfirewallproxy", service, host, port],
                    ["-setsocksfirewallproxystate", service, "on"]
                ]
            }
            // Apply profile DNS (settings → proxies) on eligible physical services only.
            // When dnsIP is nil or not an IP address, leave system DNS unchanged.
            if let effectiveDNS = dnsIP, ProfileValidator.isIPAddress(effectiveDNS) {
                backupDNSIfNeeded(effectiveDNS)
                commands += dnsServices.filter { NetworkSetup.dnsServers(for: $0) != [effectiveDNS] }
                    .map { ["-setdnsservers", $0, effectiveDNS] }
            }

        case .pac(let url, let dnsIP):
            guard !url.isEmpty else {
                return result(error: L10n.t("proxy_error_empty_pac"), services: services)
            }
            if !domains.isEmpty {
                commands += services.map { ["-setproxybypassdomains", $0] + domains }
            }
            for service in services {
                commands += [
                    ["-setwebproxystate", service, "off"],
                    ["-setsecurewebproxystate", service, "off"],
                    ["-setsocksfirewallproxystate", service, "off"],
                    ["-setautoproxyurl", service, url],
                    ["-setautoproxystate", service, "on"]
                ]
            }
            // Apply profile DNS (settings → proxies) on eligible physical services only.
            // When dnsIP is nil or not an IP address, leave system DNS unchanged.
            if let effectiveDNS = dnsIP, ProfileValidator.isIPAddress(effectiveDNS) {
                backupDNSIfNeeded(effectiveDNS)
                commands += dnsServices.filter { NetworkSetup.dnsServers(for: $0) != [effectiveDNS] }
                    .map { ["-setdnsservers", $0, effectiveDNS] }
            }

        case .disableManual(let resetDNS):
            for service in services {
                commands += [
                    ["-setwebproxystate", service, "off"],
                    ["-setsecurewebproxystate", service, "off"],
                    ["-setsocksfirewallproxystate", service, "off"]
                ]
            }
            if resetDNS {
                commands += restoreDNSCommands()
                clearsDNSBackup = true
            }

        case .disableAuto(let resetDNS):
            for service in services {
                commands += [
                    ["-setautoproxystate", service, "off"],
                    ["-setproxyautodiscovery", service, "off"]
                ]
            }
            if resetDNS {
                commands += restoreDNSCommands()
                clearsDNSBackup = true
            }

        case .disableAll:
            for service in services {
                commands += [
                    ["-setautoproxystate", service, "off"],
                    ["-setproxyautodiscovery", service, "off"],
                    ["-setwebproxystate", service, "off"],
                    ["-setsecurewebproxystate", service, "off"],
                    ["-setsocksfirewallproxystate", service, "off"]
                ]
            }
            commands += restoreDNSCommands()
            clearsDNSBackup = true

        case .setBypass:
            guard !domains.isEmpty else { return result(error: nil, services: services) }
            commands = services.map { ["-setproxybypassdomains", $0] + domains }
        }

        // Snapshot live settings before mutating so a failed verify can roll back.
        let preChangeSnapshots = services.map(NetworkSetup.readServiceStatus)

        if let error = PrivilegedHelperClient.execute(commands) {
            return result(error: error, services: services)
        }

        var snapshots = services.map(NetworkSetup.readServiceStatus)
        var verified = verify(request, snapshots: snapshots, services: services, domains: domains, dnsToRestore: dnsToRestore)
        for _ in 0..<2 where !verified {
            Thread.sleep(forTimeInterval: 0.25)
            snapshots = services.map(NetworkSetup.readServiceStatus)
            verified = verify(request, snapshots: snapshots, services: services, domains: domains, dnsToRestore: dnsToRestore)
        }
        guard verified else {
            AppLog.error("Proxy change verification failed; rolling back to previous system settings")
            let rollback = rollbackCommands(from: preChangeSnapshots, services: services)
            if let rollbackError = PrivilegedHelperClient.execute(rollback) {
                AppLog.error("Rollback also failed: \(rollbackError)")
                return ProxyChangeExecution(
                    error: "Verification failed and rollback could not fully restore previous settings: \(rollbackError)",
                    snapshots: services.map(NetworkSetup.readServiceStatus)
                )
            }
            let restored = services.map(NetworkSetup.readServiceStatus)
            return ProxyChangeExecution(
                error: "The system accepted the request, but refreshed network settings did not match. Previous proxy and DNS settings were restored.",
                snapshots: restored
            )
        }

        if clearsDNSBackup {
            var backup = state.dnsBackup ?? [:]
            for service in services { backup.removeValue(forKey: service) }
            state.dnsBackup = backup.isEmpty ? nil : backup
            ConfigStore.saveState(state)
        }
        return ProxyChangeExecution(error: nil, snapshots: snapshots)
    }

    /// Rebuild networksetup commands that restore proxy + DNS from a pre-change snapshot.
    private static func rollbackCommands(from snapshots: [NetworkServiceStatus], services: [String]) -> [[String]] {
        var commands: [[String]] = []
        for status in snapshots where services.contains(status.name) {
            let service = status.name
            // PAC
            if status.autoEnabled, !status.autoURL.isEmpty, status.autoURL != "?" {
                commands.append(["-setautoproxyurl", service, status.autoURL])
                commands.append(["-setautoproxystate", service, "on"])
            } else {
                commands.append(["-setautoproxystate", service, "off"])
                commands.append(["-setproxyautodiscovery", service, "off"])
            }
            // Manual proxies (http / https / socks)
            for entry in status.manual {
                switch entry.label {
                case "http":
                    if entry.enabled, entry.server != "?", entry.port != "?" {
                        commands.append(["-setwebproxy", service, entry.server, entry.port])
                        commands.append(["-setwebproxystate", service, "on"])
                    } else {
                        commands.append(["-setwebproxystate", service, "off"])
                    }
                case "https":
                    if entry.enabled, entry.server != "?", entry.port != "?" {
                        commands.append(["-setsecurewebproxy", service, entry.server, entry.port])
                        commands.append(["-setsecurewebproxystate", service, "on"])
                    } else {
                        commands.append(["-setsecurewebproxystate", service, "off"])
                    }
                case "socks":
                    if entry.enabled, entry.server != "?", entry.port != "?" {
                        commands.append(["-setsocksfirewallproxy", service, entry.server, entry.port])
                        commands.append(["-setsocksfirewallproxystate", service, "on"])
                    } else {
                        commands.append(["-setsocksfirewallproxystate", service, "off"])
                    }
                default:
                    break
                }
            }
            // DNS (empty string = automatic)
            let dnsList = status.dns.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if dnsList.isEmpty {
                commands.append(["-setdnsservers", service, "Empty"])
            } else {
                commands.append(["-setdnsservers", service] + dnsList)
            }
            // Bypass
            if !status.bypass.isEmpty {
                commands.append(["-setproxybypassdomains", service] + status.bypass)
            }
        }
        return commands
    }

    private static func result(error: String?, services: [String]) -> ProxyChangeExecution {
        ProxyChangeExecution(error: error, snapshots: services.map(NetworkSetup.readServiceStatus))
    }

    private static func verify(
        _ request: ProxyChangeRequest,
        snapshots: [NetworkServiceStatus],
        services: [String],
        domains: [String],
        dnsToRestore: [String: [String]]
    ) -> Bool {
        guard snapshots.map(\.name) == services else { return false }
        switch request {
        case .manual(let endpoint, let dnsIP):
            guard let colon = endpoint.lastIndex(of: ":") else { return false }
            let host = String(endpoint[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let port = String(endpoint[endpoint.index(after: colon)...])
            return snapshots.allSatisfy { service in
                !service.autoEnabled
                    && ["http", "https", "socks"].allSatisfy { label in
                        service.manual.contains {
                            $0.label == label && $0.enabled && $0.server == host && $0.port == port
                        }
                    }
                    // Only enforce DNS when the profile asked to change it.
                    && (dnsIP.map { !ProfileValidator.isIPAddress($0) || service.dns == $0 } ?? true)
                    && (domains.isEmpty || Set(service.bypass) == Set(domains))
            }

        case .pac(let url, let dnsIP):
            return snapshots.allSatisfy { service in
                service.autoEnabled
                    && service.autoURL == url
                    && service.manual.allSatisfy { !$0.enabled }
                    && (dnsIP.map { !ProfileValidator.isIPAddress($0) || service.dns == $0 } ?? true)
                    && (domains.isEmpty || Set(service.bypass) == Set(domains))
            }

        case .disableManual:
            return snapshots.allSatisfy { service in
                service.manual.allSatisfy { !$0.enabled } && restoredDNSMatches(service, dnsToRestore: dnsToRestore)
            }

        case .disableAuto:
            return snapshots.allSatisfy { service in
                !service.autoEnabled && restoredDNSMatches(service, dnsToRestore: dnsToRestore)
            }

        case .disableAll:
            return snapshots.allSatisfy { service in
                !service.autoEnabled
                    && service.manual.allSatisfy { !$0.enabled }
                    && restoredDNSMatches(service, dnsToRestore: dnsToRestore)
            }

        case .setBypass:
            return snapshots.allSatisfy { Set($0.bypass) == Set(domains) }
        }
    }

    private static func restoredDNSMatches(
        _ service: NetworkServiceStatus,
        dnsToRestore: [String: [String]]
    ) -> Bool {
        guard let expected = dnsToRestore[service.name] else { return true }
        return service.dns == expected.joined(separator: ", ")
    }
}
