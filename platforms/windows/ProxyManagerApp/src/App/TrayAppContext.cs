using Shared.Lang;
using System.Diagnostics;
using System.Reflection;
using Shared.IPC;
using Shared.Settings;
using Shared.Proxy;
using Shared.Update;
using Shared.Utils;
using static Shared.Logging.Logger;

public partial class TrayAppContext : ApplicationContext
{
    private readonly AppCommandRouter _router;
    private readonly IAppViewAdapter view;
    private string? lastPacUrl;
    private string? lastExternalProxyNotificationKey;

    private readonly Control _ui = new();
    private readonly RegistryWatcher _registryWatcher = new();
    private readonly System.Windows.Forms.Timer _registryDebounce = new() { Interval = 250 };
    private readonly System.Windows.Forms.Timer _stableTimer = new() { Interval = 10_000 };
    /// <summary>Poll schedule every 15 minutes so daily/weekly/monthly checks fire without restart.</summary>
    // Auto-update uses UpdateUtils one-shot timer (exact schedule). Keep a slow backup poll.
    private readonly System.Windows.Forms.Timer _updateScheduleTimer = new() { Interval = 60 * 60 * 1000 }; // 1h backup

    private int _toggleBusy;
    private DetailsDialog? _openDetailsDialog;
    private int _checkUpdateBusy;

    private void UiPost(Action action)
    {
        try
        {
            if (_ui.IsHandleCreated && !_ui.IsDisposed)
                _ui.BeginInvoke(action);
        }
        catch (Exception ex) { Exception("UiPost", ex); }
    }

    public TrayAppContext()
    {
        _ = _ui.Handle;
        view = new TrayAndFloatingAdapter();

        view.ShowAboutRequested += ShowAboutDialog;
        view.ToggleEnablePacRequested += ToggleEnablePac;
        view.ToggleAlwaysOnTopRequested += ToggleAlwaysOnTop;
        view.ToggleFloatingRequested += ToggleFloating;
        view.ToggleAutoCheckRequested += ToggleAutoCheck;
        view.DefaultProfileSelected += SelectProfileAsync;
        view.DisablePacRequested += () => SwitchAsync(false);
        view.SettingsRequested += ShowSettingsDialog;
        view.PrivacySettingsRequested += () => ShowSettingsDialog(openPrivacy: true);
        view.ExitRequested += ExitThread;
        view.ShowDetailsRequested += ShowDetails;
        view.CheckUpdateRequested += CheckUpdate;
        view.DnsLeakCheckRequested += RunDnsLeakCheck;
        view.SaveExternalAsProfileRequested += SaveExternalAsProfile;

        view.RebuildProfiles(ProxyProfileManager.Profiles);

        if (UpdaterSettings.AutoUpdate)
            LaunchUpdater(forceShow: false);

        UpdateUtils.RescheduleAutoCheck();
        _updateScheduleTimer.Tick += (_, _) => UpdateUtils.RescheduleAutoCheck();
        _updateScheduleTimer.Start();

        AlignRegAndConf();
        ApplyAllOptionsFromSettings();
        DnsLeakScheduler.Initialize(view);
        RefreshStatusFromSystem();
        ProcessPendingDeepLink();
        StartBackgroundWatchers();
        ShowStartupNotices();

        _router = new AppCommandRouter(
            this,
            checkUpdate: () => UiPost(CheckUpdate),
            autoUpdate: () => LaunchUpdater(forceShow: false),
            updateAvailable: () => UiPost(() => view.ShowNotification(
                Localization.Get("Notification_UpdateAvailable"), Localization.Get("Notification_NewUpdate"))),
            updateNotAvailable: () => UiPost(() => view.ShowNotification(
                Localization.Get("Notification_Update"), Localization.Get("Notification_AlreadyCurrent"))),
            exit: () => UiPost(() => { view.Dispose(); ExitThread(); })
        );
    }

    private bool dnsLeakRunning;

    /// <summary>
    /// True when the system is using any proxy path the DNS leak test can exercise:
    /// an app profile, an external PAC/manual proxy, or WPAD/auto-detect.
    /// </summary>
    private static bool IsSystemProxyActiveForDnsLeak()
    {
        if (AppSettings.EnablePac)
            return true;
        var snap = ProxyInfo.Read();
        if (snap.State is PacState.Enabled or PacState.Manual or PacState.Mixed)
            return true;
        if (snap.AutoDetectRaw)
            return true;
        return RegistryUtils.IsProxyConfigured(out _, out _, out _)
            || ProxyInfo.DetectExternalProxy(snap) != null;
    }

