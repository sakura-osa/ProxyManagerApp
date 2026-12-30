using Shared.Lang;
using Shared.Logging;
using Shared.Notifications;
using Shared.Settings;

/// <summary>
/// Typed accessors over config.json (settings) and state.json (runtime state).
/// Setters skip the write when the value did not change, and saves are debounced by ConfigManager,
/// so UI refreshes no longer cause disk writes.
/// </summary>
public static class AppSettings
{
    private static AppSection A => ConfigManager.Current.App;
    private static AppState S => ConfigManager.State;

    /// <summary>Floating bar position (state, not a setting).</summary>
    public static Point WindowLocation
    {
        get => new(S.WindowX, S.WindowY);
        set
        {
            if (S.WindowX == value.X && S.WindowY == value.Y)
                return;
            S.WindowX = value.X;
            S.WindowY = value.Y;
            ConfigManager.SaveState();
        }
    }

    /// <summary>Whether PAC is enabled (mirrors the registry; kept in state.json).</summary>
    public static bool EnablePac
    {
        get => S.EnablePac;
        set
        {
            if (S.EnablePac == value)
                return;
            S.EnablePac = value;
            ConfigManager.SaveState();
        }
    }

    /// <summary>Keep the floating window on top.</summary>
    public static bool AlwaysOnTop
    {
        get => A.AlwaysOnTop;
        set => Set(A.AlwaysOnTop, value, v => A.AlwaysOnTop = v);
    }

    /// <summary>Show the floating window.</summary>
    public static bool ShowFloatingForm
    {
        get => A.ShowFloatingForm;
        set => Set(A.ShowFloatingForm, value, v => A.ShowFloatingForm = v);
    }

    /// <summary>Comma-separated floating context menu item ids (tray order). Empty = defaults.</summary>
    public static string FloatingMenuItems
    {
        get => A.FloatingMenuItems ?? "";
        set => Set(A.FloatingMenuItems ?? "", value ?? "", v => A.FloatingMenuItems = v);
    }

    /// <summary>Show keyboard shortcut hints in tray and floating menus. Default false.</summary>
    public static bool ShowMenuShortcuts
    {
        get => A.ShowMenuShortcuts;
        set => Set(A.ShowMenuShortcuts, value, v => A.ShowMenuShortcuts = v);
    }

    /// <summary>Id of the selected proxy profile.</summary>
    public static string DefaultProfileId
    {
        get => A.DefaultProfileId;
        set => Set(A.DefaultProfileId, value ?? "", v => A.DefaultProfileId = v);
    }

    /// <summary>Mode chosen for the selected profile; null lets the profile decide.</summary>
    public static ProxyMode? DefaultProfileMode
    {
        get => (A.DefaultProfileMode ?? "").Trim().ToLowerInvariant() switch
        {
            "pac" => ProxyMode.Pac,
            "manual" => ProxyMode.Manual,
            _ => null,
        };
        set => Set(A.DefaultProfileMode ?? "", value switch
        {
            ProxyMode.Pac => "pac",
            ProxyMode.Manual => "manual",
            _ => "",
        }, v => A.DefaultProfileMode = v);
    }

    public static LogLevel LogLevel
    {
        get => Enum.TryParse<LogLevel>(A.LogLevel, true, out var level) ? level : LogLevel.Info;
        set
        {
            Set(A.LogLevel, value.ToString(), v => A.LogLevel = v);
            Logger.SetLogLevel(value); // hot switch
        }
    }

    public static string? LogDir
    {
        get => string.IsNullOrWhiteSpace(A.LogDir) ? null : A.LogDir;
        set
        {
            Set(A.LogDir, value ?? string.Empty, v => A.LogDir = v);
            Logger.SetLogDirectory(
                string.IsNullOrWhiteSpace(value)
                    ? ConfigPaths.LogsDir
                    : value); // hot switch, no restart
        }
    }

    /// <summary>Terms that count as a DNS leak; edit "DnsLeakBlacklist" in config.json (hot reloaded).</summary>
    public static string DnsLeakBlacklist
    {
        get => string.IsNullOrWhiteSpace(A.DnsLeakBlacklist) ? AppSection.DefaultDnsLeakBlacklist : A.DnsLeakBlacklist;
        set => Set(A.DnsLeakBlacklist, value ?? "", v => A.DnsLeakBlacklist = v);
    }

    /// <summary>Page opened by the interactive DNS leak test.</summary>
    public static string DnsLeakTestUrl
    {
        get => string.IsNullOrWhiteSpace(A.DnsLeakTestUrl) ? AppSection.DefaultDnsLeakTestUrl : A.DnsLeakTestUrl;
        set => Set(A.DnsLeakTestUrl, value ?? "", v => A.DnsLeakTestUrl = v);
    }

