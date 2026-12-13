using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using Shared.Lang;
using static Shared.Logging.Logger;

namespace Shared.Settings;

/// <summary>
/// Loads, validates, migrates and saves config.json (user settings + profiles) and state.json
/// (disposable runtime state). Design goals:
///   * the app always starts: any failure falls back to a backup, then to shipped defaults;
///   * writes are atomic, debounced and backed up;
///   * unknown/newer data is never destroyed (extension data + read-only mode);
///   * the public surface (Current / Save) matches the old ConfigManager so callers barely change.
/// </summary>
public static class ConfigManager
{
    private const int BackupCount = 3;
    private const int MaxStartupAttempts = 3;
    private const int KeepSnapshots = 5;
    private const int KeepCorruptFiles = 5;
    private const int DebounceMs = 400;
    private const int WatchDebounceMs = 500;

    private static readonly JsonSerializerOptions Json = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true,
        ReadCommentHandling = JsonCommentHandling.Skip,
        AllowTrailingCommas = true,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    private static readonly JsonDocumentOptions DocOptions = new()
    {
        CommentHandling = JsonCommentHandling.Skip,
        AllowTrailingCommas = true,
    };

    private static readonly object Gate = new();
    private static readonly List<Func<string>> Notices = new();

    private static volatile AppConfig? _config;
    private static volatile AppState? _state;
    private static bool _configDirty;
    private static bool _stateDirty;
    private static bool _stateFileExisted;
    private static string? _lastConfigHash;
    private static System.Threading.Timer? _saveTimer;
    private static System.Threading.Timer? _watchTimer;
    private static FileSystemWatcher? _watcher;

    // ------------------------------------------------------------------ public surface

    /// <summary>Secrets protector. The apps set the DPAPI implementation before touching config.</summary>
    public static ISecretProtector Protector { get; set; } = new PlainSecretProtector();

    /// <summary>Minimum time between rolling-backup rotations (tests set this to zero).</summary>
    public static TimeSpan BackupMinInterval { get; set; } = TimeSpan.FromMinutes(10);

    /// <summary>True when config.json came from a newer app; config is never written back.</summary>
    public static bool IsReadOnly { get; private set; }

    /// <summary>True when repeated startup failures forced defaults.</summary>
    public static bool SafeMode { get; private set; }

    /// <summary>Raised (on a thread-pool thread) after config.json was edited externally and reloaded.</summary>
    public static event Action? Changed;

    /// <summary>Raised when an external edit could not be parsed; the previous settings stay active.</summary>
    public static event Action<string>? ReloadFailed;

    public static AppConfig Current
    {
        get
        {
            var c = _config;
            if (c != null) return c;
            lock (Gate) { EnsureLoaded(); return _config!; }
        }
    }

    public static AppState State
    {
        get
        {
            var s = _state;
            if (s != null) return s;
            lock (Gate) { EnsureLoaded(); return _state!; }
        }
    }

    /// <summary>Marks config.json dirty and schedules a debounced atomic write.</summary>
    public static void Save()
    {
        lock (Gate) { _configDirty = true; }
        ArmSaveTimer();
    }

    /// <summary>Marks state.json dirty and schedules a debounced atomic write.</summary>
    public static void SaveState()
    {
        lock (Gate) { _stateDirty = true; }
        ArmSaveTimer();
    }

    /// <summary>Edit config under the store lock, then save.</summary>
    public static void Mutate(Action<AppConfig> edit)
    {
        lock (Gate) { edit(Current); }
        Save();
    }

    /// <summary>Write anything pending right now (call on exit and before updates).</summary>
    public static void Flush()
    {
        lock (Gate)
        {
            if (_config == null && _state == null)
                return;

            if (_configDirty && !IsReadOnly && _config != null)
            {
                try
                {
                    var bytes = Serialize(_config);
                    AtomicFile.RotateBackups(ConfigPaths.ConfigFile, BackupCount, BackupMinInterval);
                    AtomicFile.WriteAllBytes(ConfigPaths.ConfigFile, bytes);
                    _lastConfigHash = AtomicFile.Hash(bytes);
                    _configDirty = false;
                }
                catch (Exception ex) { Exception("ConfigManager.Flush(config)", ex); }
            }
            else if (IsReadOnly)
            {
                _configDirty = false;
            }

            if (_stateDirty && _state != null)
            {
                try
                {
                    AtomicFile.WriteAllBytes(ConfigPaths.StateFile, Serialize(_state));
                    _stateDirty = false;
                    _stateFileExisted = true;
                }
                catch (Exception ex) { Exception("ConfigManager.Flush(state)", ex); }
            }
        }
    }

