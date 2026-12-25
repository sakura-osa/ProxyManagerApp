using System.Diagnostics;
using System.Reflection;
using System.Text;
using Shared.Lang;
using Shared.Update;
using Shared.Utils;
using static Shared.Logging.Logger;

public static class UpdateUtils
{

    public static void TryAutoCheckOnStartup()
    {
        if (!UpdaterSettings.AutoCheckEnabled)
        {
            Info("Automatic update check skipped (auto-check disabled).");
            return;
        }
        if (!UpdaterSettings.IsTimeToCheck())
        {
            Info($"Automatic update check skipped (not due yet; last={UpdaterSettings.LastCheckDisplay}, schedule={UpdaterSettings.AutoCheckInterval} @ {UpdaterSettings.AutoCheckHour:D2}:{UpdaterSettings.AutoCheckMinute:D2}).");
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
