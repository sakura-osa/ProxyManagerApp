using System.Diagnostics;
using Markdig;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Shared.Lang;
using Shared.Update;
using Shared.Utils;
using static Shared.Logging.Logger;


public partial class UpdateDialog : Form, ILanguageAware
{
    private readonly UpdateCheckResult _result;
    private readonly string bootstrapperUrl = "https://go.microsoft.com/fwlink/p/?LinkId=2124703";
    private string? _pendingMarkdown;
    private bool _webViewReady;
    private string? _changelogNotes;
    private string? _latestNotes;

    // Match UiFont preference for HTML content inside WebView2
    private static string WebFontFamily =>
        "'Microsoft YaHei UI','Microsoft YaHei','微软雅黑','Noto Sans SC','Segoe UI',Tahoma,sans-serif";

    public UpdateDialog(UpdateCheckResult result)
    {
        InitializeComponent();
        _result = result;
        UiFont.ApplyTo(this);
        LanguageManager.Register(this);

        chkAuto.Checked = UpdaterSettings.AutoCheckEnabled;
        StartPosition = FormStartPosition.CenterParent;
        _latestNotes = result.ReleaseNotes;
        _changelogNotes = UpdateUtils.GetReleaseNotes();

        Debug("[UpdateDialog] LatestVersion: " + result.LatestVersion);
        Debug("[UpdateDialog] ReleaseNotes: " + result.ReleaseNotes);
        Debug("[UpdateDialog] ChangelogNotes: " + _changelogNotes);

        ApplyLanguage();
    }

    public void ApplyLanguage()
    {
        this.Text = Strings.Update_DialogTitle;
        chkSkip.Text = Strings.Update_SkipThisVersion;
        chkAuto.Text = Strings.Update_EnableAutoCheck;
        btnUpdate.Text = Strings.Update_UpdateNow;
        btnConfirm.Text = Strings.Button_OK;
        lblCurrentVersion.Text = $"{Strings.About_Version} {_result.CurrentVersion}";
        lblVersion.Text = string.Format(Localization.Get("Update_NewReleaseFormat"), _result.LatestVersion);
        if (_webViewReady && !string.IsNullOrEmpty(_latestNotes))
            RenderMarkdownSplit(_latestNotes, _changelogNotes ?? "");
    }

    protected override async void OnShown(EventArgs e)
    {
        base.OnShown(e);

        await InitMarkdownViewAsyncWithFallback();

        _webViewReady = true;

        if (!string.IsNullOrEmpty(_latestNotes))
        {
            RenderMarkdownSplit(_latestNotes, _changelogNotes!);
            _pendingMarkdown = null;
        }
    }

    private async Task InitMarkdownViewAsyncWithFallback()
    {
        var baseDir = AppContext.BaseDirectory;

        var appName = "ProxyPacUpdater";
        var userDataDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            appName,
            "WebView2"
        );

        var runtimeDir = Path.Combine(baseDir, "WebView2");
        Debug("[UpdateDialog] WebView2 Runtime Dir: " + runtimeDir);
        Debug("[UpdateDialog] WebView2 User Data Dir: " + userDataDir);

        CoreWebView2Environment env = null!;
        bool retry = false;

        try
        {
            env = await CoreWebView2Environment.CreateAsync(
                browserExecutableFolder: null,
                userDataFolder: userDataDir
            );
        }
        catch
        {
            retry = true;
        }

        if (env == null || retry)
        {
            var result = MessageBox.Show(
                Strings.Msg_WebView2_Dependency,
                Strings.Title_WebView2,
                MessageBoxButtons.OK,
                MessageBoxIcon.Information
            );

            if (result == DialogResult.OK)
            {
                string installerUrl = bootstrapperUrl;
                string localInstaller = Path.Combine(baseDir, "MicrosoftEdgeWebview2Setup.exe");

                if (!File.Exists(localInstaller))
                {
                    try
                    {
                        using var client = new HttpClient();
                        var data = await client.GetByteArrayAsync(installerUrl);
                        await File.WriteAllBytesAsync(localInstaller, data);
                    }
                    catch (Exception ex)
                    {
                        MessageBox.Show(string.Format(Strings.Msg_WebView2_DownloadFailed_Format, ex.Message));
                        return;
                    }
                }

                try
                {
                    var proc = Process.Start(new ProcessStartInfo
                    {
                        FileName = localInstaller,
                        UseShellExecute = true
                    });

                    if (proc != null)
                        await proc.WaitForExitAsync();

                    env = await CoreWebView2Environment.CreateAsync(
                        browserExecutableFolder: null,
                        userDataFolder: userDataDir
                    );
                }
                catch (Exception ex)
                {
                    MessageBox.Show(string.Format(Strings.Msg_WebView2_LaunchFailed_Format, ex.Message));
                    return;
                }
            }
            else
            {
                return;
            }
        }

        await notesView.EnsureCoreWebView2Async(env);

        var s = notesView.CoreWebView2.Settings;
        s.IsStatusBarEnabled = false;
        s.AreDefaultContextMenusEnabled = false;
        s.IsZoomControlEnabled = false;

