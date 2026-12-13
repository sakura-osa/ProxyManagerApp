using System.Text.Json;
using System.Text.Json.Serialization;

namespace Shared.Settings;

public sealed class UpdaterSection
{
    public bool AutoCheck { get; set; } = true;
    public string GitHubRepository { get; set; } = "sakura-osa/ProxyManagerApp";
    public string SkipVersion { get; set; } = "";
    public DateTime LastCheck { get; set; }

    /// <summary>DPAPI-protected GitHub token (see ISecretProtector). Never stored in clear text.</summary>
    public string GitHubToken { get; set; } = "";

    public string LogLevel { get; set; } = "Info";

    // Log directory (empty = app base directory)
    public string LogDir { get; set; } = "";
    public bool AutoUpdate { get; set; } = false;

    /// <summary>Unknown fields written by a newer version; preserved so a save never strips them.</summary>
    [JsonExtensionData]
    public Dictionary<string, JsonElement>? Extra { get; set; }
}
