using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Shared.Lang;
using Shared.Settings;
using static Shared.Logging.Logger;

/// <summary>
/// DNS leak check. A DNS leak test makes this machine resolve unique host names; the test site's authoritative
/// DNS server records which resolver asked, and that resolver is then compared with the country blacklist.
/// When a system proxy is active, bash.ws and dnscheck.tools trigger lookups the way a browser does
/// (short HTTP requests through the live system proxy/PAC) so the proxy performs DNS. When no proxy is
/// active, the system resolver is used. ipleak.net always uses a direct (proxy-free) path, matching macOS.
/// The site comes from the "Test URL" setting; sites without an API fall back to bash.ws for this quick check.
/// </summary>
public static class DnsLeakChecker
{
    public static string DefaultBlacklist { get; set; } = "cn, jp, china, japan";

    public sealed class Result
    {
        public bool Ran { get; init; }
        public bool PossibleLeak { get; init; }
        public string Summary { get; init; } = "";
        public string Detail { get; init; } = "";
        public string BlacklistUsed { get; init; } = "";
        public IReadOnlyList<string> MatchedTerms { get; init; } = Array.Empty<string>();
        public string BrowserLeaksUrl => AppSettings.DnsLeakTestUrl;
    }

    private sealed record Resolver(string Ip, string Country, string Org);

