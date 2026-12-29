public class SettingsResult
{
    public bool EnablePac = false;
    public bool AlwaysOnTop = true;
    public bool ShowFloating = true;
    public string FloatingMenuItems = "";
    public bool ShowMenuShortcuts = false;
    public string? DefaultProfileId = "auto_hosted";
    public bool AutoCheck = true;
    public string AutoCheckInterval = "daily";
    public int AutoCheckHour = 9;
    public int AutoCheckMinute = 0;
    public string GitHubToken = "";
    public string GitHubRepository = "sakura-osa/ProxyManagerApp";
    public bool AutoStartup = true;
    public bool AutoUpdate = false;
    public string Lang = "en-US";
    public string? DnsLeakBlacklist;
    public string? WebRTCTestUrl;
    public string? DnsLeakTestUrl;
    public bool DnsLeakScheduleEnabled;
    public string DnsLeakScheduleUnit = "hours";
    public int DnsLeakScheduleValue = 6;
    public bool DnsLeakCheckOnSwitch = true;
    public Dictionary<string, Shared.Settings.ProxyProfile>? Profiles;

    /// <summary>Proxy bypass list (one host pattern per line or semicolon-separated).</summary>
    public List<string>? BypassDomains;
}
