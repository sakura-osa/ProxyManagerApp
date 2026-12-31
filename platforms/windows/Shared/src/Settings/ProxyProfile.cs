using System.Text.Json;
using System.Text.Json.Serialization;

namespace Shared.Settings;

/// <summary>How a profile is applied to the system.</summary>
public enum ProxyMode
{
    Pac,
    Manual,
}

/// <summary>
/// One switchable proxy profile.
/// Both <see cref="PacUrl"/> and <see cref="ManualProxy"/> are stored independently.
/// Active mode is derived: PAC if PacUrl is set, otherwise Manual.
/// </summary>
public sealed class ProxyProfile
{
    public const string KindPac = "pac";
    public const string KindManual = "manual";

    public string Name { get; set; } = "";

    /// <summary>
    /// Master switch: when false, neither PAC nor Manual of this profile appears in tray / floating menus
    /// (profile remains editable in Settings). Interacts with <see cref="PacEnabled"/> / <see cref="ManualEnabled"/>.
    /// </summary>
    public bool Enabled { get; set; } = true;

    /// <summary>
    /// When true (and <see cref="Enabled"/> is true), the PAC endpoint of this profile is listed
    /// in tray and floating menus. Independent of <see cref="ManualEnabled"/>.
    /// </summary>
    public bool PacEnabled { get; set; } = true;

    /// <summary>
    /// When true (and <see cref="Enabled"/> is true), the manual endpoint of this profile is listed
    /// in tray and floating menus. Independent of <see cref="PacEnabled"/>.
    /// </summary>
    public bool ManualEnabled { get; set; } = true;

    /// <summary>
    /// Derived for apply/compat: <c>pac</c> when PacUrl is non-empty, else <c>manual</c>.
    /// Prefer setting PacUrl / ManualProxy; Normalize keeps this in sync.
    /// </summary>
    public string Kind { get; set; } = KindPac;

    /// <summary>PAC http(s) URL. Independent of ManualProxy.</summary>
    public string PacUrl { get; set; } = "";

    /// <summary>Manual system proxy host:port. Independent of PacUrl.</summary>
    public string ManualProxy { get; set; } = "";

    /// <summary>Mirror of the active value (PacUrl or ManualProxy). Maintained by Normalize.</summary>
    public string Endpoint { get; set; } = "";

    public string? WinHttpProxy { get; set; }
    public string? Dns { get; set; }
    /// <summary>Deprecated: ignored. Kept so older config files still deserialize.</summary>
    public string? Icon { get; set; }

    [JsonExtensionData]
    public Dictionary<string, JsonElement>? Extra { get; set; }

    /// <summary>True when this profile applies as PAC (Kind), with a non-empty PacUrl.</summary>
    [JsonIgnore]
    public bool IsPac =>
        string.Equals(Kind, KindPac, StringComparison.OrdinalIgnoreCase)
        && !string.IsNullOrWhiteSpace(PacUrl);

    [JsonIgnore]
    public bool HasPac => !string.IsNullOrWhiteSpace(PacUrl);

    [JsonIgnore]
    public bool HasManual => !string.IsNullOrWhiteSpace(ManualProxy);

    /// <summary>Mode used when the caller expresses no preference (PAC wins when both are set).</summary>
    [JsonIgnore]
    public ProxyMode NaturalMode => IsPac ? ProxyMode.Pac : ProxyMode.Manual;

    public bool Supports(ProxyMode mode) => mode == ProxyMode.Pac ? HasPac : HasManual;

    /// <summary>The preferred mode when this profile supports it, otherwise <see cref="NaturalMode"/>.</summary>
    public ProxyMode ResolveMode(ProxyMode? preferred) =>
        preferred is { } m && Supports(m) ? m : NaturalMode;

    public string EndpointFor(ProxyMode mode) =>
        (mode == ProxyMode.Pac ? PacUrl : ManualProxy ?? "").Trim();

    public string ResolvedEndpoint()
    {
        if (IsPac)
            return PacUrl.Trim();
        return (ManualProxy ?? "").Trim();
    }

    /// <summary>
    /// Recover older shapes; derive Kind/Endpoint from PacUrl + ManualProxy.
    /// Rule: non-empty PacUrl → apply as PAC; else ManualProxy → apply as manual.
    /// </summary>
    public void Normalize()
    {
        PacUrl = (PacUrl ?? "").Trim();
        ManualProxy = (ManualProxy ?? "").Trim();
        Endpoint = (Endpoint ?? "").Trim();

        // Older configs: only Endpoint or only PacUrl
        if (PacUrl.Length == 0 && Endpoint.Length > 0 && LooksLikeUrl(Endpoint))
            PacUrl = Endpoint;

        if (ManualProxy.Length == 0 && Endpoint.Length > 0 && !LooksLikeUrl(Endpoint))
            ManualProxy = Endpoint;

        // Also recover when Kind was manual and Endpoint held host:port but ManualProxy empty
        if (ManualProxy.Length == 0
            && string.Equals(Kind, KindManual, StringComparison.OrdinalIgnoreCase)
            && Endpoint.Length > 0
            && !LooksLikeUrl(Endpoint))
        {
            ManualProxy = Endpoint;
        }

        // Kind is the mode of record. Do not force PAC merely because PacUrl is non-empty —
        // a stored manual choice must survive reload even when PacUrl is also present.
        bool kindManual = string.Equals(Kind, KindManual, StringComparison.OrdinalIgnoreCase);
        bool kindPac = string.Equals(Kind, KindPac, StringComparison.OrdinalIgnoreCase);
        if (kindManual && ManualProxy.Length > 0)
            Kind = KindManual;
        else if (kindPac && PacUrl.Length > 0)
            Kind = KindPac;
        else if (PacUrl.Length > 0)
            Kind = KindPac;
        else
            Kind = KindManual;

        Endpoint = string.Equals(Kind, KindPac, StringComparison.OrdinalIgnoreCase)
            ? PacUrl
            : ManualProxy;
    }

    private static bool LooksLikeUrl(string s) =>
        s.Contains("://", StringComparison.Ordinal);
}
