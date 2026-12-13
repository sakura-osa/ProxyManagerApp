using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Shared.Lang;
using Shared.Settings;
using static Shared.Logging.Logger;

/// <summary>
/// DNS leak helper ported from macOS ProxySwitcher behavior.
/// Uses ipleak.net JSON (DNS servers + geo) and a configurable country blacklist.
/// </summary>
public static class DnsLeakChecker
{
    private const string IpleakJson = "https://ipleak.net/json/";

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

    public static async Task<Result> RunAsync(string? blacklist = null, CancellationToken ct = default)
    {
        string bl = string.IsNullOrWhiteSpace(blacklist) ? DefaultBlacklist : blacklist;
        var terms = bl
            .Split(new[] { ',', ';', ' ' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(t => t.Length > 0)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();

        try
        {
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };
            http.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("ProxyManagerApp", "1.0"));
            http.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));

            using var resp = await http.GetAsync(IpleakJson, ct);
            resp.EnsureSuccessStatusCode();
            string json = await resp.Content.ReadAsStringAsync(ct);

            var haystack = new StringBuilder();
            var matched = new List<string>();

            using (var doc = JsonDocument.Parse(json))
            {
                FlattenJson(doc.RootElement, haystack);
            }

            string text = haystack.ToString();
            foreach (var term in terms)
            {
                if (text.Contains(term, StringComparison.OrdinalIgnoreCase))
                    matched.Add(term);
            }

            string detail = FormatDetail(json);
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
                Detail = detail,
            };
        }
        catch (Exception ex)
        {
            Exception("DnsLeakChecker", ex);
            return new Result
            {
                Ran = false,
                PossibleLeak = false,
                BlacklistUsed = string.Join(", ", terms),
                Summary = string.Format(Localization.Get("DnsLeak_Summary_Failed_Format"), ex.Message),
                Detail = Localization.Get("DnsLeak_Detail_OpenBrowser"),
            };
        }
    }

    private static void FlattenJson(JsonElement el, StringBuilder sb)
    {
        switch (el.ValueKind)
        {
            case JsonValueKind.Object:
                foreach (var p in el.EnumerateObject())
                {
                    sb.Append(p.Name).Append('=');
                    FlattenJson(p.Value, sb);
                    sb.Append(' ');
                }
                break;
            case JsonValueKind.Array:
                foreach (var i in el.EnumerateArray())
                    FlattenJson(i, sb);
                break;
            case JsonValueKind.String:
                sb.Append(el.GetString()).Append(' ');
                break;
            case JsonValueKind.Number:
            case JsonValueKind.True:
            case JsonValueKind.False:
                sb.Append(el.ToString()).Append(' ');
                break;
        }
    }

    private static string FormatDetail(string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;
            var lines = new List<string>();

            if (root.TryGetProperty("ip", out var ip))
                lines.Add($"{Localization.Get("DnsLeak_Detail_Ip")}: {ip}");
            if (root.TryGetProperty("country_code", out var cc))
                lines.Add($"{Localization.Get("DnsLeak_Detail_Country")}: {cc}");
            if (root.TryGetProperty("country_name", out var cn))
                lines.Add($"{Localization.Get("DnsLeak_Detail_CountryName")}: {cn}");

            foreach (var name in new[] { "dns_servers", "dns", "resolvers" })
            {
                if (root.TryGetProperty(name, out var dns))
                {
                    lines.Add($"{Localization.Get("DnsLeak_Detail_DnsServers")}:");
                    lines.Add(dns.ToString());
                }
            }

            if (lines.Count == 0)
            {
                string s = json.Length > 2000 ? json[..2000] + "…" : json;
                return s;
            }
            return string.Join(Environment.NewLine, lines);
        }
        catch
        {
            return json.Length > 1500 ? json[..1500] + "…" : json;
        }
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
