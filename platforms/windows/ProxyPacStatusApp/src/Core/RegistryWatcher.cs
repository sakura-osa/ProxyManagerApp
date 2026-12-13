using System.Runtime.InteropServices;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;
using static Shared.Logging.Logger;

/// <summary>
/// Raises Changed (on a worker thread) whenever the Internet Settings key changes, so the tray reflects
/// changes made by other tools or by Windows. Uses RegNotifyChangeKeyValue: no polling.
/// </summary>
internal sealed class RegistryWatcher : IDisposable
{
    private const string KeyPath = @"Software\Microsoft\Windows\CurrentVersion\Internet Settings";
    private const int REG_NOTIFY_CHANGE_LAST_SET = 0x4;

    [DllImport("advapi32.dll")]
    private static extern int RegNotifyChangeKeyValue(
        SafeRegistryHandle hKey, bool bWatchSubtree, int dwNotifyFilter, SafeWaitHandle hEvent, bool fAsynchronous);

    private readonly ManualResetEvent _stop = new(false);
    private Thread? _thread;

    public event Action? Changed;

    public void Start()
    {
        if (_thread != null) return;
        _thread = new Thread(Loop) { IsBackground = true, Name = "RegistryWatcher" };
        _thread.Start();
    }

    private void Loop()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(KeyPath, writable: false);
            if (key == null) return;
            using var changed = new ManualResetEvent(false);

            while (!_stop.WaitOne(0))
            {
                changed.Reset();
                int rc = RegNotifyChangeKeyValue(key.Handle, false, REG_NOTIFY_CHANGE_LAST_SET, changed.SafeWaitHandle, true);
                if (rc != 0)
                {
                    Warn($"RegNotifyChangeKeyValue failed ({rc}); registry watcher stopped.");
                    return;
                }

                if (WaitHandle.WaitAny(new WaitHandle[] { changed, _stop }) == 1)
                    return;

                try { Changed?.Invoke(); } catch (Exception ex) { Exception("RegistryWatcher.Changed", ex); }
            }
        }
        catch (Exception ex) { Exception("RegistryWatcher", ex); }
    }

    public void Dispose()
    {
        try { _stop.Set(); } catch { /* ignore */ }
    }
}
