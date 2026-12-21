using System.Reflection;

/// <summary>
/// Loads embedded status icons once and caches them. Icons are multi-size, so the size matching the
/// current DPI is picked (crisp at 125%/150%/200%) instead of scaling one 128px bitmap.
/// Status only: per-profile icon folders were removed; tray/floating bar share one unified set.
/// </summary>
internal static class IconStore
{
    private const string IconResourceBase = "ProxyManagerApp.Resources.icons";
    private static readonly Dictionary<string, Icon> Icons = new();
    private static readonly Dictionary<string, Bitmap> Bitmaps = new();
    private static readonly object Gate = new();

    private static string FileName(PacState state) => state switch
    {
        PacState.Enabled or PacState.Manual => "pac_on.ico",   // an active manual proxy is "on", not "unknown"
        PacState.Disabled => "pac_off.ico",
        PacState.Mixed => "pac_warn.ico",
        _ => "pac_unknown.ico",
    };

    /// <summary>Icon for the notification area. The returned instance is shared: never dispose it.</summary>
    public static Icon GetTrayIcon(PacState state)
    {
        var size = SystemInformation.SmallIconSize;
        return Get(FileName(state), size, Icons, stream => new Icon(stream, size));
    }

    /// <summary>Bitmap for the floating bar. The returned instance is shared: never dispose it.</summary>
    public static Bitmap GetBarBitmap(PacState state, int px) =>
        Get(FileName(state), new Size(px, px), Bitmaps, stream =>
        {
            using var icon = new Icon(stream, new Size(px, px));
            return icon.ToBitmap();
        });

    private static T Get<T>(string file, Size size, Dictionary<string, T> cache, Func<Stream, T> load)
        where T : class
    {
        string key = $"{file}|{size.Width}";
        lock (Gate)
        {
            if (cache.TryGetValue(key, out var hit))
                return hit;

            var asm = Assembly.GetExecutingAssembly();
            string resourceName = $"{IconResourceBase}.{file}";
            using var stream = asm.GetManifestResourceStream(resourceName)
                ?? throw new FileNotFoundException($"Embedded icon not found: {resourceName}");
            var value = load(stream);
            cache[key] = value;
            return value;
        }
    }
}
