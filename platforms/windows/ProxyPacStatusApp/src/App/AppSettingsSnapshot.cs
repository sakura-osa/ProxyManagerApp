using Shared.Settings;
using Shared.Update;

public sealed class AppSettingsSnapshot
{
    public bool EnablePac { get; init; }
    public string? PacProfileId { get; init; }
    public string? GitHubToken { get; init; }

    public DateTime LastCheck { get; init; }
    public string ActiveSignature { get; init; } = "";
    public required string Lang { get; init; }

    public static AppSettingsSnapshot Capture()
    {
        return new AppSettingsSnapshot
        {
            EnablePac = AppSettings.EnablePac,
            PacProfileId = AppSettings.DefaultProfileId,
            GitHubToken = UpdaterSettings.GitHubToken,
            LastCheck = UpdaterSettings.LastCheck,
            ActiveSignature = ActiveProfileSignature(),
            Lang = AppSettings.Lang ?? "en-US",
        };
    }

    /// <summary>Changes whenever something the system actually receives from the active profile changes.</summary>
    public static string ActiveProfileSignature()
    {
        var p = ProxyProfileManager.DefaultProfile;
        return p == null ? "" : $"{p.Kind}|{p.ResolvedEndpoint()}|{p.WinHttpProxy}|{p.Dns}";
    }
}
