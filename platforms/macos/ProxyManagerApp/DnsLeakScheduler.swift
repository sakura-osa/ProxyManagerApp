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
    private var lastScheduledRun: Date?
    private var lastSwitchRun: Date?
    /// Suppress overlapping switch-triggered checks within this window.
    private let switchCooldown: TimeInterval = 30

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
            AppLog.info("DNS leak schedule timer stopped (schedule disabled).")
            return
        }

        let interval = settings.dnsLeakScheduleIntervalSeconds
        AppLog.info("DNS leak schedule timer armed (every \(Int(interval))s / unit=\(settings.dnsLeakScheduleUnit) value=\(settings.dnsLeakScheduleValue)).")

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
    func onProxySwitched() {
        let settings = AppSettings.shared
        guard settings.dnsLeakCheckOnSwitch else { return }
        if let last = lastSwitchRun, Date().timeIntervalSince(last) < switchCooldown {
            AppLog.info("DNS leak check on switch skipped (cooldown)")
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
        AppLog.info("DNS leak schedule interval elapsed; starting background check.")
        startBackgroundCheck(reason: .schedule, source: .automatic)
    }

    private func startBackgroundCheck(reason: Reason, source: TriggerSource) {
        // One in-flight check at a time; drop newer requests while busy.
        if let existing = inFlightTask, !existing.isCancelled {
            AppLog.info("DNS leak background check already running; skip (\(reason.logLabel))")
            return
        }

        AppLog.info("DNS leak background check starting (\(reason.logLabel))")
        inFlightTask = Task { [weak self] in
            let result = await DnsLeakChecker.run()
            await MainActor.run {
                guard let self else { return }
                self.inFlightTask = nil
                self.handle(result: result, reason: reason, source: source)
            }
        }
    }

    private func handle(result: DnsLeakChecker.Result, reason: Reason, source: TriggerSource) {
        guard result.completed else {
            AppLog.warning("DNS leak background check did not complete (\(reason.logLabel)): \(result.summary)")
            AppSettings.shared.recordDnsLeakCheck(result: "failed", source: source.rawValue, summary: result.summary, details: result.detail)
            notifyError(result: result)
            return
        }

        if result.possibleLeak {
            AppLog.warning("DNS leak detected (\(reason.logLabel)): \(result.summary)\n\(result.detail)")
            AppSettings.shared.recordDnsLeakCheck(result: "leak", source: source.rawValue, summary: result.summary, details: result.detail)
            notifyLeak(result: result, reason: reason)
            presentLeakAlert(result: result)
        } else {
            AppLog.info("DNS leak check clear (\(reason.logLabel)): \(result.summary)")
            AppSettings.shared.recordDnsLeakCheck(result: "clear", source: source.rawValue, summary: result.summary, details: result.detail)
            // Quiet on success for scheduled/switch — no popup.
        }
    }

    private func notifyError(result: DnsLeakChecker.Result) {
        let content = UNMutableNotificationContent()
        content.title = "DNS Leak Check Error"
        content.body = result.summary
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
        content.body = prefix + "\n" + result.summary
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
