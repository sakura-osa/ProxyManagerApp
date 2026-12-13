using System.Text.RegularExpressions;

namespace Shared.Update;

/// <summary>
/// Minimal semantic version used for update decisions on every platform.
/// Accepts "v1.2.3", "1.2", "1.2.3.4", "1.2.3-rc.1" and "1.2.3+build" (build metadata is ignored).
/// A pre-release sorts below the matching release, so 0.1.4-rc.1 &lt; 0.1.4.
/// The macOS implementation (ReleaseSupport.swift) follows the same rules;
/// both are exercised by shared/fixtures/semver-cases.json.
/// </summary>
public readonly record struct SemVer(int Major, int Minor, int Patch, int Revision, string[] Pre)
    : IComparable<SemVer>
{
    private static readonly Regex Shape = new(
        @"^[vV]?(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$",
        RegexOptions.Compiled);

    public static readonly SemVer Zero = new(0, 0, 0, 0, Array.Empty<string>());

    public bool IsPrerelease => Pre.Length > 0;

    public static bool TryParse(string? text, out SemVer value)
    {
        value = Zero;
        if (string.IsNullOrWhiteSpace(text))
            return false;

        var m = Shape.Match(text.Trim());
        if (!m.Success)
            return false;

        static int Num(Group g) => g.Success && int.TryParse(g.Value, out var n) ? n : 0;
        string[] pre = m.Groups[5].Success
            ? m.Groups[5].Value.Split('.', StringSplitOptions.RemoveEmptyEntries)
            : Array.Empty<string>();

        value = new SemVer(Num(m.Groups[1]), Num(m.Groups[2]), Num(m.Groups[3]), Num(m.Groups[4]), pre);
        return true;
    }

    /// <summary>Parses or returns 0.0.0 (never throws).</summary>
    public static SemVer ParseOrZero(string? text) => TryParse(text, out var v) ? v : Zero;

    public int CompareTo(SemVer other)
    {
        int c = Major.CompareTo(other.Major);
        if (c != 0) return c;
        c = Minor.CompareTo(other.Minor);
        if (c != 0) return c;
        c = Patch.CompareTo(other.Patch);
        if (c != 0) return c;
        c = Revision.CompareTo(other.Revision);
        if (c != 0) return c;

        // A version without pre-release identifiers is greater than one with them.
        if (Pre.Length == 0 && other.Pre.Length == 0) return 0;
        if (Pre.Length == 0) return 1;
        if (other.Pre.Length == 0) return -1;

        for (int i = 0; i < Math.Min(Pre.Length, other.Pre.Length); i++)
        {
            c = ComparePreIdentifier(Pre[i], other.Pre[i]);
            if (c != 0) return c;
        }
        return Pre.Length.CompareTo(other.Pre.Length);
    }

    private static int ComparePreIdentifier(string a, string b)
    {
        bool an = a.All(char.IsAsciiDigit), bn = b.All(char.IsAsciiDigit);
        if (an && bn)
        {
            // Numeric identifiers compare by value; compare by length first so huge values cannot overflow.
            string ta = a.TrimStart('0'), tb = b.TrimStart('0');
            if (ta.Length != tb.Length) return ta.Length.CompareTo(tb.Length);
            return string.CompareOrdinal(ta, tb);
        }
        if (an) return -1;   // numeric identifiers sort below alphanumeric ones
        if (bn) return 1;
        return string.CompareOrdinal(a, b);
    }

    public bool IsNewerThan(SemVer other) => CompareTo(other) > 0;

    // record struct equality would compare the array by reference, so define value equality explicitly.
    public bool Equals(SemVer other) => CompareTo(other) == 0;
    public override int GetHashCode() => HashCode.Combine(Major, Minor, Patch, Revision, string.Join('.', Pre));

    public static bool operator <(SemVer a, SemVer b) => a.CompareTo(b) < 0;
    public static bool operator >(SemVer a, SemVer b) => a.CompareTo(b) > 0;
    public static bool operator <=(SemVer a, SemVer b) => a.CompareTo(b) <= 0;
    public static bool operator >=(SemVer a, SemVer b) => a.CompareTo(b) >= 0;

    /// <summary>Normalized text: "1.2.3", "1.2.3.4" (only when revision is non-zero) and "-pre" when present.</summary>
    public override string ToString()
    {
        string core = Revision != 0 ? $"{Major}.{Minor}.{Patch}.{Revision}" : $"{Major}.{Minor}.{Patch}";
        return Pre.Length > 0 ? core + "-" + string.Join('.', Pre) : core;
    }
}