    /// <summary>
    /// Tries the selected site first, then the other API-backed sites, each limited to 15 s, so one unreachable
    /// service cannot make the whole check fail or hang. Cancelling <paramref name="ct"/> throws.
    /// </summary>
    public static async Task<Result> RunAsync(string? blacklist = null, CancellationToken ct = default)
    {
        string bl = string.IsNullOrWhiteSpace(blacklist) ? DefaultBlacklist : blacklist;
        var terms = bl
            .Split(new[] { ',', ';', ' ' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(t => t.Length > 0)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();

        // Omit ipleak while a system proxy is active (direct path = system DNS = false leak risk).
        bool preferProxyCompatible = GetLookupPath() != LookupPath.SystemDns;
        var sites = DnsLeakSites.QuickCheckOrder(preferProxyCompatible);
        if (sites.Count == 0)
        {
            string url = AppSettings.DnsLeakTestUrl;
            return new Result
            {
                Ran = false,
                PossibleLeak = false,
                BlacklistUsed = string.Join(", ", terms),
                Summary = string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"),
                    DnsLeakSites.TextForUrl(url) + " has no automated check; open the interactive test"),
                Detail = url + Environment.NewLine + Localization.Get("DnsLeak_Detail_OpenBrowser"),
            };
        }

        var failures = new List<string>();
        const int attemptsPerSite = 2; // first try + one retry for transient network/timeout errors
        foreach (var site in sites)
        {
            ct.ThrowIfCancellationRequested();
            Exception? siteError = null;
            for (int attempt = 1; attempt <= attemptsPerSite; attempt++)
            {
                ct.ThrowIfCancellationRequested();
                try
                {
                    using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                    cts.CancelAfter(TimeSpan.FromSeconds(15));

                    // Classification guard: a direct ipleak result is not valid evidence while a
                    // system proxy is active — it observes system DNS, not proxy-path traffic.
                    if (preferProxyCompatible && site.Engine == DnsLeakEngine.IpLeak)
                        throw new InvalidOperationException(
                            "ipleak.net direct path skipped while system proxy is active (not proxy-path evidence)");

                    List<Resolver> resolvers = site.Engine switch
                    {
                        DnsLeakEngine.DnsCheckTools => await DetectDnsCheckToolsAsync(cts.Token),
                        DnsLeakEngine.IpLeak => await DetectIpLeakAsync(cts.Token),
                        _ => await DetectBashWsAsync(cts.Token),
                    };
                    if (resolvers.Count == 0)
                        throw new InvalidOperationException("no DNS resolver was reported");

                    var matched = terms
                        .Where(t => resolvers.Any(r => TermMatches($"{r.Country} {r.Org}", t)))
                        .ToList();
                    bool leak = matched.Count > 0;
                    return new Result
                    {
                        Ran = true,
                        PossibleLeak = leak,
                        BlacklistUsed = string.Join(", ", terms),
                        MatchedTerms = matched,
                        Summary = leak
                            ? string.Format(Localization.Get("DnsLeak_Summary_Leak_Format"), string.Join(", ", matched))
                            : Localization.Get("DnsLeak_Summary_Clear"),
                        Detail = FormatDetail(site, resolvers, failures),
                    };
                }
                catch (OperationCanceledException) when (ct.IsCancellationRequested)
                {
                    throw;
                }
                catch (Exception ex)
                {
                    siteError = ex;
                    Exception("DnsLeakChecker", ex);
                    if (attempt < attemptsPerSite)
                    {
                        Info($"DnsLeakChecker: {site.Name} attempt {attempt}/{attemptsPerSite} failed ({ex.Message}); retrying…");
                        try { await Task.Delay(800, ct); }
                        catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
                    }
                }
            }
            if (siteError != null)
                failures.Add($"{site.Name}: {(siteError is OperationCanceledException ? "timed out" : siteError.Message)}");
        }

        return new Result
        {
            Ran = false,
            PossibleLeak = false,
            BlacklistUsed = string.Join(", ", terms),
            Summary = string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), failures.LastOrDefault() ?? ""),
            Detail = string.Join(Environment.NewLine, failures) + Environment.NewLine + Environment.NewLine
                     + Localization.Get("DnsLeak_Detail_OpenBrowser"),
        };
    }

    /// <summary>Short terms (country codes such as "cn") must match a whole word; longer ones may match anywhere.</summary>
    private static bool TermMatches(string haystack, string term)
    {
        if (term.Length > 3)
            return haystack.Contains(term, StringComparison.OrdinalIgnoreCase);
        return Regex.IsMatch(haystack, $@"(?<![\p{{L}}\p{{N}}]){Regex.Escape(term)}(?![\p{{L}}\p{{N}}])", RegexOptions.IgnoreCase);
    }

    /// <summary>
    /// Scrape analysis for the WebView2 path (parity with macOS DnsLeakAnalyzer.match).
    /// Blacklist terms are matched only against DNS-relevant slices (lines with IPs / DNS headers
    /// and nearby context), not the full page — full-page matching false-positives on UI copy
    /// that mentions "China"/"Japan" while resolvers are clean.
    /// </summary>
    public static (bool Leak, IReadOnlyList<string> Matched) MatchPageText(string pageText, string? blacklist)
    {
        string bl = string.IsNullOrWhiteSpace(blacklist) ? DefaultBlacklist : blacklist;
        var terms = bl
            .Split(new[] { ',', ';', ' ' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(t => t.Length > 0)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
        if (terms.Count == 0) return (false, Array.Empty<string>());

        string relevant = DnsRelevantText(pageText);
        if (string.IsNullOrWhiteSpace(relevant))
            return (false, Array.Empty<string>()); // no resolver structure — do not use page chrome

        var matched = terms.Where(t => TermMatches(relevant, t)).ToList();
        return (matched.Count > 0, matched);
    }

    private static readonly Regex IPv4Regex = new(
        @"\b(?:(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\b",
        RegexOptions.Compiled);
    private static readonly Regex IPv6Regex = new(
        @"\b(?:[0-9a-fA-F]{1,4}:){2,7}[0-9a-fA-F]{1,4}\b",
        RegexOptions.Compiled);
    private static readonly Regex DnsHeaderRegex = new(
        @"dns\s*(servers?|leaks?|resolvers?|queries)|detected\s+dns|nameservers?",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// <summary>Lines with IPs or DNS section headers, plus nearby context.</summary>
    private static string DnsRelevantText(string pageText)
    {
        var lines = pageText.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n');
        var keep = new SortedSet<int>();
        for (int i = 0; i < lines.Length; i++)
        {
            string line = lines[i];
            bool hasIp = IPv4Regex.IsMatch(line) || IPv6Regex.IsMatch(line);
            bool header = DnsHeaderRegex.IsMatch(line);
            if (!hasIp && !header) continue;
            for (int j = Math.Max(0, i - 1); j <= Math.Min(lines.Length - 1, i + 2); j++)
                keep.Add(j);
        }
        if (keep.Count == 0) return "";
        return string.Join("\n", keep.Select(i => lines[i]));
    }

    private static string FormatDetail(DnsLeakSite site, List<Resolver> resolvers, List<string> skipped)
    {
        var sb = new StringBuilder();
        sb.AppendLine(site.Name);
        foreach (var f in skipped)
            sb.AppendLine($"(skipped {f})");
        sb.AppendLine($"{Localization.Get("DnsLeak_Detail_DnsServers")}:");
        foreach (var r in resolvers)
        {
            string info = string.Join(", ", new[] { r.Country, r.Org }.Where(s => s.Length > 0));
            sb.AppendLine(info.Length > 0 ? $"{r.Ip}  [{info}]" : r.Ip);
        }
        return sb.ToString().TrimEnd();
    }

    // ------------------------------------------------------------------ engines

    /// <summary>bash.ws (the backend of the well-known dnsleaktest scripts): id, 10 lookups, JSON result.</summary>
    private static async Task<List<Resolver>> DetectBashWsAsync(CancellationToken ct)
    {
        using var http = NewHttp();
        string id = (await http.GetStringAsync("https://bash.ws/id", ct)).Trim();
        if (id.Length == 0 || id.Length > 32 || !id.All(char.IsAsciiLetterOrDigit))
            throw new InvalidOperationException("bash.ws returned an invalid test id.");

        // Browser-equivalent path when a system proxy is active (parity with macOS resolveViaProxy).
        await ResolveViaProxyOrSystemAsync(Enumerable.Range(1, 10).Select(i => $"{i}.{id}.bash.ws"), ct);

        for (int attempt = 0; attempt < 3; attempt++)
        {
            string json = await http.GetStringAsync($"https://bash.ws/dnsleak/test/{id}?json", ct);
            var found = ParseBashWs(json);
            if (found.Count > 0) return found;
            await Task.Delay(1000, ct); // the server may still be collecting the queries
        }
        return new List<Resolver>();
    }

    private static List<Resolver> ParseBashWs(string json)
    {
        var list = new List<Resolver>();
        using var doc = JsonDocument.Parse(json);
        if (doc.RootElement.ValueKind != JsonValueKind.Array) return list;
        foreach (var el in doc.RootElement.EnumerateArray())
        {
            if (Str(el, "type") != "dns") continue;
            string ip = Str(el, "ip");
            if (ip.Length == 0) continue;
            string name = Str(el, "country_name");
            string code = Str(el, "country");
            string country = name.Length > 0 && code.Length > 0 && code.Length <= 3 ? $"{name} ({code})" : name;
            list.Add(new Resolver(ip, country, Str(el, "asn")));
        }
        return list;
    }

    /// <summary>
    /// dnscheck.tools streams every DNS query that carries our id over a WebSocket; the source address of each
    /// query is the resolver in use. The names mirror what the site's own page requests.
    /// </summary>
    private static async Task<List<Resolver>> DetectDnsCheckToolsAsync(CancellationToken ct)
    {
        string id = Random.Shared.NextInt64(0x10000000, 0xffffffff).ToString("x");
        var seen = new List<string>();

        using var ws = new ClientWebSocket();
        await ws.ConnectAsync(new Uri($"wss://ws.dnscheck.tools/watch/{id}"), ct);

        var reader = Task.Run(async () =>
        {
            var buffer = new byte[8192];
            try
            {
                while (ws.State == WebSocketState.Open)
                {
                    using var message = new MemoryStream();
                    WebSocketReceiveResult r;
                    do
                    {
                        r = await ws.ReceiveAsync(new ArraySegment<byte>(buffer), ct);
                        message.Write(buffer, 0, r.Count);
                    } while (!r.EndOfMessage);

                    if (r.MessageType == WebSocketMessageType.Close) break;
                    try
                    {
                        using var doc = JsonDocument.Parse(message.ToArray());
                        string ip = Str(doc.RootElement, "remoteIp");
                        if (ip.Length > 0)
                            lock (seen) { if (!seen.Contains(ip)) seen.Add(ip); }
                    }
                    catch (JsonException) { /* ignore a malformed message */ }
                }
            }
            catch (OperationCanceledException) { }
            catch (WebSocketException) { }
        }, ct);

        try
        {
            // Browser-equivalent path when a system proxy is active (parity with macOS resolveViaProxy).
            await ResolveViaProxyOrSystemAsync(new[] { "a", "b", "c", "d" }.Select(p => $"{p}.{id}-nxdomain.test.dnscheck.tools"), ct);
            await Task.Delay(2000, ct); // let the last notifications arrive
        }
        finally
        {
            ws.Abort();
            try { await reader; } catch { /* the reader only ends because of Abort */ }
        }

        string[] ips;
        lock (seen) ips = seen.ToArray();
        using var http = NewHttp();
        return (await Task.WhenAll(ips.Select(ip => GeoAsync(http, ip, ct)))).ToList();
    }

    /// <summary>
    /// ipleak.net: GET https://{session}-{label}.ipleak.net/dnsdetection/
    /// JSON {"session":"...","ip":{"x.x.x.x":count}}.
    /// Unique test-hostname requests use a direct (proxy-free) connection — matches macOS;
    /// a proxied request would make the proxy appear as the resolver. Geo lookups (ipinfo.io)
    /// continue through the normal system proxy.
    /// </summary>
    private static async Task<List<Resolver>> DetectIpLeakAsync(CancellationToken ct)
    {
        // Explicit direct path for the ipleak probes only.
        var directHandler = new HttpClientHandler
        {
            UseProxy = false,
            Proxy = null,
        };

        using var httpClient = NewHttp(directHandler);
        string session = MakeSession();
        var probes = Enumerable.Range(1, 3).Select(async label =>
        {
            string body = await httpClient.GetStringAsync(
                $"https://{session}-{label}.ipleak.net/dnsdetection/", ct);
            return ExtractIpsFromIpLeak(body);
        }).ToList();

        var ips = (await Task.WhenAll(probes))
            .SelectMany(x => x)
            .Distinct()
            .ToList();

        // Geo may use the system proxy; it does not affect which resolver ipleak observed.
        using var http = NewHttp();
        return (await Task.WhenAll(ips.Select(ip => GeoAsync(http, ip, ct)))).ToList();
    }

    private static List<string> ExtractIpsFromIpLeak(string body)
    {
        var list = new List<string>();
        string text = body.Trim();
        if (IPAddress.TryParse(text, out _))
        {
            list.Add(text);
            return list;
        }
        try
        {
            using var doc = JsonDocument.Parse(text);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("ip", out var ipEl))
                return list;
            if (ipEl.ValueKind == JsonValueKind.String)
            {
                string ip = ipEl.GetString() ?? "";
                if (IPAddress.TryParse(ip, out _)) list.Add(ip);
            }
            else if (ipEl.ValueKind == JsonValueKind.Object)
            {
                foreach (var prop in ipEl.EnumerateObject())
                    if (IPAddress.TryParse(prop.Name, out _)) list.Add(prop.Name);
            }
        }
        catch (JsonException) { /* ignore */ }
        return list;
    }


    private static string MakeSession()
    {
        const string alphabet = "abcdefghijklmnopqrstuvwxyz0123456789";
        var sb = new StringBuilder(40);
        for (int i = 0; i < 40; i++)
            sb.Append(alphabet[Random.Shared.Next(alphabet.Length)]);
        return sb.ToString();
    }

// ------------------------------------------------------------------ helpers

    /// <summary>
    /// Lookup path for automated test hostnames.
    /// Proxy = manual / PAC / WPAD active → browser-equivalent (proxy performs DNS).
    /// SystemDns = proxy disabled.
    /// Unknown = registry read failed; treat as inconclusive rather than assuming either path.
    /// </summary>
    private enum LookupPath { Proxy, SystemDns, Unknown }

    /// <summary>
    /// Decide the lookup path from <see cref="ProxyInfo.Read"/>.
    /// Recognises manual, PAC, and WPAD (AutoDetect). <see cref="PacState.Unknown"/> is not
    /// treated as “no proxy”.
    /// </summary>
    private static LookupPath GetLookupPath()
    {
        try
        {
            var snapshot = ProxyInfo.Read();
            // Enabled = PAC and/or WPAD; Manual = ProxyEnable; Mixed = both.
            if (snapshot.State is PacState.Enabled or PacState.Manual or PacState.Mixed)
            {
                Debug($"DnsLeakChecker: proxy state={snapshot.State} " +
                      $"(ProxyEnable={snapshot.ProxyEnableRaw}, PAC={snapshot.PacUrl ?? "-"}, AutoDetect={snapshot.AutoDetectRaw}) → proxy path");
                return LookupPath.Proxy;
            }
            if (snapshot.State == PacState.Unknown)
            {
                Debug("DnsLeakChecker: proxy state=Unknown — cannot choose lookup path");
                return LookupPath.Unknown;
            }
            Debug($"DnsLeakChecker: proxy state={snapshot.State} → system DNS path");
            return LookupPath.SystemDns;
        }
        catch (Exception ex)
        {
            Debug($"GetLookupPath failed: {ex.Message}");
            return LookupPath.Unknown;
        }
    }

    /// <summary>
    /// Trigger name lookups the way a browser does under a system proxy/PAC: issue short HTTP
    /// requests so the proxy performs the DNS. When no proxy is active, uses the system resolver.
    /// When proxy state cannot be determined, does nothing (caller sees empty resolvers → inconclusive).
    /// NXDOMAIN / connection failures are expected and ignored — we only need the resolver query
    /// to be observed by the test site. Does not silently fall back to system DNS when the proxy
    /// path fails mid-flight.
    /// </summary>
    private static async Task ResolveViaProxyOrSystemAsync(IEnumerable<string> hosts, CancellationToken ct)
    {
        switch (GetLookupPath())
        {
            case LookupPath.SystemDns:
                Debug("DnsLeakChecker: using system DNS for test lookups");
                await ResolveAsync(hosts, ct);
                return;

            case LookupPath.Unknown:
                Debug("DnsLeakChecker: proxy state unknown — skipping lookups (inconclusive)");
                return;

            case LookupPath.Proxy:
            default:
                break;
        }

        var hostList = hosts.ToList();

        // Manual WinINET proxy: absolute-form HTTP over TCP to the proxy endpoint.
        // The proxy resolves test hostnames; the app never calls system DNS for those names.
        if (TryGetManualProxyEndpoint(out string proxyHost, out int proxyPort))
        {
            Debug($"DnsLeakChecker: manual proxy {proxyHost}:{proxyPort} — raw absolute-form HTTP (no local DNS for test names)");
            await Task.WhenAll(hostList.Select(h => SendHttpGetViaHttpProxyAsync(proxyHost, proxyPort, h, ct)));
            return;
        }

        // PAC / WPAD: honor the system proxy *decision* per hostname (proxy vs DIRECT).
        // Do not assume every request is proxied; do not fall back to system DNS when the
        // proxy path was selected but fails.
        await ResolveViaSystemProxyDecisionAsync(hostList, ct);
    }

    /// <summary>
    /// For each test hostname, ask the system <see cref="IWebProxy"/> whether the request is
    /// proxied or DIRECT, then use the matching lookup path explicitly.
    /// </summary>
    private static async Task ResolveViaSystemProxyDecisionAsync(List<string> hosts, CancellationToken ct)
    {
        IWebProxy systemProxy;
        try
        {
            systemProxy = HttpClient.DefaultProxy;
        }
        catch (Exception ex)
        {
            Debug($"DnsLeakChecker: DefaultProxy unavailable ({ex.Message}) — inconclusive");
            return;
        }

        await Task.WhenAll(hosts.Select(async host =>
        {
            try
            {
                var target = new Uri($"http://{host}/");
                if (systemProxy.IsBypassed(target))
                {
                    Debug($"DnsLeakChecker: PAC/bypass DIRECT for {host} — system DNS");
                    try { await Dns.GetHostAddressesAsync(host, ct); }
                    catch (SocketException) { }
                    return;
                }

                Uri? via = null;
                try { via = systemProxy.GetProxy(target); }
                catch (Exception ex)
                {
                    Debug($"DnsLeakChecker: GetProxy failed for {host}: {ex.Message} — inconclusive for this name");
                    return;
                }

                // null or same as target ⇒ treat as DIRECT (system DNS)
                if (via == null || via == target || string.Equals(via.Host, host, StringComparison.OrdinalIgnoreCase))
                {
                    Debug($"DnsLeakChecker: proxy decision DIRECT for {host} — system DNS");
                    try { await Dns.GetHostAddressesAsync(host, ct); }
                    catch (SocketException) { }
                    return;
                }

                int port = via.IsDefaultPort
                    ? (string.Equals(via.Scheme, "https", StringComparison.OrdinalIgnoreCase) ? 443 : 80)
                    : via.Port;
                if (port <= 0) port = 80;

                Debug($"DnsLeakChecker: PAC selected proxy {via.Host}:{port} for {host} — raw absolute-form HTTP");
                await SendHttpGetViaHttpProxyAsync(via.Host, port, host, ct, systemProxy.Credentials);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
            catch (Exception ex)
            {
                Debug($"DnsLeakChecker: PAC path error for {host}: {ex.Message}");
                // inconclusive for this name — do not force system DNS after a proxy failure
            }
        }));
    }

    /// <summary>
    /// Parse WinINET ProxyServer (e.g. "host:port", "http=host:port;https=host:port") into one HTTP endpoint.
    /// </summary>
    private static bool TryGetManualProxyEndpoint(out string host, out int port)
    {
        host = "";
        port = 0;
        try
        {
            var snapshot = ProxyInfo.Read();
            if (!snapshot.ProxyEnableRaw || string.IsNullOrWhiteSpace(snapshot.ProxyServer))
                return false;

            string raw = snapshot.ProxyServer.Trim();
            string? chosen = null;
            foreach (var part in raw.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            {
                string p = part;
                int eq = p.IndexOf('=');
                string scheme = eq >= 0 ? p[..eq].Trim().ToLowerInvariant() : "";
                string ep = eq >= 0 ? p[(eq + 1)..].Trim() : p;
                if (scheme is "socks" or "socks5")
                    continue; // SOCKS needs a different client; test URLs use HTTP absolute-form
                if (scheme is "http" or "https")
                {
                    chosen = ep;
                    if (scheme == "http") break;
                }
                else if (chosen == null && ep.Contains(':'))
                    chosen = ep;
            }
            if (string.IsNullOrWhiteSpace(chosen))
                return false;

            chosen = chosen.Trim().TrimStart('[').TrimEnd(']');
            int colon = chosen.LastIndexOf(':');
            if (colon <= 0 || colon == chosen.Length - 1)
                return false;
            host = chosen[..colon].Trim();
            if (!int.TryParse(chosen[(colon + 1)..].Trim(), out port) || port <= 0 || port > 65535)
                return false;
            return host.Length > 0;
        }
        catch (Exception ex)
        {
            Debug($"TryGetManualProxyEndpoint failed: {ex.Message}");
            return false;
        }
    }

    /// <summary>
    /// Open TCP to an HTTP proxy and send absolute-form GET so the proxy resolves
    /// <paramref name="testHost"/>. Never resolves <paramref name="testHost"/> locally.
    /// </summary>
    private static async Task SendHttpGetViaHttpProxyAsync(
        string proxyHost, int proxyPort, string testHost, CancellationToken ct,
        ICredentials? credentials = null)
    {
        try
        {
            using var client = new TcpClient();
            using var reg = ct.Register(() => { try { client.Close(); } catch { } });
            await client.ConnectAsync(proxyHost, proxyPort, ct);
            await using var stream = client.GetStream();

            var sb = new StringBuilder();
            sb.Append($"GET http://{testHost}/ HTTP/1.1\r\n");
            sb.Append($"Host: {testHost}\r\n");
            sb.Append("Connection: close\r\n");
            sb.Append("User-Agent: ProxyManagerApp/1.0\r\n");
            if (credentials != null)
            {
                try
                {
                    var cred = credentials.GetCredential(new Uri($"http://{proxyHost}:{proxyPort}/"), "Basic");
                    if (cred != null && !string.IsNullOrEmpty(cred.UserName))
                    {
                        string token = Convert.ToBase64String(
                            Encoding.ASCII.GetBytes($"{cred.UserName}:{cred.Password}"));
                        sb.Append($"Proxy-Authorization: Basic {token}\r\n");
                    }
                }
                catch { /* optional */ }
            }
            sb.Append("\r\n");

            byte[] bytes = Encoding.ASCII.GetBytes(sb.ToString());
            await stream.WriteAsync(bytes, ct);
            var buf = new byte[256];
            using var readCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            readCts.CancelAfter(TimeSpan.FromSeconds(5));
            try { _ = await stream.ReadAsync(buf, readCts.Token); }
            catch { /* timeout / close expected */ }
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { throw; }
        catch
        {
            /* connection failure → caller treats empty resolvers as inconclusive, not a leak */
        }
    }

    /// <summary>Resolves each name with the system resolver. NXDOMAIN and similar failures are expected and ignored.</summary>
    private static async Task ResolveAsync(IEnumerable<string> hosts, CancellationToken ct)
    {
        await Task.WhenAll(hosts.Select(async host =>
        {
            try { await Dns.GetHostAddressesAsync(host, ct); }
            catch (SocketException) { }
        }));
    }

    /// <summary>Country and network owner of a resolver address (ipinfo.io, no key).</summary>
    private static async Task<Resolver> GeoAsync(HttpClient http, string ip, CancellationToken ct)
    {
        try
        {
            using var doc = JsonDocument.Parse(await http.GetStringAsync($"https://ipinfo.io/{ip}/json", ct));
            return new Resolver(ip, CountryName(Str(doc.RootElement, "country")), Str(doc.RootElement, "org"));
        }
        catch (OperationCanceledException) { throw; }
        catch (Exception ex)
        {
            Debug($"Geo lookup failed for {ip}: {ex.Message}");
            return new Resolver(ip, "", "");
        }
    }

    private static string CountryName(string code)
    {
        if (code.Length != 2) return code;
        try { return $"{new RegionInfo(code.ToUpperInvariant()).EnglishName} ({code.ToUpperInvariant()})"; }
        catch (ArgumentException) { return code; }
    }

    private static string Str(JsonElement el, string name)
    {
        if (el.ValueKind != JsonValueKind.Object || !el.TryGetProperty(name, out var v)) return "";
        return v.ValueKind switch
        {
            JsonValueKind.String => v.GetString() ?? "",
            JsonValueKind.Null or JsonValueKind.Undefined => "",
            _ => v.ToString(),
        };
    }

    private static HttpClient NewHttp(HttpMessageHandler? handler = null)
    {
        var http = handler == null ? new HttpClient() : new HttpClient(handler);
        http.Timeout = TimeSpan.FromSeconds(20);
        http.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("ProxyManagerApp", "1.0"));
        return http;
    }

    public static void OpenInteractiveTest()
    {
        try
        {
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
            {
                FileName = AppSettings.DnsLeakTestUrl,
                UseShellExecute = true,
            });
        }
        catch (Exception ex) { Exception("OpenInteractiveTest", ex); }
    }
}
