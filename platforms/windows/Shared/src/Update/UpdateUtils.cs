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
            return;

        string updaterPath = Path.Combine(AppContext.BaseDirectory, "ProxyPacUpdater.exe");
        if (!File.Exists(updaterPath))
            return;

        string mainExe = Path.Combine(AppContext.BaseDirectory, "ProxyPacStatusApp.exe");

        string version = VersionHelper.GetCurrentVersion();
        Debug($"[UpdateUtils][TryAutoCheckOnStartup] version={version}");
        // Assembly
        //     .GetExecutingAssembly()
        //     .GetCustomAttribute<AssemblyInformationalVersionAttribute>()
        //     ?.InformationalVersion
        // ?? "0.0.0";

        Debug($"=====================version:{version}");
        // Avoid launching duplicate updater instances
        string updaterProcessName = Path.GetFileNameWithoutExtension(updaterPath);
        if (Process.GetProcessesByName(updaterProcessName).Any())
        {
            Debug("Updater process already running, skipping auto-check launch.");
            return;
        }

        var psi = new ProcessStartInfo
        {
            FileName = updaterPath,
            Arguments = $"--target \"{mainExe}\" --version {version}",
            UseShellExecute = true,
            WorkingDirectory = AppContext.BaseDirectory,
            WindowStyle = ProcessWindowStyle.Hidden,
        };

        Process.Start(psi);
    }

    private const string ReleaseNotesFile = "CHANGELOG.md";

    public static void ShowReleaseNotes(
        object sender,
        LinkLabelLinkClickedEventArgs e)
    {
        // Open the local release notes.
        var filePath = Path.Combine(AppContext.BaseDirectory, ReleaseNotesFile);
        Debug("Opening release notes file: " + filePath);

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
        Debug("Release notes file URI: " + uri);

        System.Diagnostics.Process.Start(new ProcessStartInfo
        {
            FileName = uri,
            UseShellExecute = true
        });
    }

    public static string? GetReleaseNotes()
    {
        var filePath = Path.Combine(AppContext.BaseDirectory, ReleaseNotesFile);
        Debug("Reading release notes file: " + filePath);

        if (!File.Exists(filePath))
        {
            Debug("Release notes file not found.");
            return null;
        }

        try
        {
            return File.ReadAllText(filePath);
        }
        catch (Exception ex)
        {
            Debug("Failed to read release notes: " + ex);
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
