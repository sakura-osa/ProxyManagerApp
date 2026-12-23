using Jint;
using Shared.Lang;

namespace ProxyManagerApp;

/// <summary>Read-only PAC evaluation via Jint (no system proxy change).</summary>
internal static class PacEvaluate
{
    public static async Task<(bool ok, string message)> EvaluateAsync(string pacUrl, string targetUrl, CancellationToken ct = default)
    {
        pacUrl = (pacUrl ?? "").Trim();
        targetUrl = (targetUrl ?? "").Trim();
        if (string.IsNullOrEmpty(targetUrl) || !Uri.TryCreate(targetUrl, UriKind.Absolute, out var target))
            return (false, Localization.Get("Pac_Eval_NeedUrl"));

        var script = await LoadPacAsync(pacUrl, ct);
        if (script is null)
            return (false, Localization.Get("Pac_Eval_NeedPac"));
        if (!script.Contains("FindProxyForURL", StringComparison.Ordinal))
            return (false, Strings.Profile_Test_NotPac);

        try
        {
            var engine = new Engine(options => options.TimeoutInterval(TimeSpan.FromSeconds(2)));
            engine.Execute("""
                function dnsResolve(host) { return null; }
                function isResolvable(host) { return false; }
                function myIpAddress() { return '127.0.0.1'; }
                function dnsDomainIs(host, domain) {
                  return (host || '').toLowerCase().endsWith((domain || '').toLowerCase());
                }
                function shExpMatch(str, pattern) {
                  var re = new RegExp('^' + String(pattern).replace(/\./g,'\\.').replace(/\*/g,'.*').replace(/\?/g,'.') + '$');
                  return re.test(str);
                }
                function isInNet() { return false; }
                function isPlainHostName(host) { return String(host).indexOf('.') === -1; }
                """);
            engine.Execute(script);
            var host = target.Host ?? "";
            var result = engine.Evaluate($"FindProxyForURL({JsString(targetUrl)}, {JsString(host)})");
            var text = result?.ToString() ?? "";
            if (string.IsNullOrWhiteSpace(text))
                return (false, "Empty result");
            return (true, text);
        }
        catch (Exception ex)
        {
            return (false, ex.Message);
        }
    }

    private static string JsString(string s) =>
        "\"" + s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\n", "\\n").Replace("\r", "") + "\"";

    private static async Task<string?> LoadPacAsync(string pacUrl, CancellationToken ct)
    {
        if (!Uri.TryCreate(pacUrl, UriKind.Absolute, out var uri))
            return null;
        if (uri.Scheme.Equals("file", StringComparison.OrdinalIgnoreCase))
        {
            try { return await File.ReadAllTextAsync(uri.LocalPath, ct); }
            catch { return null; }
        }
        if (uri.Scheme is not ("http" or "https"))
            return null;
        try
        {
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(6) };
            using var resp = await http.GetAsync(uri, ct);
            if (!resp.IsSuccessStatusCode) return null;
            var bytes = await resp.Content.ReadAsByteArrayAsync(ct);
            return System.Text.Encoding.UTF8.GetString(bytes.AsSpan(0, Math.Min(bytes.Length, 512 * 1024)));
        }
        catch { return null; }
    }
}
