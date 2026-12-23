public sealed class ProxyStatus
{
    public string? PacUrl { get; init; }
    public PacState State { get; init; }
    public string? DetectedSystemManualProxy { get; init; }
    public string? ExternalProxyType { get; init; }
    public string? ExternalProxyDetails { get; init; }
    public bool UsesManualStateIcon { get; init; }
}