    private void RunDnsLeakCheck()
    {
        // Allow DNS leak checks while an external system proxy (manual/PAC/WPAD) is live —
        // the embedded WebView2 uses the system proxy, which is what we want to test.
        if (!IsSystemProxyActiveForDnsLeak())
        {
            var open = MessageBox.Show(
                view.DialogOwner,
                Localization.Get("DnsLeak_NoProxyPrompt") + "\n\n" + Localization.Get("DnsLeak_OpenInteractive"),
                Localization.Get("DnsLeak_Title"),
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Information);
            if (open == DialogResult.Yes)
                DnsLeakChecker.OpenInteractiveTest();
            return;
        }

        if (dnsLeakRunning)
        {
            view.BringOpenDialogToFront();
            return;
        }
        dnsLeakRunning = true;
        var web = new DnsLeakWebDialog();
        web.FormClosed += (_, _) => dnsLeakRunning = false;
        try
        {
            // Same approach as macOS Settings / floating: load selected URL via embedded browser
            // (WebView2 uses the system proxy / PAC) and scrape the page.
            view.ShowWindow(web);
        }
        catch
        {
            dnsLeakRunning = false;
            web.Dispose();
            throw;
        }
    }

    /// <summary>
    /// Persist the live external system proxy as a normal profile (Windows parity with macOS).
    /// </summary>
    private void SaveExternalAsProfile()
    {
        try
        {
            var snap = ProxyInfo.Read();
            var external = ProxyInfo.DetectExternalProxy(snap);
            if (external == null)
            {
                view.ShowNotification(
                    Localization.Get("ExternalProxy_DetectedTitle"),
                    Localization.Get("ExternalProxy_SaveFailed"));
                return;
            }

            bool hasPac = !string.IsNullOrWhiteSpace(snap.PacUrl)
                && !snap.PacUrl.Contains("WPAD", StringComparison.OrdinalIgnoreCase);
            bool hasManual = snap.ProxyEnableRaw && !string.IsNullOrWhiteSpace(snap.ProxyServer);
            if (!hasPac && !hasManual)
            {
                // WPAD-only: no concrete URL/endpoint to store.
                view.ShowNotification(
                    Localization.Get("ExternalProxy_DetectedTitle"),
                    Localization.Get("ExternalProxy_SaveFailed"));
                return;
            }

            string baseName = hasPac && hasManual
                ? "External Auto"
                : hasPac
                    ? "External PAC"
                    : $"External {snap.ProxyServer!.Trim()}";
            string name = baseName;
            int n = 2;
            while (ProxyProfileManager.Profiles.Values.Any(p =>
                       p.Name.Equals(name, StringComparison.OrdinalIgnoreCase)))
            {
                name = $"{baseName} ({n})";
                n++;
            }

            int idNum = 1;
            string id;
            do
            {
                id = $"external_{idNum}";
                idNum++;
            } while (ProxyProfileManager.Profiles.ContainsKey(id));

            var profile = new ProxyProfile
            {
                Name = name,
                PacUrl = hasPac ? snap.PacUrl!.Trim() : "",
                ManualProxy = hasManual
                    ? (snap.ProxyServer!.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                        .Select(e =>
                        {
                            int sep = e.IndexOf('=');
                            return (sep >= 0 ? e[(sep + 1)..] : e).Trim();
                        })
                        .FirstOrDefault(e => e.Length > 0) ?? snap.ProxyServer!.Trim())
                    : "",
            };
            // Kind is derived by Normalize from PacUrl/ManualProxy.
            profile.Kind = hasPac ? ProxyProfile.KindPac : ProxyProfile.KindManual;

            ConfigManager.Mutate(cfg => cfg.Profiles[id] = profile);
            ConfigManager.Flush();
            Info($"Saved external proxy as profile: {id} {name}");
            view.ShowNotification(
                Localization.Get("ExternalProxy_DetectedTitle"),
                string.Format(Localization.Get("ExternalProxy_Saved"), name));
            view.RebuildProfiles(ProxyProfileManager.Profiles);
            RefreshStatusFromSystem();
        }
        catch (Exception ex)
        {
            Exception("SaveExternalAsProfile", ex);
            view.ShowNotification(
                Localization.Get("ExternalProxy_DetectedTitle"),
                Localization.Get("ExternalProxy_SaveFailed"));
        }
    }