        Debug("[UpdateDialog] WebView2 initialization complete.");
    }

    private void RenderMarkdownSplit(
        string latestReleaseNotes,
        string changelogMarkdown)
    {
        var pipeline = new MarkdownPipelineBuilder()
            .UseAdvancedExtensions()
            .Build();

        string latestHtml = Markdown.ToHtml(latestReleaseNotes, pipeline);
        string changelogHtml = Markdown.ToHtml(changelogMarkdown, pipeline);

        string html = $@"
<!DOCTYPE html>
<html>
<head>
<meta charset='utf-8'>
<style>
body {{
    font-family: {WebFontFamily};
    font-size: 9.5pt;
    margin: 0;
    padding: 8px;
    background: white;
    color: #2f2e2e;
}}

.latest-notes {{
    color: #005a9e;
    font-size: 9.5pt;
}}

.latest-notes h3 {{
    color: #003a70;
    font-size: 11pt;
}}

.latest-notes li {{
    color: #004f8b;
    font-size: 10pt;
}}
.notice {{
    background-color: #f09383;
    border: 1px solid #383835;
    padding: 10px;
    margin-bottom: 15px;
    border-radius: 4px;
    font-weight: bold;
    font-size: 11pt;
}}
.notice-changelog {{
    background-color: #c1b6b6;
    border: 1px solid #383835;
    padding: 10px;
    margin-bottom: 15px;
    border-radius: 4px;
    font-weight: bold;
    font-size: 11pt;
}}

hr {{
    border: none;
    border-top: 1px solid #ddd;
    margin: 12px 0;
}}
</style>
</head>
<body>
<div class='notice'>
{string.Format(Localization.Get("Update_NewReleaseNoticeFormat"), _result.LatestVersion)}
</div>

<div class='latest-notes'>
{latestHtml}
</div>

<hr/>
<div class='notice-changelog'>
{Localization.Get("Update_EarlierReleases")}
</div>

{changelogHtml}

</body>
</html>";

        notesView.NavigateToString(html);
    }

    private void RenderMarkdown(string markdown)
    {
        if (!_webViewReady)
        {
            _pendingMarkdown = markdown;
            return;
        }

        string htmlBody = Markdown.ToHtml(markdown);

        string html = $@"
<html>
<head>
<meta charset='utf-8'>
<style>
body {{
    font-family: {WebFontFamily};
    font-size: 9pt;
    margin: 0;
    padding: 8px;
}}
</style>
</head>
<body>
{htmlBody}
</body>
</html>";

        notesView.NavigateToString(html);
    }

    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        StartPosition = FormStartPosition.CenterScreen;
    }

    private void chkAuto_CheckedChanged(object sender, EventArgs e)
    {
        UpdaterSettings.AutoCheckEnabled = chkAuto.Checked;
    }

    private void chkSkip_CheckedChanged(object sender, EventArgs e)
    {
        if (chkSkip.Checked)
            UpdaterSettings.SkipVersion = _result.LatestVersion;
    }

    private void btnRestart_Click(object sender, EventArgs e)
    {
        Application.Exit();
    }

    private void btnExit_Click(object sender, EventArgs e)
    {
        Application.Exit();
    }

    private async void btnUpdate_Click(object sender, EventArgs e)
    {
        btnUpdate.Enabled = false;
        btnConfirm.Enabled = false;

        var cts = new CancellationTokenSource();
        using var progressDialog = new ProgressDialog();

        progressDialog.FormClosing += (_, e) =>
        {
            if (e.CloseReason == CloseReason.UserClosing)
                cts.Cancel();
        };

        var progress = new Progress<UpdateProgress>(p => progressDialog.UpdateProgress(p));

        var worker = Task.Run(async () =>
        {
            try
            {
                string _targetExe = VersionHelper.GetTargetExePath();
                await UpdateService.UpgradeAsync(_targetExe, _result, progress, cts.Token, startAfterUpdate: false);
                return (Exception?)null;
            }
            catch (OperationCanceledException oc)
            {
                return oc;
            }
            catch (Exception ex)
            {
                return ex;
            }
            finally
            {
                try
                {
                    if (!progressDialog.IsDisposed && progressDialog.IsHandleCreated)
                        progressDialog.Invoke((Action)(() => progressDialog.Close()));
                }
                catch { }
            }
        });

        progressDialog.ShowDialog(this);

        Exception? workerEx = null;
        try
        {
            workerEx = await worker.ConfigureAwait(true);
        }
        catch (Exception ex)
        {
            workerEx = ex;
        }

        if (workerEx == null)
        {
            var res = MessageBox.Show(
                Strings.Msg_Update_Completed_AskRestart,
                Strings.Title_Update,
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Information
            );

            if (res == DialogResult.Yes)
            {
                try
                {
                    var target = VersionHelper.GetTargetExePath();
                    Process.Start(new ProcessStartInfo { FileName = target, UseShellExecute = true });
                }
                catch (Exception ex)
                {
                    MessageBox.Show(string.Format(Strings.Msg_Update_RestartFailed_Format, ex.Message), Strings.Title_Update, MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            }

            Application.Exit();
            return;
        }
        else if (workerEx is OperationCanceledException)
        {
            MessageBox.Show(
                Strings.Msg_Update_Canceled,
                Strings.Title_Update,
                MessageBoxButtons.OK,
                MessageBoxIcon.Information
            );
        }
        else
        {
            MessageBox.Show(
                string.Format(Strings.Msg_Update_Failed_Format, workerEx.Message),
                Strings.Title_Update,
                MessageBoxButtons.OK,
                MessageBoxIcon.Error
            );
        }

        Close();
    }

    [Obsolete]
    protected override void OnClosed(EventArgs e)
    {
        LanguageManager.Unregister(this);
        base.OnClosed(e);
    }

}
