using Shared.Lang;
using Shared.Settings;
using Shared.Update;
using Shared.Utils;
using System.Diagnostics;

public partial class SettingsDialog
{
    private bool _featureTabsInitialized;
    private Button? _dnsLeakCheckButton;
    private Button? _settingsUpdateButton;
    private Label? _currentVersionLabel;

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        if (_featureTabsInitialized)
            return;

        _featureTabsInitialized = true;
        AddDnsLeakCheckAction();
        AddUpdateCheckAction();
        ApplyFeatureTabLanguage();
    }

    private void AddDnsLeakCheckAction()
    {
        if (_tabNetwork.Controls.OfType<TableLayoutPanel>().FirstOrDefault() is not { } host)
            return;

        _dnsLeakCheckButton = new Button
        {
            AutoSize = true,
            Text = Strings.DnsLeak_Menu,
            Margin = new Padding(0, Dp(8), 0, Dp(4)),
        };
        _dnsLeakCheckButton.Click += async (_, _) => await RunDnsLeakCheckFromSettingsAsync();

        int row = host.RowCount;
        host.RowCount = row + 1;
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.Controls.Add(_dnsLeakCheckButton, 0, row);
    }

    private void AddUpdateCheckAction()
    {
        if (tabUpdater.Controls.OfType<TableLayoutPanel>().FirstOrDefault() is not { } host)
            return;

        var section = new GroupBox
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
            Margin = new Padding(0, Dp(5), Dp(10), Dp(5)),
        };

        _settingsUpdateButton = new Button
        {
            AutoSize = true,
            Text = Strings.Menu_CheckForUpdates,
            Margin = new Padding(0, Dp(2), 0, Dp(2)),
        };
        _settingsUpdateButton.Click += async (_, _) => await CheckUpdatesFromSettingsAsync();

        content.Controls.Add(_currentVersionLabel, 0, 0);
        content.Controls.Add(_settingsUpdateButton, 1, 0);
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
        if (_dnsLeakCheckButton != null)
            _dnsLeakCheckButton.Text = Strings.DnsLeak_Menu;
        if (_settingsUpdateButton != null)
            _settingsUpdateButton.Text = Strings.Menu_CheckForUpdates;
        if (_currentVersionLabel != null)
            _currentVersionLabel.Text = $"{Strings.About_Version} {VersionHelper.GetCurrentVersion()}";
    }

    private async Task RunDnsLeakCheckFromSettingsAsync()
    {
        if (_dnsLeakCheckButton == null || !_dnsLeakCheckButton.Enabled)
            return;

        _dnsLeakCheckButton.Enabled = false;
        using var cancellation = new CancellationTokenSource();
        using var progress = new DnsLeakProgressDialog(() => cancellation.Cancel());
        progress.Shown += async (_, _) =>
        {
            try
            {
                var result = await DnsLeakChecker.RunAsync(txtDnsBlacklist.Text, cancellation.Token);
                if (progress.IsDisposed)
                    return;

                progress.Finished = true;
                progress.Close();
                using var resultDialog = new DnsLeakResultDialog(result);
                resultDialog.ShowDialog(this);
            }
            catch (OperationCanceledException)
            {
                if (!progress.IsDisposed)
                {
                    progress.Finished = true;
                    progress.Close();
                }
            }
            catch (Exception ex)
            {
                if (!progress.IsDisposed)
                {
                    progress.Finished = true;
                    progress.Close();
                    MessageBox.Show(this, ex.Message, Strings.Title_Error,
                        MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            }
        };

        progress.ShowDialog(this);
        if (_dnsLeakCheckButton != null && !_dnsLeakCheckButton.IsDisposed)
            _dnsLeakCheckButton.Enabled = true;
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