    private void LaunchUpdater(bool forceShow)
    {
        string updaterPath = Path.Combine(AppContext.BaseDirectory, "ProxyPacUpdater.exe");
        if (!File.Exists(updaterPath))
        {
            Debug("Updater not found: " + updaterPath);
            return;
        }

        string mainExe = Path.Combine(AppContext.BaseDirectory, "ProxyManagerApp.exe");
        string version =
            Assembly.GetExecutingAssembly()
                .GetCustomAttribute<AssemblyInformationalVersionAttribute>()
                ?.InformationalVersion
            ?? "0.0.0";

        var args = $"--target \"{mainExe}\" --version {version}" + (forceShow ? " --force" : "");

        string updaterProcessName = Path.GetFileNameWithoutExtension(updaterPath);
        if (Process.GetProcessesByName(updaterProcessName).Any())
            return;

        var psi = new ProcessStartInfo
        {
            FileName = updaterPath,
            Arguments = args,
            UseShellExecute = true,
            WorkingDirectory = AppContext.BaseDirectory,
        };

        ConfigManager.SnapshotForUpgrade(version);
        Process.Start(psi);
    }

    private void StartBackgroundWatchers()
    {
        ConfigManager.Changed += () => UiPost(OnConfigReloaded);
        ConfigManager.ReloadFailed += msg => UiPost(() => view.ShowNotification(Localization.Get("Notification_Settings"), msg));
        ConfigManager.StartWatching();

        _registryDebounce.Tick += (_, _) =>
        {
            _registryDebounce.Stop();
            if (Volatile.Read(ref _toggleBusy) == 0)
                RefreshStatusFromSystem();
        };
        _registryWatcher.Changed += () => UiPost(() => { _registryDebounce.Stop(); _registryDebounce.Start(); });
        _registryWatcher.Start();

        _stableTimer.Tick += (_, _) =>
        {
            _stableTimer.Stop();
            ConfigManager.MarkStartedCleanly();
            DeleteOldBinary();
        };
        _stableTimer.Start();
    }

    private void OnConfigReloaded()
    {
        Info("config.json reloaded after an external change");
        view.RebuildProfiles(ProxyProfileManager.Profiles);
        ApplyAllOptionsFromSettings();
        RefreshStatusFromSystem();
        view.ShowNotification(
            Localization.Get("Notification_SettingsReloaded"),
            Localization.Get("Notification_ConfigReloaded"));
    }

    private void ShowStartupNotices()
    {
        var notices = ConfigManager.TakeNotices();
        if (notices.Count == 0) return;
        string text = string.Join("\n", notices);
        if (text.Length > 250) text = text[..247] + "...";
        view.ShowNotification(Localization.Get("Notification_Settings"), text);
    }

    private static void DeleteOldBinary()
    {
        try
        {
            string old = Path.Combine(AppContext.BaseDirectory, "ProxyManagerApp.old.exe");
            if (File.Exists(old)) File.Delete(old);
        }
        catch (Exception ex) { Warn($"Could not delete previous binary: {ex.Message}"); }
    }

    protected override void ExitThreadCore()
    {
        _registryWatcher.Dispose();
        _registryDebounce.Dispose();
        _stableTimer.Dispose();
        _updateScheduleTimer.Dispose();
        _router.Dispose();
        view.Dispose();
        ConfigManager.MarkStartedCleanly();
        ConfigManager.Flush();
        _ui.Dispose();
        base.ExitThreadCore();
    }

    private void AlignRegAndConf()
    {
        bool regEnabled = RegistryUtils.IsProxyConfigured(out var pacUrl, out var proxyServer, out _);
        bool confEnabled = AppSettings.EnablePac;

        if (string.IsNullOrWhiteSpace(pacUrl))
            pacUrl = WinInetProxyUtils.GetSystemPacUrl();

        string matchKey = !string.IsNullOrWhiteSpace(pacUrl) ? pacUrl! : (proxyServer ?? "");
        var matchMode = !string.IsNullOrWhiteSpace(pacUrl) ? ProxyMode.Pac : ProxyMode.Manual;

        if (regEnabled && !confEnabled)
        {
            string profileId = AppSettings.DefaultProfileId;
            if (!string.IsNullOrWhiteSpace(matchKey))
            {
                var matchedId = GetProfileIdByEndpoint(matchKey, matchMode);
                if (!string.IsNullOrEmpty(matchedId)) profileId = matchedId;
            }
            AppSettings.DefaultProfileId = profileId;
            AppSettings.EnablePac = true;
            view.ApplyEnablePac(true);
            return;
        }

        if (!regEnabled && confEnabled)
        {
            string profileId = AppSettings.DefaultProfileId;
            if (!string.IsNullOrWhiteSpace(matchKey))
            {
                var matchedId = GetProfileIdByEndpoint(matchKey, matchMode);
                if (!string.IsNullOrEmpty(matchedId)) profileId = matchedId;
            }
            AppSettings.DefaultProfileId = profileId;
            AppSettings.EnablePac = false;
            view.ApplyEnablePac(false);
            return;
        }

        if (!string.IsNullOrWhiteSpace(matchKey))
        {
            var profileId = GetProfileIdByEndpoint(matchKey, matchMode);
            if (!string.IsNullOrEmpty(profileId) &&
                !string.Equals(profileId, AppSettings.DefaultProfileId, StringComparison.Ordinal))
                AppSettings.DefaultProfileId = profileId;
        }
    }

