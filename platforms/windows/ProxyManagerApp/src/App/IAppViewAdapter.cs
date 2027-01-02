using Shared.Settings;

public interface IAppViewAdapter : IDisposable
{
    void ApplyEnablePac(bool enabled);
    void ApplyAlwaysOnTop(bool onTop);
    void ApplyFloatingVisible(bool visible);
    void ApplyDefaultProfile(string profileId, ProxyMode mode);
    void ApplyAutoCheck(bool enabled);
    IWin32Window DialogOwner { get; }
    void ShowWindow(Form dialog);
    bool BringOpenDialogToFront();
    void UpdateProxyStatus(ProxyStatus status);
    void ShowPacChanged(string? oldUrl, string? newUrl);
    void RebuildProfiles(IReadOnlyDictionary<string, ProxyProfile> profiles);

    void ShowNotification(string title, string message);

    event Action ToggleEnablePacRequested;
    event Action ToggleAlwaysOnTopRequested;
    event Action ToggleFloatingRequested;
    event Action ToggleAutoCheckRequested;
    event Action<string, ProxyMode> DefaultProfileSelected;
    event Action DisablePacRequested;
    event Action CheckUpdateRequested;
    event Action DnsLeakCheckRequested;
    event Action SaveExternalAsProfileRequested;
    event Action SettingsRequested;
    event Action PrivacySettingsRequested;
    event Action ExitRequested;
    event Action ShowAboutRequested;
    event Action ShowDetailsRequested;
}
