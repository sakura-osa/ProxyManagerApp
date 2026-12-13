using Shared.Settings;

/// <summary>Read access to the proxy profiles stored in config.json.</summary>
public static class ProxyProfileManager
{
    public static IReadOnlyDictionary<string, ProxyProfile> Profiles =>
        ConfigManager.Current.Profiles;

    public static ProxyProfile? DefaultProfile
    {
        get
        {
            var id = ConfigManager.Current.App.DefaultProfileId;
            return Profiles.TryGetValue(id, out var p) ? p : null;
        }
    }

    public static void SetDefault(string profileId) => AppSettings.DefaultProfileId = profileId;

    /// <summary>Profile whose PAC/manual endpoint equals the given value (case-insensitive), or null.</summary>
    public static string? FindIdByEndpoint(string? endpoint)
    {
        if (string.IsNullOrWhiteSpace(endpoint))
            return null;
        string needle = endpoint.Trim();
        foreach (var kv in Profiles)
        {
            string ep = kv.Value.ResolvedEndpoint();
            if (string.IsNullOrWhiteSpace(ep)) continue;
            if (string.Equals(ep, needle, StringComparison.OrdinalIgnoreCase))
                return kv.Key;
            // Manual registry may use "http=host:port;https=..."
            if (needle.Contains(ep, StringComparison.OrdinalIgnoreCase))
                return kv.Key;
        }
        return null;
    }

    /// <summary>Legacy name — same as FindIdByEndpoint.</summary>
    public static string? FindIdByPacUrl(string? pacUrl) => FindIdByEndpoint(pacUrl);
}