    private string GetProfileIdByEndpoint(string endpoint, ProxyMode? mode = null) =>
        (mode is { } m
            ? ProxyProfileManager.FindIdByEndpoint(endpoint, m)
            : ProxyProfileManager.FindIdByEndpoint(endpoint)) ?? string.Empty;

    private string GetProfileIdByPacURL(string pacUrl) => GetProfileIdByEndpoint(pacUrl, ProxyMode.Pac);

    private void ApplyAllOptionsFromSettings()
    {
        view.ApplyEnablePac(AppSettings.EnablePac);
        view.ApplyAlwaysOnTop(AppSettings.AlwaysOnTop);
        view.ApplyFloatingVisible(AppSettings.ShowFloatingForm);
        view.ApplyAutoCheck(UpdaterSettings.AutoCheckEnabled);
        var profileId = AppSettings.DefaultProfileId;
        if (profileId != null) view.ApplyDefaultProfile(profileId, ProxyProfileManager.DefaultMode);
    }

    private void RefreshStatusFromSystem()
    {
        var snap = ProxyInfo.Read();
        bool regEnabled = snap.State is PacState.Enabled or PacState.Manual or PacState.Mixed;
        string? pacUrl = snap.PacUrl;
        if (string.IsNullOrWhiteSpace(pacUrl))
            pacUrl = WinInetProxyUtils.GetSystemPacUrl();

        if (AppSettings.EnablePac != regEnabled)
            AppSettings.EnablePac = regEnabled;

        string? matchKey = !string.IsNullOrWhiteSpace(pacUrl) ? pacUrl : snap.ProxyServer;
        if (regEnabled && !string.IsNullOrWhiteSpace(matchKey))
        {
            // The registry tells which mode is live, so the profile is matched against that mode's endpoint.
            var liveMode = !string.IsNullOrWhiteSpace(pacUrl) ? ProxyMode.Pac : ProxyMode.Manual;
            var matched = ProxyProfileManager.FindIdByEndpoint(matchKey, liveMode);
            if (!string.IsNullOrEmpty(matched))
            {
                AppSettings.DefaultProfileId = matched;
                AppSettings.DefaultProfileMode = liveMode;
            }
        }

        var profile = ProxyProfileManager.DefaultProfile;
        string? display = null;
        if (regEnabled)
        {
            display = !string.IsNullOrWhiteSpace(pacUrl)
                ? pacUrl
                : (snap.ProxyServer ?? profile?.EndpointFor(ProxyProfileManager.DefaultMode));
        }

        string? detectedManualProxy = snap.ProxyEnableRaw
            ? ProxyInfo.DetectLocalManualProxy(snap.ProxyServer)
            : null;
        var externalProxy = ProxyInfo.DetectExternalProxy(snap);
        if (externalProxy != null)
        {
            string notificationKey = $"{externalProxy.Type}|{externalProxy.Details}";
            if (!string.Equals(lastExternalProxyNotificationKey, notificationKey, StringComparison.Ordinal))
            {
                lastExternalProxyNotificationKey = notificationKey;
                view.ShowNotification(
                    Localization.Get("ExternalProxy_DetectedTitle"),
                    Localization.Get("ExternalProxy_DnsWarning"));
            }
        }
        else
        {
            lastExternalProxyNotificationKey = null;
        }

        bool manualIconContext = snap.State == PacState.Manual
            || (snap.State == PacState.Mixed
                && (detectedManualProxy != null || ProxyProfileManager.DefaultMode == ProxyMode.Manual))
            || ((snap.State is PacState.Disabled or PacState.Unknown)
                && ProxyProfileManager.DefaultMode == ProxyMode.Manual);
        var status = new ProxyStatus
        {
            PacUrl = display,
            State = snap.State,
            DetectedSystemManualProxy = externalProxy?.Type.Contains("MANUAL", StringComparison.OrdinalIgnoreCase) == true
                ? detectedManualProxy ?? snap.ProxyServer
                : null,
            ExternalProxyType = externalProxy?.Type,
            ExternalProxyDetails = externalProxy?.Details,
            UsesManualStateIcon = manualIconContext
        };

        if (lastPacUrl != null && lastPacUrl != status.PacUrl)
            view.ShowPacChanged(lastPacUrl, status.PacUrl);

        lastPacUrl = status.PacUrl;
        view.UpdateProxyStatus(status);
        view.ApplyEnablePac(regEnabled);
        if (!string.IsNullOrEmpty(AppSettings.DefaultProfileId))
            view.ApplyDefaultProfile(AppSettings.DefaultProfileId, ProxyProfileManager.DefaultMode);
    }

