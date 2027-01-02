using System.Collections.Concurrent;
using System.Net;
using System.Net.Http.Headers;
using System.Net.NetworkInformation;
using System.Text;
using System.Text.Json;
using Shared.Lang;
using Shared.Logging;
using Shared.Settings;

namespace Shared.Notifications;

/// <summary>Payload for a remote privacy alert (Bark / Telegram).</summary>
public sealed class PrivacyNotification
{
    public required string CheckType { get; init; }  // dns_leak | webrtc
    public required string Result { get; init; }     // failed | error
    public required DateTime CompletedAtLocal { get; init; }
    public string Summary { get; init; } = "";
    public string StableId { get; init; } = "";      // dedup key
    public string HostName { get; init; } = "";
    public string IpAddress { get; init; } = "";

    public string CheckLabel => CheckType switch
    {
        "dns_leak" => Localization.Get("Privacy_DnsLeakCheck"),
        "webrtc" => Localization.Get("Privacy_WebRTCCheck"),
        _ => CheckType,
    };

    public string ResultLabel => Result switch
    {
        "failed" => Localization.Get("Privacy_Failed"),
        "error" => Localization.Get("Privacy_Error"),
        _ => Result,
    };

    public string FormatMessage()
    {
        var time = CompletedAtLocal.ToString("yyyy-MM-dd HH:mm:ss");
        string template = Localization.Get(Result == "error"
            ? "Privacy_Notification_ErrorFormat"
            : "Privacy_Notification_AbnormalFormat");
        return string.Format(
            template,
            CheckLabel,
            ResultLabel,
            time,
            HostName,
            IpAddress);
    }
}

public sealed class NotificationResult
{
    public bool Success { get; init; }
    public bool TransientFailure { get; init; }
    public string? Error { get; init; }

    public static NotificationResult Ok() => new() { Success = true };
    public static NotificationResult Fail(string error, bool transient = false) =>
        new() { Success = false, TransientFailure = transient, Error = error };
}

public interface IPrivacyNotificationProvider
{
    string Name { get; }
    bool IsConfigured { get; }
    Task<NotificationResult> SendAsync(PrivacyNotification notification, CancellationToken cancellationToken);
}

/// <summary>
/// Dispatches abnormal privacy results to enabled remote providers.
/// Delivery failures never affect the privacy-check result itself.
/// </summary>
public static class PrivacyNotificationDispatcher
{
    private static readonly ConcurrentDictionary<string, byte> Delivered = new(StringComparer.Ordinal);
    private static readonly ConcurrentDictionary<string, byte> ProviderDelivered = new(StringComparer.Ordinal);
    private static readonly HttpClient Http = CreateClient(allowInsecureTls: false);
    private static readonly HttpClient HttpInsecure = CreateClient(allowInsecureTls: true);

