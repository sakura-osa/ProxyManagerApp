using Shared.Lang;
using System.Diagnostics;
using Shared.Settings;
using Shared.Update;
using Shared.Utils;
using static Shared.Logging.Logger;

public partial class TrayAppContext
{
    private void ToggleAlwaysOnTop()
    {
        var cfg = ConfigManager.Current.App;
        AppSettings.AlwaysOnTop = !cfg.AlwaysOnTop;
        ApplyAllOptionsFromSettings();
    }

    private void ToggleFloating()
    {
        var cfg = ConfigManager.Current.App;
        AppSettings.ShowFloatingForm = !cfg.ShowFloatingForm;
        ApplyAllOptionsFromSettings();
    }

    private void ShowAboutDialog()
    {
        var info = VersionHelper.GetAssemblyInfo(typeof(Program).Assembly);
        Icon appIcon = IconHelper.LoadEmbeddedIcon("app.ico");
        AboutDialog.Show(info, appIcon, view.ShowWindow, () => view.BringOpenDialogToFront());
    }

    private SettingsDialog? _openSettingsDialog;

    private void ShowSettingsDialog() => ShowSettingsDialog(openPrivacy: false);

    private void ShowSettingsDialog(bool openPrivacy)
    {
        // Enforce a single Settings dialog instance (standard secondary-dialog behaviour).
        if (_openSettingsDialog != null && !_openSettingsDialog.IsDisposed)
        {
            if (openPrivacy)
                _openSettingsDialog.SelectPrivacyTab();
            if (_openSettingsDialog.WindowState == FormWindowState.Minimized)
                _openSettingsDialog.WindowState = FormWindowState.Normal;
            _openSettingsDialog.Activate();
            _openSettingsDialog.BringToFront();
            view.BringOpenDialogToFront();
            return;
        }

        var before = AppSettingsSnapshot.Capture();

        var dlg = new SettingsDialog(result =>
        {
            ApplySettings(result, before);
            RefreshStatusFromSystem();
        }, openPrivacy);

        _openSettingsDialog = dlg;
        dlg.FormClosed += (_, _) =>
        {
            if (ReferenceEquals(_openSettingsDialog, dlg))
                _openSettingsDialog = null;
        };
        dlg.StartPosition = FormStartPosition.CenterScreen;
        view.ShowWindow(dlg);
    }

