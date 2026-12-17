namespace Shared.Settings;

/// <summary>
/// Single place that decides where config lives.
///   install dir : read-only payload shipped in the release zip (exe, config.default.json)
///   data dir    : %AppData%\ProxyManager (user config + state + logs + backups), or the install dir when
///                 a "portable.flag" file sits next to the exe.
/// </summary>
public static class ConfigPaths
{
    public const string ConfigFileName = "config.json";
    public const string StateFileName = "state.json";
    public const string DefaultsFileName = "config.default.json";
    public const string PortableFlagName = "portable.flag";

    private static string? _installDirOverride;
    private static string? _dataDirOverride;

    /// <summary>Tests only: redirect both directories. Pass nulls to restore defaults.</summary>
    public static void Override(string? installDir, string? dataDir)
    {
        _installDirOverride = installDir;
        _dataDirOverride = dataDir;
    }

    public static string InstallDir => _installDirOverride ?? AppContext.BaseDirectory;

    public static bool IsPortable => File.Exists(Path.Combine(InstallDir, PortableFlagName));

    public static string DataDir =>
        _dataDirOverride
        ?? (IsPortable
            ? InstallDir
            : Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                "ProxyManager"));

    public static string ConfigFile => Path.Combine(DataDir, ConfigFileName);
    public static string StateFile => Path.Combine(DataDir, StateFileName);
    public static string DefaultsFile => Path.Combine(InstallDir, DefaultsFileName);
    public static string LogsDir => Path.Combine(DataDir, "logs");

    /// <summary>Pre-2.2 location: config.json beside the exe.</summary>
    public static string LegacyConfigFile => Path.Combine(InstallDir, ConfigFileName);

    public static string BackupsDir => Path.Combine(DataDir, "backups");
}
