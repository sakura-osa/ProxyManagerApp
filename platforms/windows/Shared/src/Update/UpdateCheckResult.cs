namespace Shared.Update;

public sealed class UpdateCheckResult
{
    public bool HasUpdate { get; init; }
    public string CurrentVersion { get; init; } = "";
    public string LatestVersion { get; init; } = "";
    public string ReleaseNotes { get; init; } = "";
    public string DownloadUrl { get; init; } = "";
    public string Repository { get; init; } = "sakura-osa/ProxyManagerApp";
    public DateTime PublishedAt { get; init; }
    public long AssetId { get; set; }

    /// <summary>Asset id of "&lt;zip&gt;.sha256" published by CI; 0 when the release has none.</summary>
    public long ChecksumAssetId { get; set; }
}
