using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Shared.Lang;
using Shared.Utils;

/// <summary>
/// Windows counterpart of the macOS Settings / floating DNS leak check:
/// load the selected test URL in WebView2 (system proxy / PAC) and scrape the page text.
/// Compact layout (≤ 640×480), macOS-like result banner height (~82px), buttons on the right.
/// </summary>
internal sealed class DnsLeakWebDialog : Form
{
    private readonly WebView2 _web = new() { Dock = DockStyle.Fill };
    private readonly Panel _runningPanel = new();
    private readonly Label _runningLabel = new();
    private readonly Label _urlLabel = new();
    private readonly ProgressBar _bar = new() { Style = ProgressBarStyle.Marquee };
    private readonly Panel _resultBanner = new();
    private readonly Label _resultTitle = new();
    private readonly Label _resultSummary = new();
    private readonly Label _resultBlacklist = new();
    private readonly Panel _webHost = new();
    private readonly FlowLayoutPanel _buttons = new();
    private readonly Button _openBrowser = new();
    private readonly Button _cancel = new();
    private readonly Button _close = new();
    private readonly Button _rerun = new();

    private CancellationTokenSource? _timeoutCts;
    private bool _finished;
    private bool _navigating;
    private int _scrapeGeneration;

    public DnsLeakChecker.Result? Result { get; private set; }

    private int Dp(int logical) => LogicalToDeviceUnits(logical);

    public DnsLeakWebDialog()
    {
        Text = Localization.Get("DnsLeak_Title");
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.Sizable;
        MinimizeBox = false;
        MaximizeBox = false;
        ShowInTaskbar = false;
        AutoScaleMode = AutoScaleMode.Dpi;
        // Compact: similar to macOS check dialog (~500×340–420)
        ClientSize = new Size(Dp(520), Dp(400));
        MinimumSize = new Size(Dp(420), Dp(320));
        MaximumSize = new Size(Dp(640), Dp(480));

        var root = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 3,
            Padding = new Padding(Dp(12)),
            TabIndex = 0,
        };
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        BuildRunningHeader();
        BuildResultBanner();
        BuildWebHost();
        BuildButtons();

        var header = new Panel { Dock = DockStyle.Top, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink };
        _runningPanel.Dock = DockStyle.Top;
        _resultBanner.Dock = DockStyle.Top;
        header.Controls.Add(_resultBanner);
        header.Controls.Add(_runningPanel);

        header.TabIndex = 0;
        root.Controls.Add(header, 0, 0);
        _webHost.TabIndex = 1;
        root.Controls.Add(_webHost, 0, 1);
        _buttons.TabIndex = 2;
        root.Controls.Add(_buttons, 0, 2);
        Controls.Add(root);

        CancelButton = _cancel;
        AcceptButton = _close;
        UiFont.ApplyTo(this);

