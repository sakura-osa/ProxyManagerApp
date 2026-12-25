import SwiftUI
import AppKit
import WebKit

// MARK: - Settings tab (in-app WebKit scrape of the selected test page)

struct DNSLeakTab: View {
    @EnvironmentObject var manager: ProxyManager
    @ObservedObject private var settings = AppSettings.shared
    @State private var isRunning = false
    @State private var resultMessage = ""
    @State private var isLeak: Bool? = nil
    @State private var matchedTerms: [String] = []
    @State private var reloadID = UUID()
    @State private var shouldLoad = false
    @State private var didAutoRun = false
    @State private var stopID = UUID()
    @State private var timeoutTask: Task<Void, Never>?
    @State private var showTestPage = false

    var body: some View {
        Form {
            Section {
                Picker(L10n.t("dns_test_url"), selection: siteSelection) {
                    ForEach(DnsLeakSites.all) { site in
                        Text(site.name).tag(site.id)
                    }
                }
                .pickerStyle(.menu)

                HStack {
                    Text(L10n.t("dns_blacklist"))
                    TextField(L10n.t("dns_blacklist_placeholder"), text: $settings.dnsLeakBlacklist)
                        .textFieldStyle(.roundedBorder)
                }
            }
            header: {
                Text(L10n.t("dns_settings_section"))
            }
            footer: {
                Text(L10n.t("dns_test_explanation"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textCase(nil)

            Section {
                Toggle(L10n.t("dns_schedule_enabled"), isOn: $settings.dnsLeakScheduleEnabled)
                if settings.dnsLeakScheduleEnabled {
                    HStack {
                        Text(L10n.t("dns_schedule_every"))
                        TextField("", value: $settings.dnsLeakScheduleValue, format: .number)
                            .frame(width: 56)
                            .textFieldStyle(.roundedBorder)
                        Picker("", selection: $settings.dnsLeakScheduleUnit) {
                            Text(L10n.t("dns_schedule_unit_hours")).tag("hours")
                            Text(L10n.t("dns_schedule_unit_days")).tag("days")
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 180)
                        Spacer(minLength: 0)
                    }
                }
                Toggle(L10n.t("dns_check_on_switch"), isOn: $settings.dnsLeakCheckOnSwitch)
            } header: {
                Text(L10n.t("dns_schedule_section"))
            } footer: {
                Text(L10n.t("dns_schedule_hint") + "\n" + L10n.t("dns_check_on_switch_hint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textCase(nil)

            Section {
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    Button(L10n.t("run_dns_test")) {
                        startTest()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRunning)

                    if isRunning {
                        ProgressView().controlSize(.small)
                        Button(L10n.t("cancel")) {
                            stopTest(message: L10n.t("dns_test_cancelled"))
                        }
                    }

                    Button(L10n.t("open_in_browser")) {
                        if let url = URL(string: settings.dnsLeakTestURL) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                .listRowSeparator(.hidden)

                if !resultMessage.isEmpty {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: resultSymbol)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(resultColor)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(resultTitle)
                                .font(.headline)
                                .foregroundStyle(resultColor)
                            Text(resultMessage)
                                .font(.callout)
                                .textSelection(.enabled)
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
                    .accessibilityElement(children: .combine)
                    .listRowSeparator(.hidden)
                }
            }

            Section {
                DisclosureGroup(isExpanded: $showTestPage) {
                    DNSLeakWebView(
                        urlString: settings.dnsLeakTestURL,
                        reloadID: reloadID,
                        shouldLoad: shouldLoad,
                        stopID: stopID,
                        blacklist: settings.dnsLeakBlacklist,
                        onFinished: { leak, matched, message in
                            timeoutTask?.cancel()
                            isRunning = false
                            isLeak = leak
                            matchedTerms = matched
                            resultMessage = message
                        }
                    )
                    .frame(maxWidth: .infinity, minHeight: 240)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                    .listRowSeparator(.hidden)
                } label: {
                    // Full-width row so both the disclosure chevron and the label toggle expand/collapse.
                    Text(L10n.t("dns_page_section"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
        }
        .formStyle(.grouped)
        .padding(.top, 4)
        .onAppear {
            // Catalog-only: if a legacy custom URL is stored, snap to the first known site.
            if DnsLeakSites.find(url: settings.dnsLeakTestURL) == nil, let first = DnsLeakSites.all.first {
                settings.dnsLeakTestURL = first.url
            }
            // Auto-run once when switching to this tab (original behavior).
            guard !didAutoRun else { return }
            didAutoRun = true
            startTest()
        }
    }

    /// Picker value: catalog site only (no free-form / custom URL).
    private var siteSelection: Binding<String> {
        Binding(
            get: {
                DnsLeakSites.find(url: settings.dnsLeakTestURL)?.id ?? DnsLeakSites.all.first?.id ?? ""
            },
            set: { id in
                if let site = DnsLeakSites.all.first(where: { $0.id == id }) {
                    settings.dnsLeakTestURL = site.url
                }
            }
        )
    }

    private var resultColor: Color {
        switch isLeak {
        case true: .red
        case false: .green
        case nil: .orange
        }
    }

    private var resultSymbol: String {
        switch isLeak {
        case true: "exclamationmark.triangle.fill"
        case false: "checkmark.shield.fill"
        case nil: "info.circle.fill"
        }
    }

    private var resultTitle: String {
        switch isLeak {
        case true: L10n.t("dns_result_leak_title")
        case false: L10n.t("dns_result_clear_title")
        case nil: L10n.t("dns_result_unknown_title")
        }
    }

    /// App profile, external PAC/manual, or any non-off selection — system proxy is live.
    private var systemProxyActiveForDnsLeak: Bool {
        manager.activePreset != "none" || manager.externalProxy != nil
    }

    private func startTest() {
        showTestPage = true
        // External system proxies (Settings → Network, not in app profiles) still use the
        // system resolver path under that proxy; allow the leak check in that case too.
        guard systemProxyActiveForDnsLeak else {
            resultMessage = L10n.t("dns_need_proxy")
            isLeak = nil
            matchedTerms = []
            shouldLoad = false
            isRunning = false
            return
        }
        isRunning = true
        resultMessage = L10n.t("dns_test_running")
        isLeak = nil
        matchedTerms = []
        shouldLoad = true
        reloadID = UUID()

        // Some test pages never finish loading; do not wait for them forever.
        timeoutTask?.cancel()
        timeoutTask = Task {
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if isRunning { stopTest(message: L10n.t("dns_test_timeout")) }
            }
        }
    }

    private func stopTest(message: String) {
        timeoutTask?.cancel()
        stopID = UUID()
        isRunning = false
        isLeak = nil
        matchedTerms = []
        resultMessage = message
    }
}

// MARK: - WKWebView bridge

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

    static func match(pageText: String, blacklist: String) -> (Bool, [String]) {
        let terms = parseBlacklist(blacklist)
        let matched = terms.filter { matches(pageText, term: $0) }
        return (!matched.isEmpty, matched)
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

    /// Tries the selected site first, then the other API-backed sites, each limited to 15 s, so one unreachable
    /// service cannot make the whole check fail or hang. Cancelling the calling task stops it early.
    static func run() async -> Result {
        let (blacklist, testURL) = await MainActor.run {
            (AppSettings.shared.dnsLeakBlacklist, AppSettings.shared.dnsLeakTestURL)
        }
        let terms = DnsLeakAnalyzer.parseBlacklist(blacklist)

        var failures: [String] = []
        for site in DnsLeakSites.quickCheckOrder(forURL: testURL) {
            if Task.isCancelled { break }
            do {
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
            } catch {
                if Task.isCancelled { break }
                failures.append("\(site.name): \(error.localizedDescription)")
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

// MARK: - Modeless DNS check window

@MainActor
private enum DNSLeakCheckWindow {
    private static weak var window: NSWindow?

    static func show() {
        if let existing = window, existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        newWindow.contentMinSize = NSSize(width: 500, height: 460)
        newWindow.title = L10n.t("dns_alert_title")
        newWindow.contentView = NSHostingView(rootView: DNSLeakCheckDialogView())
        newWindow.center()
        newWindow.isReleasedWhenClosed = false
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct DNSLeakCheckDialogView: View {
    /// Same path as Settings → DNS Leak: load the selected URL in WKWebView (uses system proxy / PAC)
    /// and scrape the page text. Floating window and tray menu must not use the headless API cascade.
    @ObservedObject private var settings = AppSettings.shared
    @State private var isRunning = true
    @State private var resultMessage = ""
    @State private var isLeak: Bool? = nil
    @State private var matchedTerms: [String] = []
    @State private var reloadID = UUID()
    @State private var shouldLoad = false
    @State private var stopID = UUID()
    @State private var timeoutTask: Task<Void, Never>?
    @State private var finished = false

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
                    timeoutTask?.cancel()
                    isRunning = false
                    finished = true
                    isLeak = leak
                    matchedTerms = matched
                    resultMessage = message
                }
            )
            .frame(maxWidth: .infinity, minHeight: finished ? 0 : 220)
            .opacity(finished ? 0 : 1)
            .frame(height: finished ? 0 : nil)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
            .allowsHitTesting(!finished)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button(L10n.t("open_in_browser")) {
                    DnsLeakChecker.openInteractiveTest()
                }
                if !finished {
                    Button(L10n.t("cancel")) {
                        timeoutTask?.cancel()
                        stopID = UUID()
                        shouldLoad = false
                        isRunning = false
                        NSApp.keyWindow?.close()
                    }
                    .keyboardShortcut(.cancelAction)
                }
                Button(L10n.t("ok")) {
                    timeoutTask?.cancel()
                    stopID = UUID()
                    NSApp.keyWindow?.close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!finished && isRunning)
            }
        }
        .padding(20)
        .frame(minWidth: 500, minHeight: 420)
        .onAppear { startTest() }
        .onDisappear {
            timeoutTask?.cancel()
            stopID = UUID()
            shouldLoad = false
        }
    }

    private func startTest() {
        guard !finished else { return }
        isRunning = true
        resultMessage = ""
        isLeak = nil
        matchedTerms = []
        shouldLoad = true
        reloadID = UUID()

        timeoutTask?.cancel()
        timeoutTask = Task {
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if isRunning {
                    stopID = UUID()
                    shouldLoad = false
                    isRunning = false
                    finished = true
                    isLeak = nil
                    matchedTerms = []
                    resultMessage = L10n.t("dns_test_timeout")
                }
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
