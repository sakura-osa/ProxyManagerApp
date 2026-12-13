using System.Diagnostics;
using System.Globalization;
using System.Threading;
using System.Windows.Forms;

namespace Shared.Lang;

public static class LanguageManager
{
    private static readonly List<ILanguageAware> _targets = new();
    private static readonly object _lock = new();

    public static void Register(ILanguageAware target)
    {
        if (target == null) return;
        lock (_lock)
        {
            if (!_targets.Contains(target))
                _targets.Add(target);
        }

        // apply current language immediately so the target is up-to-date
        try { target.ApplyLanguage(); } catch { /* swallow errors to avoid crashing */ }
    }

    public static void Unregister(ILanguageAware target)
    {
        if (target == null) return;
        lock (_lock)
        {
            _targets.Remove(target);
        }
    }

    public static void ChangeLanguage(string culture)
    {
        if (string.IsNullOrWhiteSpace(culture))
            culture = "en-US";

        CultureInfo ci;
        try
        {
            ci = new CultureInfo(culture);
        }
        catch (CultureNotFoundException)
        {
            ci = new CultureInfo("en-US");
        }

        // 1) Thread defaults — used when Strings.Culture is null
        CultureInfo.DefaultThreadCurrentUICulture = ci;
        CultureInfo.DefaultThreadCurrentCulture = ci;
        Thread.CurrentThread.CurrentUICulture = ci;
        Thread.CurrentThread.CurrentCulture = ci;

        // 2) Strongly-typed resource override — REQUIRED for immediate effect.
        // Strings.* properties pass resourceCulture into ResourceManager.GetString.
        // Without setting this, many lookups keep the culture from first access.
        Strings.Culture = ci;

        // 3) Notify all registered UI targets
        ILanguageAware[] targetsSnapshot;
        lock (_lock)
        {
            targetsSnapshot = _targets.ToArray();
        }

        foreach (var t in targetsSnapshot)
        {
            try
            {
                Debug.WriteLine($"[LanguageManager] Applying language to registered target: {t.GetType().FullName}");
                if (t is Control c && c.IsHandleCreated)
                {
                    if (c.InvokeRequired)
                        c.Invoke(new Action(() => t.ApplyLanguage()));
                    else
                        t.ApplyLanguage();
                }
                else
                {
                    // Tray adapter is not a Control — still must apply
                    t.ApplyLanguage();
                }
            }
            catch (Exception ex)
            {
                Debug.WriteLine($"[LanguageManager] Error applying to {t.GetType().FullName}: {ex}");
            }
        }

        // 4) Also refresh any open forms that implement ILanguageAware
        try
        {
            foreach (Form f in Application.OpenForms)
            {
                if (f is ILanguageAware la)
                {
                    try
                    {
                        Debug.WriteLine($"[LanguageManager] Applying to open form: {f.GetType().FullName}");
                        if (f.IsHandleCreated && f.InvokeRequired)
                            f.Invoke(new Action(() => la.ApplyLanguage()));
                        else
                            la.ApplyLanguage();
                    }
                    catch (Exception ex)
                    {
                        Debug.WriteLine($"[LanguageManager] Error applying to open form {f.GetType().FullName}: {ex}");
                    }
                }
            }
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"[LanguageManager] Error iterating Application.OpenForms: {ex}");
        }
    }
}

public interface ILanguageAware
{
    void ApplyLanguage();
}
