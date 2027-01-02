import SwiftUI
import AppKit
import WebKit
import UserNotifications

// MARK: - Settings tab (in-app WebKit scrape of the selected test page)

struct DNSLeakTab: View {
    @EnvironmentObject var manager: ProxyManager
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var privacyHistory = PrivacyCheckHistoryStore.shared
    /// Brief confirmation after a WebRTC result is recorded (or corrected).
    @State private var webrtcFeedback: String = ""
    /// Prevent rapid double-clicks from appending many identical records.
    @State private var webrtcRecordBusy = false
    @State private var remoteTestFeedback: String = ""
    @State private var remoteTestBusy = false
    /// Forces SwiftUI to refresh remote-notification toggles backed by UserDefaults.
    @State private var remoteUITick = 0

    private var siteSelection: Binding<String> {
        Binding(
            get: {
                DnsLeakSites.all.first(where: { $0.url == settings.dnsLeakTestURL })?.id
                    ?? DnsLeakSites.all.first?.id
                    ?? ""
            },
            set: { id in
                if let site = DnsLeakSites.all.first(where: { $0.id == id }) {
                    settings.dnsLeakTestURL = site.url
                }
            }
        )
    }

    private var lastCheckLine: String {
        guard let at = settings.dnsLeakLastCheckAt else {
            return L10n.t("dns_last_check") + ": " + L10n.t("dns_last_never")
        }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let when = df.string(from: at)
        let result: String
        switch settings.dnsLeakLastResult {
        case "leak": result = L10n.t("dns_result_leak_short")
        case "clear": result = L10n.t("dns_result_clear_short")
        case "failed": result = "Error"
        default: result = settings.dnsLeakLastResult.isEmpty ? "—" : settings.dnsLeakLastResult
        }
        let source: String
        switch settings.dnsLeakLastSource {
        case "scheduled": source = L10n.t("dns_check_source_scheduled")
        case "switch": source = L10n.t("dns_check_source_switch")
        case "manual": source = L10n.t("dns_check_source_manual")
        case "automatic": source = L10n.t("privacy_automatic")
        default: source = settings.dnsLeakLastSource
        }
        var line = "\(L10n.t("dns_last_check")): \(when)  \(result)"
        if !source.isEmpty { line += "  ·  \(source)" }
        return line
    }

    private var lastWebRTCLine: String {
        guard let at = settings.webrtcLastTestedAt else {
            return L10n.t("webrtc_last_tested") + ": " + L10n.t("dns_last_never")
        }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return "\(L10n.t("webrtc_last_tested")): \(df.string(from: at))    \(privacyHistory.status(for: "webrtc"))"
    }

