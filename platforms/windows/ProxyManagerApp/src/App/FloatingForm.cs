using Microsoft.Win32;
using Shared.Lang;
using Shared.Utils;
using static Shared.Logging.Logger;


/// <summary>
/// Compact always-on-top pill: [status icon] [profile name]. The icon and the text are painted directly
/// (no child controls), so they always share one vertical centre line, and the width is measured with the
/// same text API that draws it, so the name is never clipped.
/// </summary>
public class FloatingForm : Form, ILanguageAware
{
    // Layout is defined in logical (96 dpi) units and scaled by the current monitor DPI.
    private const int BaseHeight = 28;
    private const int BaseIconSize = 16;
    private const int BaseMinWidth = 84;
    private const int BaseMaxWidth = 260;
    private const int DragThreshold = 3;

    private const int WS_EX_TOOLWINDOW = 0x00000080;
    private const int WS_EX_NOACTIVATE = 0x08000000;

    private const TextFormatFlags MeasureFlags =
        TextFormatFlags.Left | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding;

    private const TextFormatFlags DrawFlags =
        MeasureFlags | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis;

    private readonly ToolTip tip = new();
    private Font? _ownFont;

    private bool dragging;
    private bool moved;
    private bool suppressNextClick;
    private Point dragStartCursor;
    private Point dragStartLocation;

    private PacState _lastState = PacState.Unknown;
    private string? _lastPacUrl;

    private string _text = "";
    private Bitmap? _icon; // shared from IconStore: never disposed here
    private Rectangle _iconRect;
    private Rectangle _privacyIconRect;
    private Rectangle _textRect;
    private string _privacyAggregate = "Unknown";
    private string _privacyTooltip = "DNS Leak: Not checked • WebRTC: Not checked • Never";
    private string _privacyLatestResult = "";

    public event Action? ShowDetailsRequested;
    public event Action<Point>? MenuRequested;
    public event Action? PrivacySettingsRequested;
    public event Func<bool>? BringOpenDialogToFrontRequested;

    // Clicking the bar must never steal focus from the window the user is working in,
    // and it should not appear in Alt+Tab.
    protected override bool ShowWithoutActivation => true;

    protected override CreateParams CreateParams
    {
        get
        {
            var cp = base.CreateParams;
            cp.ExStyle |= WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
            return cp;
        }
    }

    public FloatingForm()
    {
        StartPosition = FormStartPosition.Manual;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        TopMost = true;
        Opacity = 0.85;
        DoubleBuffered = true;
        AutoScaleMode = AutoScaleMode.None; // scaled explicitly in ApplyLayout
        ForeColor = Color.White;

        MouseDown += StartDrag;
        MouseMove += Drag;
        MouseUp += EndDrag;
        MouseUp += HandleRightMouseUp;
        MouseClick += HandleClick;
        MouseDoubleClick += (_, _) =>
        {
            if (BringOpenDialogToFrontRequested?.Invoke() != true)
                ShowDetailsRequested?.Invoke();
        };

        ApplyLayout();

        SystemEvents.DisplaySettingsChanged += OnDisplaySettingsChanged;
        LanguageManager.Register(this);
    }

    public void ApplyLanguage()
    {
        UpdateStatus(_lastState, _lastPacUrl);
        tip.SetToolTip(this, _privacyTooltip);
    }

    // UiFont.Create can fall back to the shared SystemFonts.DefaultFont, which must never be disposed.
    private void DisposeOwnFont()
    {
        if (_ownFont != null && !ReferenceEquals(_ownFont, SystemFonts.DefaultFont))
            _ownFont.Dispose();
        _ownFont = null;
    }

    private float DpiScale => DeviceDpi / 96f;

    private int Px(int logical) => (int)Math.Round(logical * DpiScale);

    private void ApplyLayout()
    {
        // The font is recreated per layout: after a DPI change the old HFONT would still be at the old DPI.
        // Only dispose fonts created here; the initial Font is the shared ambient default.
        var created = UiFont.Create(9f, FontStyle.Regular);
        Font = created;
        DisposeOwnFont();
        _ownFont = created;

        int icon = Px(BaseIconSize);
        int padLeft = Px(11), gap = Px(7), padRight = Px(13);

        int textWidth = _text.Length == 0
            ? 0
            : TextRenderer.MeasureText(_text, Font, new Size(int.MaxValue, int.MaxValue), MeasureFlags).Width + Px(2);

        // Privacy is a badge on the status icon (composite), not a separate icon.
        int width = Math.Clamp(padLeft + icon + gap + textWidth + padRight, Px(BaseMinWidth), Px(BaseMaxWidth));
        Size = new Size(width, Px(BaseHeight));

        _iconRect = new Rectangle(padLeft, (Height - icon) / 2, icon, icon);
        int badge = Math.Max(Px(7), icon * 42 / 100);
        _privacyIconRect = new Rectangle(_iconRect.Right - badge + 1, _iconRect.Bottom - badge + 1, badge, badge);
        int textLeft = _iconRect.Right + gap;
        _textRect = new Rectangle(textLeft, 0, Math.Max(1, Width - textLeft - padRight), Height);

        ApplyRoundedRegion(Height); // full pill
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e); // background colour

