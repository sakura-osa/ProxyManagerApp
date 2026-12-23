using System.Net.Sockets;
using Shared.Lang;
using Shared.Settings;

namespace Shared.Proxy;

public static class ProxyReachability
{
    public readonly record struct Result(bool Ok, string Detail);

    public static async Task<Result> CheckAsync(ProxyProfile profile, TimeSpan? timeout = null, CancellationToken ct = default)
    {
        var t = timeout ?? TimeSpan.FromSeconds(3);
        profile.Normalize();
        if (profile.IsPac)
            return await CheckPacUrlAsync(profile.PacUrl, t, ct);
        return await CheckTcpAsync(profile.ManualProxy ?? profile.Endpoint, t, ct);
    }

    public static async Task<Result> CheckTcpAsync(string endpoint, TimeSpan timeout, CancellationToken ct = default)
    {
        endpoint = (endpoint ?? "").Trim();
        var colon = endpoint.LastIndexOf(':');
        if (colon <= 0 || colon == endpoint.Length - 1)
            return new Result(true, "skipped");
        var host = endpoint[..colon].Trim().Trim('[', ']');
        if (!int.TryParse(endpoint[(colon + 1)..], out var port) || port is < 1 or > 65535)
            return new Result(true, "skipped");

        try
        {
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(timeout);
            using var client = new TcpClient();
            await client.ConnectAsync(host, port, cts.Token);
            return new Result(true, "");
        }
        catch (OperationCanceledException)
        {
            return new Result(false, Localization.Get("Reachability_Timeout"));
        }
        catch (Exception ex)
        {
            return new Result(false, ex.Message);
        }
    }

    public static async Task<Result> CheckPacUrlAsync(string url, TimeSpan timeout, CancellationToken ct = default)
    {
        url = (url ?? "").Trim();
        if (string.IsNullOrEmpty(url) || !Uri.TryCreate(url, UriKind.Absolute, out var uri))
            return new Result(true, "skipped");
        if (uri.Scheme.Equals("file", StringComparison.OrdinalIgnoreCase))
        {
            var path = uri.LocalPath;
            return File.Exists(path)
                ? new Result(true, "")
                : new Result(false, Localization.Get("Reachability_Failed"));
        }
        if (uri.Scheme is not ("http" or "https"))
            return new Result(true, "skipped");

        try
        {
            using var http = new HttpClient { Timeout = timeout };
            using var req = new HttpRequestMessage(HttpMethod.Get, uri);
            req.Headers.TryAddWithoutValidation("Range", "bytes=0-1023");
            using var resp = await http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
            if ((int)resp.StatusCode is >= 200 and < 400)
                return new Result(true, "");
            return new Result(false, $"HTTP {(int)resp.StatusCode}");
        }
        catch (TaskCanceledException)
        {
            return new Result(false, Localization.Get("Reachability_Timeout"));
        }
        catch (Exception ex)
        {
            return new Result(false, ex.Message);
        }
    }
}
