using Microsoft.Win32;

public static class RegistryUtils
{
    private const string KeyPath = @"Software\Microsoft\Windows\CurrentVersion\Internet Settings";

    /// <summary>True when a PAC AutoConfigURL is set (non-empty).</summary>
    public static bool IsPacConfigured(out string? pacUrl)
    {
        pacUrl = null;
        using var key = Registry.CurrentUser.OpenSubKey(KeyPath, writable: false);
        if (key == null) return false;
        var autoConfigUrl = key.GetValue("AutoConfigURL") as string;
        if (string.IsNullOrWhiteSpace(autoConfigUrl)) return false;
        pacUrl = autoConfigUrl;
        return true;
    }

    /// <summary>True when PAC is set or manual ProxyEnable is on.</summary>
    public static bool IsProxyConfigured(out string? pacUrl, out string? proxyServer, out bool manualEnabled)
    {
        pacUrl = null;
        proxyServer = null;
        manualEnabled = false;

        using var key = Registry.CurrentUser.OpenSubKey(KeyPath, writable: false);
        if (key == null) return false;

        pacUrl = key.GetValue("AutoConfigURL") as string;
        proxyServer = key.GetValue("ProxyServer") as string;
        // REG_DWORD may box as int or long depending on runtime / prior writers
        var pe = key.GetValue("ProxyEnable");
        manualEnabled = pe is int i && i == 1
            || pe is long l && l == 1
            || (pe is not null && int.TryParse(pe.ToString(), out var n) && n == 1);

        bool hasPac = !string.IsNullOrWhiteSpace(pacUrl);
        return hasPac || manualEnabled;
    }

    public static string? GetCurrentPacUrl()
    {
        using var key = Registry.CurrentUser.OpenSubKey(KeyPath, writable: false);
        return key?.GetValue("AutoConfigURL") as string;
    }
}
