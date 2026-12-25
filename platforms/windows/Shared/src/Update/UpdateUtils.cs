using System.Diagnostics;
using System.Reflection;
using System.Text;
using Shared.Lang;
using Shared.Update;
using Shared.Utils;
using static Shared.Logging.Logger;

public static class UpdateUtils
{
    private static readonly object ScheduleGate = new();
    private static System.Threading.Timer? _scheduleTimer;
    private static int _skipLogBudget; // avoid Info spam when a fallback poll is used

    /// <summary>
    /// Arm a one-shot timer for the next scheduled auto-check (exact clock time).
    /// Call at startup and whenever auto-check settings change.
    /// </summary>
    public static void RescheduleAutoCheck()
    {
        lock (ScheduleGate)
        {
            _scheduleTimer?.Dispose();
            _scheduleTimer = null;

            if (!UpdaterSettings.AutoCheckEnabled)
            {
                Info("Auto update timer stopped (auto-check disabled).");
                return;
            }

            var now = DateTime.Now;
            var next = UpdaterSettings.GetNextDueTime(now);
            if (next == null)
            {
                Warn("Auto update timer not armed: could not compute next due time.");
                return;
            }

            var delay = next.Value - now;
            if (delay <= TimeSpan.FromSeconds(2))
            {
                Info($"Auto update due now (scheduled {next:o}); starting check.");
                // Fire asynchronously so callers (UI thread) are not blocked.
                _ = Task.Run(() =>
                {
                    TryAutoCheckOnStartup();
                    // Updater may update LastCheck asynchronously; schedule next day from settings.
                    RescheduleAutoCheckAfterDue(next.Value);
                });
                return;
            }

            // Threading.Timer uses dueTime from now; clamp to int range (~24 days).
            var ms = delay.TotalMilliseconds;
            if (ms > int.MaxValue)
                ms = int.MaxValue;
            int dueMs = Math.Max(1000, (int)ms);

            _scheduleTimer = new System.Threading.Timer(_ =>
            {
                try
                {
                    Info("Auto update timer fired at scheduled time.");
                    TryAutoCheckOnStartup();
                }
                catch (Exception ex)
                {
                    Exception("Auto update scheduled check", ex);
                }
                finally
                {
                    RescheduleAutoCheck();
                }
            }, null, dueMs, Timeout.Infinite);

            Info($"Auto update timer armed for {next:o} (in {dueMs / 1000}s; {UpdaterSettings.AutoCheckInterval} @ {UpdaterSettings.AutoCheckHour:D2}:{UpdaterSettings.AutoCheckMinute:D2}).");
        }
    }

    /// <summary>
    /// After a due check was started, prefer next interval from the due slot (not "now")
    /// so a slow updater does not immediately re-trigger.
    /// </summary>
    private static void RescheduleAutoCheckAfterDue(DateTime dueSlot)
    {
        // Temporarily treat dueSlot as last check for scheduling if LastCheck not yet written.
        if (UpdaterSettings.LastCheck < dueSlot)
            UpdaterSettings.LastCheck = dueSlot;
        RescheduleAutoCheck();
    }

    public static void TryAutoCheckOnStartup()
    {
        if (!UpdaterSettings.AutoCheckEnabled)
        {
            if (System.Threading.Interlocked.Exchange(ref _skipLogBudget, 1) == 0)
                Info("Automatic update check skipped (auto-check disabled).");
            return;
        }
        if (!UpdaterSettings.IsTimeToCheck())
        {
            // One-shot path logs arming; keep skip at Debug unless rarely called.
            Debug($"Automatic update check skipped (not due yet; last={UpdaterSettings.LastCheckDisplay}, schedule={UpdaterSettings.AutoCheckInterval} @ {UpdaterSettings.AutoCheckHour:D2}:{UpdaterSettings.AutoCheckMinute:D2}).");
            return;
        }

        string updaterPath = Path.Combine(AppContext.BaseDirectory, "ProxyPacUpdater.exe");
        if (!File.Exists(updaterPath))
        {
            Warn($"Automatic update check skipped: updater not found at {updaterPath}.");
            return;
        }

        string mainExe = Path.Combine(AppContext.BaseDirectory, "ProxyManagerApp.exe");

        string version = VersionHelper.GetCurrentVersion();
        // Avoid launching duplicate updater instances
        string updaterProcessName = Path.GetFileNameWithoutExtension(updaterPath);
        if (Process.GetProcessesByName(updaterProcessName).Any())
        {
            Debug("Updater already running; skipping automatic update check.");
            return;
        }

        Info($"Starting automatic update check (current version {version}).");
        var psi = new ProcessStartInfo
        {
            FileName = updaterPath,
            Arguments = $"--target \"{mainExe}\" --version {version}",
            UseShellExecute = true,
            WorkingDirectory = AppContext.BaseDirectory,
            WindowStyle = ProcessWindowStyle.Hidden,
        };

        try
        {
            Process.Start(psi);
        }
        catch (Exception ex)
        {
            Warn($"Failed to start updater for automatic check: {ex.Message}");
        }
    }

    private const string ReleaseNotesFile = "CHANGELOG.md";

    public static void ShowReleaseNotes(
        object sender,
        LinkLabelLinkClickedEventArgs e)
    {
        // Open the local release notes.
        var filePath = Path.Combine(AppContext.BaseDirectory, ReleaseNotesFile);
        Debug($"Opening release notes: {filePath}");

        if (!File.Exists(filePath))
        {
            MessageBox.Show(
                Strings.Msg_ReleaseNotes_NotFound,
                Strings.AppName,
                MessageBoxButtons.OK,
                MessageBoxIcon.Information);
            return;
        }

        var uri = new Uri(filePath).AbsoluteUri;
        Debug($"Release notes URI: {uri}");

        System.Diagnostics.Process.Start(new ProcessStartInfo
        {
            FileName = uri,
            UseShellExecute = true
        });
    }

    public static string? GetReleaseNotes()
    {
        var filePath = Path.Combine(AppContext.BaseDirectory, ReleaseNotesFile);
        Debug($"Reading release notes: {filePath}");

        if (!File.Exists(filePath))
        {
            Debug("Release notes file not found; none to display.");
            return null;
        }

        try
        {
            return File.ReadAllText(filePath);
        }
        catch (Exception ex)
        {
            Warn($"Failed to read release notes: {ex.Message}");
            return null;
        }
    }


    public static string MergeMarkdown(
        string md1,
        string md2,
        string? header = null)
    {
        var sb = new StringBuilder();

        if (!string.IsNullOrWhiteSpace(header))
        {
            sb.AppendLine(header.Trim());
            sb.AppendLine(); // Preserve a blank line.
        }

        if (!string.IsNullOrWhiteSpace(md1))
        {
            sb.AppendLine(md1.Trim());
            sb.AppendLine();
        }

        if (!string.IsNullOrWhiteSpace(md2))
        {
            sb.AppendLine("---");
            sb.AppendLine();
            sb.AppendLine(md2.Trim());
        }

        return sb.ToString();
    }


}