    /// <summary>UI language, e.g. "en-US" or "zh-CN".</summary>
    public static string Lang
    {
        get => string.IsNullOrWhiteSpace(A.Lang) ? "en-US" : A.Lang;
        set => Set(A.Lang, string.IsNullOrWhiteSpace(value) ? "en-US" : value.Trim(), v => A.Lang = v);
    }

    public static bool DnsLeakScheduleEnabled
    {
        get => A.DnsLeakScheduleEnabled;
        set => Set(A.DnsLeakScheduleEnabled, value, v => A.DnsLeakScheduleEnabled = v);
    }

    public static string DnsLeakScheduleUnit
    {
        get => string.IsNullOrWhiteSpace(A.DnsLeakScheduleUnit) ? "hours" : A.DnsLeakScheduleUnit;
        set => Set(A.DnsLeakScheduleUnit, value ?? "hours", v => A.DnsLeakScheduleUnit = v);
    }

    public static int DnsLeakScheduleValue
    {
        get => A.DnsLeakScheduleValue <= 0 ? 6 : A.DnsLeakScheduleValue;
        set => Set(A.DnsLeakScheduleValue, value <= 0 ? 6 : value, v => A.DnsLeakScheduleValue = v);
    }

    public static bool DnsLeakCheckOnSwitch
    {
        get => A.DnsLeakCheckOnSwitch;
        set => Set(A.DnsLeakCheckOnSwitch, value, v => A.DnsLeakCheckOnSwitch = v);
    }

    public static string DnsLeakLastCheckAt
    {
        get => A.DnsLeakLastCheckAt ?? "";
        set => Set(A.DnsLeakLastCheckAt, value ?? "", v => A.DnsLeakLastCheckAt = v);
    }
    public static string DnsLeakLastResult
    {
        get => A.DnsLeakLastResult ?? "";
        set => Set(A.DnsLeakLastResult, value ?? "", v => A.DnsLeakLastResult = v);
    }
    public static string DnsLeakLastSource
    {
        get => A.DnsLeakLastSource ?? "";
        set => Set(A.DnsLeakLastSource, value ?? "", v => A.DnsLeakLastSource = v);
    }

    public static string WebRTCTestUrl
    {
        get => string.IsNullOrWhiteSpace(A.WebRTCTestUrl) ? AppSection.DefaultWebRTCTestUrl : A.WebRTCTestUrl;
        set => Set(A.WebRTCTestUrl, value ?? "", v => A.WebRTCTestUrl = v);
    }
    public static string WebRTCLastTestedAt
    {
        get => A.WebRTCLastTestedAt ?? "";
        set => Set(A.WebRTCLastTestedAt, value ?? "", v => A.WebRTCLastTestedAt = v);
    }

    /// <summary>
    /// Optional UI notification hook for abnormal privacy results (failed/error).
    /// DnsLeakScheduler wires this to ShowNotification; unit tests leave it null.
    /// </summary>
    public static Action<string, string>? PrivacyAbnormalNotified { get; set; }

    public static int PrivacyHistoryRetentionDays
    {
        get => A.PrivacyHistoryRetentionDays > 0 ? A.PrivacyHistoryRetentionDays : 90;
        set
        {
            if (value <= 0) throw new ArgumentOutOfRangeException(nameof(value));
            Set(A.PrivacyHistoryRetentionDays, value, v => A.PrivacyHistoryRetentionDays = v);
            PrivacyCheckHistory.Prune(value);
        }
    }

    // --- Remote privacy notifications (Bark / Telegram) ---

    public static bool RemoteNotificationsEnabled
    {
        get => A.RemoteNotificationsEnabled;
        set => Set(A.RemoteNotificationsEnabled, value, v => A.RemoteNotificationsEnabled = v);
    }

    public static bool BarkEnabled
    {
        get => A.BarkEnabled;
        set => Set(A.BarkEnabled, value, v => A.BarkEnabled = v);
    }

    public static string BarkServerUrl
    {
        get => string.IsNullOrWhiteSpace(A.BarkServerUrl) ? "https://api.day.app" : A.BarkServerUrl;
        set => Set(A.BarkServerUrl, string.IsNullOrWhiteSpace(value) ? "https://api.day.app" : value.Trim(), v => A.BarkServerUrl = v);
    }

    public static bool BarkAllowInsecureTLS
    {
        get => A.BarkAllowInsecureTLS;
        set => Set(A.BarkAllowInsecureTLS, value, v => A.BarkAllowInsecureTLS = v);
    }

    /// <summary>Plaintext device key; stored DPAPI-protected in config.</summary>
    public static string BarkDeviceKey
    {
        get
        {
            string stored = A.BarkDeviceKeyProtected ?? "";
            if (string.IsNullOrEmpty(stored)) return "";
            return ConfigManager.Protector.Unprotect(stored) ?? stored;
        }
        set
        {
            string plain = value?.Trim() ?? "";
            string protectedValue = string.IsNullOrEmpty(plain) ? "" : ConfigManager.Protector.Protect(plain);
            Set(A.BarkDeviceKeyProtected, protectedValue, v => A.BarkDeviceKeyProtected = v);
        }
    }

