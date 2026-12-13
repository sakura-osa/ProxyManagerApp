using Shared.Settings;

public interface IAppViewAdapter : IDisposable
{
    void ApplyEnablePac(bool enabled);
    void ApplyAlwaysOnTop(bool onTop);
    void ApplyFloatingVisible(bool visible);
    void ApplyDefaultProfile(string profileId);
    void ApplyAutoCheck(bool enabled);
    void UpdateProxyStatus(ProxyStatus status);
    void ShowPacChanged(string? oldUrl, string? newUrl);
    void RebuildProfiles(IReadOnlyDictionary<string, ProxyProfile> profiles);

    void ShowNotification(string title, string message);

    event Action ToggleEnablePacRequested;
    event Action ToggleAlwaysOnTopRequested;
    event Action ToggleFloatingRequested;
    event Action ToggleAutoCheckRequested;
    event Action<string> DefaultProfileSelected;
    event Action DisablePacRequested;
    event Action CheckUpdateRequested;
    event Action DnsLeakCheckRequested;
    event Action SettingsRequested;
    event Action ExitRequested;
    event Action ShowAboutRequested;
    event Action ShowDetailsRequested;
}
