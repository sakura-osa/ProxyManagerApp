using System.Text.Json;

namespace Shared.Update;

/// <summary>
/// Turns a GitHub "releases/latest" JSON payload into an <see cref="UpdateCheckResult"/>.
/// Pure (no network, no UI) so it can be unit-tested.
/// </summary>
public static class ReleaseParser
{
    public static UpdateCheckResult Parse(string json, string repository, string zipName, string currentVersion)
    {
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;

        string tag = root.TryGetProperty("tag_name", out var tagProp) ? tagProp.GetString() ?? "" : "";
        if (!SemVer.TryParse(tag, out var latest))
            throw new InvalidDataException($"Release tag '{tag}' is not a valid version.");

        if (!root.TryGetProperty("assets", out var assets) || assets.ValueKind != JsonValueKind.Array)
            throw new InvalidDataException($"Release {tag} has no assets. Expected '{zipName}'.");

        JsonElement? zip = null, checksum = null;
        string checksumName = ReleaseAssets.ChecksumName(zipName);
        foreach (var a in assets.EnumerateArray())
        {
            string? name = a.TryGetProperty("name", out var n) ? n.GetString() : null;
            if (name == null) continue;
            if (string.Equals(name, zipName, StringComparison.OrdinalIgnoreCase)) zip ??= a;
            else if (string.Equals(name, checksumName, StringComparison.OrdinalIgnoreCase)) checksum ??= a;
        }

        if (zip == null)
            throw new InvalidDataException($"Release asset '{zipName}' not found in {repository} {tag}.");

        DateTime published = DateTime.MinValue;
        if (root.TryGetProperty("published_at", out var pub))
            pub.TryGetDateTime(out published);

        return new UpdateCheckResult
        {
            CurrentVersion = currentVersion,
            LatestVersion = latest.ToString(),
            HasUpdate = latest.IsNewerThan(SemVer.ParseOrZero(currentVersion)),
            ReleaseNotes = root.TryGetProperty("body", out var body) ? body.GetString() ?? "" : "",
            DownloadUrl = zip.Value.TryGetProperty("browser_download_url", out var url) ? url.GetString() ?? "" : "",
            PublishedAt = published,
            AssetId = zip.Value.GetProperty("id").GetInt64(),
            ChecksumAssetId = checksum is { } c ? c.GetProperty("id").GetInt64() : 0,
            Repository = repository,
        };
    }
}