        if (_icon != null)
        {
            e.Graphics.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
            e.Graphics.DrawImage(_icon, _iconRect);
        }

        // Privacy badge overlay on the status icon (matches tray composite style).
        if (_privacyLatestResult is "passed" or "failed" or "error")
        {
            using var brush = new SolidBrush(_privacyLatestResult switch
            {
                "passed" => Color.FromArgb(0, 190, 85),
                "failed" => Color.FromArgb(240, 170, 0),
                _ => Color.Gray,
            });
            e.Graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            e.Graphics.FillEllipse(brush, _privacyIconRect);
            using (var pen = new Pen(Color.White, 1f))
                e.Graphics.DrawEllipse(pen, _privacyIconRect);
            string glyph = _privacyLatestResult switch { "passed" => "✓", "failed" => "!", _ => "×" };
            using var glyphFont = new Font(Font.FontFamily, Math.Max(5f, _privacyIconRect.Height * 0.55f), FontStyle.Bold);
            TextRenderer.DrawText(e.Graphics, glyph, glyphFont, _privacyIconRect, Color.White,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
        }
        TextRenderer.DrawText(e.Graphics, _text, Font, _textRect, ForeColor, DrawFlags);
    }

    protected override void OnDpiChanged(DpiChangedEventArgs e)
    {
        base.OnDpiChanged(e);
        UpdateStatus(_lastState, _lastPacUrl); // re-measures the text and reloads the icon at the new size
        EnsureOnScreen();
    }

    public void SetCurrentProfile(string profileId)
    {
        Debug($"[DEBUG] FloatingForm.SetCurrentProfile: {profileId}");
        UpdateStatus(_lastState, _lastPacUrl);
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);

