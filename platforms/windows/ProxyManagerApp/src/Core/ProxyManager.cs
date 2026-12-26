using System.Runtime.InteropServices;
using System.Net;
using Microsoft.Win32;
using Shared.Lang;
using Shared.Settings;
using Shared.Utils;
using static Shared.Logging.Logger;

/// <summary>
/// Applies a ProxyProfile to the system (PAC or Manual) and shared BypassDomains.
/// </summary>
public static class ProxyManager
{
    private const string KeyPath = @"Software\Microsoft\Windows\CurrentVersion\Internet Settings";
    private const int INTERNET_OPTION_SETTINGS_CHANGED = 39;
    private const int INTERNET_OPTION_REFRESH = 37;

    [DllImport("wininet.dll", SetLastError = true)]
    private static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int lpdwBufferLength);

    private static int _generation;


    /// <summary>ProxyEnable is REG_DWORD; GetValue may box it as int (common) or long.</summary>
    private static bool IsProxyEnableOn(object? value) =>
        value is int i && i == 1
        || value is long l && l == 1
        || value is uint ui && ui == 1
        || (value is not null && int.TryParse(value.ToString(), out var n) && n == 1);

    private sealed record RegistrySnapshot(
        string? AutoConfigUrl,
        object? ProxyEnable,
        object? ProxyServer,
        object? ProxyOverride);

    public static void ApplyProfile(ProxyProfile profile, ProxyMode? preferred = null)
    {
        var invalid = ProfileValidator.Validate(profile);
        if (invalid != null)
            throw new InvalidOperationException(string.Format(Localization.Get("Msg_ProfileInvalidFormat"), profile?.Name, invalid));

        var mode = profile.ResolveMode(preferred);
        Info($"ApplyProfile: name={profile.Name}, preferred={preferred}, resolved={mode}, pac={profile.PacUrl}, manual={profile.ManualProxy}");
        if (mode == ProxyMode.Pac)
            ApplyPac(profile);
        else
            ApplyManual(profile);
    }

    private static string CurrentBypass() =>
        BypassDefaults.ToOverrideString(ConfigManager.Current.BypassDomains);

    private static void ApplyPac(ProxyProfile profile)
    {
        string pacUrl = profile.EndpointFor(ProxyMode.Pac);
        string bypass = CurrentBypass();
        int gen = Interlocked.Increment(ref _generation);

        var before = ReadRaw();
        try
        {
            WriteRegistryPac(pacUrl, bypass);
            var after = ReadRaw();
            if (!string.Equals(after.AutoConfigUrl, pacUrl, StringComparison.Ordinal))
                throw new InvalidOperationException(Localization.Get("Msg_PacRegistryMismatch"));
        }
        catch
        {
            TryRestore(before);
            NotifyProxySettingsChanged();
            throw;
        }

        if (!WinInetProxyUtils.SetPacUrl(pacUrl, bypass))
            Warn($"WinInet SetPacUrl returned false for {pacUrl}; registry was written anyway");

        NotifyProxySettingsChanged();
        Info($"PAC enabled: {profile.Name} ({pacUrl})");
        RunWinHttpAndDns(gen, profile, bypassList: bypass);
    }

    private static void ApplyManual(ProxyProfile profile)
    {
        string endpoint = profile.EndpointFor(ProxyMode.Manual);
        if (string.IsNullOrWhiteSpace(endpoint))
            throw new InvalidOperationException(Localization.Get("Msg_ManualProxyRegistryMismatch"));

        string bypass = CurrentBypass();
        if (bypass.IndexOf("<local>", StringComparison.OrdinalIgnoreCase) < 0)
            bypass = string.IsNullOrEmpty(bypass) ? "<local>" : bypass + ";<local>";

        int gen = Interlocked.Increment(ref _generation);
        var before = ReadRaw();

        try
        {
            // 1) Apply through WinINet; continue to the registry fallback if the native call fails.
            bool winInetOk;
            try
            {
                winInetOk = WinInetProxyUtils.SetManualProxy(endpoint, bypass);
            }
            catch (Exception ex)
            {
                Exception("WinInet SetManualProxy failed; continuing with registry fallback", ex);
                winInetOk = false;
            }

            if (!winInetOk)
                Warn($"WinInet SetManualProxy failed for {endpoint}; applying registry fallback");

            // 2) Keep the standard per-user proxy values synchronized.
            WriteRegistryManual(endpoint, bypass);

            // 3) Notify once
            NotifyProxySettingsChanged();

            var after = ReadRaw();
            bool registryOk = IsProxyEnableOn(after.ProxyEnable)
                              && ManualServerMatches(after.ProxyServer as string, endpoint);
            if (!registryOk)
            {
                throw new InvalidOperationException(
                    $"{Localization.Get("Msg_ManualProxyRegistryMismatch")} (server={after.ProxyServer}, enable={after.ProxyEnable}, expected={endpoint})");
            }

            Info($"Manual proxy enabled: {profile.Name} ({endpoint}) winInetOk={winInetOk} server={after.ProxyServer}");
        }
        catch
        {
            TryRestore(before);
            NotifyProxySettingsChanged();
            throw;
        }

        RunWinHttpAndDns(gen, profile, forceWinHttp: endpoint, bypassList: bypass);
    }

    public static void Disable()
    {
        int gen = Interlocked.Increment(ref _generation);

        var before = ReadRaw();
        try
        {
            ClearRegistry();
            var after = ReadRaw();
            if (!string.IsNullOrWhiteSpace(after.AutoConfigUrl))
                throw new InvalidOperationException(Localization.Get("Msg_PacRegistryNotCleared"));
            if (IsProxyEnableOn(after.ProxyEnable))
                throw new InvalidOperationException(Localization.Get("Msg_ProxyEnableRegistryNotCleared"));
        }
        catch
        {
            TryRestore(before);
            NotifyProxySettingsChanged();
            throw;
        }

        if (!WinInetProxyUtils.ClearProxy())
            Warn("WinInet ClearProxy returned false; registry was cleared anyway");

        NotifyProxySettingsChanged();
        Info("Proxy disabled (PAC + manual cleared)");

        RunBackground(gen, "WinHTTP/DNS reset", () =>
        {
            NetshRunner.Run("winhttp reset proxy");
            if (gen != Volatile.Read(ref _generation)) return;
            DnsManager.Restore();
        });
    }

    private static RegistrySnapshot ReadRaw()
    {
        using var key = Registry.CurrentUser.OpenSubKey(KeyPath);
        return new RegistrySnapshot(
            key?.GetValue("AutoConfigURL") as string,
            key?.GetValue("ProxyEnable"),
            key?.GetValue("ProxyServer"),
            key?.GetValue("ProxyOverride"));
    }

    private static void WriteRegistryPac(string pacUrl, string bypass)
    {
        using var key = Registry.CurrentUser.CreateSubKey(KeyPath, writable: true)
                        ?? throw new InvalidOperationException(Localization.Get("Msg_InternetSettingsRegistryUnavailable"));
        key.SetValue("AutoConfigURL", pacUrl, RegistryValueKind.String);
        key.SetValue("ProxyEnable", 0, RegistryValueKind.DWord);
        key.SetValue("ProxyOverride", bypass, RegistryValueKind.String);
    }

    private static void WriteRegistryManual(string hostPort, string bypass)
    {
        if (string.IsNullOrWhiteSpace(hostPort))
            throw new InvalidOperationException(Localization.Get("Msg_ManualProxyRegistryMismatch"));

        string server = hostPort.Trim();
        // Normalize "host:port" only (strip accidental schemes)
        if (server.Contains("://", StringComparison.Ordinal))
        {
            if (Uri.TryCreate(server, UriKind.Absolute, out var u) && !string.IsNullOrEmpty(u.Host))
                server = u.IsDefaultPort ? u.Host : $"{u.Host}:{u.Port}";
        }

        using var key = Registry.CurrentUser.CreateSubKey(KeyPath, writable: true)
                        ?? throw new InvalidOperationException(Localization.Get("Msg_InternetSettingsRegistryUnavailable"));

        // Remove PAC URL entirely (empty string can leave Settings in a mixed state)
        try { key.DeleteValue("AutoConfigURL"); } catch { /* missing */ }

        key.SetValue("ProxyServer", server, RegistryValueKind.String);
        key.SetValue("ProxyOverride", bypass ?? "", RegistryValueKind.String);
        key.SetValue("ProxyEnable", 1, RegistryValueKind.DWord);
        key.Flush();
    }

    private static void ClearRegistry()
    {
        using var key = Registry.CurrentUser.CreateSubKey(KeyPath, writable: true)
                        ?? throw new InvalidOperationException(Localization.Get("Msg_InternetSettingsRegistryUnavailable"));
        key.DeleteValue("AutoConfigURL", throwOnMissingValue: false);
        key.SetValue("AutoConfigURL", "", RegistryValueKind.String);
        key.SetValue("ProxyEnable", 0, RegistryValueKind.DWord);
        key.DeleteValue("ProxyServer", throwOnMissingValue: false);
        key.SetValue("ProxyServer", "", RegistryValueKind.String);
    }

    private static void TryRestore(RegistrySnapshot s)
    {
        try
        {
            using var key = Registry.CurrentUser.CreateSubKey(KeyPath, writable: true);
            if (key == null) return;

            if (s.AutoConfigUrl == null) key.DeleteValue("AutoConfigURL", throwOnMissingValue: false);
            else key.SetValue("AutoConfigURL", s.AutoConfigUrl, RegistryValueKind.String);

            if (s.ProxyEnable is int i) key.SetValue("ProxyEnable", i, RegistryValueKind.DWord);
            else if (s.ProxyEnable is long ll) key.SetValue("ProxyEnable", (int)ll, RegistryValueKind.DWord);
            if (s.ProxyServer is string ps) key.SetValue("ProxyServer", ps, RegistryValueKind.String);
            else if (s.ProxyServer == null) key.DeleteValue("ProxyServer", throwOnMissingValue: false);
            if (s.ProxyOverride is string po) key.SetValue("ProxyOverride", po, RegistryValueKind.String);
            else if (s.ProxyOverride == null) key.DeleteValue("ProxyOverride", throwOnMissingValue: false);
            Warn("Registry restored to its previous state after a failed change.");
        }
        catch (Exception ex) { Exception("TryRestore", ex); }
    }

    private static bool ManualServerMatches(string? registryValue, string expectedHostPort)
    {
        if (string.IsNullOrWhiteSpace(registryValue))
            return false;
        if (string.Equals(registryValue.Trim(), expectedHostPort.Trim(), StringComparison.OrdinalIgnoreCase))
            return true;
        return registryValue.Contains(expectedHostPort, StringComparison.OrdinalIgnoreCase);
    }

    private static void NotifyProxySettingsChanged()
    {
        try
        {
            InternetSetOption(IntPtr.Zero, INTERNET_OPTION_SETTINGS_CHANGED, IntPtr.Zero, 0);
            InternetSetOption(IntPtr.Zero, INTERNET_OPTION_REFRESH, IntPtr.Zero, 0);
        }
        catch (Exception ex) { Exception("NotifyProxySettingsChanged", ex); }
    }

    private static void RunWinHttpAndDns(
        int gen,
        ProxyProfile profile,
        string? forceWinHttp = null,
        string? bypassList = null)
    {
        string bypass = bypassList ?? CurrentBypass();
        RunBackground(gen, "WinHTTP/DNS apply", () =>
        {
            string? winHttp = !string.IsNullOrWhiteSpace(profile.WinHttpProxy)
                ? profile.WinHttpProxy.Trim()
                : forceWinHttp;

            if (!string.IsNullOrWhiteSpace(winHttp))
            {
                // netsh: proxy-server=host:port bypass-list=a;b;c
                string bl = bypass.Replace("\"", "");
                NetshRunner.Run($"winhttp set proxy proxy-server=\"{winHttp}\" bypass-list=\"{bl}\"");
            }
            else
                NetshRunner.Run("winhttp import proxy source=ie");

            if (gen != Volatile.Read(ref _generation)) return;
            // Apply the profile's DNS (settings → proxies) on every eligible active physical adapter.
            // Prefer the explicit Dns field; otherwise derive from a manual proxy host when it is an IP.
            string? dns = profile.Dns?.Trim();
            if (string.IsNullOrWhiteSpace(dns))
            {
                var defaults = ProfileValidator.GetManualProxyDefaults(profile.ManualProxy);
                dns = defaults.Dns;
            }
            if (!string.IsNullOrWhiteSpace(dns))
                DnsManager.Apply(dns);
        });
    }

    private static void RunBackground(int generation, string what, Action work)
    {
        _ = Task.Run(() =>
        {
            try
            {
                if (generation != Volatile.Read(ref _generation)) return;
                work();
            }
            catch (Exception ex) { Exception(what, ex); }
        });
    }
}
