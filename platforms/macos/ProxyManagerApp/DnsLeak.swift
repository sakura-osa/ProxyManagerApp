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
            guard !isCancellation(error) else { return }
            parent.onFinished(nil, [], L10n.t("dns_load_failed") + error.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard !isCancellation(error) else { return }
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
        let (blacklist, testURL) = await MainActor.run {
            (AppSettings.shared.dnsLeakBlacklist, AppSettings.shared.dnsLeakTestURL)
        }
        let terms = DnsLeakAnalyzer.parseBlacklist(blacklist)

        // Default preferProxyCompatible=true: omit ipleak while a system proxy is typical.
        // ipleak uses a direct connection and reports the system resolver, which conflicts with
        // browser/proxy traffic when system DNS is a local forwarder (false leak).
        var failures: [String] = []
        // Per-site attempts: first try + one retry after a short backoff.
        let attemptsPerSite = 2
        for site in DnsLeakSites.quickCheckOrder(forURL: testURL, preferProxyCompatible: preferProxyCompatible) {
            if Task.isCancelled { break }
            var siteError: Error?
            for attempt in 1...attemptsPerSite {
                if Task.isCancelled { break }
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

                    return Result(
                        completed: true,
                        possibleLeak: leak,
                        summary: leak ? L10n.t("dns_result_leak_detail") : L10n.t("dns_result_clear_detail"),
                        detail: lines.joined(separator: "\n"),
                        blacklistUsed: blacklist
                    )
                } catch is CancellationError {
                    break
                } catch {
                    if Task.isCancelled { break }
                    siteError = error
                    // Retry only transient failures (timeout / empty / network), not cancellation.
                    if attempt < attemptsPerSite {
                        if Task.isCancelled { break }
                        AppLog.warning(
                            "DNS leak check \(site.name) attempt \(attempt)/\(attemptsPerSite) failed: \(error.localizedDescription). Retrying…"
                        )
                        // Cooperative sleep: cancels immediately when the parent task is cancelled.
                        do {
                            try await Task.sleep(nanoseconds: 800_000_000) // 0.8 s
                        } catch {
                            break
                        }
                    }
                }
            }
            if let siteError {
                failures.append("\(site.name): \(siteError.localizedDescription)")
            }
        }

        return Result(
            completed: false,
            possibleLeak: false,
            summary: Task.isCancelled ? L10n.t("dns_test_cancelled") : (failures.last ?? ""),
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

struct DNSLeakCheckDialogView: View {
    @Environment(\.dismiss) private var dismiss
    /// Set when presented in a standalone NSWindow (floating context menu); nil for sheets.
    @Environment(\.standaloneWindowClose) private var standaloneWindowClose
    /// Run check prefers API engines (same path as automated checks) when the selected site has one;
    /// otherwise WKWebView + DNS-relevant text scrape (not full-page keywords).
    @ObservedObject private var settings = AppSettings.shared
    @State private var isRunning = true
    @State private var resultMessage = ""
    @State private var isLeak: Bool? = nil
    @State private var matchedTerms: [String] = []
    @State private var reloadID = UUID()
    @State private var shouldLoad = false
    @State private var stopID = UUID()
    /// Overall wall-clock watchdog (API and webview paths).
    @State private var timeoutTask: Task<Void, Never>?
    /// The active check work (API `DnsLeakChecker.run` or webview-driven completion wait).
    @State private var checkTask: Task<Void, Never>?
    /// Bumped on every start/cancel so late completions from a previous run are ignored.
    @State private var runGeneration = 0
    @State private var finished = false

    /// Hard upper bound for a single interactive check (API multi-site retries or webview scrape).
    private static let overallTimeoutNanoseconds: UInt64 = 45_000_000_000

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if finished {
                resultBanner
            } else {
                ProgressView(L10n.t("dns_test_running"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(settings.dnsLeakTestURL)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .focusable()
                Text(L10n.t("dns_test_explanation"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            DNSLeakWebView(
                urlString: settings.dnsLeakTestURL,
                reloadID: reloadID,
                shouldLoad: shouldLoad,
                stopID: stopID,
                blacklist: settings.dnsLeakBlacklist,
                onFinished: { leak, matched, message in
                    // Ignore webview callbacks from a cancelled or superseded run.
                    guard isRunning, !finished else { return }
                    finishCheck(
                        leak: leak,
                        matched: matched,
                        message: message,
                        recordResult: {
                            if let leak {
                                return leak ? "leak" : "clear"
                            }
                            return "failed"
                        }(),
                        notifyOnLeakOrError: true
                    )
                }
            )
            .frame(maxWidth: .infinity, minHeight: finished ? 0 : 220)
            .opacity(finished ? 0 : 1)
            .frame(height: finished ? 0 : nil)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
            .focusable(!finished)
            .allowsHitTesting(!finished)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                if finished {
                    Button(L10n.t("run_check")) {
                        startTest()
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .focusable()
                }
                Button(L10n.t("open_in_browser")) {
                    DnsLeakChecker.openInteractiveTest()
                }
                .focusable()
                if !finished {
                    Button(L10n.t("cancel")) {
                        cancelRunningCheck(userInitiated: true, close: true)
                    }
                    .keyboardShortcut(.cancelAction)
                    .focusable()
                }
                Button(L10n.t("ok")) {
                    cancelRunningCheck(userInitiated: false, close: true)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!finished && isRunning)
                .focusable()
            }
        }
        .padding(20)
        .frame(minWidth: 500, minHeight: 420)
        .onAppear { startTest() }
        .onDisappear {
            // Closing the window (title-bar, Esc via other paths, sheet dismiss) must stop work.
            cancelRunningCheck(userInitiated: false, close: false)
        }
    }

    private func closeDialog() {
        dismiss()
        standaloneWindowClose?()
    }

    /// Stops network/webview work and invalidates in-flight completions.
    /// - Parameters:
    ///   - userInitiated: when true, records a cancelled result if the check had not finished.
    ///   - close: when true, dismisses the dialog/window after stopping.
    private func cancelRunningCheck(userInitiated: Bool, close: Bool) {
        let wasRunning = isRunning && !finished
        runGeneration += 1
        checkTask?.cancel()
        checkTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        stopID = UUID()
        shouldLoad = false
        isRunning = false

        if userInitiated && wasRunning {
            // Persist cancel so history matches user action; no notification spam.
            AppSettings.shared.recordDnsLeakCheck(
                result: "failed",
                source: "manual",
                summary: L10n.t("dns_test_cancelled")
            )
        }

        if close {
            closeDialog()
        }
    }

    private func finishCheck(
        leak: Bool?,
        matched: [String],
        message: String,
        recordResult: String,
        notifyOnLeakOrError: Bool
    ) {
        timeoutTask?.cancel()
        timeoutTask = nil
        checkTask?.cancel()
        checkTask = nil
        stopID = UUID()
        shouldLoad = false
        isRunning = false
        finished = true
        isLeak = leak
        matchedTerms = matched
        resultMessage = message

        AppSettings.shared.recordDnsLeakCheck(
            result: recordResult,
            source: "manual",
            summary: message,
            details: matched.joined(separator: ", ")
        )

        if notifyOnLeakOrError, leak == true || leak == nil {
            let content = UNMutableNotificationContent()
            content.title = leak == true ? L10n.t("dns_possible_leak") : "DNS Leak Check Error"
            content.body = message
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: "privacy-manual-\(UUID().uuidString)", content: content, trigger: nil
            ))
        }
    }

    private func startTest() {
        // Abort any previous run before starting a new one.
        checkTask?.cancel()
        timeoutTask?.cancel()
        runGeneration += 1
        let generation = runGeneration

        finished = false
        isRunning = true
        resultMessage = ""
        isLeak = nil
        matchedTerms = []
        stopID = UUID()
        shouldLoad = false

        // Prefer the same API engines as automated checks when available — same proxy-path
        // policy and no full-page keyword false positives.
        let site = DnsLeakSites.find(url: settings.dnsLeakTestURL)
        if let site, site.engine != .none {
            checkTask = Task {
                let result = await DnsLeakChecker.run(preferProxyCompatible: true)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard generation == runGeneration, isRunning, !finished else { return }
                    if result.completed {
                        finishCheck(
                            leak: result.possibleLeak,
                            matched: [],
                            message: result.summary + (result.detail.isEmpty ? "" : "\n" + result.detail),
                            recordResult: result.possibleLeak ? "leak" : "clear",
                            notifyOnLeakOrError: result.possibleLeak
                        )
                    } else {
                        // Cancelled cooperative exit surfaces as cancelled summary from the checker.
                        let cancelled = result.summary == L10n.t("dns_test_cancelled")
                        finishCheck(
                            leak: nil,
                            matched: [],
                            message: result.summary.isEmpty ? L10n.t("dns_result_unknown_title") : result.summary,
                            recordResult: cancelled ? "failed" : "failed",
                            notifyOnLeakOrError: !cancelled
                        )
                    }
                }
            }
            armOverallTimeout(generation: generation)
            return
        }

        // No API: load page in WKWebView and scrape DNS-relevant text only.
        shouldLoad = true
        reloadID = UUID()
        armOverallTimeout(generation: generation)
    }

    private func armOverallTimeout(generation: Int) {
        timeoutTask?.cancel()
        timeoutTask = Task {
            try? await Task.sleep(nanoseconds: Self.overallTimeoutNanoseconds)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard generation == runGeneration, isRunning, !finished else { return }
                // Force-stop engines / webview; generation bump drops late completions.
                runGeneration += 1
                checkTask?.cancel()
                checkTask = nil
                stopID = UUID()
                shouldLoad = false
                isRunning = false
                finished = true
                isLeak = nil
                matchedTerms = []
                resultMessage = L10n.t("dns_test_timeout")
                AppSettings.shared.recordDnsLeakCheck(result: "failed", source: "manual", summary: resultMessage)
                let content = UNMutableNotificationContent()
                content.title = "DNS Leak Check Error"
                content.body = resultMessage
                content.sound = .default
                UNUserNotificationCenter.current().add(UNNotificationRequest(
                    identifier: "privacy-manual-\(UUID().uuidString)", content: content, trigger: nil
                ))
            }
        }
    }

    @ViewBuilder
    private var resultBanner: some View {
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
