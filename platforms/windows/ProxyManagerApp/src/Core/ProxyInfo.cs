using System.Net;
using System.Net.NetworkInformation;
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

    public static string? DetectLocalManualProxy(string? proxyServer, IEnumerable<IPAddress>? localAddresses = null)
    {
        if (string.IsNullOrWhiteSpace(proxyServer))
            return null;

        var addresses = (localAddresses ?? GetLocalAddresses())
            .Append(IPAddress.Loopback)
            .Append(IPAddress.IPv6Loopback)
            .ToArray();
        var matches = new List<string>();
        foreach (var entry in proxyServer.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            int separator = entry.IndexOf('=');
            string endpoint = separator >= 0 ? entry[(separator + 1)..].Trim() : entry;
            if (TryGetHost(endpoint, out var host) && IsLocalProxyHost(host, addresses))
                matches.Add(entry);
        }

        return matches.Count == 0 ? null : string.Join("; ", matches.Distinct(StringComparer.OrdinalIgnoreCase));
    }

    private static IEnumerable<IPAddress> GetLocalAddresses()
    {
        var addresses = new List<IPAddress>();
        try
        {
            foreach (var adapter in NetworkInterface.GetAllNetworkInterfaces())
            {
                try
                {
                    addresses.AddRange(adapter.GetIPProperties().UnicastAddresses.Select(a => a.Address));
                }
                catch (NetworkInformationException ex)
                {
                    Warn($"Unable to read local addresses for network interface {adapter.Name}: {ex.Message}");
                }
            }
        }
        catch (NetworkInformationException ex)
        {
            Warn($"Unable to enumerate local network interfaces: {ex.Message}");
        }
        return addresses;
    }

    private static bool IsLocalProxyHost(string host, IReadOnlyCollection<IPAddress> localAddresses)
    {
        string normalized = host.Trim().Trim('[', ']').TrimEnd('.').ToLowerInvariant();
        if (normalized == "localhost" || normalized.EndsWith(".localhost", StringComparison.Ordinal))
            return true;
        if (!IPAddress.TryParse(normalized, out var address))
            return false;
        return IPAddress.IsLoopback(address)
               || localAddresses.Any(local =>
                   local.AddressFamily == address.AddressFamily
                   && local.GetAddressBytes().SequenceEqual(address.GetAddressBytes()));
    }

    private static bool TryGetHost(string endpoint, out string host)
    {
        endpoint = endpoint.Trim();
        if (Uri.TryCreate(endpoint, UriKind.Absolute, out var uri) && !string.IsNullOrWhiteSpace(uri.Host))
        {
            host = uri.Host;
            return true;
        }

        if (endpoint.StartsWith("[", StringComparison.Ordinal))
        {
            int close = endpoint.IndexOf(']');
            if (close > 1 && (close == endpoint.Length - 1 || endpoint[close + 1] == ':'))
            {
                host = endpoint[1..close];
                return true;
            }
        }

        if (IPAddress.TryParse(endpoint, out _))
        {
            host = endpoint;
            return true;
        }

        int colon = endpoint.LastIndexOf(':');
        if (colon > 0 && endpoint.IndexOf(':') == colon)
        {
            host = endpoint[..colon].Trim();
            return host.Length > 0;
        }

        host = endpoint;
        return host.Length > 0 && !host.Any(char.IsWhiteSpace);
    }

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
