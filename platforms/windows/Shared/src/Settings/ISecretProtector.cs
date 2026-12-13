namespace Shared.Settings;

/// <summary>Protects secrets (the GitHub token) before they are written to config.json.</summary>
public interface ISecretProtector
{
    /// <summary>Returns an opaque string that is safe to store on disk.</summary>
    string Protect(string plain);

    /// <summary>Returns the original secret, or null when the value is unreadable (wrong user, corrupt).</summary>
    string? Unprotect(string stored);
}

/// <summary>
/// Non-secure fallback used only by tests and non-Windows hosts. The apps replace it with the
/// DPAPI implementation at startup (see DpapiSecretProtector).
/// </summary>
public sealed class PlainSecretProtector : ISecretProtector
{
    private const string Prefix = "plain:";

    public string Protect(string plain) => Prefix + Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes(plain));

    public string? Unprotect(string stored)
    {
        if (!stored.StartsWith(Prefix, StringComparison.Ordinal))
            return null;
        try { return System.Text.Encoding.UTF8.GetString(Convert.FromBase64String(stored[Prefix.Length..])); }
        catch { return null; }
    }
}