    var body: some View {
        // One "DNS Leak" section; each hint sits under the control it describes.
        Form {
            Section {
                Picker(L10n.t("dns_test_url"), selection: siteSelection) {
                    ForEach(DnsLeakSites.all) { site in
                        Text(site.name).tag(site.id)
                    }
                }
                .pickerStyle(.menu)
                .focusable()

                VStack(alignment: .leading, spacing: 4) {
                    TextField(
                        L10n.t("dns_blacklist"),
                        text: $settings.dnsLeakBlacklist,
                        prompt: Text(L10n.t("dns_blacklist_placeholder"))
                    )
                    .focusable()
                    formHint(L10n.t("dns_test_explanation"))
                }

                Text(L10n.t("dns_schedule_section"))
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                Toggle(L10n.t("dns_schedule_enabled"), isOn: $settings.dnsLeakScheduleEnabled)
                    .focusable()
                if settings.dnsLeakScheduleEnabled {
                    HStack(alignment: .center, spacing: 8) {
                        Text(L10n.t("dns_schedule_every"))
                        Spacer(minLength: 8)
                        TextField("", value: $settings.dnsLeakScheduleValue, format: .number)
                            .frame(width: 56)
                            .multilineTextAlignment(.trailing)
                            .focusable()
                        Picker("", selection: $settings.dnsLeakScheduleUnit) {
                            Text(L10n.t("dns_schedule_unit_hours")).tag("hours")
                            Text(L10n.t("dns_schedule_unit_days")).tag("days")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 140)
                        .focusable()
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(L10n.t("dns_check_on_switch"), isOn: $settings.dnsLeakCheckOnSwitch)
                        .focusable()
                    formHint(L10n.t("dns_schedule_hint") + " " + L10n.t("dns_check_on_switch_hint"))
                }

                Text(L10n.t("dns_section_manual"))
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    Button(L10n.t("run_dns_test")) {
                        let proxyActive = manager.activePreset != "none" || manager.externalProxy != nil
                        DnsLeakChecker.runFromTray(proxyActive: proxyActive)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("r", modifiers: .command)
                    .focusable()
                    Button(L10n.t("dns_open_test_page")) {
                        if let url = URL(string: settings.dnsLeakTestURL) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .focusable()
                }
                // Status row (not a hint): own Form row → separator above.
                Text(lastCheckLine)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } header: {
                Text(L10n.t("dns_settings_section"))
            }
            .textCase(nil)

            Section {
                TextField(
                    L10n.t("webrtc_test_url"),
                    text: $settings.webrtcTestURL,
                    prompt: Text("https://browserleaks.com/webrtc")
                )
                .onSubmit { settings.openWebRTCTest() }
                .focusable()
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Spacer(minLength: 0)
                        Button(L10n.t("webrtc_open_test")) {
                            settings.openWebRTCTest()
                        }
                        .focusable()
                    }
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        Button(L10n.t("privacy_record_passed")) { recordWebRTCResult("passed") }
                            .disabled(webrtcRecordBusy)
                            .focusable()
                        Button(L10n.t("privacy_record_failed")) { recordWebRTCResult("failed") }
                            .disabled(webrtcRecordBusy)
                            .focusable()
                        Button(L10n.t("privacy_record_error")) { recordWebRTCResult("error") }
                            .disabled(webrtcRecordBusy)
                            .focusable()
                    }
                    if !webrtcFeedback.isEmpty {
                        Text(webrtcFeedback)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    formHint(L10n.t("webrtc_hint"))
                }
                // Status row (not a hint): own Form row → separator above.
                Text(lastWebRTCLine)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } header: {
                Text(L10n.t("webrtc_section"))
            }
            .textCase(nil)

            // Retention saves immediately (same as other settings); no separate Save button.
            // Label left, value + unit right — fixedSize on unit avoids "da/ys" wrap on narrow (x86) layouts.
            Section {
                HStack(alignment: .center, spacing: 8) {
                    Text(L10n.t("privacy_history_retention"))
                        .layoutPriority(1)
                    Spacer(minLength: 12)
                    TextField(
                        "",
                        value: $settings.privacyHistoryRetentionDays,
                        format: .number
                    )
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 56, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
                    .focusable()
                    Text(L10n.t("privacy_days"))
                        .fixedSize(horizontal: true, vertical: true)
                }
            }

            Section {
                Toggle(L10n.t("privacy_remote_enable"), isOn: remoteEnabledBinding)
                    .focusable()

                Group {
                    Toggle(L10n.t("privacy_bark_enable"), isOn: barkEnabledBinding)
                        .disabled(!PrivacyRemoteNotificationDispatcher.remoteEnabled)
                        .focusable()
                    TextField(L10n.t("privacy_bark_server"), text: barkServerBinding)
                        .disabled(!PrivacyRemoteNotificationDispatcher.remoteEnabled || !PrivacyRemoteNotificationDispatcher.barkEnabled)
                        .focusable()
                    SecureField(L10n.t("privacy_bark_key"), text: barkKeyBinding)
                        .disabled(!PrivacyRemoteNotificationDispatcher.remoteEnabled || !PrivacyRemoteNotificationDispatcher.barkEnabled)
                        .focusable()
                    Toggle(L10n.t("privacy_bark_insecure_tls"), isOn: barkInsecureTLSBinding)
                        .disabled(!PrivacyRemoteNotificationDispatcher.remoteEnabled || !PrivacyRemoteNotificationDispatcher.barkEnabled)
                        .focusable()
                }

                Group {
                    Toggle(L10n.t("privacy_telegram_enable"), isOn: telegramEnabledBinding)
                        .disabled(!PrivacyRemoteNotificationDispatcher.remoteEnabled)
                        .focusable()
                    SecureField(L10n.t("privacy_telegram_token"), text: telegramTokenBinding)
                        .disabled(!PrivacyRemoteNotificationDispatcher.remoteEnabled || !PrivacyRemoteNotificationDispatcher.telegramEnabled)
                        .focusable()
                    TextField(L10n.t("privacy_telegram_chat"), text: telegramChatBinding)
                        .disabled(!PrivacyRemoteNotificationDispatcher.remoteEnabled || !PrivacyRemoteNotificationDispatcher.telegramEnabled)
                        .focusable()
                }

                HStack {
                    Spacer(minLength: 0)
                    Button(L10n.t("privacy_test_notification")) {
                        testRemoteNotification()
                    }
                    .disabled(
                        !PrivacyRemoteNotificationDispatcher.remoteEnabled
                        || (!PrivacyRemoteNotificationDispatcher.barkEnabled
                            && !PrivacyRemoteNotificationDispatcher.telegramEnabled)
                        || remoteTestBusy
                    )
                    .focusable()
                    if remoteTestBusy {
                        ProgressView().controlSize(.small)
                    }
                }
                if !remoteTestFeedback.isEmpty {
                    Text(remoteTestFeedback)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } header: {
                Text(L10n.t("privacy_remote_section"))
            } footer: {
                // Section footer is measured into Form scroll height; an in-row hint was clipped.
                Text(L10n.t("privacy_remote_hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textCase(nil)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.automatic)
        // Extra bottom inset so the last footer is not flush against the window edge.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 12)
        }
    }

    // Bindings bridge UserDefaults-backed dispatcher settings into SwiftUI.
    private var remoteEnabledBinding: Binding<Bool> {
        Binding(
            get: { PrivacyRemoteNotificationDispatcher.remoteEnabled },
            set: { PrivacyRemoteNotificationDispatcher.remoteEnabled = $0; remoteUITick += 1 }
        )
    }
    private var barkEnabledBinding: Binding<Bool> {
        Binding(
            get: { _ = remoteUITick; return PrivacyRemoteNotificationDispatcher.barkEnabled },
            set: { PrivacyRemoteNotificationDispatcher.barkEnabled = $0; remoteUITick += 1 }
        )
    }
    private var barkServerBinding: Binding<String> {
        Binding(
            get: { _ = remoteUITick; return PrivacyRemoteNotificationDispatcher.barkServerUrl },
            set: { PrivacyRemoteNotificationDispatcher.barkServerUrl = $0 }
        )
    }
    private var barkKeyBinding: Binding<String> {
        Binding(
            get: { _ = remoteUITick; return PrivacyRemoteNotificationDispatcher.barkDeviceKey },
            set: { PrivacyRemoteNotificationDispatcher.barkDeviceKey = $0 }
        )
    }
    private var barkInsecureTLSBinding: Binding<Bool> {
        Binding(
            get: { _ = remoteUITick; return PrivacyRemoteNotificationDispatcher.barkAllowInsecureTLS },
            set: { PrivacyRemoteNotificationDispatcher.barkAllowInsecureTLS = $0; remoteUITick += 1 }
        )
    }
    private var telegramEnabledBinding: Binding<Bool> {
        Binding(
            get: { _ = remoteUITick; return PrivacyRemoteNotificationDispatcher.telegramEnabled },
            set: { PrivacyRemoteNotificationDispatcher.telegramEnabled = $0; remoteUITick += 1 }
        )
    }
    private var telegramTokenBinding: Binding<String> {
        Binding(
            get: { _ = remoteUITick; return PrivacyRemoteNotificationDispatcher.telegramBotToken },
            set: { PrivacyRemoteNotificationDispatcher.telegramBotToken = $0 }
        )
    }
    private var telegramChatBinding: Binding<String> {
        Binding(
            get: { _ = remoteUITick; return PrivacyRemoteNotificationDispatcher.telegramChatId },
            set: { PrivacyRemoteNotificationDispatcher.telegramChatId = $0 }
        )
    }

    private func testRemoteNotification() {
        guard !remoteTestBusy else { return }
        remoteTestBusy = true
        remoteTestFeedback = ""
        Task {
            let results = await PrivacyRemoteNotificationDispatcher.testAll()
            await MainActor.run {
                remoteTestBusy = false
                if results.isEmpty {
                    remoteTestFeedback = L10n.t("privacy_test_no_providers")
                    return
                }
                remoteTestFeedback = results.map { name, result in
                    switch result {
                    case .success:
                        return name + ": " + L10n.t("privacy_test_success")
                    case .failure(let msg, _):
                        return name + ": " + L10n.t("privacy_test_failed") + " — " + msg
                    }
                }.joined(separator: "\n")
            }
        }
    }

    /// Records (or corrects) a WebRTC result. Rapid re-clicks update the latest recent
    /// manual webrtc entry instead of creating duplicates; a short busy window blocks spam.
    private func recordWebRTCResult(_ result: String) {
        guard !webrtcRecordBusy else { return }
        webrtcRecordBusy = true
        let resultLabel = result == "passed" ? L10n.t("privacy_passed")
            : result == "failed" ? L10n.t("privacy_failed") : L10n.t("privacy_error")
        let summary = L10n.f("privacy_webrtc_marked", resultLabel)
        let corrected = settings.recordOrCorrectWebRTCCheck(result: result, source: "manual", summary: summary)
        webrtcFeedback = corrected
            ? L10n.f("privacy_result_corrected", resultLabel)
            : L10n.f("privacy_result_recorded", resultLabel)
        // Re-enable after a short cooldown so accidental multi-clicks are ignored.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            webrtcRecordBusy = false
        }
        // Clear feedback after a few seconds.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if webrtcFeedback.contains(resultLabel) {
                webrtcFeedback = ""
            }
        }
    }

    /// Caption under a related control: left-aligned, same Form row (no separator).
    @ViewBuilder
    private func formHint(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct DNSLeakWebView: NSViewRepresentable {
    let urlString: String
    let reloadID: UUID
    let shouldLoad: Bool
    let stopID: UUID
    let blacklist: String
    let onFinished: (_ possibleLeak: Bool?, _ matched: [String], _ message: String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        return web
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastStopID != stopID {
            context.coordinator.lastStopID = stopID
            context.coordinator.generation += 1   // drops a scrape that is still scheduled
            webView.stopLoading()
        }
        guard shouldLoad else { return }
        if context.coordinator.lastReloadID != reloadID {
            context.coordinator.lastReloadID = reloadID
            guard let url = URL(string: urlString) else {
                onFinished(nil, [], L10n.t("dns_invalid_url"))
                return
            }
            webView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: DNSLeakWebView
        var lastReloadID: UUID?
        var lastStopID: UUID?
        var generation = 0

        init(parent: DNSLeakWebView) {
            self.parent = parent
        }

        /// A stopped load reports "cancelled"; the user (or the timeout) already has an answer for that.
        private func isCancellation(_ error: Error) -> Bool {
            (error as NSError).domain == NSURLErrorDomain && (error as NSError).code == NSURLErrorCancelled
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if isCancellation(error) {
                AppLog.debug("DNS webview didFail cancelled generation=\(generation)")
                return
            }
            AppLog.debug("DNS webview didFail generation=\(generation) url=\(parent.urlString) error=\(AppLog.describeError(error))")
            parent.onFinished(nil, [], L10n.t("dns_load_failed") + error.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if isCancellation(error) {
                AppLog.debug("DNS webview provisionalFail cancelled generation=\(generation)")
                return
            }
            AppLog.debug("DNS webview provisionalFail generation=\(generation) url=\(parent.urlString) error=\(AppLog.describeError(error))")
            parent.onFinished(nil, [], L10n.t("dns_load_failed") + error.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let scheduledGeneration = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak webView] in
                guard let webView, scheduledGeneration == self.generation else { return }
                webView.evaluateJavaScript("document.body ? document.body.innerText : ''") { result, error in
                    // Cancel / timeout / new run may have advanced generation while JS ran.
                    guard scheduledGeneration == self.generation else { return }
                    let text = (result as? String) ?? ""
                    if let error {
                        AppLog.debug("DNS webview scrape failed generation=\(scheduledGeneration) error=\(AppLog.describeError(error))")
                        self.parent.onFinished(nil, [], L10n.t("dns_scrape_failed") + error.localizedDescription)
                        return
                    }
                    let (leak, matched) = DnsLeakAnalyzer.match(pageText: text, blacklist: self.parent.blacklist)
                    let message: String
                    if leak {
                        message = L10n.t("dns_leak_detected")
                    } else {
                        message = L10n.t("dns_no_leak")
                    }
                    self.parent.onFinished(leak, matched, message)
                }
            }
        }
    }
}

// MARK: - Shared analyzer + API check (Windows tray parity)

enum DnsLeakAnalyzer {
    static func parseBlacklist(_ raw: String) -> [String] {
        raw
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    /// Short terms (country codes such as "cn") must match a whole word; longer ones may match anywhere.
    static func matches(_ text: String, term: String) -> Bool {
        let lower = text.lowercased()
        if term.count > 3 { return lower.contains(term) }
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: term) + "(?![\\p{L}\\p{N}])"
        return lower.range(of: pattern, options: .regularExpression) != nil
    }

    private static let ipv4Pattern = #"\b(?:(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\b"#
    private static let ipv6Pattern = #"\b(?:[0-9a-fA-F]{1,4}:){2,7}[0-9a-fA-F]{1,4}\b"#
    private static let dnsHeaderPattern = #"(?i)dns\s*(servers?|leaks?|resolvers?|queries)|detected\s+dns|nameservers?"#

    /// Restrict analysis to lines that look like DNS resolver results (IPs + nearby context),
    /// not the full page (footers/UI often contain "China"/"Japan" and cause false leaks).
    static func dnsRelevantText(from pageText: String) -> String {
        let lines = pageText.components(separatedBy: .newlines)
        var keep = Set<Int>()
        for (i, line) in lines.enumerated() {
            let hasIP = line.range(of: ipv4Pattern, options: .regularExpression) != nil
                || line.range(of: ipv6Pattern, options: .regularExpression) != nil
            let isHeader = line.range(of: dnsHeaderPattern, options: .regularExpression) != nil
            if hasIP || isHeader {
                for j in max(0, i - 1)...min(lines.count - 1, i + 2) {
                    keep.insert(j)
                }
            }
        }
        if keep.isEmpty { return "" }
        return keep.sorted().map { lines[$0] }.joined(separator: "\n")
    }

    /// Match blacklist only against DNS-relevant slices of the page (resolver rows / nearby labels).
    /// When no resolver-like structure is present, do not treat generic page copy as a leak.
    static func match(pageText: String, blacklist: String) -> (Bool, [String]) {
        let terms = parseBlacklist(blacklist)
        guard !terms.isEmpty else { return (false, []) }

        let relevant = dnsRelevantText(from: pageText)
        if !relevant.isEmpty {
            let matched = terms.filter { matches(relevant, term: $0) }
            return (!matched.isEmpty, matched)
        }
        return (false, [])
    }
}


enum DnsLeakChecker {
    struct Result {
        var completed: Bool
        var possibleLeak: Bool
        var summary: String
        var detail: String
        var blacklistUsed: String
    }

    /// Tries the selected site first, then the other API-backed sites.
    /// Each site is limited to 15 s and retried once on transient errors (timeouts,
    /// empty resolver lists, brief network blips) so occasional failures do not
    /// surface as a hard Error. Cancelling the calling task stops it early.
    static func run(preferProxyCompatible: Bool = true) async -> Result {
        let startedAt = Date()
        let (blacklist, testURL) = await MainActor.run {
            (AppSettings.shared.dnsLeakBlacklist, AppSettings.shared.dnsLeakTestURL)
        }
        let terms = DnsLeakAnalyzer.parseBlacklist(blacklist)
        let order = DnsLeakSites.quickCheckOrder(forURL: testURL, preferProxyCompatible: preferProxyCompatible)

        AppLog.debug(
            "DNS leak check BEGIN preferProxyCompatible=\(preferProxyCompatible) testURL=\(testURL) "
            + "sites=\(order.map { "\($0.name)[\($0.engine)]" }.joined(separator: ",")) "
            + "blacklistTerms=\(terms.count) cancelled=\(Task.isCancelled)"
        )

        // Default preferProxyCompatible=true: omit ipleak while a system proxy is typical.
        // ipleak uses a direct connection and reports the system resolver, which conflicts with
        // browser/proxy traffic when system DNS is a local forwarder (false leak).
        var failures: [String] = []
        // Per-site attempts: first try + one retry after a short backoff.
        let attemptsPerSite = 2
        for site in order {
            if Task.isCancelled {
                AppLog.debug("DNS leak check cancelled before site \(site.name) (elapsed \(String(format: "%.1f", Date().timeIntervalSince(startedAt)))s)")
                break
            }
            var siteError: Error?
            for attempt in 1...attemptsPerSite {
                if Task.isCancelled {
                    AppLog.debug("DNS leak check cancelled during \(site.name) attempt \(attempt)")
                    break
                }
                let attemptStarted = Date()
                AppLog.debug(
                    "DNS leak check TRY site=\(site.name) engine=\(site.engine) url=\(site.url) "
                    + "attempt=\(attempt)/\(attemptsPerSite)"
                )
                do {
                    // Classification guard: a direct ipleak result is not valid evidence while
                    // preferProxyCompatible is set — it observes system DNS, not proxy-path traffic.
                    if preferProxyCompatible && site.engine == .ipLeak {
                        throw DnsLeakError.message(
                            "ipleak.net direct path skipped while system proxy is active (not proxy-path evidence)"
                        )
                    }

                    let resolvers = try await DnsLeakEngines.detect(site: site)
                    guard !resolvers.isEmpty else {
                        throw DnsLeakError.message(L10n.f("dns_no_resolvers", site.name))
                    }

                    let matched = terms.filter { term in
                        resolvers.contains { DnsLeakAnalyzer.matches("\($0.country) \($0.org)", term: term) }
                    }
                    let leak = !matched.isEmpty

                    var lines: [String] = []
                    if leak { lines.append(L10n.t("dns_matched_terms") + matched.joined(separator: ", ")) }
                    lines.append(L10n.f("dns_check_source", site.name))
                    if attempt > 1 {
                        lines.append("(succeeded on retry \(attempt)/\(attemptsPerSite))")
                    }
                    for f in failures { lines.append("(skipped \(f))") }
                    for r in resolvers {
                        let info = [r.country, r.org].filter { !$0.isEmpty }.joined(separator: ", ")
                        lines.append(info.isEmpty ? r.ip : "\(r.ip)  [\(info)]")
                    }

                    let elapsed = Date().timeIntervalSince(startedAt)
                    let attemptElapsed = Date().timeIntervalSince(attemptStarted)
                    // Final test outcome for this run (clear or leak).
                    AppLog.info(
                        "DNS leak check RESULT site=\(site.name) attempt=\(attempt) "
                        + "resolvers=\(resolvers.count) leak=\(leak) matched=\(matched) "
                        + "attemptElapsed=\(String(format: "%.2f", attemptElapsed))s "
                        + "totalElapsed=\(String(format: "%.2f", elapsed))s"
                        + (leak
                            ? " resolvers=\(resolvers.map { "\($0.ip)/\($0.country)/\($0.org)" }.joined(separator: "; "))"
                            : "")
                    )

                    return Result(
                        completed: true,
                        possibleLeak: leak,
                        summary: leak ? L10n.t("dns_result_leak_detail") : L10n.t("dns_result_clear_detail"),
                        detail: lines.joined(separator: "\n"),
                        blacklistUsed: blacklist
                    )
                } catch is CancellationError {
                    AppLog.debug(
                        "DNS leak check CancellationError site=\(site.name) attempt=\(attempt) "
                        + "elapsed=\(String(format: "%.2f", Date().timeIntervalSince(attemptStarted)))s"
                    )
                    break
                } catch {
                    if Task.isCancelled {
                        AppLog.debug("DNS leak check cancelled after error site=\(site.name) attempt=\(attempt)")
                        break
                    }
                    siteError = error
                    let attemptElapsed = Date().timeIntervalSince(attemptStarted)
                    AppLog.debug(
                        "DNS leak check FAIL site=\(site.name) engine=\(site.engine) url=\(site.url) "
                        + "attempt=\(attempt)/\(attemptsPerSite) "
                        + "elapsed=\(String(format: "%.2f", attemptElapsed))s "
                        + "Task.isCancelled=\(Task.isCancelled) "
                        + "error=\(AppLog.describeError(error))"
                    )
                    // Retry only transient failures (timeout / empty / network), not cancellation.
                    if attempt < attemptsPerSite {
                        if Task.isCancelled { break }
                        AppLog.debug(
                            "DNS leak check \(site.name) attempt \(attempt)/\(attemptsPerSite) failed: "
                            + "\(AppLog.describeError(error)). Retrying in 0.8s…"
                        )
                        // Cooperative sleep: cancels immediately when the parent task is cancelled.
                        do {
                            try await Task.sleep(nanoseconds: 800_000_000) // 0.8 s
                        } catch {
                            AppLog.debug("DNS leak check retry sleep interrupted site=\(site.name): \(AppLog.describeError(error))")
                            break
                        }
                    }
                }
            }
            if let siteError {
                let line = "\(site.name): \(siteError.localizedDescription)"
                failures.append(line)
                AppLog.debug(
                    "DNS leak check site exhausted site=\(site.name) engine=\(site.engine) "
                    + "detail=\(AppLog.describeError(siteError))"
                )
            }
        }

        let elapsed = Date().timeIntervalSince(startedAt)
        let cancelled = Task.isCancelled
        let summary = cancelled ? L10n.t("dns_test_cancelled") : (failures.last ?? "")
        // Final outcome when no site completed (cancel or all failed).
        AppLog.info(
            "DNS leak check RESULT incomplete cancelled=\(cancelled) "
            + "elapsed=\(String(format: "%.2f", elapsed))s "
            + "failures=\(failures.count) summary=\(summary) "
            + "detail=\(failures.joined(separator: " || "))"
        )

        return Result(
            completed: false,
            possibleLeak: false,
            summary: summary,
            detail: failures.joined(separator: "\n"),
            blacklistUsed: blacklist
        )
    }

    static func openInteractiveTest() {
        Task { @MainActor in
            let s = AppSettings.shared.dnsLeakTestURL
            if let u = URL(string: s) {
                NSWorkspace.shared.open(u)
            }
        }
    }

    @MainActor
    static func runFromTray(proxyActive: Bool) {
        guard proxyActive else {
            let alert = NSAlert()
            alert.messageText = L10n.t("dns_alert_title")
            alert.informativeText = L10n.t("dns_need_proxy") + "\n\n" + L10n.t("dns_open_interactive_prompt")
            alert.alertStyle = .informational
            alert.addButton(withTitle: L10n.t("yes"))
            alert.addButton(withTitle: L10n.t("no"))
            if alert.runModal() == .alertFirstButtonReturn {
                openInteractiveTest()
            }
            return
        }
        DNSLeakCheckWindow.show()
        DnsLeakInteractiveSession.shared.startNewCheckPublic()
    }

    @MainActor
    private static func resultBanner(title: String, summary: String, color: NSColor, symbol: String) -> NSView {
        let banner = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 82))
        banner.wantsLayer = true
        banner.layer?.backgroundColor = color.withAlphaComponent(0.1).cgColor
        banner.layer?.borderColor = color.withAlphaComponent(0.45).cgColor
        banner.layer?.borderWidth = 1.5
        banner.layer?.cornerRadius = 8

        let icon = NSImageView(frame: NSRect(x: 16, y: 27, width: 28, height: 28))
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(.init(pointSize: 24, weight: .bold))
        icon.contentTintColor = color
        banner.addSubview(icon)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.frame = NSRect(x: 56, y: 47, width: 368, height: 24)
        titleLabel.font = .systemFont(ofSize: 16, weight: .bold)
        titleLabel.textColor = color
        titleLabel.lineBreakMode = .byTruncatingTail
        banner.addSubview(titleLabel)

        let summaryLabel = NSTextField(labelWithString: summary)
        summaryLabel.frame = NSRect(x: 56, y: 15, width: 368, height: 30)
        summaryLabel.font = .systemFont(ofSize: 13)
        summaryLabel.cell?.wraps = true
        summaryLabel.maximumNumberOfLines = 2
        summaryLabel.lineBreakMode = .byWordWrapping
        banner.addSubview(summaryLabel)

        return banner
    }
}


// MARK: - Menu actions shared by the tray and floating-window menus

@MainActor
enum MenuActions {
    static func checkForUpdates() {
        Task { @MainActor in
            let settings = AppSettings.shared
            await settings.checkForUpdates(silent: false)
            let alert = NSAlert()
            alert.messageText = L10n.t("check_update")
            alert.informativeText = settings.updateMessage.isEmpty
                ? "No update information was returned."
                : settings.updateMessage
            alert.alertStyle = settings.isUpdateAvailable ? .informational : .warning
            alert.addButton(withTitle: L10n.t("ok"))
            let canInstallUpdate = settings.isUpdateAvailable
                && settings.downloadAssetURL != nil
                && settings.checksumAssetURL != nil
            if canInstallUpdate {
                alert.addButton(withTitle: L10n.t("update_install"))
            }

            if alert.runModal() == .alertSecondButtonReturn, canInstallUpdate {
                await settings.installUpdate()
            }
        }
    }
}

// MARK: - DNS check sheet

@MainActor
private enum DNSLeakCheckWindow {
    static func show() {
        // Bring existing dedicated window to front, or rely on callers that have openWindow.
        for w in NSApp.windows where w.title == "DNS Leak Check" || w.identifier?.rawValue == "dnsleakcheck" {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        // Fallback for code paths without openWindow environment: post sheet notification
        // (Settings must already be open for the sheet to appear).
        NotificationCenter.default.post(name: .showDNSLeakCheckSheet, object: nil)
    }
}


// MARK: - Notification context (hostname / IP)

enum DnsLeakNotificationContext {
    /// Short line appended to local notification bodies so alerts identify the machine.
    static func hostLine() -> String {
        let host = Host.current().localizedName
            ?? Host.current().name
            ?? ProcessInfo.processInfo.hostName
        let ipv4 = Host.current().addresses.filter { addr in
            addr.contains(".") && !addr.hasPrefix("127.") && !addr.hasPrefix("169.254.")
        }
        let ipv6 = Host.current().addresses.filter { addr in
            addr.contains(":") && !addr.lowercased().hasPrefix("fe80") && addr != "::1"
        }
        let ip = ipv4.first ?? ipv6.first ?? ""
        if ip.isEmpty {
            return "Host: \(host)"
        }
        return "Host: \(host) · IP: \(ip)"
    }

    static func body(with message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return hostLine()
        }
        return trimmed + "\n" + hostLine()
    }
}

// MARK: - Shared interactive DNS leak session
//
// One in-flight manual check for the whole app. Cancel / close always cancels this task.
// Reopening the dialog while a check is still running attaches to the same session
// (progress UI). Reopening after finish/cancel/timeout shows a fresh run, not the old result.

@MainActor
final class DnsLeakInteractiveSession: ObservableObject {
    static let shared = DnsLeakInteractiveSession()

    enum Phase: Equatable {
        case idle
        case running
        case finished(leak: Bool?, message: String, matched: [String])
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var testURL: String = ""
    /// Webview drive signals — only used when the selected site has no API engine.
    @Published private(set) var shouldLoad = false
    @Published private(set) var reloadID = UUID()
    @Published private(set) var stopID = UUID()

    private var checkTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var generation = UUID()

    private static let overallTimeoutNanoseconds: UInt64 = 45_000_000_000

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    /// Called when the dialog appears.
    /// - If a check is still running (not cancelled / not timed out), keep it and show progress.
    /// - Otherwise show the initial idle UI (no previous result page, no auto-start).
    func onDialogAppear() {
        if isRunning {
            AppLog.debug("DNS interactive appear: attach to in-flight check testURL=\(testURL)")
            return
        }
        if case .finished = phase {
            phase = .idle
        }
        shouldLoad = false
        stopID = UUID()
        AppLog.debug("DNS interactive appear: idle initial UI")
    }

    /// Cancel the in-flight check and return to idle. Safe to call when already idle.
    func cancel(userInitiated: Bool) {
        let wasRunning = isRunning
        AppLog.debug(
            "DNS interactive cancel userInitiated=\(userInitiated) wasRunning=\(wasRunning) "
            + "phase=\(String(describing: phase)) testURL=\(testURL)"
        )
        // 1) Bump generation + cancel Swift Task
        // 2) invalidateAndCancel all in-flight URLSessions / WebSockets (hard stop)
        // 3) Stop WKWebView loads
        invalidateWork(abortNetwork: true)
        phase = .idle
        shouldLoad = false
        stopID = UUID()
        if userInitiated && wasRunning {
            // History only — never notification on explicit cancel.
            AppSettings.shared.recordDnsLeakCheck(
                result: "failed",
                source: "manual",
                summary: L10n.t("dns_test_cancelled"),
                sendNotification: false
            )
        }
    }

    /// Dialog closed: always stop work so a closed window cannot leave a zombie check.
    /// Finished results are dropped so the next open starts clean (not the previous result page).
    func onDialogDisappear() {
        AppLog.debug(
            "DNS interactive dialog disappear phase=\(String(describing: phase)) isRunning=\(isRunning) testURL=\(testURL)"
        )
        if isRunning {
            cancel(userInitiated: false)
        } else if case .finished = phase {
            phase = .idle
        }
        shouldLoad = false
        stopID = UUID()
    }

    /// WebView scrape callback.
    func webViewFinished(leak: Bool?, matched: [String], message: String) {
        guard isRunning else {
            AppLog.debug(
                "DNS interactive webViewFinished ignored (not running) leak=\(String(describing: leak)) "
                + "message=\(message)"
            )
            return
        }
        AppLog.debug(
            "DNS interactive webViewFinished leak=\(String(describing: leak)) matched=\(matched) "
            + "message=\(message)"
        )
        complete(
            leak: leak,
            matched: matched,
            message: message,
            recordResult: {
                if let leak { return leak ? "leak" : "clear" }
                return "failed"
            }(),
            notify: leak == true || leak == nil
        )
    }

    func startNewCheckPublic() {
        guard !isRunning else {
            AppLog.debug("DNS interactive start ignored (check already running)")
            return
        }
        startNewCheck()
    }

    private func startNewCheck() {
        // Drop any leftover network from a prior run before starting clean.
        invalidateWork(abortNetwork: true)
        let gen = UUID()
        generation = gen
        let url = AppSettings.shared.dnsLeakTestURL
        testURL = url
        phase = .running
        shouldLoad = false
        stopID = UUID()
        matchedReset()

        let site = DnsLeakSites.find(url: url)
        AppLog.debug(
            "DNS interactive START generation=\(gen) url=\(url) "
            + "site=\(site?.name ?? "custom") engine=\(String(describing: site?.engine)) "
            + "host=\(DnsLeakNotificationContext.hostLine())"
        )
        if let site, site.engine != .none {
            checkTask = Task { [weak self] in
                let result = await DnsLeakChecker.run(preferProxyCompatible: true)
                await MainActor.run {
                    guard let self else { return }
                    if self.generation != gen || !self.isRunning {
                        AppLog.debug(
                            "DNS interactive result dropped (stale generation or not running) "
                            + "completed=\(result.completed) summary=\(result.summary)"
                        )
                        return
                    }
                    if Task.isCancelled {
                        AppLog.debug("DNS interactive Task.isCancelled after run; dropping result summary=\(result.summary)")
                        return
                    }
                    if result.completed {
                        self.complete(
                            leak: result.possibleLeak,
                            matched: [],
                            message: result.summary + (result.detail.isEmpty ? "" : "\n" + result.detail),
                            recordResult: result.possibleLeak ? "leak" : "clear",
                            notify: result.possibleLeak
                        )
                    } else {
                        let cancelled = result.summary == L10n.t("dns_test_cancelled") || Task.isCancelled
                        AppLog.debug(
                            "DNS interactive incomplete result cancelled=\(cancelled) "
                            + "summary=\(result.summary) detail=\(result.detail)"
                        )
                        self.complete(
                            leak: nil,
                            matched: [],
                            message: result.summary.isEmpty ? L10n.t("dns_result_unknown_title") : result.summary,
                            recordResult: "failed",
                            notify: !cancelled
                        )
                    }
                }
            }
            armTimeout(generation: gen)
            return
        }

        // WebView path
        AppLog.debug("DNS interactive using WKWebView path (no API engine) url=\(url)")
        shouldLoad = true
        reloadID = UUID()
        armTimeout(generation: gen)
    }

    private func matchedReset() {}

    private func armTimeout(generation gen: UUID) {
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.overallTimeoutNanoseconds)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.generation == gen, self.isRunning else { return }
                self.invalidateWork(abortNetwork: true)
                self.shouldLoad = false
                self.stopID = UUID()
                let message = L10n.t("dns_test_timeout")
                AppLog.info(
                    "DNS interactive RESULT timeout generation=\(gen) testURL=\(self.testURL) "
                    + "host=\(DnsLeakNotificationContext.hostLine())"
                )
                self.phase = .finished(leak: nil, message: message, matched: [])
                AppSettings.shared.recordDnsLeakCheck(result: "failed", source: "manual", summary: message)
                self.postNotification(title: "DNS Leak Check Error", body: message)
            }
        }
    }

