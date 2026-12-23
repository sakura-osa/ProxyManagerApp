public sealed class ProxyStatus
{
    public string? PacUrl { get; init; }
    public PacState State { get; init; }
    public string? DetectedSystemManualProxy { get; init; }
    public bool UsesManualStateIcon { get; init; }
}
