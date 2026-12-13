using System.Runtime.InteropServices;

namespace Shared.Update;

/// <summary>
/// Release naming contract shared with the macOS updater and release.yml.
/// Source of truth: shared/release-contract.json (verified by shared/scripts/check_release.py).
/// </summary>
public static class ReleaseAssets
{
    public const string DefaultRepository = "sakura-osa/ProxyManagerApp";

    /// <summary>{0} = x64 | arm64.</summary>
    public const string WinZipFormat = "ProxyManagerApp-win-{0}.zip";

    public const string ChecksumSuffix = ".sha256";

    /// <summary>Release asset name for the given OS architecture, or null when no package is published for it.</summary>
    public static string? WinZipName(Architecture arch) => arch switch
    {
        Architecture.X64 => string.Format(WinZipFormat, "x64"),
        Architecture.Arm64 => string.Format(WinZipFormat, "arm64"),
        _ => null,
    };

    public static string ChecksumName(string zipName) => zipName + ChecksumSuffix;
}
