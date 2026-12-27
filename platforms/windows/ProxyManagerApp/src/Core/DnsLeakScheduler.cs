using Shared.Lang;
using Shared.Settings;
using static Shared.Logging.Logger;

/// <summary>
/// Background DNS leak checks: scheduled interval and post-proxy-switch triggers.
/// Uses DnsLeakChecker.RunAsync (system resolver, API sites) so the UI is never blocked.
/// </summary>
internal static class DnsLeakScheduler
{
    private static readonly object Gate = new();
    private static System.Threading.Timer? _timer;
    private static int _inFlight; // 0/1
    private static DateTime _lastScheduledRun = DateTime.MinValue;
    private static DateTime _lastSwitchRun = DateTime.MinValue;
    private static readonly TimeSpan SwitchCooldown = TimeSpan.FromSeconds(30);
    private static IAppViewAdapter? _view;
    private static SynchronizationContext? _uiContext;
    private const string LastScheduledRunKey = "DnsLeakLastScheduledRunUtc";

    /// <summary>Call once after the tray view is ready so leak popups can use ShowNotification / MessageBox.</summary>
    public static void Initialize(IAppViewAdapter view)
    {
        PrivacyCheckHistory.Prune(AppSettings.PrivacyHistoryRetentionDays);
        _view = view;
        _uiContext = SynchronizationContext.Current;
        // AppSettings records WebRTC results without referencing the scheduler (keeps Shared.Tests lean).
        AppSettings.PrivacyAbnormalNotified = NotifyPrivacyAbnormal;
        // Restore last scheduled run from history so app restarts do not immediately re-fire.
        try
        {
            var last = PrivacyCheckHistory.Records
                .Where(r => r.CheckType == "dns_leak" && r.TriggerSource == "automatic")
                .OrderByDescending(r => r.CompletedAtUtc)
                .FirstOrDefault();
            if (last != null)
                _lastScheduledRun = last.CompletedAtUtc;
        }
        catch { /* best effort */ }
        Reschedule();
    }

    public static void Reschedule()
    {
        lock (Gate)
        {
            _timer?.Dispose();
            _timer = null;
            if (!AppSettings.DnsLeakScheduleEnabled)
            {
                Info("DNS leak schedule timer stopped (schedule disabled).");
                return;
            }

            int intervalMs = AppSettings.DnsLeakScheduleIntervalMs;
            Info($"DNS leak schedule timer armed (every {intervalMs}ms, unit={AppSettings.DnsLeakScheduleUnit}, value={AppSettings.DnsLeakScheduleValue}).");
            // Poll every 60s; decide whether the configured interval has elapsed.
            _timer = new System.Threading.Timer(_ => TickSchedule(), null, TimeSpan.FromSeconds(15), TimeSpan.FromMinutes(1));
        }
    }

    /// <summary>Fire after a successful proxy enable/switch. Async; never blocks the UI thread.</summary>
    public static void OnProxySwitched()
    {
        if (!AppSettings.DnsLeakCheckOnSwitch)
            return;
        if (DateTime.UtcNow - _lastSwitchRun < SwitchCooldown)
        {
            Info("DNS leak check on switch skipped (cooldown)");
            return;
        }
        _lastSwitchRun = DateTime.UtcNow;
        _ = StartBackgroundCheckAsync("proxy-switch", "automatic");
    }

    private static void TickSchedule()
    {
        try
        {
            if (!AppSettings.DnsLeakScheduleEnabled)
                return;
            int intervalMs = AppSettings.DnsLeakScheduleIntervalMs;
            if (intervalMs <= 0)
                return;
            if (DateTime.UtcNow - _lastScheduledRun < TimeSpan.FromMilliseconds(intervalMs))
            {
                Debug($"DNS leak schedule tick: waiting more (interval {intervalMs}ms).");
                return;
            }
            _lastScheduledRun = DateTime.UtcNow;
            Info("DNS leak schedule interval elapsed; starting background check.");
            _ = StartBackgroundCheckAsync("scheduled", "automatic");
        }
        catch (Exception ex)
        {
            Exception("DnsLeakScheduler.TickSchedule", ex);
        }
    }

    private static async Task StartBackgroundCheckAsync(string reason, string triggerSource)
    {
        if (Interlocked.CompareExchange(ref _inFlight, 1, 0) != 0)
        {
            Info($"DNS leak background check already running; skip ({reason})");
            return;
        }

        Info($"DNS leak background check starting ({reason})");
        try
        {
            var result = await DnsLeakChecker.RunAsync().ConfigureAwait(false);
            HandleResult(result, reason, triggerSource);
        }
        catch (Exception ex)
        {
            Exception($"DnsLeakScheduler ({reason})", ex);
            AppSettings.RecordDnsLeakCheck("error", triggerSource, ex.Message, ex.ToString());
            NotifyPrivacyAbnormal(Localization.Get("DnsLeak_Title"), ex.Message);
        }
        finally
        {
            Interlocked.Exchange(ref _inFlight, 0);
        }
    }

    public static void NotifyPrivacyAbnormal(string title, string body)
    {
        try { _view?.ShowNotification(title, body); }
        catch { /* best effort */ }
    }

    private static void HandleResult(DnsLeakChecker.Result result, string reason, string triggerSource)
    {
        if (!result.Ran)
        {
            Warn($"DNS leak background check did not complete ({reason}): {result.Summary}");
            AppSettings.RecordDnsLeakCheck("error", triggerSource, result.Summary, result.Detail);
            NotifyPrivacyAbnormal(Localization.Get("DnsLeak_Title"), result.Summary);
            return;
        }

        if (!result.PossibleLeak)
        {
            Info($"DNS leak check clear ({reason}): {result.Summary}");
            AppSettings.RecordDnsLeakCheck("clear", triggerSource, result.Summary, result.Detail);
            return;
        }

        Warn($"DNS leak detected ({reason}): {result.Summary}\n{result.Detail}");
        AppSettings.RecordDnsLeakCheck("leak", triggerSource, result.Summary, result.Detail);
        string title = Localization.Get("DnsLeak_LeakTitle");
        string prefix = reason == "scheduled"
            ? Localization.Get("DnsLeak_ScheduleLeakPrefix")
            : Localization.Get("DnsLeak_SwitchLeakPrefix");
        string body = prefix + Environment.NewLine + result.Summary;

        NotifyPrivacyAbnormal(title, body);

        void ShowAlert()
        {
            try
            {
                var r = MessageBox.Show(
                    body + Environment.NewLine + Environment.NewLine + result.Detail,
                    title,
                    MessageBoxButtons.OKCancel,
                    MessageBoxIcon.Warning);
                if (r == DialogResult.OK)
                    DnsLeakChecker.OpenInteractiveTest();
            }
            catch (Exception ex)
            {
                Exception("DnsLeakScheduler.ShowLeak", ex);
            }
        }

        if (_uiContext != null)
            _uiContext.Post(_ => ShowAlert(), null);
        else
            ShowAlert();
    }
}
