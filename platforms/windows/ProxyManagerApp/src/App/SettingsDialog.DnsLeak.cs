using Microsoft.Web.WebView2.Core;
using Shared.Lang;
using Shared.Settings;
using Shared.Utils;

/// <summary>
/// Settings → DNS Leak interactive check (macOS DNSLeakTab parity):
/// load the selected test URL in an embedded WebView2 and scrape page text against the blacklist.
/// </summary>
public partial class SettingsDialog
{
    private async Task EnsureDnsWebViewReadyAsync()
    {
        if (_dnsWeb == null || _dnsWebReady || IsDisposed)
            return;

        try
        {
            string userData = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "ProxyManagerApp", "WebView2");
            Directory.CreateDirectory(userData);
            var env = await CoreWebView2Environment.CreateAsync(userDataFolder: userData);
            await _dnsWeb.EnsureCoreWebView2Async(env);
            _dnsWeb.CoreWebView2.Settings.AreDefaultContextMenusEnabled = false;
            _dnsWeb.CoreWebView2.Settings.AreDevToolsEnabled = false;
            _dnsWeb.NavigationCompleted += OnDnsNavigationCompleted;
            _dnsWebReady = true;
        }
        catch
        {
            // WebView2 runtime may be missing; Run will surface the error.
            _dnsWebReady = false;
        }
    }

    private async Task RunDnsLeakInteractiveFromSettingsAsync()
    {
        if (_dnsRunButton == null || _dnsTestRunning || IsDisposed)
            return;

        string url = DnsLeakSites.UrlForText(cmbDnsTestUrl.Text).Trim();
        if (url.Length == 0)
            url = (AppSettings.DnsLeakTestUrl ?? "").Trim();

        if (url.Length == 0 || !Uri.TryCreate(url, UriKind.Absolute, out var uri)
            || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            ShowDnsResult(
                failed: true,
                leak: false,
                title: Localization.Get("DnsLeak_FailedTitle"),
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), "invalid URL"),
                matched: Array.Empty<string>());
            return;
        }

        // Persist the values the user is testing so tray/dialog checks stay aligned.
        AppSettings.DnsLeakTestUrl = url;
        AppSettings.DnsLeakBlacklist = txtDnsBlacklist.Text.Trim();

        SetDnsPageExpanded(true);
        SetDnsTestRunning(true);
        ShowDnsResult(
            failed: false,
            leak: false,
            title: Localization.Get("DnsLeak_Running"),
            summary: url,
            matched: Array.Empty<string>(),
            running: true);

        await EnsureDnsWebViewReadyAsync();
        if (!_dnsWebReady || _dnsWeb?.CoreWebView2 == null)
        {
            SetDnsTestRunning(false);
            ShowDnsResult(
                failed: true,
                leak: false,
                title: Localization.Get("DnsLeak_FailedTitle"),
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"),
                    Localization.Get("Msg_WebView2_Dependency")),
                matched: Array.Empty<string>());
            return;
        }

        _dnsTimeoutCts?.Cancel();
        _dnsTimeoutCts = new CancellationTokenSource();
        var timeoutToken = _dnsTimeoutCts.Token;
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(TimeSpan.FromSeconds(45), timeoutToken);
                if (!timeoutToken.IsCancellationRequested && _dnsTestRunning)
                {
                    BeginInvoke(() =>
                    {
                        if (!_dnsTestRunning) return;
                        CancelDnsLeakInteractiveFromSettings();
                        ShowDnsResult(
                            failed: true,
                            leak: false,
                            title: Localization.Get("DnsLeak_FailedTitle"),
                            summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), "timed out"),
                            matched: Array.Empty<string>());
                    });
                }
            }
            catch (OperationCanceledException) { }
        });

        try
        {
            _dnsScrapeGeneration++;
            _dnsWeb.CoreWebView2.Navigate(url);
        }
        catch (Exception ex)
        {
            SetDnsTestRunning(false);
            ShowDnsResult(
                failed: true,
                leak: false,
                title: Localization.Get("DnsLeak_FailedTitle"),
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), ex.Message),
                matched: Array.Empty<string>());
        }
    }

    private void CancelDnsLeakInteractiveFromSettings()
    {
        bool wasRunning = _dnsTestRunning;
        _dnsTimeoutCts?.Cancel();
        _dnsScrapeGeneration++;
        try { _dnsWeb?.CoreWebView2?.Stop(); } catch { /* ignore */ }
        SetDnsTestRunning(false);
        if (wasRunning)
        {
            ShowDnsResult(
                failed: true,
                leak: false,
                title: Localization.Get("DnsLeak_FailedTitle"),
                summary: Localization.Get("Button_Cancel"),
                matched: Array.Empty<string>());
        }
    }

    private async void OnDnsNavigationCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs e)
    {
        if (!_dnsTestRunning || IsDisposed || _dnsWeb?.CoreWebView2 == null)
            return;

        if (!e.IsSuccess)
        {
            SetDnsTestRunning(false);
            ShowDnsResult(
                failed: true,
                leak: false,
                title: Localization.Get("DnsLeak_FailedTitle"),
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), e.WebErrorStatus.ToString()),
                matched: Array.Empty<string>());
            return;
        }

        int gen = ++_dnsScrapeGeneration;
        try { await Task.Delay(2500); } catch { return; }
        if (!_dnsTestRunning || gen != _dnsScrapeGeneration || IsDisposed)
            return;

        try
        {
            string json = await _dnsWeb.CoreWebView2.ExecuteScriptAsync(
                "document.body ? document.body.innerText : ''");
            string text = System.Text.Json.JsonSerializer.Deserialize<string>(json) ?? "";
            var (leak, matched) = DnsLeakChecker.MatchPageText(text, txtDnsBlacklist.Text);
            string siteName = DnsLeakSites.TextForUrl(DnsLeakSites.UrlForText(cmbDnsTestUrl.Text));
            string summary = leak
                ? string.Format(Localization.Get("DnsLeak_Summary_Leak_Format"), string.Join(", ", matched))
                : Localization.Get("DnsLeak_Summary_Clear");

            SetDnsTestRunning(false);
            ShowDnsResult(
                failed: false,
                leak: leak,
                title: leak
                    ? Localization.Get("DnsLeak_LeakTitle")
                    : Localization.Get("DnsLeak_ClearTitle"),
                summary: siteName + " — " + summary,
                matched: matched);
        }
        catch (Exception ex)
        {
            SetDnsTestRunning(false);
            ShowDnsResult(
                failed: true,
                leak: false,
                title: Localization.Get("DnsLeak_FailedTitle"),
                summary: string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), ex.Message),
                matched: Array.Empty<string>());
        }
    }

    private void SetDnsTestRunning(bool running)
    {
        _dnsTestRunning = running;
        if (_dnsRunButton != null)
            _dnsRunButton.Enabled = !running;
        if (_dnsCancelButton != null)
        {
            _dnsCancelButton.Visible = running;
            _dnsCancelButton.Enabled = running;
        }
        if (_dnsProgress != null)
            _dnsProgress.Visible = running;
        if (_dnsOpenBrowserButton != null)
            _dnsOpenBrowserButton.Enabled = true;
    }

    private void ShowDnsResult(
        bool failed,
        bool leak,
        string title,
        string summary,
        IReadOnlyList<string> matched,
        bool running = false)
    {
        if (_dnsResultBanner == null || _dnsResultTitle == null || _dnsResultSummary == null || _dnsResultMatched == null)
            return;

        Color accent = running
            ? SystemColors.ControlText
            : failed
                ? Color.FromArgb(180, 110, 0)
                : leak ? Color.FromArgb(180, 35, 35) : Color.FromArgb(0, 120, 60);
        Color background = running
            ? SystemColors.Control
            : failed
                ? Color.FromArgb(255, 247, 224)
                : leak ? Color.FromArgb(255, 235, 235) : Color.FromArgb(230, 247, 237);

        _dnsResultBanner.BackColor = background;
        _dnsResultTitle.Text = title;
        _dnsResultTitle.ForeColor = accent;
        _dnsResultSummary.Text = summary;
        _dnsResultSummary.ForeColor = SystemColors.ControlText;

        if (!running && matched.Count > 0)
        {
            _dnsResultMatched.Text = string.Format(
                Localization.Get("DnsLeak_Matched_Format"),
                string.Join(", ", matched));
            _dnsResultMatched.Visible = true;
        }
        else
        {
            string bl = txtDnsBlacklist.Text.Trim();
            if (bl.Length == 0)
                bl = DnsLeakChecker.DefaultBlacklist;
            _dnsResultMatched.Text = Localization.Get("DnsLeak_Blacklist") + ": " + bl;
            _dnsResultMatched.ForeColor = SystemColors.GrayText;
            _dnsResultMatched.Visible = !running;
        }

        _dnsResultBanner.Visible = true;
    }
}
