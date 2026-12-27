using System.Reflection;

/// <summary>
/// Loads embedded status icons once and caches them. Icons are multi-size, so the size matching the
/// current DPI is picked (crisp at 125%/150%/200%) instead of scaling one 128px bitmap.
/// PAC and manual proxy states use distinct artwork, including off, mixed, and unknown states.
/// </summary>
internal static class IconStore
{
    private const string IconResourceBase = "ProxyManagerApp.Resources.icons";
    private static readonly Dictionary<string, Icon> Icons = new();
    private static readonly Dictionary<string, Bitmap> Bitmaps = new();
    private static readonly object Gate = new();

    private static string FileName(PacState state, bool manualContext) => state switch
    {
        PacState.Enabled => "pac_on.ico",
        PacState.Manual => "man_on.ico",
        PacState.Disabled => manualContext ? "man_off.ico" : "pac_off.ico",
        PacState.Mixed => manualContext ? "man_warn.ico" : "pac_warn.ico",
        _ => manualContext ? "man_unknown.ico" : "pac_unknown.ico",
    };

    /// <summary>Icon for the notification area. The returned instance is shared: never dispose it.</summary>
    public static Icon GetTrayIcon(PacState state, bool manualContext = false, string privacyResult = "")
    {
        var size = SystemInformation.SmallIconSize;
        var baseIcon = Get(FileName(state, manualContext), size, Icons, stream => new Icon(stream, size));
        if (string.IsNullOrEmpty(privacyResult)) return baseIcon;
        string key = $"privacy|{FileName(state, manualContext)}|{privacyResult}|{size.Width}";
        lock (Gate)
        {
            if (Icons.TryGetValue(key, out var cached)) return cached;
            using var bitmap = baseIcon.ToBitmap();
            using (var graphics = Graphics.FromImage(bitmap))
            {
                int d = Math.Max(7, size.Width / 2);
                int x = size.Width - d, y = size.Height - d;
                Color fill = privacyResult switch
                {
                    "passed" => Color.FromArgb(0, 150, 70),
                    "failed" => Color.FromArgb(230, 155, 0),
                    "error" => Color.FromArgb(115, 115, 115),
                    _ => Color.Transparent,
                };
                if (fill != Color.Transparent)
                {
                    using var brush = new SolidBrush(fill);
                    using var pen = new Pen(Color.White, Math.Max(1, d / 7f));
                    graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                    graphics.FillEllipse(brush, x, y, d - 1, d - 1);
                    graphics.DrawEllipse(pen, x, y, d - 1, d - 1);
                    string glyph = privacyResult == "passed" ? "✓" : privacyResult == "failed" ? "!" : "×";
                    using var font = new Font(SystemFonts.DefaultFont.FontFamily, Math.Max(6, d * 0.72f), FontStyle.Bold);
                    TextRenderer.DrawText(graphics, glyph, font, new Rectangle(x, y, d, d), Color.White,
                        TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
                }
            }
            var handle = bitmap.GetHicon();
            using var temp = Icon.FromHandle(handle);
            var result = (Icon)temp.Clone();
            DestroyIcon(handle);
            Icons[key] = result;
            return result;
        }
    }

    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Auto)]
    private static extern bool DestroyIcon(IntPtr handle);

    /// <summary>Bitmap for the floating bar. The returned instance is shared: never dispose it.</summary>
    public static Bitmap GetBarBitmap(PacState state, int px, bool manualContext = false) =>
        Get(FileName(state, manualContext), new Size(px, px), Bitmaps, stream =>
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
