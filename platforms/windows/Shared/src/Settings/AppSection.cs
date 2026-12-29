using System.Text.Json;
using System.Text.Json.Serialization;

namespace Shared.Settings;

public sealed class AppSection
{
    public bool AlwaysOnTop { get; set; } = true;
    public bool ShowFloatingForm { get; set; } = true;

    /// <summary>
    /// Comma-separated tray menu item ids shown in the floating window context menu.
    /// Order is fixed (tray order). Empty = defaults.
    /// </summary>
    public string FloatingMenuItems { get; set; } = "";

    /// <summary>When true, tray and floating menus show keyboard shortcut hints. Default false.</summary>
    public bool ShowMenuShortcuts { get; set; } = false;

    public string DefaultProfileId { get; set; } = "";

    /// <summary>Mode chosen for the selected profile: "pac", "manual" or empty (profile decides).</summary>
    public string DefaultProfileMode { get; set; } = "";

    // Log configuration
    public string LogLevel { get; set; } = "Info";

    // Log directory (empty = app base directory)
    public string LogDir { get; set; } = "";

    public bool AutoStartup { get; set; } = true;

    /// <summary>
    /// Comma-separated country/region terms that make the DNS leak check report a leak
    /// (same setting as on macOS). Empty = built-in default.
    /// </summary>
    public string DnsLeakBlacklist { get; set; } = DefaultDnsLeakBlacklist;

    public const string DefaultDnsLeakBlacklist = "cn, jp, china, japan";

    /// <summary>Page opened by "interactive test" (same setting as the macOS DNS Leak tab). Empty = default.</summary>
    public string DnsLeakTestUrl { get; set; } = DefaultDnsLeakTestUrl;

    public const string DefaultDnsLeakTestUrl = "https://browserleaks.com/dns";

    /// <summary>When true, run a background DNS leak check on a fixed interval.</summary>
    public bool DnsLeakScheduleEnabled { get; set; } = false;

    /// <summary>Interval unit: "hours" or "days".</summary>
    public string DnsLeakScheduleUnit { get; set; } = "hours";

    /// <summary>Interval value (hours or days). Default 6 hours.</summary>
    public int DnsLeakScheduleValue { get; set; } = 6;

    /// <summary>When true, run a background DNS leak check after a successful proxy switch.</summary>
    
    public bool DnsLeakCheckOnSwitch { get; set; } = true;

    /// <summary>ISO timestamp of last completed DNS leak check.</summary>
    public string DnsLeakLastCheckAt { get; set; } = "";
    /// <summary>clear | leak | failed</summary>
    public string DnsLeakLastResult { get; set; } = "";
    /// <summary>manual | scheduled | switch</summary>
    public string DnsLeakLastSource { get; set; } = "";

    public const string DefaultWebRTCTestUrl = "https://browserleaks.com/webrtc";
    public string WebRTCTestUrl { get; set; } = DefaultWebRTCTestUrl;
    public string WebRTCLastTestedAt { get; set; } = "";

    /// <summary>Retention period for privacy check history, in whole days.</summary>
    public int PrivacyHistoryRetentionDays { get; set; } = 90;


    /// <summary>UI language (BCP-47 name, e.g. "en-US", "zh-CN").</summary>
    public string Lang { get; set; } = "en-US";

    /// <summary>Unknown fields written by a newer version; preserved so a save never strips them.</summary>
    [JsonExtensionData]
    public Dictionary<string, JsonElement>? Extra { get; set; }
}
