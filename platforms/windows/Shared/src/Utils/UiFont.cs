using System.Drawing;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Windows.Forms;

namespace Shared.Utils;

/// <summary>
/// Consistent UI font that prefers CJK-capable faces so Chinese text looks the
/// same across Windows installs (Win10 / Win11 / Server).
/// </summary>
public static class UiFont
{
    private static readonly string[] PreferredFamilies =
    [
        "Microsoft YaHei UI",
        "Microsoft YaHei",
        "微软雅黑",
        "Noto Sans SC",
        "Source Han Sans SC",
        "Segoe UI",
        "Tahoma",
    ];

    private static FontFamily? _cachedFamily;
    private static Font? _defaultFont;

    /// <summary>Default UI size used app-wide (dialogs, menus, message boxes).</summary>
    public const float DefaultSize = 9f;
    public const int StandardButtonHeight = 32;

    private static readonly ConditionalWeakTable<Button, object> ButtonSizingHooks = new();
    private static readonly ConditionalWeakTable<Form, object> FormSizingHooks = new();

    public static FontFamily PreferredFamily
    {
        get
        {
            if (_cachedFamily != null)
                return _cachedFamily;

            try
            {
                var installed = FontFamily.Families;
                foreach (var name in PreferredFamilies)
                {
                    var match = installed.FirstOrDefault(f =>
                        string.Equals(f.Name, name, StringComparison.OrdinalIgnoreCase));
                    if (match != null)
                    {
                        _cachedFamily = match;
                        return match;
                    }
                }
            }
            catch
            {
                // fall through
            }

            _cachedFamily = SystemFonts.MessageBoxFont?.FontFamily
                            ?? SystemFonts.DefaultFont.FontFamily;
            return _cachedFamily;
        }
    }

    /// <summary>Shared default font instance (9pt). Do not Dispose.</summary>
    public static Font Default
    {
        get
        {
            _defaultFont ??= Create(DefaultSize);
            return _defaultFont;
        }
    }

    public static Font Create(float size, FontStyle style = FontStyle.Regular)
    {
        try
        {
            return new Font(PreferredFamily, size, style);
        }
        catch
        {
            try
            {
                return new Font(SystemFonts.DefaultFont.FontFamily, size, style);
            }
            catch
            {
                return SystemFonts.DefaultFont;
            }
        }
    }

    /// <summary>
    /// Apply preferred font to a control and every descendant (panels, tabs,
    /// labels, buttons, menus owned by the control, etc.).
    /// </summary>
    public static void ApplyTo(Control root, float? size = null)
    {
        if (root == null)
            return;

        var font = size.HasValue ? Create(size.Value) : Default;

        void Walk(Control c)
        {
            try { c.Font = font; } catch { /* some controls reject Font */ }

            if (c is Button button)
            {
                ApplyStandardButtonSize(button);
                _ = ButtonSizingHooks.GetValue(button, b =>
                {
                    b.TextChanged += (_, _) => ApplyStandardButtonSize(b);
                    return new object();
                });
            }

            foreach (Control child in c.Controls)
                Walk(child);

            // ToolStrip / MenuStrip / StatusStrip / ContextMenuStrip hosted on the control
            if (c is ToolStrip ts)
            {
                try { ts.Font = font; } catch { }
                foreach (ToolStripItem item in ts.Items)
                    ApplyToToolStripItem(item, font);
            }
        }

        Walk(root);

        // Form may own a ContextMenuStrip not in Controls
        if (root is Form form)
        {
            _ = FormSizingHooks.GetValue(form, f =>
            {
                f.Shown += (_, _) => ApplyButtonSizes(f);
                f.DpiChanged += (_, _) => ApplyButtonSizes(f);
                return new object();
            });

            if (form.ContextMenuStrip != null)
            {
                try { form.ContextMenuStrip.Font = font; } catch { }
                foreach (ToolStripItem item in form.ContextMenuStrip.Items)
                    ApplyToToolStripItem(item, font);
            }
        }
    }

    private static void ApplyButtonSizes(Control root)
    {
        if (root is Button button)
            ApplyStandardButtonSize(button);

        foreach (Control child in root.Controls)
            ApplyButtonSizes(child);
    }

    private static void ApplyStandardButtonSize(Button button)
    {
        int height = (int)Math.Round(StandardButtonHeight * button.DeviceDpi / 96d);
        Size preferred = button.GetPreferredSize(Size.Empty);
        int width = Math.Max(button.Width, Math.Max(button.MinimumSize.Width, preferred.Width));

        button.AutoSize = false;
        button.MinimumSize = new Size(button.MinimumSize.Width, height);
        button.Size = new Size(width, height);
    }

    /// <summary>Apply font to a standalone ContextMenuStrip / NotifyIcon menu.</summary>
    public static void ApplyTo(ToolStrip strip, float? size = null)
    {
        if (strip == null)
            return;

        var font = size.HasValue ? Create(size.Value) : Default;
        try { strip.Font = font; } catch { }
        foreach (ToolStripItem item in strip.Items)
            ApplyToToolStripItem(item, font);
    }

    private static void ApplyToToolStripItem(ToolStripItem item, Font font)
    {
        try { item.Font = font; } catch { }

        if (item is ToolStripDropDownItem drop)
        {
            foreach (ToolStripItem sub in drop.DropDownItems)
                ApplyToToolStripItem(sub, font);
        }
    }

    /// <summary>
    /// Call once at process start so new Forms inherit the CJK-preferring font.
    /// Still call <see cref="ApplyTo"/> after InitializeComponent for designer controls.
    /// </summary>
    public static void SetApplicationDefault()
    {
        try
        {
            Application.SetDefaultFont(Default);
        }
        catch
        {
            // older hosts / restricted environments
        }
    }
}
