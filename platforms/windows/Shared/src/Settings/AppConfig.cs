using System.Text.Json;
using System.Text.Json.Serialization;

namespace Shared.Settings;

public sealed class AppConfig
{
    public int SchemaVersion { get; set; } = ConfigMigrator.CurrentSchema;

    public AppSection App { get; set; } = new();
    public UpdaterSection Updater { get; set; } = new();

    public Dictionary<string, ProxyProfile> Profiles { get; set; } = new();

    public List<string> SeededProfileIds { get; set; } = new();

    /// <summary>
    /// Hosts/CIDRs that skip the proxy (Windows ProxyOverride / WinHTTP bypass-list).
    /// Semicolon-joined when written to the registry.
    /// </summary>
    public List<string> BypassDomains { get; set; } = new(BypassDefaults.List);

    [JsonExtensionData]
    public Dictionary<string, JsonElement>? Extra { get; set; }
}

/// <summary>Default bypass list aligned with shared schema.</summary>
public static class BypassDefaults
{
    public static readonly string[] List =
    {
        "localhost", "127.0.0.1", "::1",
        "*.local", "*.lan", "*.home.arpa", "*.internal",
        "10.*", "172.16.*", "192.168.*",
        "<local>",
    };

    public static string ToOverrideString(IEnumerable<string>? items)
    {
        if (items == null) return string.Join(";", List);
        var parts = items
            .Select(s => s.Trim())
            .Where(s => s.Length > 0)
            .SelectMany(BypassCidr.ExpandForWinInet)   // CIDR (shared contract) -> WinINET wildcards
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
        return parts.Count == 0 ? string.Join(";", List) : string.Join(";", parts);
    }

    public static List<string> ParseOverrideString(string? text)
    {
        if (string.IsNullOrWhiteSpace(text))
            return new List<string>(List);

        // Split on semicolon or line breaks without using '\n' char literals (tooling-safe).
        char[] seps = { ';', (char)10, (char)13 };
        return text
            .Split(seps, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(s => s.Length > 0)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
    }
}

public sealed class AppState
{
    public int SchemaVersion { get; set; } = 1;
    public bool EnablePac { get; set; }
    public int WindowX { get; set; }
    public int WindowY { get; set; }
    public int StartupAttempts { get; set; }
    public Dictionary<string, DnsBackupEntry> DnsBackup { get; set; } = new();

    [JsonExtensionData]
    public Dictionary<string, JsonElement>? Extra { get; set; }
}

public sealed class DnsBackupEntry
{
    public bool Dhcp { get; set; }
    public List<string> Servers { get; set; } = new();
}
