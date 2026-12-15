namespace Shared.Utils;

public sealed class AssemblyVersionInfo
{
    // Basic metadata
    public string Name { get; init; } = string.Empty;
    public string FullName { get; init; } = string.Empty;

    // Version
    public string AssemblyVersion { get; init; } = "0.0.0.0";
    public string FileVersion { get; init; } = "0.0.0.0";
    public string InformationalVersion { get; init; } = "0.0.0";

    public int VersionMajor { get; init; }
    public int VersionMinor { get; init; }
    public int VersionBuild { get; init; }
    public int VersionRevision { get; init; }

    // Description
    public string Company { get; init; } = string.Empty;
    public string Product { get; init; } = string.Empty;
    public string Description { get; init; } = string.Empty;
    public string Configuration { get; init; } = string.Empty;
    public string TargetFramework { get; init; } = string.Empty;
    public string Copyright { get; init; } = string.Empty;
    public string Trademark { get; init; } = string.Empty;

    // Paths
    public string Location { get; init; } = string.Empty;
    public string ExecutablePath { get; init; } = string.Empty;
    public string BaseDirectory { get; init; } = string.Empty;

    // Runtime environment
    public string OSDescription { get; init; } = string.Empty;
    public string RuntimeIdentifier { get; init; } = string.Empty;
    public string ProcessArchitecture { get; init; } = string.Empty;

    // Build / CI
    public string BuildTimestamp { get; init; } = string.Empty;
    public string CommitHash { get; init; } = string.Empty;
    public string Branch { get; init; } = string.Empty;

    // Additional metadata
    public IReadOnlyDictionary<string, string> Metadata { get; init; }
        = new Dictionary<string, string>();
}