    private func complete(leak: Bool?, matched: [String], message: String, recordResult: String, notify: Bool) {
        AppLog.info(
            "DNS interactive RESULT leak=\(String(describing: leak)) record=\(recordResult) "
            + "notify=\(notify) matched=\(matched) message=\(message.prefix(300))"
        )
        invalidateWork()
        shouldLoad = false
        stopID = UUID()
        phase = .finished(leak: leak, message: message, matched: matched)
        let looksCancelled = message == L10n.t("dns_test_cancelled")
            || message.localizedCaseInsensitiveContains("cancel")
        AppSettings.shared.recordDnsLeakCheck(
            result: recordResult,
            source: "manual",
            summary: message,
            details: matched.joined(separator: ", "),
            sendNotification: notify && !looksCancelled
        )
        // Cancelled checks must stay silent (no banner, no remote).
        if notify && !looksCancelled {
            let title = leak == true ? L10n.t("dns_possible_leak") : "DNS Leak Check Error"
            postNotification(title: title, body: message)
        } else if looksCancelled {
            AppLog.debug("DNS interactive RESULT suppressed notification (cancelled)")
        }
    }

    private func invalidateWork(abortNetwork: Bool = false) {
        generation = UUID()
        checkTask?.cancel()
        checkTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        if abortNetwork {
            // Tear down CFNetwork work that ignores cooperative Task cancellation until
            // request timeouts (often many seconds per site/attempt).
            DnsLeakEngines.abortInFlightWork(reason: "interactive-cancel")
        }
    }