    private static HttpClient CreateClient(bool allowInsecureTls)
    {
        HttpMessageHandler handler;
        if (allowInsecureTls)
        {
            handler = new HttpClientHandler
            {
                ServerCertificateCustomValidationCallback =
                    HttpClientHandler.DangerousAcceptAnyServerCertificateValidator,
            };
        }
        else
        {
            handler = new HttpClientHandler();
        }
        var c = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(15) };
        c.DefaultRequestHeaders.UserAgent.ParseAdd("ProxyManagerApp/0.0.16");
        return c;
    }

    public static IReadOnlyList<IPrivacyNotificationProvider> BuildProviders(AppSection app, ISecretProtector? secrets)
    {
        var list = new List<IPrivacyNotificationProvider>();
        if (!app.RemoteNotificationsEnabled) return list;

        if (app.BarkEnabled)
        {
            string key = Unprotect(secrets, app.BarkDeviceKeyProtected) ?? "";
            var http = app.BarkAllowInsecureTLS ? HttpInsecure : Http;
            list.Add(new BarkNotificationProvider(app.BarkServerUrl, key, http));
        }
        if (app.TelegramEnabled)
        {
            string token = Unprotect(secrets, app.TelegramBotTokenProtected) ?? "";
            list.Add(new TelegramNotificationProvider(token, app.TelegramChatId, Http));
        }
        return list;
    }

    private static string? Unprotect(ISecretProtector? secrets, string? stored)
    {
        if (string.IsNullOrWhiteSpace(stored)) return null;
        if (secrets == null) return stored;
        return secrets.Unprotect(stored) ?? stored;
    }

    /// <summary>
    /// Fire-and-forget dispatch after an abnormal result has been recorded.
    /// Safe to call from any thread; never throws to the caller.
    /// </summary>
    public static void NotifyAbnormal(
        AppSection app,
        ISecretProtector? secrets,
        string checkType,
        string result,
        string summary,
        string? stableId = null)
    {
        if (result is not ("failed" or "error")) return;
        if (!app.RemoteNotificationsEnabled) return;

        var notification = new PrivacyNotification
        {
            CheckType = checkType,
            Result = result,
            CompletedAtLocal = DateTime.Now,
            Summary = summary ?? "",
            StableId = stableId ?? $"{checkType}|{result}|{DateTime.UtcNow:yyyyMMddHHmmss}",
            HostName = Environment.MachineName,
            IpAddress = GetCurrentIpAddresses(),
        };

        _ = Task.Run(async () =>
        {
            try
            {
                await DispatchAsync(app, secrets, notification, CancellationToken.None).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                Logger.Warn($"Privacy remote notification dispatch error: {ex.Message}");
            }
        });
    }

    private static string GetCurrentIpAddresses()
    {
        var addresses = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        try
        {
            foreach (var adapter in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (adapter.OperationalStatus != OperationalStatus.Up ||
                    adapter.NetworkInterfaceType == NetworkInterfaceType.Loopback)
                    continue;

                try
                {
                    foreach (var address in adapter.GetIPProperties().UnicastAddresses
                                 .Select(unicast => unicast.Address)
                                 .Where(address => !IPAddress.IsLoopback(address) && !address.IsIPv6LinkLocal))
                        addresses.Add(address.ToString());
                }
                catch (NetworkInformationException)
                {
                    // Skip an interface that became unavailable during enumeration.
                }
            }
        }
        catch (NetworkInformationException)
        {
            // Notifications should still be delivered if local interface details are unavailable.
        }

        return addresses.Count == 0
            ? Localization.Get("Privacy_Notification_Unknown")
            : string.Join(", ", addresses.OrderBy(address => address, StringComparer.OrdinalIgnoreCase));
    }

    public static async Task<IReadOnlyList<(string Provider, NotificationResult Result)>> DispatchAsync(
        AppSection app,
        ISecretProtector? secrets,
        PrivacyNotification notification,
        CancellationToken ct)
    {
        var providers = BuildProviders(app, secrets);
        var results = new List<(string, NotificationResult)>();

        foreach (var provider in providers)
        {
            string dedupKey = $"{provider.Name}|{notification.StableId}";
            if (ProviderDelivered.ContainsKey(dedupKey))
            {
                results.Add((provider.Name, NotificationResult.Ok()));
                continue;
            }

            if (!provider.IsConfigured)
            {
                results.Add((provider.Name, NotificationResult.Fail("Provider is not configured.")));
                continue;
            }

            NotificationResult result = await SendWithRetryAsync(provider, notification, ct).ConfigureAwait(false);
            if (result.Success)
                ProviderDelivered[dedupKey] = 0;
            results.Add((provider.Name, result));
        }
        return results;
    }

    /// <summary>Test path: sends without touching dedup state or Privacy History.</summary>
    public static async Task<IReadOnlyList<(string Provider, NotificationResult Result)>> TestAsync(
        AppSection app,
        ISecretProtector? secrets,
        CancellationToken ct = default)
    {
        var test = new PrivacyNotification
        {
            CheckType = "dns_leak",
            Result = "failed",
            CompletedAtLocal = DateTime.Now,
            Summary = "Test notification",
            StableId = $"test|{Guid.NewGuid():N}",
            HostName = Environment.MachineName,
            IpAddress = GetCurrentIpAddresses(),
        };
        var providers = BuildProviders(app, secrets);
        var results = new List<(string, NotificationResult)>();
        foreach (var provider in providers)
        {
            if (!provider.IsConfigured)
            {
                results.Add((provider.Name, NotificationResult.Fail("Provider is not configured.")));
                continue;
            }
            results.Add((provider.Name, await provider.SendAsync(test, ct).ConfigureAwait(false)));
        }
        return results;
    }

    private static async Task<NotificationResult> SendWithRetryAsync(
        IPrivacyNotificationProvider provider,
        PrivacyNotification notification,
        CancellationToken ct)
    {
        const int maxAttempts = 3;
        for (int attempt = 1; attempt <= maxAttempts; attempt++)
        {
            try
            {
                var result = await provider.SendAsync(notification, ct).ConfigureAwait(false);
                if (result.Success || !result.TransientFailure)
                    return result;
                if (attempt < maxAttempts)
                    await Task.Delay(TimeSpan.FromMilliseconds(400 * attempt), ct).ConfigureAwait(false);
                else
                    return result;
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                return NotificationResult.Fail("Cancelled.");
            }
            catch (Exception ex)
            {
                if (attempt >= maxAttempts)
                    return NotificationResult.Fail(ex.Message, transient: true);
                await Task.Delay(TimeSpan.FromMilliseconds(400 * attempt), ct).ConfigureAwait(false);
            }
        }
        return NotificationResult.Fail("Exhausted retries.", transient: true);
    }
}