    /// <summary>Human-readable messages produced while loading (reset, migrated, read-only...). Cleared on read.</summary>
    public static IReadOnlyList<string> TakeNotices()
    {
        lock (Gate)
        {
            var copy = Notices.Select(notice => notice()).ToList();
            Notices.Clear();
            return copy;
        }
    }

    /// <summary>Call once at startup, after config is loaded. Persists immediately.</summary>
    public static void BeginStartup()
    {
        lock (Gate)
        {
            EnsureLoaded();
            _state!.StartupAttempts++;
            _stateDirty = true;
        }
        Flush();
    }

    /// <summary>Call after the app has run cleanly (or is exiting normally).</summary>
    public static void MarkStartedCleanly()
    {
        lock (Gate)
        {
            if (_state == null || _state.StartupAttempts == 0)
                return;
            _state.StartupAttempts = 0;
            _stateDirty = true;
        }
        Flush();
    }

    /// <summary>Copy config and state to backups\&lt;version&gt;\ before an update replaces the exe.</summary>
    public static void SnapshotForUpgrade(string version)
    {
        try
        {
            Flush();
            string safe = string.Concat(version.Select(c => char.IsAsciiLetterOrDigit(c) || c is '.' or '-' or '_' ? c : '_'));
            if (safe.Length == 0) safe = "unknown";

            string dir = Path.Combine(ConfigPaths.BackupsDir, safe);
            Directory.CreateDirectory(dir);
            foreach (var src in new[] { ConfigPaths.ConfigFile, ConfigPaths.StateFile })
                if (File.Exists(src))
                    File.Copy(src, Path.Combine(dir, Path.GetFileName(src)), overwrite: true);
            Directory.SetLastWriteTimeUtc(dir, DateTime.UtcNow);

            foreach (var old in new DirectoryInfo(ConfigPaths.BackupsDir).GetDirectories()
                         .OrderByDescending(d => d.LastWriteTimeUtc).Skip(KeepSnapshots))
                try { old.Delete(recursive: true); } catch { /* best effort */ }
        }
        catch (Exception ex) { Exception("SnapshotForUpgrade", ex); }
    }

    /// <summary>Watch config.json for hand edits and reload them without a restart.</summary>
    public static void StartWatching()
    {
        lock (Gate)
        {
            EnsureLoaded();
            if (_watcher != null) return;
            try
            {
                Directory.CreateDirectory(ConfigPaths.DataDir);
                _watchTimer = new System.Threading.Timer(_ => OnExternalChange(), null, Timeout.Infinite, Timeout.Infinite);
                _watcher = new FileSystemWatcher(ConfigPaths.DataDir, ConfigPaths.ConfigFileName)
                {
                    NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.FileName | NotifyFilters.Size,
                    EnableRaisingEvents = true,
                };
                void Kick(object? s, EventArgs e) => _watchTimer?.Change(WatchDebounceMs, Timeout.Infinite);
                _watcher.Changed += Kick;
                _watcher.Created += Kick;
                _watcher.Renamed += Kick;
            }
            catch (Exception ex) { Exception("StartWatching", ex); }
        }
    }

    /// <summary>Tests only: drop all in-memory state so the next access loads from disk again.</summary>
    public static void ResetForTests()
    {
        lock (Gate)
        {
            _saveTimer?.Dispose(); _saveTimer = null;
            _watchTimer?.Dispose(); _watchTimer = null;
            _watcher?.Dispose(); _watcher = null;
            _config = null; _state = null;
            _configDirty = _stateDirty = _stateFileExisted = false;
            _lastConfigHash = null;
            IsReadOnly = SafeMode = false;
            Notices.Clear();
        }
    }

    // ------------------------------------------------------------------ loading

