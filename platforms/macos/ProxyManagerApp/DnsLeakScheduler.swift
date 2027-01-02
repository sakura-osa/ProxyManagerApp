import Foundation
import AppKit
import UserNotifications

/// Background DNS leak checks: scheduled interval and post-proxy-switch triggers.
/// Uses the same quick API path as the interactive check (`DnsLeakChecker.run`).
@MainActor
final class DnsLeakScheduler {
    static let shared = DnsLeakScheduler()

    private var scheduleTimer: Timer?
    private var inFlightTask: Task<Void, Never>?
    private var inFlightTaskGeneration: UUID?
    private var lastScheduledRun: Date?
    private var lastSwitchRun: Date?
    /// Suppress overlapping switch-triggered *starts* within this window, unless
    /// an in-flight switch check is cancelled and replaced by a newer switch.
    private let switchCooldown: TimeInterval = 30
    /// After a proxy switch, DNS/routes can still be settling. Whole-check retries
    /// run only when the previous attempt failed with a transient incomplete result
    /// (empty resolvers / timeouts). Backoff is failure-driven, not a fixed pre-wait.
    private static let switchMaxAttempts = 4
    private static let switchBaseBackoffNs: UInt64 = 500_000_000 // 0.5 s, doubles each failure

    private init() {
        lastScheduledRun = UserDefaults.standard.object(forKey: "lastDnsLeakScheduleCheck") as? Date
        reschedule()
    }

    // MARK: - Public API

    func reschedule() {
        scheduleTimer?.invalidate()
        scheduleTimer = nil
        let settings = AppSettings.shared
        guard settings.dnsLeakScheduleEnabled else {
            AppLog.debug("DNS leak schedule timer stopped (schedule disabled).")
            return
        }

        let interval = settings.dnsLeakScheduleIntervalSeconds
        AppLog.debug("DNS leak schedule timer armed (every \(Int(interval))s / unit=\(settings.dnsLeakScheduleUnit) value=\(settings.dnsLeakScheduleValue)).")

        // Poll every minute; decide whether an interval has elapsed.
        let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickSchedule()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        scheduleTimer = timer
        // Catch up if already overdue.
        tickSchedule()
    }

    /// Called after a successful proxy profile apply (or enable). Runs async; does not block UI.
    /// If a previous switch-triggered check is still running, it is cancelled and replaced so the
    /// check always targets the *latest* network state (rapid switches no longer leave a stale run).
    func onProxySwitched() {
        let settings = AppSettings.shared
        guard settings.dnsLeakCheckOnSwitch else { return }

        if let existing = inFlightTask, !existing.isCancelled {
            AppLog.debug("DNS leak check on switch: cancelling in-flight check to restart against latest proxy state")
            existing.cancel()
            inFlightTask = nil
            inFlightTaskGeneration = nil
            lastSwitchRun = Date()
            startBackgroundCheck(reason: .proxySwitch, source: .automatic)
            return
        }

        if let last = lastSwitchRun, Date().timeIntervalSince(last) < switchCooldown {
            AppLog.debug("DNS leak check on switch skipped (cooldown)")
            return
        }
        lastSwitchRun = Date()
        startBackgroundCheck(reason: .proxySwitch, source: .automatic)
    }

    // MARK: - Internals

    private enum TriggerSource {
        case manual
        case automatic

        var rawValue: String {
            switch self {
            case .manual: return "manual"
            case .automatic: return "automatic"
            }
        }
    }

    private enum Reason {
        case schedule
        case proxySwitch

        var logLabel: String {
            switch self {
            case .schedule: return "scheduled"
            case .proxySwitch: return "proxy-switch"
            }
        }
    }

    private func tickSchedule() {
        let settings = AppSettings.shared
        guard settings.dnsLeakScheduleEnabled else { return }
        let interval = settings.dnsLeakScheduleIntervalSeconds
        guard interval > 0 else {
            AppLog.warning("DNS leak schedule skipped: invalid interval \(interval).")
            return
        }

        let now = Date()
        if let last = lastScheduledRun, now.timeIntervalSince(last) < interval {
            // Avoid log spam on the 60s poll; only debug.
            AppLog.debug("DNS leak schedule tick: waiting \(Int(interval - now.timeIntervalSince(last)))s more.")
            return
        }
        lastScheduledRun = now
        UserDefaults.standard.set(now, forKey: "lastDnsLeakScheduleCheck")
        AppLog.debug("DNS leak schedule interval elapsed; starting background check.")
        startBackgroundCheck(reason: .schedule, source: .automatic)
    }