public sealed class BarkNotificationProvider : IPrivacyNotificationProvider
{
    private readonly string _serverUrl;
    private readonly string _deviceKey;
    private readonly HttpClient _http;

    public BarkNotificationProvider(string serverUrl, string deviceKey, HttpClient http)
    {
        _serverUrl = (serverUrl ?? "").Trim().TrimEnd('/');
        _deviceKey = (deviceKey ?? "").Trim();
        _http = http;
    }

    public string Name => "Bark";
    public bool IsConfigured =>
        !string.IsNullOrWhiteSpace(_serverUrl) &&
        !string.IsNullOrWhiteSpace(_deviceKey) &&
        Uri.TryCreate(_serverUrl, UriKind.Absolute, out var u) &&
        (u.Scheme == Uri.UriSchemeHttp || u.Scheme == Uri.UriSchemeHttps);

    public async Task<NotificationResult> SendAsync(PrivacyNotification notification, CancellationToken cancellationToken)
    {
        if (!IsConfigured)
            return NotificationResult.Fail("Bark is not configured.");

        var attempts = BuildEndpointAttempts(_serverUrl, _deviceKey);
        if (attempts.Count == 0)
            return NotificationResult.Fail("Invalid Bark URL.");

        NotificationResult last = NotificationResult.Fail("Bark request failed.", transient: true);
        foreach (var (url, keyInBody) in attempts)
        {
            var payload = new Dictionary<string, string>
            {
                ["title"] = "ProxyManagerApp Privacy Alert",
                ["body"] = notification.FormatMessage(),
                ["group"] = "ProxyManagerApp",
            };
            if (keyInBody)
                payload["device_key"] = _deviceKey;

            string json = JsonSerializer.Serialize(payload);
            using var content = new StringContent(json, Encoding.UTF8, "application/json");
            try
            {
                using var response = await _http.PostAsync(url, content, cancellationToken).ConfigureAwait(false);
                if (response.IsSuccessStatusCode)
                    return NotificationResult.Ok();

                int code = (int)response.StatusCode;
                bool transient = code is >= 500 or 408 or 429;
                string body = await response.Content.ReadAsStringAsync(cancellationToken).ConfigureAwait(false);
                string snippet = body.Length > 120 ? body[..120] + "…" : body;
                last = NotificationResult.Fail($"HTTP {code}: {snippet}", transient);
                if (code is 404 or 405)
                    continue;
                if (!transient)
                    return last;
            }
            catch (TaskCanceledException)
            {
                last = NotificationResult.Fail("Bark request timed out.", transient: true);
            }
            catch (HttpRequestException ex)
            {
                string msg = ex.Message;
                if (msg.Contains("SSL", StringComparison.OrdinalIgnoreCase)
                    || msg.Contains("TLS", StringComparison.OrdinalIgnoreCase)
                    || msg.Contains("certificate", StringComparison.OrdinalIgnoreCase)
                    || (ex.InnerException?.Message.Contains("certificate", StringComparison.OrdinalIgnoreCase) ?? false))
                {
                    return NotificationResult.Fail(
                        "TLS failed for this Bark server. If it is self-hosted with a self-signed certificate, enable “Allow insecure TLS”. ("
                        + msg + ")",
                        transient: false);
                }
                last = NotificationResult.Fail(msg, transient: true);
            }
        }
        return last;
    }

