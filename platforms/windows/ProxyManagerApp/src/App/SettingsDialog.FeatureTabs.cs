using Shared.Lang;
using Shared.Settings;
using Shared.Update;
using Shared.Utils;
using System.Diagnostics;

public partial class SettingsDialog
{
    private bool _featureTabsInitialized;
    private Button? _settingsUpdateButton;
    private Label? _currentVersionLabel;
    private GroupBox? _applicationSection;
    private Label? _lastCheckedLabel;

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        if (_featureTabsInitialized)
            return;

        _featureTabsInitialized = true;
        // DNS leak interactive controls are built in BuildNetworkTab (macOS-parity layout).
        AddUpdateCheckAction();
        ApplyFeatureTabLanguage();
        _ = EnsureDnsWebViewReadyAsync();
    }

    private void AddUpdateCheckAction()
    {
        if (tabUpdater.Controls.OfType<TableLayoutPanel>().FirstOrDefault() is not { } host)
            return;

        var section = _applicationSection = new GroupBox
        {
            Text = Localization.Get("Settings_Section_Application"),
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Dock = DockStyle.Top,
            Padding = new Padding(Dp(10), Dp(14), Dp(10), Dp(8)),
            Margin = new Padding(0, 0, Dp(6), Dp(8)),
        };

        var content = new TableLayoutPanel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            ColumnCount = 2,
            Margin = Padding.Empty,
            Padding = Padding.Empty,
        };
        content.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        content.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        _currentVersionLabel = new Label
        {
            AutoSize = true,
            Text = $"{Strings.About_Version} {VersionHelper.GetCurrentVersion()}",
            Anchor = AnchorStyles.Left,
            Margin = new Padding(0, Dp(5), Dp(10), Dp(2)),
        };

        _settingsUpdateButton = new Button
        {
            AutoSize = true,
            Text = Strings.Menu_CheckForUpdates,
            Margin = new Padding(0, Dp(2), 0, Dp(2)),
        };
        _settingsUpdateButton.Click += async (_, _) => await CheckUpdatesFromSettingsAsync();

        _lastCheckedLabel = new Label
        {
            AutoSize = true,
            ForeColor = SystemColors.GrayText,
            Anchor = AnchorStyles.Left,
            Margin = new Padding(0, 0, Dp(10), Dp(4)),
        };
        RefreshLastCheckedLabel();

        content.Controls.Add(_currentVersionLabel, 0, 0);
        content.Controls.Add(_settingsUpdateButton, 1, 0);
        content.Controls.Add(_lastCheckedLabel, 0, 1);
        content.SetColumnSpan(_lastCheckedLabel, 2);
        section.Controls.Add(content);

        for (int i = host.Controls.Count - 1; i >= 0; i--)
        {
            var control = host.Controls[i];
            int row = host.GetRow(control);
            host.SetRow(control, row + 1);
        }

        host.RowCount = Math.Max(host.RowCount + 1, host.Controls.Count + 1);
        host.RowStyles.Insert(0, new RowStyle(SizeType.AutoSize));
        host.Controls.Add(section, 0, 0);
        host.SetColumnSpan(section, 1);
    }

    private void ApplyFeatureTabLanguage()
    {
        if (_dnsRunButton != null)
            _dnsRunButton.Text = Strings.DnsLeak_Menu;
        if (_dnsCancelButton != null)
            _dnsCancelButton.Text = Localization.Get("Button_Cancel");
        if (_dnsOpenBrowserButton != null)
            _dnsOpenBrowserButton.Text = Localization.Get("DnsLeak_OpenInteractive");
        if (_dnsActionsSection != null)
            _dnsActionsSection.Text = Localization.Get("DnsLeak_Title");
        if (_dnsPageSection != null)
            _dnsPageSection.Text = Localization.Get("DnsLeak_PageSection");
        UpdateDnsPageToggleText();
        if (_applicationSection != null)
            _applicationSection.Text = Localization.Get("Settings_Section_Application");
        if (_settingsUpdateButton != null)
            _settingsUpdateButton.Text = Strings.Menu_CheckForUpdates;
        if (_currentVersionLabel != null)
            _currentVersionLabel.Text = $"{Strings.About_Version} {VersionHelper.GetCurrentVersion()}";
        RefreshLastCheckedLabel();
    }

    private void RefreshLastCheckedLabel()
    {
        if (_lastCheckedLabel == null)
            return;
        string when = UpdaterSettings.LastCheck != DateTime.MinValue
            ? UpdaterSettings.LastCheck.ToString("yyyy-MM-dd HH:mm:ss")
            : "—";
        _lastCheckedLabel.Text = $"{Strings.Label_LastChecked} {when}";
    }

    private async Task CheckUpdatesFromSettingsAsync()
    {
        if (_settingsUpdateButton == null)
            return;

        _settingsUpdateButton.Enabled = false;
        try
        {
            string repository = (txtGitHubRepo?.Text ?? UpdaterSettings.GitHubRepository).Trim();
            var result = await GitHubUpdateChecker.CheckAsync(
                txtGitHubToken?.Text ?? UpdaterSettings.GitHubToken,
                repository);

            if (!result.HasUpdate)
            {
                MessageBox.Show(
                    this,
                    UpdateMessageFormatter.AlreadyUpToDate(result.CurrentVersion),
                    Strings.Title_Update,
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information);
                return;
            }

            string message = Localization.Get("Notification_NewUpdate") + Environment.NewLine
                + $"{Strings.About_Version} {result.CurrentVersion} → {result.LatestVersion}";
            if (MessageBox.Show(
                    this,
                    message + Environment.NewLine + Environment.NewLine + Localization.Get("Update_UpdateNow"),
                    Strings.Title_Update,
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Information) != DialogResult.Yes)
                return;

            string updaterPath = Path.Combine(AppContext.BaseDirectory, "ProxyPacUpdater.exe");
            string mainExe = Path.Combine(AppContext.BaseDirectory, "ProxyManagerApp.exe");
            if (!File.Exists(updaterPath) || !File.Exists(mainExe))
            {
                MessageBox.Show(this, Strings.Msg_Updater_NotFound, Strings.Title_Error,
                    MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            string version = VersionHelper.GetCurrentVersion();
            // Keep the updater's release lookup aligned with the repository/token used by this check.
            UpdaterSettings.GitHubRepository = repository;
            UpdaterSettings.GitHubToken = txtGitHubToken?.Text?.Trim() ?? "";
            string updaterName = Path.GetFileNameWithoutExtension(updaterPath);
            if (Process.GetProcessesByName(updaterName).Length > 0)
                return;

            ConfigManager.SnapshotForUpgrade(version);
            Process.Start(new ProcessStartInfo
            {
                FileName = updaterPath,
                Arguments = $"--target \"{mainExe}\" --version {version} --force",
                WorkingDirectory = AppContext.BaseDirectory,
                UseShellExecute = true,
            });
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                this,
                string.Format(Strings.Msg_UpdateCheckFailed_Format, ex.Message),
                Strings.Title_Update,
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
        }
        finally
        {
            if (_settingsUpdateButton != null && !_settingsUpdateButton.IsDisposed)
                _settingsUpdateButton.Enabled = true;
        }
    }
}
