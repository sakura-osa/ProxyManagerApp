using Shared.Lang;
using System.Diagnostics;
using System.Security.Principal;
using Shared.IPC;
using Shared.Logging;
using Shared.Settings;
using Shared.Utils;
using static Shared.Logging.Logger;

internal static class Program
{
    private const string AppMutexName = "Global\\ProxyManagerAppMutex";
    private const string LegacyExecutableName = "ProxyPacStatusApp.exe";
    private const string ExecutableName = "ProxyManagerApp.exe";
    private static Mutex? _appMutex;

    [STAThread]
    static void Main(string[] args)
    {
        // The token protector must be in place before config is first loaded (a v1 token is migrated on load).
        ConfigManager.Protector = new DpapiSecretProtector();

        bool createdNew;
        _appMutex = new Mutex(true, AppMutexName, out createdNew);
        if (!createdNew)
        {
            // Another instance is running: hand the command over to it.
            ForwardCommand(args);
            return;
        }

        // Commands are only meaningful for a running instance; nothing to do when none exists.
        if (IsCommand(args))
            return;

        if (!IsAdministrator())
        {
            // Give the mutex back BEFORE starting the elevated copy. Otherwise the new process can start
            // while we still own it, see "already running" and silently exit, so nothing would launch.
            ReleaseMutex();

            var exePath = Process.GetCurrentProcess().MainModule!.FileName;
            var psi = new ProcessStartInfo(exePath)
            {
                UseShellExecute = true,
                Verb = "runas",
                Arguments = string.Join(" ", args.Select(QuoteArg)),
            };
            try
            {
                Process.Start(psi);
            }
            catch
            {
                MessageBox.Show(
                    Strings.Msg_NeedAdmin,
                    Strings.Title_PermissionDenied,
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Warning
                );
            }
            return;
        }

        Logger.Configure(
            logDirectory: string.IsNullOrWhiteSpace(AppSettings.LogDir)
                ? ConfigPaths.LogsDir
                : AppSettings.LogDir,
            fileName: "ProxyManagerApp",
            logToConsole: true,
            minLevel: AppSettings.LogLevel
        );

        if (TryMigrateLegacyExecutable())
        {
            Logger.Flush();
            return;
        }

        Info("Application started with administrator privileges.");
        RegisterProxymanagerProtocol();
        HandleDeepLinkArgs(args);
        ConfigManager.BeginStartup(); // crash-loop guard: reset once the app has run cleanly
        ApplicationConfiguration.Initialize();

        // App-wide default font for MessageBox / new Forms
        UiFont.SetApplicationDefault();

        try
        {
            var _lang = AppSettings.Lang ?? "en-US";
            Info($"UI language: {_lang}");
            LanguageManager.ChangeLanguage(_lang);
        }
        catch { /* ignore if settings not available yet */ }

        Application.ThreadException += (sender, e) =>
        {
            Exception(e.Exception);
            MessageBox.Show(
                e.Exception.Message,
                Strings.Title_Error,
                MessageBoxButtons.OK,
                MessageBoxIcon.Error
            );
        };

        AppDomain.CurrentDomain.UnhandledException += (sender, e) =>
        {
            Exception? ex = e.ExceptionObject as Exception;
            Exception(ex!);
            Logger.Flush();
            MessageBox.Show(
                ex?.Message ?? "Unknown exception",
                Strings.Title_Error,
                MessageBoxButtons.OK,
                MessageBoxIcon.Error
            );
        };

        TryApplyUpdaterReplacement();
        try
        {
            Application.Run(new TrayAppContext());
        }
        finally
        {
            // Debounced saves and the log queue must reach disk before the process ends.
            ConfigManager.Flush();
            Logger.Flush();
        }
    }

    private static bool IsCommand(string[] args) =>
        args.Any(a => a.Equals("/exit", StringComparison.OrdinalIgnoreCase)
                   || a.Equals("/checkUpdate", StringComparison.OrdinalIgnoreCase)
                   || a.Equals("/autoUpdate", StringComparison.OrdinalIgnoreCase)
                   || a.StartsWith("proxymanager:", StringComparison.OrdinalIgnoreCase));

    private static void ForwardCommand(string[] args)
    {
        if (args.Any(a => a.Equals("/exit", StringComparison.OrdinalIgnoreCase)))
            AppCommandSender.Send(AppCommand.Exit);
        else if (args.Any(a => a.Equals("/checkUpdate", StringComparison.OrdinalIgnoreCase)))
            AppCommandSender.Send(AppCommand.CheckUpdate);
        else if (args.Any(a => a.Equals("/autoUpdate", StringComparison.OrdinalIgnoreCase)))
            AppCommandSender.Send(AppCommand.AutoUpdate);
        else if (args.FirstOrDefault(a => a.StartsWith("proxymanager:", StringComparison.OrdinalIgnoreCase)) is { } link)
            Info($"Deep link received while instance running (forward not yet wired): {link}");
    }