    private void RefreshStatus() => RefreshStatusFromSystem();

    private void ShowDetails()
    {
        if (_openDetailsDialog != null && !_openDetailsDialog.IsDisposed)
        {
            if (_openDetailsDialog.WindowState == FormWindowState.Minimized)
                _openDetailsDialog.WindowState = FormWindowState.Normal;
            _openDetailsDialog.Activate();
            _openDetailsDialog.BringToFront();
            view.BringOpenDialogToFront();
            return;
        }

        var dlg = new DetailsDialog();
        _openDetailsDialog = dlg;
        dlg.FormClosed += (_, _) =>
        {
            if (ReferenceEquals(_openDetailsDialog, dlg))
                _openDetailsDialog = null;
        };
        view.ShowWindow(dlg);
    }

    private void ToggleAutoCheck()
    {
        bool newValue = !UpdaterSettings.AutoCheckEnabled;
        UpdaterSettings.AutoCheckEnabled = newValue;
        UpdateUtils.RescheduleAutoCheck();
        DelayRefresh();
        view.ApplyAutoCheck(newValue);
        ApplyAllOptionsFromSettings();
    }

    private void ToggleEnablePac() => SwitchAsync(!AppSettings.EnablePac);

    private void SelectProfileAsync(string id, ProxyMode mode)
    {
        AppSettings.DefaultProfileId = id;
        AppSettings.DefaultProfileMode = mode;
        // Pass mode explicitly so Apply cannot fall back to NaturalMode (PAC) if settings lag.
        SwitchAsync(true, mode);
    }

    private async void SwitchAsync(bool desired, ProxyMode? forceMode = null)
    {
        if (Interlocked.CompareExchange(ref _toggleBusy, 1, 0) != 0)
            return;

        view.ApplyEnablePac(desired);
        var pendingMode = forceMode ?? ProxyProfileManager.DefaultMode;
        view.UpdateProxyStatus(new ProxyStatus
        {
            PacUrl = desired ? ProxyProfileManager.DefaultProfile?.EndpointFor(pendingMode) : null,
            State = desired
                ? (pendingMode == ProxyMode.Manual ? PacState.Manual : PacState.Enabled)
                : PacState.Disabled
        });

        string? error = null;
        try
        {
            // Capture mode for the worker thread — do not re-read AppSettings inside Task.Run.
            var modeForApply = forceMode ?? AppSettings.DefaultProfileMode;
            error = await Task.Run(() => desired ? EnablePacCore(modeForApply) : DisablePacCore());
        }
        catch (Exception ex)
        {
            Exception("ToggleEnablePac", ex);
            error = ex.Message;
        }
        finally
        {
            Interlocked.Exchange(ref _toggleBusy, 0);
        }

        // Always re-read system state so a failed apply (with automatic registry/DNS restore)
        // is reflected in the tray without an interactive recovery step.
        RefreshStatusFromSystem();

        if (error != null)
        {
            view.ShowNotification(Strings.Title_Error, error);
        }
        else
        {
            bool regEnabled = RegistryUtils.IsProxyConfigured(out _, out _, out _);
            if (regEnabled != desired)
            {
                view.ShowNotification(
                    Strings.Title_Error,
                    desired
                        ? Localization.Get("Msg_Switch_EnableFailed")
                        : Localization.Get("Msg_Switch_DisableFailed"));
                RefreshStatusFromSystem();
            }
            else if (desired)
            {
                // Background DNS leak check after a successful enable/switch (async, non-blocking).
                DnsLeakScheduler.OnProxySwitched();
            }
        }

        ApplyAllOptionsFromSettings();
    }

