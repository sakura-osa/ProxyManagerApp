using System.Net;
using Shared.Lang;

namespace Shared.Settings;

public static class ProfileValidator
{
    public static string? Validate(ProxyProfile? p)
    {
        if (p == null)
            return Localization.Get("Profile_Validation_Missing");
        if (string.IsNullOrWhiteSpace(p.Name))
            return Localization.Get("Profile_Validation_NameRequired");

        p.Normalize();

        bool hasPac = !string.IsNullOrWhiteSpace(p.PacUrl);
        bool hasManual = !string.IsNullOrWhiteSpace(p.ManualProxy);

        if (!hasPac && !hasManual)
            return Localization.Get("Profile_Validation_EndpointRequired");

        if (hasPac)
        {
            if (!Uri.TryCreate(p.PacUrl.Trim(), UriKind.Absolute, out var u) || u.Scheme is not ("http" or "https"))
                return Localization.Get("Profile_Validation_PacInvalid");
        }

        if (hasManual && !IsHostPort(p.ManualProxy.Trim()))
            return Localization.Get("Profile_Validation_ManualInvalid");

        if (!string.IsNullOrWhiteSpace(p.WinHttpProxy) && !IsHostPort(p.WinHttpProxy.Trim()))
            return Localization.Get("Profile_Validation_WinHttpInvalid");
        if (!string.IsNullOrWhiteSpace(p.Dns) && !IPAddress.TryParse(p.Dns.Trim(), out _))
            return Localization.Get("Profile_Validation_DnsInvalid");
        return null;
    }

    public static string? ValidateId(string? id)
    {
        if (string.IsNullOrWhiteSpace(id))
            return Localization.Get("Profile_Validation_IdRequired");
        foreach (var c in id)
            if (!(char.IsAsciiLetterOrDigit(c) || c is '_' or '-'))
                return Localization.Get("Profile_Validation_IdChars");
        return null;
    }

    public static (string? WinHttpProxy, string? Dns) GetManualProxyDefaults(string? manualProxy)
    {
        string value = manualProxy?.Trim() ?? "";
        if (!IsHostPort(value))
            return (null, null);

        string host = value[..value.LastIndexOf(':')].Trim().Trim('[', ']');
        return (value, IPAddress.TryParse(host, out _) ? host : null);
    }

    private static bool IsHostPort(string s)
    {
        int i = s.LastIndexOf(':');
        if (i <= 0 || i == s.Length - 1)
            return false;
        return int.TryParse(s[(i + 1)..], out var port) && port is > 0 and <= 65535
               && Uri.CheckHostName(s[..i].Trim('[', ']')) != UriHostNameType.Unknown;
    }
}