    private static void EnsureLoaded()
    {
        if (_config != null && _state != null)
            return;

        _state = LoadState();
        _config = LoadConfig();

        if (_configDirty || _stateDirty)
            Flush();
    }

    private static AppState LoadState()
    {
        AppState state = new();
        string path = ConfigPaths.StateFile;
        _stateFileExisted = false;

        if (File.Exists(path))
        {
            try
            {
                state = JsonSerializer.Deserialize<AppState>(AtomicFile.ReadAllBytesShared(path), Json) ?? new AppState();
                state.DnsBackup ??= new();
                _stateFileExisted = true;
            }
            catch (Exception ex)
            {
                Warn($"state.json unreadable, starting with fresh state: {ex.Message}");
                Quarantine(path, "state");
                state = new AppState();
            }
        }

        if (state.StartupAttempts >= MaxStartupAttempts)
        {
            SafeMode = true;
            state.StartupAttempts = 0;
            _stateDirty = true;
        }
        return state;
    }

    private static AppConfig LoadConfig()
    {
        var legacy = new LegacyState();

        if (SafeMode)
        {
            Warn("Safe mode: repeated startup failures, loading shipped defaults.");
            string? moved = Quarantine(ConfigPaths.ConfigFile, "safemode");
            Notices.Add(() => Localization.Get("Notice_SafeMode")
                             + (moved != null ? " " + string.Format(Localization.Get("Notice_SafeMode_KeptFileFormat"), Path.GetFileName(moved)) : ""));
            return SeedFromDefaults();
        }

        bool mainExisted = File.Exists(ConfigPaths.ConfigFile);
        bool mainFailed = false;
        string? mainQuarantined = null;

        foreach (var (path, kind) in BuildCandidates())
        {
            AppConfig cfg;
            int fileSchema;
            bool newer;
            try
            {
                cfg = ReadConfig(path, legacy, out fileSchema, out newer);
            }
            catch (Exception ex)
            {
                Warn($"Could not use {path}: {ex.Message}");
                if (kind == CandidateKind.Main)
                {
                    mainFailed = true;
                    if (ex is not NewerSchemaException)
                        mainQuarantined = Quarantine(path, "corrupt");
                }
                continue;
            }

            Normalize(cfg);

            if (kind == CandidateKind.Main)
            {
                _lastConfigHash = AtomicFile.Hash(AtomicFile.ReadAllBytesShared(path));
                if (newer)
                {
                    IsReadOnly = true;
                    Notices.Add(() => string.Format(Localization.Get("Notice_NewerSchema_Format"), fileSchema));
                }
            }
            else
            {
                _configDirty = true;
                if (kind == CandidateKind.Backup || kind == CandidateKind.Snapshot)
                    Notices.Add(() => mainQuarantined != null
                        ? string.Format(Localization.Get("Notice_ConfigRestoredBackup_KeptFileFormat"), Path.GetFileName(mainQuarantined))
                        : Localization.Get("Notice_ConfigRestoredBackup"));
            }

            if (fileSchema < ConfigMigrator.CurrentSchema && (kind == CandidateKind.Main || kind == CandidateKind.Legacy))
            {
                _configDirty = true;
                PreserveOriginal(path, fileSchema, move: kind == CandidateKind.Legacy);
                if (!_stateFileExisted)
                    ApplyLegacyState(legacy);
            }

            if (!newer)
                ApplyBuiltIns(cfg, announce: mainExisted || kind != CandidateKind.Legacy, treatAllDefaultsAsSeen: fileSchema < ConfigMigrator.CurrentSchema);
            return cfg;
        }

        // Nothing usable.
        if (mainFailed)
        {
            Notices.Add(() => mainQuarantined != null
                ? string.Format(Localization.Get("Notice_ConfigNoBackup_KeptFileFormat"), Path.GetFileName(mainQuarantined))
                : Localization.Get("Notice_ConfigNoBackup"));
            return SeedFromDefaults();
        }

        return SeedFromDefaults();
    }

    private enum CandidateKind { Main, Backup, Snapshot, Legacy }

