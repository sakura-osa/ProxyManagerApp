using Shared.Logging;
using Shared.Settings;
using Shared.Utils;
using static Shared.Logging.Logger;

namespace Shared.Update;


public static class UpdaterSettings
{
    private static UpdaterSection U => ConfigManager.Current.Updater;

    public static string GitHubRepository
    {
        get => string.IsNullOrWhiteSpace(U.GitHubRepository)
            ? "sakura-osa/ProxyManagerApp"
            : U.GitHubRepository.Trim();
        set
        {
            var v = (value ?? string.Empty).Trim().Trim('/');
            if (v.Length == 0)
                v = "sakura-osa/ProxyManagerApp";
            if (!System.Text.RegularExpressions.Regex.IsMatch(v, @"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"))
                throw new ArgumentException("GitHub repository must use owner/name format.", nameof(value));
            if (string.Equals(U.GitHubRepository, v, StringComparison.Ordinal))
                return;
            U.GitHubRepository = v;
            ConfigManager.Save();
        }
    }

    /// <summary>daily | weekly | monthly (default daily).</summary>
    public static string AutoCheckInterval
    {
        get
        {
            var v = (U.AutoCheckInterval ?? "daily").Trim().ToLowerInvariant();
            return v is "weekly" or "monthly" ? v : "daily";
        }
        set
        {
            var v = (value ?? "daily").Trim().ToLowerInvariant();
            if (v is not ("daily" or "weekly" or "monthly"))
                v = "daily";
            if (string.Equals(U.AutoCheckInterval, v, StringComparison.OrdinalIgnoreCase))
                return;
            U.AutoCheckInterval = v;
            ConfigManager.Save();
        }
    }

    public static int AutoCheckHour
    {
        get => Math.Clamp(U.AutoCheckHour, 0, 23);
        set
        {
            int v = Math.Clamp(value, 0, 23);
            if (U.AutoCheckHour == v) return;
            U.AutoCheckHour = v;
            ConfigManager.Save();
        }
    }

    public static int AutoCheckMinute
    {
        get => Math.Clamp(U.AutoCheckMinute, 0, 59);
        set
        {
            int v = Math.Clamp(value, 0, 59);
            if (U.AutoCheckMinute == v) return;
            U.AutoCheckMinute = v;
            ConfigManager.Save();
        }
    }

    /// <summary>
    /// True when an automatic check is due: at/after the scheduled local time,
    /// and at least one full interval has elapsed since <see cref="LastCheck"/>.
    /// Never-checked (LastCheck == default) is due once the scheduled time of day has passed today.
    /// </summary>
    public static bool IsTimeToCheck()
    {
        if (!AutoCheckEnabled)
            return false;
        var now = DateTime.Now;
        var last = U.LastCheck;
        var scheduledToday = new DateTime(now.Year, now.Month, now.Day, AutoCheckHour, AutoCheckMinute, 0);

        if (last == default || last == DateTime.MinValue)
            return now >= scheduledToday;

        // Next due = last check date advanced by interval, at scheduled clock time.
        var baseDate = last.Date;
        DateTime nextDate = AutoCheckInterval switch
        {
            "weekly" => baseDate.AddDays(7),
            "monthly" => baseDate.AddMonths(1),
            _ => baseDate.AddDays(1),
        };
        var nextDue = new DateTime(nextDate.Year, nextDate.Month, nextDate.Day, AutoCheckHour, AutoCheckMinute, 0);
        // If last check was before today's scheduled time and interval is daily, allow same-day schedule.
        if (AutoCheckInterval == "daily" && last < scheduledToday && now >= scheduledToday)
            return true;
        return now >= nextDue;
    }

