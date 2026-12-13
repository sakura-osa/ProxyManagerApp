using System.Diagnostics;
using System.Reflection;
using System.Runtime.Versioning;
using Shared.Update;

namespace Shared.Utils;

public static class VersionHelper
{
    /// <summary>
    /// Display / API version. Prefer entry-assembly InformationalVersion (from root VERSION),
    /// then FileVersionInfo on the main exe, then "0.0.0". Keeps a pre-release tag ("0.1.4-rc.1")
    /// so update comparison matches the macOS app; build metadata ("+sha") is dropped.
    /// </summary>
    public static string GetCurrentVersion()
    {
        try
        {
            var asm = Assembly.GetEntryAssembly() ?? Assembly.GetExecutingAssembly();
            var info =
                asm.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
            if (SemVer.TryParse(info, out var sv))
                return sv.ToString();
        }
        catch { /* fall through */ }

        try
        {
            string exePath = Path.Combine(AppContext.BaseDirectory, "ProxyPacStatusApp.exe");
            if (File.Exists(exePath))
            {
                var fvi = FileVersionInfo.GetVersionInfo(exePath);
                var v = fvi.ProductVersion ?? fvi.FileVersion;
                if (SemVer.TryParse(v, out var sv))
                    return sv.ToString();
            }
        }
        catch { /* fall through */ }

        return "0.0.0";
    }

    public static AssemblyVersionInfo GetAssemblyInfo(Assembly? assembly = null)
    {
        var asm = assembly
                ?? Assembly.GetEntryAssembly()
                ?? Assembly.GetExecutingAssembly();

        var metadata = asm.GetCustomAttributes<AssemblyMetadataAttribute>()
            .GroupBy(m => m.Key)
            .ToDictionary(g => g.Key, g => g.Last().Value ?? string.Empty);

        return new AssemblyVersionInfo
        {
            Name = asm.GetName().Name ?? string.Empty,

            AssemblyVersion = asm.GetName().Version?.ToString() ?? "0.0.0.0",

            FileVersion =
                asm.GetCustomAttribute<AssemblyFileVersionAttribute>()?.Version ?? "0.0.0.0",

            InformationalVersion =
                asm.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion
                ?? GetCurrentVersion(),

            Company = asm.GetCustomAttribute<AssemblyCompanyAttribute>()?.Company ?? string.Empty,
            Copyright =
                asm.GetCustomAttribute<AssemblyCopyrightAttribute>()?.Copyright ?? string.Empty,

            Product = asm.GetCustomAttribute<AssemblyProductAttribute>()?.Product ?? "ProxyManagerApp",

            Description =
                asm.GetCustomAttribute<AssemblyDescriptionAttribute>()?.Description ?? string.Empty,

            Configuration =
                asm.GetCustomAttribute<AssemblyConfigurationAttribute>()?.Configuration
                ?? string.Empty,

            TargetFramework =
                asm.GetCustomAttribute<TargetFrameworkAttribute>()?.FrameworkName ?? string.Empty,

            Metadata = metadata,
        };
    }

    public static string GetTargetExePath()
    {
        return Path.Combine(AppContext.BaseDirectory, "ProxyPacStatusApp.exe");
    }

    public static Version ParseVersionSafe(string? s)
    {
        if (string.IsNullOrWhiteSpace(s))
            return new Version(0, 0, 0);

        var match = System.Text.RegularExpressions.Regex.Match(s, @"\d+(\.\d+){1,3}");
        if (!match.Success)
            return new Version(0, 0, 0);

        return Version.TryParse(match.Value, out var v) ? v : new Version(0, 0, 0);
    }

    public static string ParseVersionStringSafe(string? s)
    {
        if (string.IsNullOrWhiteSpace(s))
            return "0.0.0";

        var match = System.Text.RegularExpressions.Regex.Match(s, @"\d+(\.\d+){1,3}");
        return match.Success ? match.Value : "0.0.0";
    }
}