    private static List<(string Url, bool KeyInBody)> BuildEndpointAttempts(string serverUrl, string deviceKey)
    {
        var list = new List<(string, bool)>();
        if (!Uri.TryCreate(serverUrl.TrimEnd('/'), UriKind.Absolute, out var uri))
            return list;

        // Strip device key if pasted into the server URL path.
        string path = uri.AbsolutePath.Trim('/');
        var parts = path.Split('/', StringSplitOptions.RemoveEmptyEntries).ToList();
        if (parts.Count > 0 && string.Equals(parts[^1], deviceKey, StringComparison.Ordinal))
        {
            parts.RemoveAt(parts.Count - 1);
            path = string.Join("/", parts);
        }

        string authority = uri.GetLeftPart(UriPartial.Authority);
        string pathLower = path.ToLowerInvariant();

        if (pathLower == "push" || pathLower.EndsWith("/push", StringComparison.Ordinal))
        {
            list.Add(($"{authority}/{path.TrimStart('/')}", true));
            return list;
        }

        // 1) Path-style
        string pathStyle = string.IsNullOrEmpty(path)
            ? $"{authority}/{Uri.EscapeDataString(deviceKey)}"
            : $"{authority}/{path}/{Uri.EscapeDataString(deviceKey)}";
        list.Add((pathStyle, false));

        // 2) /push JSON
        string pushStyle = string.IsNullOrEmpty(path)
            ? $"{authority}/push"
            : $"{authority}/{path}/push";
        list.Add((pushStyle, true));
        return list;
    }
}

public sealed class TelegramNotificationProvider : IPrivacyNotificationProvider
{
    private readonly string _botToken;
    private readonly string _chatId;
    private readonly HttpClient _http;

    public TelegramNotificationProvider(string botToken, string chatId, HttpClient http)
    {
        _botToken = (botToken ?? "").Trim();
        _chatId = (chatId ?? "").Trim();
        _http = http;
    }

    public string Name => "Telegram";
    public bool IsConfigured =>
        !string.IsNullOrWhiteSpace(_botToken) &&
        !string.IsNullOrWhiteSpace(_chatId);

    public async Task<NotificationResult> SendAsync(PrivacyNotification notification, CancellationToken cancellationToken)
    {
        if (!IsConfigured)
            return NotificationResult.Fail("Telegram is not configured.");

        string url = $"https://api.telegram.org/bot{_botToken}/sendMessage";
        var payload = new Dictionary<string, string>
        {
            ["chat_id"] = _chatId,
            ["text"] = notification.FormatMessage(),
            ["disable_web_page_preview"] = "true",
        };
        using var content = new FormUrlEncodedContent(payload);
        try
        {
            using var response = await _http.PostAsync(url, content, cancellationToken).ConfigureAwait(false);
            if (response.IsSuccessStatusCode)
                return NotificationResult.Ok();
            int code = (int)response.StatusCode;
            // 401/403 are auth problems — do not retry indefinitely
            bool transient = code is >= 500 or 408 or 429;
            string body = await response.Content.ReadAsStringAsync(cancellationToken).ConfigureAwait(false);
            string snippet = body.Length > 120 ? body[..120] + "…" : body;
            return NotificationResult.Fail($"HTTP {code}: {snippet}", transient);
        }
        catch (TaskCanceledException)
        {
            return NotificationResult.Fail("Telegram request timed out.", transient: true);
        }
        catch (HttpRequestException ex)
        {
            return NotificationResult.Fail(ex.Message, transient: true);
        }
    }
}
