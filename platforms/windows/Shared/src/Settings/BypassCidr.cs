using System.Net;
using System.Net.Sockets;

namespace Shared.Settings;

/// <summary>
/// The shared config contract stores bypass entries as hosts or IPv4 CIDR blocks (the macOS form).
/// WinINET ProxyOverride and WinHTTP bypass lists do not understand CIDR, so each block is expanded
/// into the equivalent wildcard entries when it is written to Windows.
/// </summary>
public static class BypassCidr
{
    private const int MaxExpansion = 64;

    /// <summary>
    /// "10.0.0.0/8" -> "10.*"; "172.16.0.0/12" -> "172.16.*" ... "172.31.*".
    /// Anything that is not an IPv4 CIDR block (or cannot be expressed in at most 64 entries) is returned unchanged.
    /// </summary>
    public static IEnumerable<string> ExpandForWinInet(string entry)
    {
        string trimmed = entry.Trim();
        int slash = trimmed.IndexOf('/');
        if (slash <= 0
            || !IPAddress.TryParse(trimmed[..slash], out var ip)
            || ip.AddressFamily != AddressFamily.InterNetwork
            || !int.TryParse(trimmed[(slash + 1)..], out int prefix)
            || prefix < 8 || prefix > 32)
        {
            return new[] { trimmed };
        }

        byte[] o = ip.GetAddressBytes();
        int fixedOctets = prefix / 8;
        int remainder = prefix % 8;
        string head = string.Join('.', o.Take(fixedOctets));

        if (fixedOctets == 4)
            return new[] { head };                                   // /32 = single host

        if (remainder == 0)
            return new[] { head + ".*" };                            // /8, /16, /24

        int count = 1 << (8 - remainder);
        if (count > MaxExpansion)
            return new[] { trimmed };

        int start = o[fixedOctets] & ~(count - 1);
        var list = new List<string>(count);
        for (int i = 0; i < count; i++)
        {
            string octet = (start + i).ToString();
            list.Add(fixedOctets == 3 ? $"{head}.{octet}" : $"{head}.{octet}.*");
        }
        return list;
    }
}