    /// <summary>
    /// Next local time an automatic check should run, or null when auto-check is off.
    /// Aligns with <see cref="IsTimeToCheck"/>.
    /// </summary>
    public static DateTime? GetNextDueTime(DateTime? now = null)
    {
        if (!AutoCheckEnabled)
            return null;
        var n = now ?? DateTime.Now;
        var last = U.LastCheck;
        var scheduledToday = new DateTime(n.Year, n.Month, n.Day, AutoCheckHour, AutoCheckMinute, 0);

        if (last == default || last == DateTime.MinValue)
            return scheduledToday;

        if (AutoCheckInterval == "daily" && last < scheduledToday)
            return scheduledToday;

        var baseDate = last.Date;
        DateTime nextDate = AutoCheckInterval switch
        {
            "weekly" => baseDate.AddDays(7),
            "monthly" => baseDate.AddMonths(1),
            _ => baseDate.AddDays(1),
        };
        var nextDue = new DateTime(nextDate.Year, nextDate.Month, nextDate.Day, AutoCheckHour, AutoCheckMinute, 0);
        // If nextDue is still at/before last, advance one more interval from scheduled clock on last's day.
        if (nextDue <= last)
        {
            nextDate = AutoCheckInterval switch
            {
                "weekly" => last.Date.AddDays(7),
                "monthly" => last.Date.AddMonths(1),
                _ => last.Date.AddDays(1),
            };
            nextDue = new DateTime(nextDate.Year, nextDate.Month, nextDate.Day, AutoCheckHour, AutoCheckMinute, 0);
        }
        return nextDue;
    }

    public static string LastCheckDisplay
    {
        get
        {
            var last = U.LastCheck;
            if (last == default || last == DateTime.MinValue)
                return "never";
            return last.ToString("o");
        }
    }

    public static void MarkCheckedNow()
    {
        U.LastCheck = DateTime.Now;
        ConfigManager.Save();
    }
    public static bool AutoCheckEnabled
    {
        get => U.AutoCheck;
        set
        {
            U.AutoCheck = value;
            ConfigManager.Save(); // Persist the setting.
        }
    }
    public static string? SkipVersion
    {
        get => string.IsNullOrWhiteSpace(U.SkipVersion) ? "" : U.SkipVersion;
        set
        {
            var v = value ?? "";
            if (U.SkipVersion == v)
                return;
            U.SkipVersion = v;
            ConfigManager.Save();
        }
    }

    /// <summary>
    /// Stored DPAPI-protected (see ConfigManager.Protector). Assigning an empty value clears the token.
    /// </summary>
    public static string GitHubToken
    {
        get
        {
            if (string.IsNullOrWhiteSpace(U.GitHubToken))
                return "";

            return ConfigManager.Protector.Unprotect(U.GitHubToken) ?? "";
        }
        set
        {
            var v = (value ?? "").Trim();
            if (v == GitHubToken)
                return; // unchanged: do not rewrite the file (DPAPI output differs on every call)

            U.GitHubToken = v.Length == 0 ? "" : ConfigManager.Protector.Protect(v);
            ConfigManager.Save();
        }
    }

    public static DateTime LastCheck
    {
        get => U.LastCheck;
        set
        {
            U.LastCheck = value;
            ConfigManager.Save();
        }
    }

    public static bool IsVersionSkipped(string version) =>
        string.Equals(SkipVersion, version, StringComparison.OrdinalIgnoreCase);

    public static LogLevel LogLevel
    {
        get
        {
            if (Enum.TryParse<LogLevel>(U.LogLevel, true, out var level))
                return level;
            return LogLevel.Info;
        }
        set
        {
            U.LogLevel = value.ToString();
            ConfigManager.Save();

            // Apply the setting at runtime.
            Logger.SetLogLevel(value);
        }
    }

    public static string? LogDir
    {
        get => string.IsNullOrWhiteSpace(U.LogDir) ? null : U.LogDir;
        set
        {
            U.LogDir = value ?? string.Empty;
            ConfigManager.Save();

            // Switch the log directory at runtime without restarting.
            Logger.SetLogDirectory(
                string.IsNullOrWhiteSpace(value)
                    ? ConfigPaths.LogsDir
                    : value);
        }
    }
        public static bool AutoUpdate
    {
        get => U.AutoUpdate;
        set
        {
            U.AutoUpdate = value;
            ConfigManager.Save();
        }
    }

}
