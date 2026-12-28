using System.Text.Json;
using Shared.Lang;
using Shared.Settings;

internal sealed class PrivacyCheckRecord
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public string CheckType { get; set; } = "dns_leak";
    public string TriggerSource { get; set; } = "manual";
    public string Result { get; set; } = "error";
    public DateTime? StartedAtUtc { get; set; }
    public DateTime CompletedAtUtc { get; set; }
    public long? DurationMs { get; set; }
    public string Summary { get; set; } = "";
    public string Details { get; set; } = "";
}

internal static class PrivacyCheckHistory
{
    private static readonly object Gate = new();
    private static readonly string FilePath = Path.Combine(ConfigPaths.DataDir, "privacy-check-history.json");
    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };
    private static List<PrivacyCheckRecord>? _records;

    public static event Action? Changed;

    public static IReadOnlyList<PrivacyCheckRecord> Records
    {
        get { lock (Gate) return Load().OrderByDescending(r => r.CompletedAtUtc).ToArray(); }
    }

    public static string AggregateStatus
    {
        get
        {
            var latest = LatestByType();
            if (latest.Values.Any(r => r.Result is "failed" or "error")) return Localization.Get("Privacy_Abnormal");
            return latest.Count == 0 ? Localization.Get("Privacy_Unknown") : Localization.Get("Privacy_Normal");
        }
    }

    public static string LatestOverallResult
    {
        get
        {
            lock (Gate)
                return Load().OrderByDescending(r => r.CompletedAtUtc).FirstOrDefault()?.Result ?? "";
        }
    }

    public static DateTime? LastCheckAt
    {
        get
        {
            lock (Gate)
                return Load().Select(r => (DateTime?)r.CompletedAtUtc).Max();
        }
    }

    public static string StatusFor(string checkType)
    {
        var latest = LatestByType();
        return latest.TryGetValue(checkType, out var record) ? DisplayResult(record.Result) : "Not checked";
    }

    public static string TooltipDetails => $"{Localization.Get("Privacy_DnsLeak")}: {StatusFor("dns_leak")}\n{Localization.Get("Privacy_WebRTC")}: {StatusFor("webrtc")}";

    public static void Record(string checkType, string source, string result, string summary = "", string details = "", DateTime? startedAtUtc = null)
    {
        _ = RecordOrCorrect(checkType, source, result, summary, details, startedAtUtc, withinSeconds: 0);
    }

    /// <summary>
    /// Appends a new record, or updates the latest matching type/source record when it falls
    /// within <paramref name="withinSeconds"/> of now (used to correct a mistaken WebRTC result).
    /// Returns true when an existing record was updated.
    /// </summary>
    public static bool RecordOrCorrect(string checkType, string source, string result, string summary = "", string details = "", DateTime? startedAtUtc = null, double withinSeconds = 0)
    {
        if (checkType is not ("dns_leak" or "webrtc")) throw new ArgumentOutOfRangeException(nameof(checkType));
        if (source is not ("manual" or "automatic")) throw new ArgumentOutOfRangeException(nameof(source));
        if (result is not ("passed" or "failed" or "error")) throw new ArgumentOutOfRangeException(nameof(result));

        var completed = DateTime.UtcNow;
        bool corrected = false;
        lock (Gate)
        {
            var list = Load();
            if (withinSeconds > 0)
            {
                var existing = list
                    .Where(r => r.CheckType == checkType && r.TriggerSource == source)
                    .OrderByDescending(r => r.CompletedAtUtc)
                    .FirstOrDefault();
                if (existing != null && (completed - existing.CompletedAtUtc).TotalSeconds <= withinSeconds)
                {
                    existing.Result = result;
                    existing.CompletedAtUtc = completed;
                    existing.Summary = summary ?? "";
                    existing.Details = details ?? "";
                    if (startedAtUtc.HasValue)
                    {
                        existing.StartedAtUtc = startedAtUtc;
                        existing.DurationMs = Math.Max(0, (long)(completed - startedAtUtc.Value).TotalMilliseconds);
                    }
                    corrected = true;
                }
            }
            if (!corrected)
            {
                list.Add(new PrivacyCheckRecord
                {
                    CheckType = checkType,
                    TriggerSource = source,
                    Result = result,
                    StartedAtUtc = startedAtUtc,
                    CompletedAtUtc = completed,
                    DurationMs = startedAtUtc.HasValue
                        ? Math.Max(0, (long)(completed - startedAtUtc.Value).TotalMilliseconds)
                        : null,
                    Summary = summary ?? "",
                    Details = details ?? "",
                });
            }
            PruneLocked(AppSettings.PrivacyHistoryRetentionDays);
            SaveLocked();
        }
        Changed?.Invoke();
        return corrected;
    }

    public static void Reload()
    {
        lock (Gate)
            _records = null;
        _ = Records;
        Changed?.Invoke();
    }

    public static void Prune(int retentionDays)
    {
        lock (Gate)
        {
            if (PruneLocked(retentionDays)) SaveLocked();
        }
        Changed?.Invoke();
    }

    private static bool PruneLocked(int retentionDays)
    {
        if (retentionDays <= 0) return false;
        var records = Load();
        double availableDays = (DateTime.UtcNow - DateTime.MinValue).TotalDays;
        var cutoff = retentionDays >= availableDays
            ? DateTime.MinValue
            : DateTime.UtcNow.AddDays(-retentionDays);
        int count = records.RemoveAll(r => r.CompletedAtUtc < cutoff);
        return count > 0;
    }

    private static Dictionary<string, PrivacyCheckRecord> LatestByType()
    {
        lock (Gate)
            return Load().GroupBy(r => r.CheckType)
                .ToDictionary(g => g.Key, g => g.OrderByDescending(r => r.CompletedAtUtc).First());
    }

    private static string DisplayResult(string result) => result switch
    {
        "passed" => Localization.Get("Privacy_Passed"),
        "failed" => Localization.Get("Privacy_Failed"),
        "error" => Localization.Get("Privacy_Error"),
        _ => Localization.Get("Privacy_NotChecked"),
    };

    private static List<PrivacyCheckRecord> Load()
    {
        if (_records != null) return _records;
        try
        {
            _records = File.Exists(FilePath)
                ? JsonSerializer.Deserialize<List<PrivacyCheckRecord>>(File.ReadAllText(FilePath)) ?? new()
                : new();
        }
        catch
        {
            _records = new();
        }
        return _records;
    }

    private static void SaveLocked()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            string temp = FilePath + ".tmp";
            File.WriteAllText(temp, JsonSerializer.Serialize(Load(), JsonOptions));
            File.Move(temp, FilePath, true);
        }
        catch { /* A history write must not interrupt a privacy check or its UI. */ }
    }
}