        var saved = AppSettings.WindowLocation;
        Location = (saved.X != 0 || saved.Y != 0) ? saved : DefaultLocation();
        EnsureOnScreen();
    }

    private Point DefaultLocation()
    {
        var screen = Screen.PrimaryScreen ?? Screen.FromPoint(Cursor.Position);
        var workArea = screen.WorkingArea;
        return new Point(
            Math.Max(workArea.Left, workArea.Right - Width - 10),
            Math.Max(workArea.Top, workArea.Bottom - Height - 10));
    }

    /// <summary>A saved position may now be off-screen (monitor removed, resolution/DPI change).</summary>
    private void EnsureOnScreen()
    {
        var bounds = new Rectangle(Location, Size);
        bool visible = Screen.AllScreens.Any(s =>
        {
            var r = Rectangle.Intersect(s.WorkingArea, bounds);
            return r.Width >= Px(40) && r.Height >= Px(20);
        });

        if (!visible)
            Location = DefaultLocation();
    }

    private void OnDisplaySettingsChanged(object? sender, EventArgs e)
    {
        if (IsHandleCreated && !IsDisposed)
            BeginInvoke(EnsureOnScreen);
    }

    private void ApplyRoundedRegion(int diameter)
    {
        using var path = new System.Drawing.Drawing2D.GraphicsPath();
        int d = Math.Min(diameter, Math.Min(Width, Height));
        path.AddArc(0, 0, d, d, 180, 90);
        path.AddArc(Width - d, 0, d, d, 270, 90);
        path.AddArc(Width - d, Height - d, d, d, 0, 90);
        path.AddArc(0, Height - d, d, d, 90, 90);
        path.CloseFigure();

        var old = Region;
        Region = new Region(path);
        old?.Dispose();
    }

    public void SetAlwaysOnTop(bool onTop) => TopMost = onTop;

    // ---- dragging: use screen coordinates so the bar does not jump,
    // ---- and only persist the position when it actually moved.

    private void StartDrag(object? s, MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left && BringOpenDialogToFrontRequested?.Invoke() == true)
        {
            suppressNextClick = _privacyIconRect.Contains(e.Location);
            return;
        }

        if (e.Button != MouseButtons.Left)
            return;
        dragging = true;
        moved = false;
        dragStartCursor = Cursor.Position;
        dragStartLocation = Location;
    }

    private void Drag(object? s, MouseEventArgs e)
    {
        if (!dragging)
            return;

        var delta = new Size(Cursor.Position.X - dragStartCursor.X, Cursor.Position.Y - dragStartCursor.Y);
        if (!moved && Math.Abs(delta.Width) < DragThreshold && Math.Abs(delta.Height) < DragThreshold)
            return;

        moved = true;
        Location = dragStartLocation + delta;
    }

    private void EndDrag(object? s, MouseEventArgs e)
    {
        if (!dragging)
            return;
        dragging = false;

        if (moved)
        {
            EnsureOnScreen();
            AppSettings.WindowLocation = Location; // debounced, and skipped when unchanged
            suppressNextClick = true;
        }
        moved = false;
    }

    // FIX-v0.0.15-floating-rightclick: right-click via MouseUp (NOACTIVATE)
    private void HandleRightMouseUp(object? s, MouseEventArgs e)
    {
        // WS_EX_NOACTIVATE: MouseClick is not always raised for right-button.
        // MouseUp is reliable; HandleClick still covers left-button privacy badge.
        if (e.Button != MouseButtons.Right) return;
        if (suppressNextClick)
        {
            suppressNextClick = false;
            return;
        }
        MenuRequested?.Invoke(Cursor.Position);
    }

    private void HandleClick(object? s, MouseEventArgs e)
    {
        if (suppressNextClick)
        {
            suppressNextClick = false;
            return;
        }
        // Right-click handled in HandleRightMouseUp to avoid double-open/toggle-close.
        if (e.Button == MouseButtons.Left && _privacyIconRect.Contains(e.Location))
            PrivacySettingsRequested?.Invoke();
    }

    public void UpdatePrivacyStatus(string aggregate, string details, string latestResult, string lastTime)
    {
        _privacyAggregate = aggregate;
        _privacyLatestResult = latestResult;
        string dns = details.Split('\n').FirstOrDefault() ?? $"{Localization.Get("Privacy_DnsLeak")}: {Localization.Get("Privacy_NotChecked")}";
        string webrtc = details.Split('\n').Skip(1).FirstOrDefault() ?? $"{Localization.Get("Privacy_WebRTC")}: {Localization.Get("Privacy_NotChecked")}";
        _privacyTooltip = $"{dns} • {webrtc} • {lastTime}";
        tip.SetToolTip(this, _privacyTooltip);
        Invalidate(_privacyIconRect);
    }

    public void UpdateStatus(PacState state, string? pacUrl = null, bool manualIconContext = false)
    {
        _lastState = state;
        _lastPacUrl = pacUrl;

        var profile = ProxyProfileManager.DefaultProfile;
        string name = string.IsNullOrWhiteSpace(profile?.Name) ? "PAC" : profile!.Name;
        // Mirror tray: show mode so Manual is not mistaken for PAC.
        if (state == PacState.Manual)
            name = $"{name} (Manual)";
        else if (state == PacState.Enabled && profile?.HasManual == true)
            name = $"{name} (PAC)";

        _text = state == PacState.Unknown ? Strings.Proxy_Status_UNKNOWN : name;

        // Backgrounds chosen so white text keeps WCAG AA contrast (Goldenrod + white did not).
        BackColor = state switch
        {
            PacState.Enabled or PacState.Manual => Color.FromArgb(0, 100, 0),
            PacState.Mixed => Color.FromArgb(153, 102, 0),
            PacState.Disabled => Color.FromArgb(139, 0, 0),
            _ => Color.DimGray,
        };

        string stateText = state switch
        {
            PacState.Enabled => Strings.Proxy_Status_ENABLED,
            PacState.Manual => Strings.Proxy_Status_MANUAL,
            PacState.Mixed => Strings.Proxy_Status_MIXED,
            PacState.Disabled => Strings.Proxy_Status_DISABLED,
            _ => Strings.Proxy_Status_UNKNOWN,
        };
        string detail = pacUrl;
        if (state == PacState.Manual && string.IsNullOrWhiteSpace(detail))
            detail = profile?.EndpointFor(Shared.Settings.ProxyMode.Manual);
        string tipText = $"{name}: {stateText}" + (detail != null ? $"\n{detail}" : "");
        tipText += "\n" + NetworkInfoProvider.CurrentDnsHintLine();
        tip.SetToolTip(this, tipText + "\n" + _privacyTooltip);

        ApplyLayout(); // the name may have changed width

        try
        {
            // Cached, shared bitmap: not disposed here.
            _icon = IconStore.GetBarBitmap(state, _iconRect.Width, manualIconContext);
            Invalidate();
        }
        catch (Exception ex)
        {
            Error($"[ERROR] FloatingForm.UpdateStatus: {ex}");
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            SystemEvents.DisplaySettingsChanged -= OnDisplaySettingsChanged;
            LanguageManager.Unregister(this);
            tip.Dispose();
            DisposeOwnFont();
        }
        base.Dispose(disposing);
    }
}
