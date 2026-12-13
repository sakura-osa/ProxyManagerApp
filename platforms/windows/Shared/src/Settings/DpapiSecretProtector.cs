using System.Security.Cryptography;
using System.Text;

namespace Shared.Settings;

/// <summary>
/// Windows DPAPI (current-user scope). The token is only readable by the same Windows account on the
/// same machine, so copying config.json elsewhere does not leak it.
/// </summary>
public sealed class DpapiSecretProtector : ISecretProtector
{
    private const string Prefix = "dpapi:";

    // Extra entropy ties the blob to this app; it is not a secret.
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("ProxyManager.v2");

    public string Protect(string plain)
    {
        byte[] blob = ProtectedData.Protect(Encoding.UTF8.GetBytes(plain), Entropy, DataProtectionScope.CurrentUser);
        return Prefix + Convert.ToBase64String(blob);
    }

    public string? Unprotect(string stored)
    {
        if (!stored.StartsWith(Prefix, StringComparison.Ordinal))
            return null;
        try
        {
            byte[] plain = ProtectedData.Unprotect(Convert.FromBase64String(stored[Prefix.Length..]), Entropy, DataProtectionScope.CurrentUser);
            return Encoding.UTF8.GetString(plain);
        }
        catch
        {
            return null; // different user/machine or corrupt blob
        }
    }
}