        Shown += async (_, _) => await StartAsync();
        FormClosed += (_, _) =>
        {
            _timeoutCts?.Cancel();
            try { _web.Dispose(); } catch { /* ignore */ }
        };
    }

    private void BuildRunningHeader()
    {
        // Compact status strip while loading
        _runningPanel.Height = Dp(56);
        _runningPanel.Padding = new Padding(0, 0, 0, Dp(8));

        _runningLabel.Text = Localization.Get("DnsLeak_Running");
        _runningLabel.AutoSize = false;
        _runningLabel.SetBounds(0, 0, Dp(480), Dp(18));

        _urlLabel.Text = AppSettings.DnsLeakTestUrl;
        _urlLabel.AutoSize = false;
        _urlLabel.ForeColor = SystemColors.GrayText;
        _urlLabel.SetBounds(0, Dp(18), Dp(480), Dp(16));

        _bar.SetBounds(0, Dp(38), Dp(480), Dp(10));
        _bar.Anchor = AnchorStyles.Left | AnchorStyles.Right | AnchorStyles.Top;

        _runningPanel.Controls.Add(_runningLabel);
        _runningPanel.Controls.Add(_urlLabel);
        _runningPanel.Controls.Add(_bar);
        _runningPanel.Resize += (_, _) =>
        {
            int w = Math.Max(40, _runningPanel.ClientSize.Width);
            _runningLabel.Width = w;
            _urlLabel.Width = w;
            _bar.Width = w;
        };
    }

    private void BuildResultBanner()
    {
        // macOS resultBanner height ≈ 82px with padding 12
        _resultBanner.Visible = false;
        _resultBanner.Height = Dp(82);
        _resultBanner.Padding = new Padding(Dp(12), Dp(10), Dp(12), Dp(10));
        _resultBanner.Margin = new Padding(0, 0, 0, Dp(8));

        _resultTitle.AutoSize = false;
        _resultTitle.Font = new Font(Font.FontFamily, Font.Size + 1f, FontStyle.Bold);
        _resultTitle.SetBounds(Dp(12), Dp(10), Dp(460), Dp(20));

        _resultSummary.AutoSize = false;
        _resultSummary.SetBounds(Dp(12), Dp(32), Dp(460), Dp(20));

        _resultBlacklist.AutoSize = false;
        _resultBlacklist.ForeColor = SystemColors.GrayText;
        _resultBlacklist.SetBounds(Dp(12), Dp(54), Dp(460), Dp(16));

        _resultBanner.Controls.Add(_resultTitle);
        _resultBanner.Controls.Add(_resultSummary);
        _resultBanner.Controls.Add(_resultBlacklist);
        _resultBanner.Resize += (_, _) =>
        {
            int w = Math.Max(40, _resultBanner.ClientSize.Width - Dp(24));
            _resultTitle.Width = w;
            _resultSummary.Width = w;
            _resultBlacklist.Width = w;
        };
    }

    private void BuildWebHost()
    {
        _webHost.Dock = DockStyle.Fill;
        _webHost.Padding = new Padding(0, 0, 0, Dp(8));
        _webHost.BorderStyle = BorderStyle.FixedSingle;
        _web.Dock = DockStyle.Fill;
        _webHost.Controls.Add(_web);
    }

    private void BuildButtons()
    {
        // All controls on the right (macOS places OK/Cancel on the trailing edge)
        _buttons.Dock = DockStyle.Fill;
        _buttons.AutoSize = true;
        _buttons.FlowDirection = FlowDirection.RightToLeft;
        _buttons.WrapContents = false;
        _buttons.Padding = new Padding(0, Dp(4), 0, 0);

        _close.Text = Localization.Get("DnsLeak_Close");
        _close.AutoSize = true;
        _close.TabIndex = 3;
        _close.MinimumSize = new Size(Dp(88), 0);
        _close.Margin = new Padding(Dp(6), 0, 0, 0);
        _close.Enabled = false;
        _close.Click += (_, _) => Close();

        _cancel.Text = Localization.Get("Button_Cancel");
        _cancel.AutoSize = true;
        _cancel.TabIndex = 2;
        _cancel.MinimumSize = new Size(Dp(88), 0);
        _cancel.Margin = new Padding(Dp(6), 0, 0, 0);
        _cancel.Click += (_, _) => { CancelCheck(); Close(); };

        _openBrowser.Text = Localization.Get("DnsLeak_OpenInteractive");
        _openBrowser.AutoSize = true;
        _openBrowser.TabIndex = 0;
        _openBrowser.MinimumSize = new Size(Dp(140), 0);
        _openBrowser.Margin = new Padding(Dp(6), 0, 0, 0);
        _openBrowser.Click += (_, _) => DnsLeakChecker.OpenInteractiveTest();

        _rerun.Text = Localization.Get("DnsLeak_RunAgain");
        _rerun.AutoSize = true;
        _rerun.TabIndex = 1;
        _rerun.Margin = new Padding(Dp(6), 0, 0, 0);
        _rerun.Visible = false;
        _rerun.Click += async (_, _) => await RerunAsync();

        // RightToLeft → visual order left-to-right: Open | Run Again | Cancel | Close
        _buttons.Controls.Add(_close);
        _buttons.Controls.Add(_rerun);
        _buttons.Controls.Add(_cancel);
        _buttons.Controls.Add(_openBrowser);
    }

    private async Task StartAsync()
    {
        string url = AppSettings.DnsLeakTestUrl?.Trim() ?? "";
        if (url.Length == 0 || !Uri.TryCreate(url, UriKind.Absolute, out var uri)
            || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            Finish(failed: true,
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), "invalid URL"),
                detail: url);
            return;
        }

        // Prefer the same API engines as automated checks when available.
        var site = DnsLeakSites.FindByUrl(url);
        if (site is { Engine: not DnsLeakEngine.None })
        {
            try
            {
                var api = await DnsLeakChecker.RunAsync();
                if (api.Ran)
                {
                    Finish(failed: false, leak: api.PossibleLeak, summary: api.Summary, detail: api.Detail,
                        matched: api.MatchedTerms);
                    return;
                }
                // Incomplete API result → fall through to WebView scrape for non-API confirmation path
                // only when the selected site had an API; still report inconclusive rather than scrape
                // a different site's page shape incorrectly.
                Finish(failed: true, summary: api.Summary, detail: api.Detail);
                return;
            }
            catch (Exception ex)
            {
                Finish(failed: true,
                    summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), ex.Message),
                    detail: url);
                return;
            }
        }

        try
        {
            string userData = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "ProxyManagerApp", "WebView2");
            Directory.CreateDirectory(userData);
            var env = await CoreWebView2Environment.CreateAsync(userDataFolder: userData);
            await _web.EnsureCoreWebView2Async(env);
        }
        catch (Exception ex)
        {
            Finish(failed: true,
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), ex.Message),
                detail: Localization.Get("DnsLeak_Detail_OpenBrowser") + Environment.NewLine + ex.Message);
            return;
        }

        _web.CoreWebView2.Settings.AreDefaultContextMenusEnabled = false;
        _web.CoreWebView2.Settings.AreDevToolsEnabled = false;
        _web.NavigationCompleted += OnNavigationCompleted;

        var timeoutCts = new CancellationTokenSource();
        _timeoutCts = timeoutCts;
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(TimeSpan.FromSeconds(45), timeoutCts.Token);
                if (!_finished)
                    BeginInvoke(() => Finish(failed: true,
                        summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), "timed out"),
                        detail: url));
            }
            catch (OperationCanceledException) { }
        });

        _navigating = true;
        _web.CoreWebView2.Navigate(url);
    }

    private async void OnNavigationCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs e)
    {
        if (_finished || !_navigating) return;
        if (!e.IsSuccess)
        {
            Finish(failed: true,
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), e.WebErrorStatus.ToString()),
                detail: AppSettings.DnsLeakTestUrl);
            return;
        }

        int gen = ++_scrapeGeneration;
        try { await Task.Delay(2500); } catch { return; }
        if (_finished || gen != _scrapeGeneration) return;

        try
        {
            string json = await _web.CoreWebView2.ExecuteScriptAsync(
                "document.body ? document.body.innerText : ''");
            string text = System.Text.Json.JsonSerializer.Deserialize<string>(json) ?? "";
            var (leak, matched) = MatchPageText(text, AppSettings.DnsLeakBlacklist);
            string siteName = DnsLeakSites.TextForUrl(AppSettings.DnsLeakTestUrl);
            string summary = leak
                ? string.Format(Localization.Get("DnsLeak_Summary_Leak_Format"), string.Join(", ", matched))
                : Localization.Get("DnsLeak_Summary_Clear");
            string detail = siteName + Environment.NewLine
                + (matched.Count > 0 ? string.Join(", ", matched) + Environment.NewLine : "")
                + (text.Length > 4000 ? text[..4000] + "…" : text);
            Finish(failed: false, leak: leak, summary: summary, detail: detail, matched: matched);
        }
        catch (Exception ex)
        {
            Finish(failed: true,
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), ex.Message),
                detail: AppSettings.DnsLeakTestUrl);
        }
    }

    private void CancelCheck()
    {
        _timeoutCts?.Cancel();
        _scrapeGeneration++;
        _finished = true;
        try { _web.CoreWebView2?.Stop(); } catch { /* ignore */ }
    }

    private void Finish(bool failed, string summary, string detail, bool leak = false, IReadOnlyList<string>? matched = null)
    {
        if (_finished && Result != null) return;
        _finished = true;
        _navigating = false;
        _timeoutCts?.Cancel();

        _runningPanel.Visible = false;
        _cancel.Visible = false;
        _cancel.Enabled = false;
        _close.Enabled = true;

        var terms = (AppSettings.DnsLeakBlacklist ?? "")
            .Split(new[] { ',', ';', ' ' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();

        Result = new DnsLeakChecker.Result
        {
            Ran = !failed,
            PossibleLeak = !failed && leak,
            Summary = summary,
            Detail = detail,
            BlacklistUsed = string.Join(", ", terms),
            MatchedTerms = matched ?? Array.Empty<string>(),
        };
        string outcome = failed ? "failed" : (leak ? "leak" : "clear");
        AppSettings.RecordDnsLeakCheck(outcome, "manual", summary, detail);
        if (failed || leak)
            DnsLeakScheduler.NotifyPrivacyAbnormal(
                failed ? Localization.Get("DnsLeak_Title") : Localization.Get("DnsLeak_LeakTitle"), summary);

        Color accent = failed
            ? Color.FromArgb(180, 110, 0)
            : leak ? Color.FromArgb(180, 35, 35) : Color.FromArgb(0, 120, 60);
        Color background = failed
            ? Color.FromArgb(255, 247, 224)
            : leak ? Color.FromArgb(255, 235, 235) : Color.FromArgb(230, 247, 237);
        string title = failed
            ? Localization.Get("DnsLeak_FailedTitle")
            : leak ? Localization.Get("DnsLeak_LeakTitle") : Localization.Get("DnsLeak_ClearTitle");

        _resultBanner.BackColor = background;
        _resultTitle.Text = title;
        _resultTitle.ForeColor = accent;
        _resultSummary.Text = summary;
        _resultBlacklist.Text = Localization.Get("DnsLeak_Blacklist") + ": " + Result.BlacklistUsed;
        _resultBanner.Visible = true;
        _rerun.Visible = true;
    }

    private async Task RerunAsync()
    {
        if (!_finished) return;
        _timeoutCts?.Cancel();
        _scrapeGeneration++;
        _finished = false;
        Result = null;
        _resultBanner.Visible = false;
        _runningPanel.Visible = true;
        _rerun.Visible = false;
        _cancel.Visible = true;
        _cancel.Enabled = true;
        _close.Enabled = false;
        _urlLabel.Text = AppSettings.DnsLeakTestUrl;

        var site = DnsLeakSites.FindByUrl(AppSettings.DnsLeakTestUrl);
        if (site is { Engine: not DnsLeakEngine.None })
        {
            try
            {
                var api = await DnsLeakChecker.RunAsync();
                if (api.Ran)
                    Finish(failed: false, leak: api.PossibleLeak, summary: api.Summary, detail: api.Detail,
                        matched: api.MatchedTerms);
                else
                    Finish(failed: true, summary: api.Summary, detail: api.Detail);
            }
            catch (Exception ex)
            {
                Finish(failed: true,
                    summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), ex.Message),
                    detail: AppSettings.DnsLeakTestUrl);
            }
            return;
        }

        if (_web.CoreWebView2 == null) return;
        _navigating = true;
        var timeoutCts = new CancellationTokenSource();
        _timeoutCts = timeoutCts;
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(TimeSpan.FromSeconds(45), timeoutCts.Token);
                if (!_finished && IsHandleCreated)
                    BeginInvoke(() => Finish(failed: true,
                        summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), "timed out"),
                        detail: AppSettings.DnsLeakTestUrl));
            }
            catch (OperationCanceledException) { }
        });
        _web.CoreWebView2.Navigate(AppSettings.DnsLeakTestUrl);
        await Task.CompletedTask;
    }

    private static (bool Leak, IReadOnlyList<string> Matched) MatchPageText(string pageText, string? blacklist)
        => DnsLeakChecker.MatchPageText(pageText, blacklist);

}