    private void EnablePac()
    {
        var err = EnablePacCore();
        if (err != null)
            MessageBox.Show(view.DialogOwner, err, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Error);
        RefreshStatusFromSystem();
        ApplyAllOptionsFromSettings();
    }

    private string? EnablePacCore(ProxyMode? preferredMode = null)
    {
        try
        {
            var profile = ProxyProfileManager.DefaultProfile;
            if (profile == null)
                return Localization.Get("Msg_NoProfileAvailable");

            var mode = preferredMode ?? AppSettings.DefaultProfileMode;
            try { ProxyManager.ApplyProfile(profile, mode); }
            catch (Exception ex)
            {
                Exception("Apply proxy failed", ex);
                return string.Format(Localization.Get("Msg_ApplyProxyFailed_Format"), ex.Message);
            }

            if (!RegistryUtils.IsProxyConfigured(out _, out _, out _))
            {
                AppSettings.EnablePac = false;
                return Localization.Get("Msg_Switch_StillDisabled");
            }

            AppSettings.EnablePac = true;
            // Non-blocking reachability probe (does not undo a successful apply).
            _ = Task.Run(async () =>
            {
                try
                {
                    var result = await ProxyReachability.CheckAsync(profile);
                    if (!result.Ok)
                    {
                        Warn($"Reachability failed for {profile.Name}: {result.Detail}");
                        try
                        {
                            view.ShowNotification(
                                Localization.Get("Reachability_Failed"),
                                string.IsNullOrEmpty(result.Detail) ? profile.Name : result.Detail);
                        }
                        catch { /* UI may be disposed */ }
                    }
                    else
                        Info($"Reachability OK for {profile.Name}");
                }
                catch (Exception ex)
                {
                    Debug($"Reachability check error: {ex.Message}");
                }
            });
            return null;
        }
        catch (Exception ex)
        {
            Exception("EnablePac failed", ex);
            AppSettings.EnablePac = false;
            return string.Format(Localization.Get("Msg_EnableProxyFailed_Format"), ex.Message);
        }
    }

    private void DisablePac()
    {
        var err = DisablePacCore();
        if (err != null)
            MessageBox.Show(view.DialogOwner, err, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Error);
        RefreshStatusFromSystem();
        ApplyAllOptionsFromSettings();
    }

    private string? DisablePacCore()
    {
        try
        {
            try { ProxyManager.Disable(); }
            catch (Exception ex)
            {
                Exception("Apply proxy failed", ex);
                return string.Format(Localization.Get("Msg_DisableProxyFailed_Format"), ex.Message);
            }

            if (RegistryUtils.IsProxyConfigured(out _, out _, out _))
            {
                AppSettings.EnablePac = true;
                return Localization.Get("Msg_Switch_StillEnabled");
            }

            AppSettings.EnablePac = false;
            return null;
        }
        catch (Exception ex)
        {
            Exception("DisablePac failed", ex);
            return string.Format(Localization.Get("Msg_DisableProxyFailed_Format"), ex.Message);
        }
    }


    private void ProcessPendingDeepLink()
    {
        var link = Program.PendingDeepLink;
        Program.PendingDeepLink = null;
        if (string.IsNullOrWhiteSpace(link))
            return;
        try
        {
            if (!Uri.TryCreate(link, UriKind.Absolute, out var uri) ||
                !uri.Scheme.Equals("proxymanager", StringComparison.OrdinalIgnoreCase))
                return;
            string host = (uri.Host ?? "").ToLowerInvariant();
            var segments = uri.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries);
            if (string.IsNullOrEmpty(host) && segments.Length > 0)
            {
                host = segments[0].ToLowerInvariant();
                segments = segments.Skip(1).ToArray();
            }
            switch (host)
            {
                case "enable":
                    var id = segments.FirstOrDefault();
                    if (!string.IsNullOrEmpty(id) && ProxyProfileManager.Profiles.ContainsKey(id))
                    {
                        AppSettings.DefaultProfileId = id;
                        EnablePac();
                    }
                    else
                        Warn($"Deep link enable: unknown proxy id {id}");
                    break;
                case "disable":
                    DisablePac();
                    break;
                case "toggle":
                    ToggleEnablePac();
                    break;
                default:
                    Debug($"Unhandled deep link: {link}");
                    break;
            }
        }
        catch (Exception ex)
        {
            Exception("ProcessPendingDeepLink", ex);
        }
    }

}