    private func postNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = DnsLeakNotificationContext.body(with: body)
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "privacy-manual-\(UUID().uuidString)",
            content: content,
            trigger: nil
        ))
    }
}

struct DNSLeakCheckDialogView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.standaloneWindowClose) private var standaloneWindowClose
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var session = DnsLeakInteractiveSession.shared

    private var isRunning: Bool { session.isRunning }

    private var isFinished: Bool {
        if case .finished = session.phase { return true }
        return false
    }

    private var isIdle: Bool {
        if case .idle = session.phase { return true }
        return false
    }

    private var resultLeak: Bool? {
        if case .finished(let leak, _, _) = session.phase { return leak }
        return nil
    }

    private var resultMessage: String {
        if case .finished(_, let message, _) = session.phase { return message }
        return ""
    }

    private var matchedTerms: [String] {
        if case .finished(_, _, let matched) = session.phase { return matched }
        return []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch session.phase {
            case .finished:
                resultBanner
            case .running:
                ProgressView(L10n.t("dns_test_running"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(session.testURL.isEmpty ? settings.dnsLeakTestURL : session.testURL)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .focusable()
                Text(L10n.t("dns_test_explanation"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case .idle:
                Text(L10n.t("dns_test_explanation"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(settings.dnsLeakTestURL)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .focusable()
            }

            // WebView only drives work while session.shouldLoad is true (running web path).
            DNSLeakWebView(
                urlString: session.testURL.isEmpty ? settings.dnsLeakTestURL : session.testURL,
                reloadID: session.reloadID,
                shouldLoad: session.shouldLoad,
                stopID: session.stopID,
                blacklist: settings.dnsLeakBlacklist,
                onFinished: { leak, matched, message in
                    session.webViewFinished(leak: leak, matched: matched, message: message)
                }
            )
            .frame(maxWidth: .infinity, minHeight: isRunning ? 220 : 0)
            .opacity(isRunning && session.shouldLoad ? 1 : 0)
            .frame(height: isRunning && session.shouldLoad ? nil : 0)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
            .allowsHitTesting(isRunning && session.shouldLoad)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                if isIdle || isFinished {
                    Button(L10n.t("run_check")) {
                        session.startNewCheckPublic()
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .focusable()
                }
                Button(L10n.t("open_in_browser")) {
                    DnsLeakChecker.openInteractiveTest()
                }
                .focusable()
                if isRunning {
                    Button(L10n.t("cancel")) {
                        session.cancel(userInitiated: true)
                        closeDialog()
                    }
                    .keyboardShortcut(.cancelAction)
                    .focusable()
                }
                Button(L10n.t("ok")) {
                    if isRunning {
                        session.cancel(userInitiated: false)
                    }
                    closeDialog()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isRunning)
                .focusable()
            }
        }
        .padding(20)
        .frame(minWidth: 500, minHeight: 420)
        .onAppear { session.onDialogAppear() }
        .onDisappear { session.onDialogDisappear() }
    }

    private func closeDialog() {
        dismiss()
        standaloneWindowClose?()
    }

    @ViewBuilder
    private var resultBanner: some View {
        let isLeak = resultLeak
        let resultColor: Color = isLeak == nil
            ? .orange
            : (isLeak == true ? .red : .green)
        let title: String = isLeak == nil
            ? L10n.t("dns_result_unknown_title")
            : (isLeak == true ? L10n.t("dns_possible_leak") : L10n.t("dns_result_clear_title"))
        let symbol = isLeak == nil
            ? "info.circle.fill"
            : (isLeak == true ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")

        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title2.weight(.bold))
                .foregroundStyle(resultColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(resultColor)
                Text(resultMessage)
                    .font(.callout)
                    .textSelection(.enabled)
                    .focusable()
                Text(L10n.t("dns_blacklist_label") + settings.dnsLeakBlacklist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !matchedTerms.isEmpty {
                    Text(L10n.t("dns_matched_terms") + matchedTerms.joined(separator: ", "))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(resultColor.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(resultColor.opacity(0.45), lineWidth: 1.5))
    }
}