    /// <summary>HKCU URL protocol so Shortcuts / browsers can launch proxymanager://…</summary>
    private static void RegisterProxymanagerProtocol()
    {
        try
        {
            string exe = Process.GetCurrentProcess().MainModule?.FileName
                ?? Path.Combine(AppContext.BaseDirectory, "ProxyManagerApp.exe");
            using var key = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(@"Software\Classes\proxymanager");
            key?.SetValue("", "URL:ProxyManagerApp Protocol");
            key?.SetValue("URL Protocol", "");
            using var cmd = key?.CreateSubKey(@"shell\open\command");
            cmd?.SetValue("", $"\"{exe}\" \"%1\"");
            Info("Registered proxymanager:// protocol handler");
        }
        catch (Exception ex)
        {
            Debug($"Protocol registration failed: {ex.Message}");
        }
    }

    private static void HandleDeepLinkArgs(string[] args)
    {
        var link = args.FirstOrDefault(a => a.StartsWith("proxymanager:", StringComparison.OrdinalIgnoreCase));
        if (link is null) return;
        // Persist for TrayAppContext to consume after UI is up.
        PendingDeepLink = link;
        Info($"Stashed deep link for UI: {link}");
    }

    /// <summary>Consumed by TrayAppContext after the tray UI is ready.</summary>
    internal static string? PendingDeepLink { get; set; }


    private static void ReleaseMutex()
    {
        try { _appMutex?.ReleaseMutex(); } catch { /* not owned */ }
        try { _appMutex?.Dispose(); } catch { /* ignore */ }
        _appMutex = null;
    }

    private static bool TryMigrateLegacyExecutable()
    {
        string currentPath = Process.GetCurrentProcess().MainModule!.FileName!;
        if (!Path.GetFileName(currentPath).Equals(LegacyExecutableName, StringComparison.OrdinalIgnoreCase))
            return false;

        string newPath = Path.Combine(AppContext.BaseDirectory, ExecutableName);
        try
        {
            if (!File.Exists(newPath))
                File.Copy(currentPath, newPath);

            Info($"Starting renamed application executable: {newPath}");
            ReleaseMutex();
            Process.Start(new ProcessStartInfo(newPath) { UseShellExecute = true });
            return true;
        }
        catch (Exception ex)
        {
            Error($"Could not start {ExecutableName} from the legacy executable: {ex}");
            if (_appMutex is null)
            {
                bool createdNew;
                _appMutex = new Mutex(true, AppMutexName, out createdNew);
                if (!createdNew)
                {
                    _appMutex.Dispose();
                    _appMutex = null;
                    return true;
                }
            }
            return false;
        }
    }

    private static string QuoteArg(string a) => a.Contains(' ') || a.Contains('"') ? "\"" + a.Replace("\"", "\\\"") + "\"" : a;

    private static bool IsAdministrator()
    {
        using var identity = WindowsIdentity.GetCurrent();
        var principal = new WindowsPrincipal(identity);
        return principal.IsInRole(WindowsBuiltInRole.Administrator);
    }

    [System.Runtime.InteropServices.DllImport("kernel32.dll")]
    private static extern bool AllocConsole();

    private static void TryApplyUpdaterReplacement()
    {
        try
        {
            string dir = AppContext.BaseDirectory;
            string newName = Path.Combine(dir, "ProxyPacUpdater.new.exe");
            if (!File.Exists(newName))
                return;

            string target = Path.Combine(dir, "ProxyPacUpdater.exe");
            Info($"Found updater replacement file: {newName}");

            const int maxAttempts = 8;
            int attempt = 0;
            bool ok = false;

            while (attempt < maxAttempts && !ok)
            {
                attempt++;
                try
                {
                    if (File.Exists(target))
                    {
                        File.Delete(target);
                        Info($"Deleted existing {target}");
                    }

                    File.Move(newName, target);
                    Info($"Replaced updater executable with {Path.GetFileName(newName)} (attempt {attempt}).");
                    ok = true;
                    break;
                }
                catch (IOException ioex)
                {
                    Warn($"Attempt {attempt} to replace updater failed (IOException): {ioex.Message}");
                    System.Threading.Thread.Sleep(500);
                }
                catch (UnauthorizedAccessException uaex)
                {
                    Warn($"Attempt {attempt} to replace updater failed (Unauthorized): {uaex.Message}");
                    System.Threading.Thread.Sleep(500);
                }
                catch (Exception ex)
                {
                    Error($"Unexpected error while replacing updater: {ex}");
                    break;
                }
            }

            if (!ok)
            {
                Error($"Failed to apply updater replacement after {maxAttempts} attempts. Leaving {Path.GetFileName(newName)} for next run.");
            }
        }
        catch (Exception ex)
        {
            Error($"TryApplyUpdaterReplacement failed: {ex}");
        }
    }
}
