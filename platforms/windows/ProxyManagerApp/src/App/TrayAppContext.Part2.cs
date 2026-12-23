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
        AboutDialog.Show(info, appIcon);
    }

    private void ShowSettingsDialog()
    {
        var before = AppSettingsSnapshot.Capture();

        using var dlg = new SettingsDialog(result =>
        {
            ApplySettings(result, before);
            RefreshStatusFromSystem();
        });

        dlg.StartPosition = FormStartPosition.CenterScreen;
        dlg.ShowDialog();
    }

    private void ApplySettings(SettingsResult r, AppSettingsSnapshot old)
    {
        AppSettings.AlwaysOnTop = r.AlwaysOnTop;
        AppSettings.ShowFloatingForm = r.ShowFloating;

        UpdaterSettings.AutoCheckEnabled = r.AutoCheck;
        UpdaterSettings.GitHubToken = r.GitHubToken?.Trim() ?? "";
        UpdaterSettings.GitHubRepository = r.GitHubRepository;
        AppSettings.AutoStartup = r.AutoStartup;
        UpdaterSettings.AutoUpdate = r.AutoUpdate;
        AppSettings.DnsLeakBlacklist = r.DnsLeakBlacklist?.Trim() ?? "";
        AppSettings.DnsLeakTestUrl = r.DnsLeakTestUrl?.Trim() ?? "";

        if (r.Profiles != null)
        {
            ConfigManager.Mutate(c => c.Profiles = r.Profiles);
            view.RebuildProfiles(ProxyProfileManager.Profiles);
        }

        if (r.BypassDomains != null)
        {
            ConfigManager.Mutate(c => c.BypassDomains = r.BypassDomains);
        }

        if (r.DefaultProfileId != null)
            AppSettings.DefaultProfileId = ProxyProfileManager.Profiles.ContainsKey(r.DefaultProfileId)
                ? r.DefaultProfileId
                : ProxyProfileManager.Profiles.Keys.FirstOrDefault() ?? "";

        // Active profile was deleted: turn system proxy off instead of leaving a stale setting.
        bool activeProfileRemoved = r.Profiles != null
            && !string.IsNullOrEmpty(old.PacProfileId)
            && !ProxyProfileManager.Profiles.ContainsKey(old.PacProfileId);
        if (activeProfileRemoved && r.EnablePac)
        {
            Info("Active profile was deleted; disabling system proxy");
            DisablePac();
        }
        else if (r.EnablePac != old.EnablePac)
        {
            if (r.EnablePac) EnablePac();
            else DisablePac();
        }
        else if (r.EnablePac &&
                 (AppSettings.DefaultProfileId != old.PacProfileId
                  || AppSettingsSnapshot.ActiveProfileSignature() != old.ActiveSignature
                  || r.BypassDomains != null))
        {
            // Re-apply so bypass / profile field changes take effect while proxy stays on
            EnablePac();
        }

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
        string updaterPath = Path.Combine(AppContext.BaseDirectory, "ProxyPacUpdater.exe");
        if (!File.Exists(updaterPath))
        {
            MessageBox.Show(
                Strings.Msg_Updater_NotFound,
                Strings.Title_Error,
                MessageBoxButtons.OK,
                MessageBoxIcon.Error
            );
            return;
        }

        try
        {
            var result = await Shared.Update.GitHubUpdateChecker.CheckAsync(UpdaterSettings.GitHubToken, UpdaterSettings.GitHubRepository);

            Debug($"Manual CheckUpdate: hasUpdate={result?.HasUpdate}, latest={result?.LatestVersion}");

            if (result == null || !result.HasUpdate)
            {
                MessageBox.Show(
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
            MessageBox.Show(
                string.Format(Strings.Msg_UpdateCheckFailed_Format, ex.Message),
                Strings.Title_Update,
                MessageBoxButtons.OK,
                MessageBoxIcon.Error
            );
        }
    }
}