    private static IEnumerable<(string Path, CandidateKind Kind)> BuildCandidates()
    {
        string main = ConfigPaths.ConfigFile;
        if (File.Exists(main))
            yield return (main, CandidateKind.Main);

        for (int i = 1; i <= BackupCount; i++)
        {
            string b = $"{main}.{i}";
            if (File.Exists(b))
                yield return (b, CandidateKind.Backup);
        }

        if (Directory.Exists(ConfigPaths.BackupsDir))
        {
            foreach (var d in new DirectoryInfo(ConfigPaths.BackupsDir).GetDirectories().OrderByDescending(x => x.LastWriteTimeUtc))
            {
                string f = Path.Combine(d.FullName, ConfigPaths.ConfigFileName);
                if (File.Exists(f))
                    yield return (f, CandidateKind.Snapshot);
            }
        }

        string legacy = ConfigPaths.LegacyConfigFile;
        if (!string.Equals(Path.GetFullPath(legacy), Path.GetFullPath(main), StringComparison.OrdinalIgnoreCase) && File.Exists(legacy))
            yield return (legacy, CandidateKind.Legacy);
    }

    /// <summary>Parse, upgrade in memory, deserialize. Never touches disk.</summary>
    private static AppConfig ReadConfig(string path, LegacyState legacy, out int fileSchema, out bool newer)
    {
        var node = JsonNode.Parse(AtomicFile.ReadAllBytesShared(path), null, DocOptions) as JsonObject
                   ?? throw new InvalidDataException("Root element is not a JSON object.");

        fileSchema = ConfigMigrator.GetSchema(node);
        newer = fileSchema > ConfigMigrator.CurrentSchema;
        if (!newer)
            ConfigMigrator.Upgrade(node, Protector, legacy);

        return node.Deserialize<AppConfig>(Json) ?? throw new InvalidDataException("Config deserialized to null.");
    }

    private static void Normalize(AppConfig cfg)
    {
        cfg.App ??= new AppSection();
        cfg.Updater ??= new UpdaterSection();
        cfg.Profiles ??= new Dictionary<string, ProxyProfile>();
        cfg.SeededProfileIds ??= new List<string>();

        foreach (var key in cfg.Profiles.Where(kv => kv.Value == null || string.IsNullOrWhiteSpace(kv.Key)).Select(kv => kv.Key).ToList())
            cfg.Profiles.Remove(key);

        cfg.App.DefaultProfileId ??= "";
        if (!cfg.Profiles.ContainsKey(cfg.App.DefaultProfileId))
            cfg.App.DefaultProfileId = cfg.Profiles.Keys.FirstOrDefault() ?? "";
    }

    /// <summary>First run, safe mode, or total recovery failure: start from the shipped defaults.</summary>
    private static AppConfig SeedFromDefaults()
    {
        var defaults = TryReadDefaults();
        if (defaults == null)
            Notices.Add(() => Localization.Get("Notice_DefaultsMissing"));

        var cfg = defaults ?? new AppConfig();
        Normalize(cfg);
        cfg.SeededProfileIds = cfg.Profiles.Keys.ToList();
        _configDirty = true;
        return cfg;
    }

    private static AppConfig? TryReadDefaults()
    {
        try
        {
            string path = ConfigPaths.DefaultsFile;
            if (!File.Exists(path)) return null;
            var cfg = ReadConfig(path, new LegacyState(), out _, out var newer);
            return newer ? null : cfg;
        }
        catch (Exception ex)
        {
            Warn($"Could not read defaults: {ex.Message}");
            return null;
        }
    }

    /// <summary>
    /// Offer built-in profiles added by a newer release exactly once. Profiles the user deleted stay deleted
    /// because their ids are recorded in SeededProfileIds.
    /// </summary>
    private static void ApplyBuiltIns(AppConfig cfg, bool announce, bool treatAllDefaultsAsSeen)
    {
        var defaults = TryReadDefaults();
        if (defaults == null) return;

        var added = new List<string>();
        foreach (var (id, profile) in defaults.Profiles)
        {
            if (cfg.SeededProfileIds.Contains(id))
                continue;

            cfg.SeededProfileIds.Add(id);
            _configDirty = true;

            if (treatAllDefaultsAsSeen || cfg.Profiles.ContainsKey(id))
                continue; // migrating users keep exactly the profiles they had

            cfg.Profiles[id] = profile;
            added.Add(profile.Name.Length > 0 ? profile.Name : id);
        }

        if (added.Count > 0 && announce)
            Notices.Add(() => string.Format(Localization.Get("Notice_ProfilesAddedFormat"), string.Join(", ", added)));
    }