    private void ApplySettings(SettingsResult r, AppSettingsSnapshot old)
    {
        string[] oldBypass = ConfigManager.Current.BypassDomains?.ToArray() ?? Array.Empty<string>();

        if (AppSettings.AlwaysOnTop != r.AlwaysOnTop)
            AppSettings.AlwaysOnTop = r.AlwaysOnTop;
        if (AppSettings.ShowFloatingForm != r.ShowFloating)
            AppSettings.ShowFloatingForm = r.ShowFloating;
        AppSettings.FloatingMenuItems = r.FloatingMenuItems ?? "";
        if (AppSettings.ShowMenuShortcuts != r.ShowMenuShortcuts)
        {
            AppSettings.ShowMenuShortcuts = r.ShowMenuShortcuts;
            // Refresh shortcut display strings on the tray/floating menus.
            try
            {
                if (view is ILanguageAware langAware)
                    langAware.ApplyLanguage();
            }
            catch { }
        }

        if (UpdaterSettings.AutoCheckEnabled != r.AutoCheck)
            UpdaterSettings.AutoCheckEnabled = r.AutoCheck;
        UpdaterSettings.AutoCheckInterval = r.AutoCheckInterval ?? "daily";
        UpdaterSettings.AutoCheckHour = r.AutoCheckHour;
        UpdaterSettings.AutoCheckMinute = r.AutoCheckMinute;
        UpdateUtils.RescheduleAutoCheck();
        string token = r.GitHubToken?.Trim() ?? "";
        if (!string.Equals(UpdaterSettings.GitHubToken ?? "", token, StringComparison.Ordinal))
            UpdaterSettings.GitHubToken = token;
        if (!string.Equals(UpdaterSettings.GitHubRepository, r.GitHubRepository, StringComparison.Ordinal))
            UpdaterSettings.GitHubRepository = r.GitHubRepository;
        if (AppSettings.AutoStartup != r.AutoStartup)
            AppSettings.AutoStartup = r.AutoStartup;
        if (UpdaterSettings.AutoUpdate != r.AutoUpdate)
            UpdaterSettings.AutoUpdate = r.AutoUpdate;

        string blacklist = r.DnsLeakBlacklist?.Trim() ?? "";
        if (!string.Equals(AppSettings.DnsLeakBlacklist, blacklist, StringComparison.Ordinal))
            AppSettings.DnsLeakBlacklist = blacklist;
        string testUrl = r.DnsLeakTestUrl?.Trim() ?? "";
        if (!string.Equals(AppSettings.DnsLeakTestUrl, testUrl, StringComparison.Ordinal))
            AppSettings.DnsLeakTestUrl = testUrl;

        string webrtc = r.WebRTCTestUrl?.Trim() ?? "";
        if (webrtc.Length > 0 && !string.Equals(AppSettings.WebRTCTestUrl, webrtc, StringComparison.Ordinal))
            AppSettings.WebRTCTestUrl = webrtc;

        if (AppSettings.DnsLeakScheduleEnabled != r.DnsLeakScheduleEnabled)
            AppSettings.DnsLeakScheduleEnabled = r.DnsLeakScheduleEnabled;
        string unit = string.IsNullOrWhiteSpace(r.DnsLeakScheduleUnit) ? "hours" : r.DnsLeakScheduleUnit;
        if (!string.Equals(AppSettings.DnsLeakScheduleUnit, unit, StringComparison.OrdinalIgnoreCase))
            AppSettings.DnsLeakScheduleUnit = unit;
        if (AppSettings.DnsLeakScheduleValue != r.DnsLeakScheduleValue)
            AppSettings.DnsLeakScheduleValue = r.DnsLeakScheduleValue;
        if (AppSettings.DnsLeakCheckOnSwitch != r.DnsLeakCheckOnSwitch)
            AppSettings.DnsLeakCheckOnSwitch = r.DnsLeakCheckOnSwitch;
        DnsLeakScheduler.Reschedule();

        bool profilesChanged = r.Profiles != null &&
            !string.Equals(
                System.Text.Json.JsonSerializer.Serialize(ConfigManager.Current.Profiles),
                System.Text.Json.JsonSerializer.Serialize(r.Profiles),
                StringComparison.Ordinal);

        if (profilesChanged)
        {
            ConfigManager.Mutate(c => c.Profiles = r.Profiles!);
            view.RebuildProfiles(ProxyProfileManager.Profiles);
        }

        bool bypassChanged = r.BypassDomains != null &&
            !oldBypass.SequenceEqual(r.BypassDomains, StringComparer.OrdinalIgnoreCase);
        if (bypassChanged)
            ConfigManager.Mutate(c => c.BypassDomains = r.BypassDomains!);

        if (r.DefaultProfileId != null &&
            !string.Equals(AppSettings.DefaultProfileId, r.DefaultProfileId, StringComparison.Ordinal))
        {
            AppSettings.DefaultProfileId = ProxyProfileManager.Profiles.ContainsKey(r.DefaultProfileId)
                ? r.DefaultProfileId
                : ProxyProfileManager.Profiles.Keys.FirstOrDefault() ?? "";
        }

        // Saving Settings only persists configuration. System proxy changes are explicit
        // actions from the Proxies UI; never reapply or disable a live proxy from this dialog.

        if (!string.IsNullOrEmpty(r.Lang) &&
            !r.Lang.Equals(old.Lang, StringComparison.OrdinalIgnoreCase))
        {
            AppSettings.Lang = r.Lang;
            LanguageManager.ChangeLanguage(r.Lang.Trim());
        }

        ApplyAllOptionsFromSettings();
    }

    private async void DelayRefresh()
    {
        await Task.Delay(100);
        RefreshStatusFromSystem();
    }

    private async void CheckUpdate()
    {
        // Only one manual check at a time (menu + IPC can both fire while the await is in flight).
        if (System.Threading.Interlocked.CompareExchange(ref _checkUpdateBusy, 1, 0) != 0)
        {
            Info("Manual update check already in progress; ignoring duplicate request.");
            return;
        }

        try
        {
            string updaterPath = Path.Combine(AppContext.BaseDirectory, "ProxyPacUpdater.exe");
            if (!File.Exists(updaterPath))
            {
                Warn($"Manual update check aborted: updater not found at {updaterPath}.");
                MessageBox.Show(
                    view.DialogOwner,
                    Strings.Msg_Updater_NotFound,
                    Strings.Title_Error,
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                return;
            }

            Info("Manual update check requested.");
            var result = await Shared.Update.GitHubUpdateChecker.CheckAsync(UpdaterSettings.GitHubToken, UpdaterSettings.GitHubRepository);

            Info($"Manual CheckUpdate: hasUpdate={result?.HasUpdate}, current={result?.CurrentVersion}, latest={result?.LatestVersion}");

            if (result == null || !result.HasUpdate)
            {
                MessageBox.Show(
                    view.DialogOwner,
                    UpdateMessageFormatter.AlreadyUpToDate(
                        result?.CurrentVersion ?? VersionHelper.GetCurrentVersion()),
                    Strings.Title_Update,
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information
                );
                return;
            }

            LaunchUpdater(forceShow: true);
        }
        catch (Exception ex)
        {
            Exception("Manual update check failed", ex);
            MessageBox.Show(
                view.DialogOwner,
                string.Format(Strings.Msg_UpdateCheckFailed_Format, ex.Message),
                Strings.Title_Update,
                MessageBoxButtons.OK,
                MessageBoxIcon.Error
            );
        }
        finally
        {
            System.Threading.Interlocked.Exchange(ref _checkUpdateBusy, 0);
        }
    }
}
