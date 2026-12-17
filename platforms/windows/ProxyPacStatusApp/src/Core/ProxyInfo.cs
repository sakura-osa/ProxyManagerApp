using Microsoft.Win32;
using static Shared.Logging.Logger;

public enum PacState
{
    Enabled,   // PAC only
    Manual,    // manual proxy only (ProxyEnable=1, no PAC)
    Disabled,
    Mixed,     // PAC + manual proxy both on
    Unknown,
}

public record ProxySnapshot(
    PacState State,
    string? PacUrl,
    string? ProxyServer,
    bool ProxyEnableRaw);

public static class ProxyInfo
{
    private const string KeyPath = @"Software\Microsoft\Windows\CurrentVersion\Internet Settings";

    public static ProxySnapshot Read()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(KeyPath);

            var pac = key?.GetValue("AutoConfigURL") as string;
            var proxyServer = key?.GetValue("ProxyServer") as string;
            var pe = key?.GetValue("ProxyEnable");
            var proxyEnable = pe is int i && i == 1
                || pe is long l && l == 1
                || (pe is not null && int.TryParse(pe.ToString(), out var n) && n == 1);
            bool hasPac = !string.IsNullOrWhiteSpace(pac);

            if (hasPac && proxyEnable)
                return new(PacState.Mixed, pac, proxyServer, proxyEnable);
            if (hasPac)
                return new(PacState.Enabled, pac, proxyServer, proxyEnable);
            if (proxyEnable)
                return new(PacState.Manual, null, proxyServer, proxyEnable);
            return new(PacState.Disabled, null, proxyServer, proxyEnable);
        }
        catch (Exception ex)
        {
            Exception("ProxyInfo.Read", ex);
            return new(PacState.Unknown, null, null, false);
        }
    }

    public static string GetPacDetails()
    {
        var s = Read();
        return $"PAC State : {s.State}\n"
            + $"PAC URL   : {s.PacUrl ?? "N/A"}\n"
            + $"ProxyServer: {s.ProxyServer ?? "N/A"}\n"
            + $"ProxyEnable (raw): {s.ProxyEnableRaw}";
    }

    public static ProxySnapshot GetProxySnapshot() => Read();
}