    private static void ApplyLegacyState(LegacyState legacy)
    {
        var s = _state!;
        if (legacy.WindowX.HasValue) s.WindowX = legacy.WindowX.Value;
        if (legacy.WindowY.HasValue) s.WindowY = legacy.WindowY.Value;
        if (legacy.EnablePac.HasValue) s.EnablePac = legacy.EnablePac.Value;
        _stateDirty = true;
    }

    /// <summary>Keep the pre-migration file as config.json.v{N}.bak (moved for the legacy location).</summary>
    private static void PreserveOriginal(string path, int fileSchema, bool move)
    {
        try
        {
            string bak = $"{path}.v{fileSchema}.bak";
            if (File.Exists(bak)) return;
            if (move) File.Move(path, bak); else File.Copy(path, bak);
        }
        catch (Exception ex) { Warn($"Could not preserve original config: {ex.Message}"); }
    }

    private static string? Quarantine(string path, string reason)
    {
        try
        {
            if (!File.Exists(path)) return null;
            string dir = Path.GetDirectoryName(path)!;
            string name = Path.GetFileNameWithoutExtension(path);
            string target = Path.Combine(dir, $"{name}.{reason}-{DateTime.Now:yyyyMMddHHmmssfff}.json");
            File.Move(path, target);

            foreach (var f in new DirectoryInfo(dir).GetFiles($"{name}.{reason}-*.json")
                         .OrderByDescending(f => f.LastWriteTimeUtc).Skip(KeepCorruptFiles))
                try { f.Delete(); } catch { /* best effort */ }
            return target;
        }
        catch (Exception ex)
        {
            Warn($"Could not quarantine {path}: {ex.Message}");
            return null;
        }
    }

    // ------------------------------------------------------------------ saving / reloading

    private static void ArmSaveTimer()
    {
        lock (Gate)
        {
            _saveTimer ??= new System.Threading.Timer(_ =>
            {
                try { Flush(); } catch { /* never throw on a timer thread */ }
            }, null, Timeout.Infinite, Timeout.Infinite);
            _saveTimer.Change(DebounceMs, Timeout.Infinite);
        }
    }

    private static byte[] Serialize<T>(T value)
    {
        // Other threads may mutate the object while we serialize; retry on the resulting race.
        for (int i = 0; i < 3; i++)
        {
            try { return JsonSerializer.SerializeToUtf8Bytes(value, Json); }
            catch (InvalidOperationException) { Thread.Sleep(10); }
        }
        return JsonSerializer.SerializeToUtf8Bytes(value, Json);
    }

    internal static void OnExternalChange()
    {
        try
        {
            byte[] bytes = AtomicFile.ReadAllBytesShared(ConfigPaths.ConfigFile);
            string hash = AtomicFile.Hash(bytes);
            lock (Gate)
            {
                if (hash == _lastConfigHash) return; // our own write
            }

            AppConfig cfg;
            bool newer;
            try
            {
                cfg = ReadConfig(ConfigPaths.ConfigFile, new LegacyState(), out _, out newer);
                Normalize(cfg);
            }
            catch (Exception ex)
            {
                Warn($"External config edit rejected: {ex.Message}");
                string message = ex is NewerSchemaException newerSchema
                    ? string.Format(Localization.Get("Notification_ConfigNewerSchemaRejectedFormat"), newerSchema.FoundVersion)
                    : string.Format(Localization.Get("Notification_ConfigReloadFailedFormat"), ex.Message);
                ReloadFailed?.Invoke(message);
                return;
            }

            lock (Gate)
            {
                if (_configDirty) return; // our unsaved changes win; they will overwrite shortly
                _config = cfg;
                _lastConfigHash = hash;
                IsReadOnly = newer;
            }
            Changed?.Invoke();
        }
        catch (Exception ex) { Warn($"OnExternalChange failed: {ex.Message}"); }
    }
}