    public static bool TelegramEnabled
    {
        get => A.TelegramEnabled;
        set => Set(A.TelegramEnabled, value, v => A.TelegramEnabled = v);
    }

    /// <summary>Plaintext bot token; stored DPAPI-protected in config.</summary>
    public static string TelegramBotToken
    {
        get
        {
            string stored = A.TelegramBotTokenProtected ?? "";
            if (string.IsNullOrEmpty(stored)) return "";
            return ConfigManager.Protector.Unprotect(stored) ?? stored;
        }
        set
        {
            string plain = value?.Trim() ?? "";
            string protectedValue = string.IsNullOrEmpty(plain) ? "" : ConfigManager.Protector.Protect(plain);
            Set(A.TelegramBotTokenProtected, protectedValue, v => A.TelegramBotTokenProtected = v);
        }
    }

    public static string TelegramChatId
    {
        get => A.TelegramChatId ?? "";
        set => Set(A.TelegramChatId, value?.Trim() ?? "", v => A.TelegramChatId = v);
    }

    public static void RecordDnsLeakCheck(string result, string source, string summary = "", string details = "")
    {
        string normalized = result switch
        {
            "clear" or "passed" => "passed",
            "leak" => "failed",
            "error" => "error",
            "failed" => "error",
            _ => "error",
        };
        string trigger = source switch
        {
            "manual" => "manual",
            "automatic" or "scheduled" or "switch" => "automatic",
            _ => throw new ArgumentOutOfRangeException(nameof(source)),
        };
        DnsLeakLastCheckAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss");
        DnsLeakLastResult = result;
        DnsLeakLastSource = source;
        PrivacyCheckHistory.Record("dns_leak", trigger, normalized, summary, details);
        if (normalized is "failed" or "error")
        {
            PrivacyAbnormalNotified?.Invoke(Localization.Get("Privacy_DnsLeakCheck"), summary);
            PrivacyNotificationDispatcher.NotifyAbnormal(
                A, ConfigManager.Protector, "dns_leak", normalized, summary);
        }
    }

    /// <summary>
    /// Records a WebRTC result. Recent manual entries (within 5 minutes) are updated in place
    /// so a mistaken click can be corrected without creating a duplicate.
    /// Returns true when an existing record was corrected.
    /// </summary>
    public static bool RecordWebRTCCheck(string result, string summary = "", string details = "", string source = "manual")
    {
        string normalized = result switch
        {
            "passed" => "passed",
            "failed" => "failed",
            _ => "error",
        };
        if (source is not ("manual" or "automatic")) throw new ArgumentOutOfRangeException(nameof(source));
        WebRTCLastTestedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss");
        bool corrected = PrivacyCheckHistory.RecordOrCorrect("webrtc", source, normalized, summary, details, withinSeconds: 300);
        if (normalized is "failed" or "error")
        {
            PrivacyAbnormalNotified?.Invoke(Localization.Get("Privacy_WebRTCCheck"), summary);
            PrivacyNotificationDispatcher.NotifyAbnormal(
                A, ConfigManager.Protector, "webrtc", normalized, summary);
        }
        return corrected;
    }

    public static void RecordWebRTCTestOpened()
    {
        WebRTCLastTestedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss");
    }

    public static void OpenWebRTCTest()
    {
        string url = (WebRTCTestUrl ?? "").Trim();
        if (url.Length == 0)
            url = AppSection.DefaultWebRTCTestUrl;
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)
            || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
            return;
        try
        {
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
            {
                FileName = uri.AbsoluteUri,
                UseShellExecute = true,
            });
            RecordWebRTCTestOpened();
        }
        catch { /* ignore */ }
    }

    /// <summary>Scheduled interval in milliseconds.</summary>
    public static int DnsLeakScheduleIntervalMs
    {
        get
        {
            int v = Math.Max(1, DnsLeakScheduleValue);
            bool days = string.Equals(DnsLeakScheduleUnit, "days", StringComparison.OrdinalIgnoreCase);
            if (days) return Math.Min(30, v) * 24 * 60 * 60 * 1000;
            return Math.Min(168, v) * 60 * 60 * 1000;
        }
    }


    public static bool AutoStartup
    {
        get => A.AutoStartup;
        set => Set(A.AutoStartup, value, v => A.AutoStartup = v);
    }

    private static void Set<T>(T current, T value, Action<T> assign)
    {
        if (EqualityComparer<T>.Default.Equals(current, value))
            return;
        assign(value);
        ConfigManager.Save();
    }
}