    private func startBackgroundCheck(reason: Reason, source: TriggerSource) {
        // One in-flight check at a time; scheduled checks still drop when busy.
        // Switch path may cancel+replace via onProxySwitched before calling here.
        if let existing = inFlightTask, !existing.isCancelled {
            AppLog.debug("DNS leak background check already running; skip (\(reason.logLabel))")
            return
        }

        AppLog.debug("DNS leak background check starting (\(reason.logLabel))")
        let generation = UUID()
        // Store generation on the task via a side map would be heavy; use object identity:
        // assign inFlightTask only after creating the Task, and compare identity on completion.
        let task = Task { [weak self] in
            let result: DnsLeakChecker.Result
            if reason == .proxySwitch {
                result = await Self.runAfterProxySwitch()
            } else {
                result = await DnsLeakChecker.run(preferProxyCompatible: true)
                // preferProxyCompatible: omit ipleak (direct/system-DNS path) to match browser/proxy traffic
            }
            await MainActor.run {
                guard let self else { return }
                // Ignore completion if a newer switch already replaced this task.
                guard self.inFlightTaskGeneration == generation else {
                    AppLog.debug("DNS leak background check finished after replace (\(reason.logLabel)); ignoring")
                    return
                }
                self.inFlightTask = nil
                self.inFlightTaskGeneration = nil
                if Task.isCancelled {
                    AppLog.debug("DNS leak background check cancelled (\(reason.logLabel))")
                    return
                }
                self.handle(result: result, reason: reason, source: source)
            }
        }
        inFlightTaskGeneration = generation
        inFlightTask = task
    }

    /// Proxy-switch path:
    /// 1) Wait until the system resolver can answer an external name used by the check
    ///    (failure-driven; not a fixed pre-delay; not polling public DNS IPs).
    /// 2) Run the check preferring proxy-compatible engines (skip direct-only ipleak first).
    /// 3) On incomplete result only, retry with failure-driven exponential backoff.
    private static func runAfterProxySwitch() async -> DnsLeakChecker.Result {
        if Task.isCancelled {
            return DnsLeakChecker.Result(
                completed: false,
                possibleLeak: false,
                summary: L10n.t("dns_test_cancelled"),
                detail: "",
                blacklistUsed: ""
            )
        }

        // Headless engines now trigger name lookups via the system proxy (same path as
        // the manual WKWebView check). Retry only on incomplete results.
        var last = await DnsLeakChecker.run(preferProxyCompatible: true)
        if last.completed || Task.isCancelled {
            return last
        }

        for attempt in 2...switchMaxAttempts {
            if Task.isCancelled { return last }
            let shift = UInt64(attempt - 2)
            let backoff = switchBaseBackoffNs << min(shift, 3) // 0.5, 1, 2 s
            AppLog.debug(
                "DNS leak check after proxy switch incomplete (attempt \(attempt - 1)); " +
                "retrying after failure-driven backoff (\(backoff / 1_000_000)ms)…"
            )
            try? await Task.sleep(nanoseconds: backoff)
            if Task.isCancelled { return last }
            last = await DnsLeakChecker.run(preferProxyCompatible: true)
            if last.completed {
                AppLog.debug("DNS leak check after proxy switch succeeded on attempt \(attempt)/\(switchMaxAttempts)")
                return last
            }
        }
        return last
    }

    private func handle(result: DnsLeakChecker.Result, reason: Reason, source: TriggerSource) {
        guard result.completed else {
            let cancelled = result.summary == L10n.t("dns_test_cancelled")
                || result.summary.localizedCaseInsensitiveContains("cancel")
            AppLog.info(
                "DNS leak check RESULT incomplete (\(reason.logLabel)): \(result.summary) cancelled=\(cancelled)"
            )
            AppSettings.shared.recordDnsLeakCheck(
                result: "failed",
                source: source.rawValue,
                summary: result.summary,
                details: result.detail,
                sendNotification: !cancelled
            )
            if !cancelled {
                notifyError(result: result)
            }
            return
        }

        if result.possibleLeak {
            AppLog.info("DNS leak check RESULT leak (\(reason.logLabel)): \(result.summary)\n\(result.detail)")
            AppSettings.shared.recordDnsLeakCheck(result: "leak", source: source.rawValue, summary: result.summary, details: result.detail)
            notifyLeak(result: result, reason: reason)
            presentLeakAlert(result: result)
        } else {
            AppLog.info("DNS leak check RESULT clear (\(reason.logLabel)): \(result.summary)")
            AppSettings.shared.recordDnsLeakCheck(result: "clear", source: source.rawValue, summary: result.summary, details: result.detail)
            // Quiet on success for scheduled/switch — no popup.
        }
    }

    private func notifyError(result: DnsLeakChecker.Result) {
        let content = UNMutableNotificationContent()
        content.title = "DNS Leak Check Error"
        content.body = DnsLeakNotificationContext.body(with: result.summary)
        content.sound = .default
        let request = UNNotificationRequest(identifier: "privacy-error-\(UUID().uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func notifyLeak(result: DnsLeakChecker.Result, reason: Reason) {
        let content = UNMutableNotificationContent()
        content.title = L10n.t("dns_possible_leak")
        let prefix: String
        switch reason {
        case .schedule:
            prefix = L10n.t("dns_schedule_leak_prefix")
        case .proxySwitch:
            prefix = L10n.t("dns_switch_leak_prefix")
        }
        content.body = DnsLeakNotificationContext.body(with: prefix + "\n" + result.summary)
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: "dns-leak-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }

    private func presentLeakAlert(result: DnsLeakChecker.Result) {
        // Ensure UI work is on main (we are already @MainActor).
        let alert = NSAlert()
        alert.messageText = L10n.t("dns_possible_leak")
        alert.informativeText = result.summary + "\n\n" + result.detail
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.t("dns_open_interactive"))
        alert.addButton(withTitle: L10n.t("ok"))
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            DnsLeakChecker.openInteractiveTest()
        }
    }
}
