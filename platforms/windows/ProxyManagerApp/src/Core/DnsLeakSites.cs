using Shared.Settings;

/// <summary>How a DNS leak test site can be driven without a browser.</summary>
public enum DnsLeakEngine
{
    /// <summary>No usable API: the page is only opened in the browser.</summary>
    None,
    /// <summary>bash.ws: GET /id, resolve N.{id}.bash.ws, GET /dnsleak/test/{id}?json.</summary>
    BashWs,
    /// <summary>dnscheck.tools: watch wss://ws.dnscheck.tools/watch/{id}, resolve names containing {id}.</summary>
    DnsCheckTools,
    /// <summary>ipleak.net: GET https://{40 chars}.ipleak.net/dnsdetect/ returns the resolver that asked.</summary>
    IpLeak,
}

public sealed record DnsLeakSite(string Name, string Url, DnsLeakEngine Engine);

/// <summary>Catalog behind the "Test URL" drop-down. The stored setting stays a plain URL.</summary>
public static class DnsLeakSites
{
    public static readonly IReadOnlyList<DnsLeakSite> All = new[]
    {
        new DnsLeakSite("BrowserLeaks", "https://browserleaks.com/dns", DnsLeakEngine.None),
        new DnsLeakSite("ipleak.net", "https://ipleak.net/", DnsLeakEngine.IpLeak),
        new DnsLeakSite("dnscheck.tools", "https://dnscheck.tools/", DnsLeakEngine.DnsCheckTools),
        new DnsLeakSite("DNSLeakTest.com", "https://www.dnsleaktest.com/", DnsLeakEngine.None),
        new DnsLeakSite("dnsleaktest.org", "https://dnsleaktest.org/dns-leak-test", DnsLeakEngine.None),
        new DnsLeakSite("DNSLeak.com", "https://dnsleak.com/", DnsLeakEngine.None),
        new DnsLeakSite("bash.ws", "https://bash.ws/dnsleak", DnsLeakEngine.BashWs),
    };

    private static string Normalize(string? url) => (url ?? "").Trim().TrimEnd('/').ToLowerInvariant();

    public static DnsLeakSite? FindByUrl(string? url)
    {
        string n = Normalize(url);
        return n.Length == 0 ? null : All.FirstOrDefault(s => Normalize(s.Url) == n);
    }

    /// <summary>Drop-down text for a stored URL: the site name, or the URL itself when it is a custom one.</summary>
    public static string TextForUrl(string? url) => FindByUrl(url)?.Name ?? (url ?? "").Trim();

    /// <summary>Stored URL for the drop-down text: a site name maps to its URL, anything else is a custom URL.</summary>
    public static string UrlForText(string? text)
    {
        string t = (text ?? "").Trim();
        var site = All.FirstOrDefault(s => s.Name.Equals(t, StringComparison.OrdinalIgnoreCase));
        return site?.Url ?? t;
    }

    /// <summary>
    /// Sites the automated (scheduled / on-switch / API) check tries, in order:
    /// the selected Test URL when it has an API engine, then the other API-backed sites.
    /// BrowserLeaks / DNSLeakTest.com / etc. have <see cref="DnsLeakEngine.None"/> and are
    /// only usable via the interactive browser dialog — they never appear here alone.
    /// When <paramref name="preferProxyCompatible"/> is true (system proxy active), ipleak is
    /// omitted entirely: its direct path observes the system resolver and disagrees with
    /// browser/proxy traffic (false leak when system DNS is a local forwarder).
    /// Matches macOS DnsLeakSites.quickCheckOrder.
    /// </summary>
    public static IReadOnlyList<DnsLeakSite> QuickCheckOrder(bool preferProxyCompatible = true)
    {
        var order = new List<DnsLeakSite>();
        var selected = FindByUrl(AppSettings.DnsLeakTestUrl);
        if (selected is { Engine: not DnsLeakEngine.None })
        {
            if (!(preferProxyCompatible && selected.Engine == DnsLeakEngine.IpLeak))
                order.Add(selected);
        }

        // Proxy-compatible engines only when a system proxy is active; never fall back to ipleak.
        var engines = preferProxyCompatible
            ? new[] { DnsLeakEngine.BashWs, DnsLeakEngine.DnsCheckTools }
            : new[] { DnsLeakEngine.BashWs, DnsLeakEngine.DnsCheckTools, DnsLeakEngine.IpLeak };
        foreach (var engine in engines)
        {
            if (order.Any(s => s.Engine == engine))
                continue;
            var site = All.FirstOrDefault(s => s.Engine == engine);
            if (site != null)
                order.Add(site);
        }
        return order;
    }
}
