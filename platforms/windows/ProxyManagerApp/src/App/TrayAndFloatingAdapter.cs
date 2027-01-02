using System.Runtime.InteropServices;
using System.Reflection;
using Shared.Lang;
using Shared.Settings;
using Shared.Utils;
using static Shared.Logging.Logger;

public sealed class TrayAndFloatingAdapter : IAppViewAdapter, ILanguageAware
{
    private const uint WM_NULL = 0;
    private const int SW_RESTORE = 9;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern IntPtr GetLastActivePopup(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    private static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);

    /// <summary>
    /// WinForms NotifyIcon owns a private NativeWindow. Its HWND is the correct
    /// foreground owner for notification-area popup menus.
    /// </summary>
    private static IntPtr GetNotifyIconWindowHandle(NotifyIcon icon)
    {
        // This application targets net10.0-windows. In that WinForms version the
        // NotifyIcon implementation stores its callback NativeWindow in _window.
        var field = typeof(NotifyIcon).GetField("_window", BindingFlags.Instance | BindingFlags.NonPublic);
        var nativeWindow = field?.GetValue(icon);
        return nativeWindow is NativeWindow window ? window.Handle : IntPtr.Zero;
    }

    /// <summary>
    /// Use the same internal positioning path as NotifyIcon.ShowContextMenu.
    /// ShowInTaskbar also handles positioning at the screen edge and topmost style.
    /// </summary>
    private static void ShowAsTrayPopup(ContextMenuStrip menu, Point screenPoint)
    {
        var showInTaskbar = typeof(ContextMenuStrip).GetMethod(
            "ShowInTaskbar", BindingFlags.Instance | BindingFlags.NonPublic);
        if (showInTaskbar == null)
            throw new MissingMethodException(typeof(ContextMenuStrip).FullName, "ShowInTaskbar");
        showInTaskbar.Invoke(menu, new object[] { screenPoint.X, screenPoint.Y });
    }
    private Padding MENU_ITEM_PADDING = new(0, 5, 5, 5);
    private const int MaxTrayTextLength = 127;
    private string? lastPacUrl;
    private string baseTrayTooltip = "";

    private readonly NotifyIcon trayIcon;
    private readonly FloatingForm floatingForm;
    private readonly List<Form> openDialogs = new();
    private readonly System.Windows.Forms.Timer traySingleClickTimer = new()
    {
        Interval = SystemInformation.DoubleClickTime + 50,
    };
    private readonly Form dialogOwner = new()
    {
        FormBorderStyle = FormBorderStyle.None,
        ShowInTaskbar = false,
        ShowIcon = false,
        StartPosition = FormStartPosition.Manual,
        Size = new Size(1, 1),
    };
    private readonly Font privacyMenuFont = UiFont.Create(8.5f);

    private ToolStripMenuItem offItem = null!;
    private ToolStripMenuItem aboutItem = null!;
    private ToolStripMenuItem alwaysOnTopItem = null!;
    private ToolStripMenuItem floatingItem = null!;
    private ToolStripMenuItem autoCheckItem = null!;
    private ToolStripMenuItem showDetailsItem = null!;
    private ToolStripMenuItem privacyStatusItem = null!;
    /// <summary>Non-interactive status line under Proxy Details (e.g. "Hosted (PAC)").</summary>
    private ToolStripLabel proxyStatusCaptionItem = null!;
    private ToolStripMenuItem dnsLeakItem = null!;
    private ToolStripMenuItem webrtcItem = null!;
    private ToolStripMenuItem checkUpdatesItem = null!;
    private ToolStripMenuItem exitItem = null!;
    private ToolStripMenuItem? settingsItem;
    private ToolStripSeparator profilesOffSeparator = null!;
    private ToolStripSeparator profilesEndSeparator = null!;
    private ToolStripMenuItem proxyProfilesItem = null!;
    private ToolStripMenuItem systemProxyItem = null!;
    private ToolStripMenuItem systemProxyHintItem = null!;
    private ToolStripMenuItem saveExternalItem = null!;
    private readonly List<ToolStripMenuItem> profileItems = new();
    private readonly List<ToolStripLabel> captionItems = new();
    private readonly List<ToolStripSeparator> profileGroupSeparators = new();

    /// <summary>Menu item payload: which profile, applied in which mode.</summary>
    private sealed record ProfileTag(string Id, ProxyMode Mode);

    private bool pacEnabled;
    private PacState currentProxyState = PacState.Unknown;
    private string? detectedSystemManualProxy;
    private string? externalProxyType;
    private string? externalProxyDetails;
    private string currentProfileId = "";
    private ProxyMode currentMode = ProxyMode.Pac;
    private PacState currentTrayIconState = PacState.Unknown;
    private bool currentManualIconContext;

    public event Action? ShowAboutRequested;
    public event Action? ShowDetailsRequested;
    public event Action? ToggleEnablePacRequested;
    public event Action? ToggleAlwaysOnTopRequested;
    public event Action? ToggleFloatingRequested;
    public event Action? ToggleAutoCheckRequested;
    public event Action<string, ProxyMode>? DefaultProfileSelected;
    public event Action? DisablePacRequested;
    public event Action? CheckUpdateRequested;
    public event Action? DnsLeakCheckRequested;
    public event Action? SaveExternalAsProfileRequested;
    public event Action? SettingsRequested;
    public event Action? PrivacySettingsRequested;
    public event Action? ExitRequested;


    // Tray-ordered catalog ids (floating context = configurable subset).
    public const string MenuId_ProxyDetails = "proxy_details";
    public const string MenuId_Privacy = "privacy";
    public const string MenuId_ProxyProfiles = "proxy_profiles";
    public const string MenuId_ToggleProxy = "toggle_proxy";
    public const string MenuId_DnsLeak = "dns_leak";
    public const string MenuId_WebRTC = "webrtc";
    public const string MenuId_ShowFloating = "show_floating";
    public const string MenuId_AlwaysOnTop = "always_on_top";
    public const string MenuId_CheckUpdate = "check_update";
    public const string MenuId_AutoUpdate = "auto_update";
    public const string MenuId_Settings = "settings";
    public const string MenuId_About = "about";
    public const string MenuId_Exit = "quit";

    public static readonly string[] FloatingMenuCatalogOrder =
    {
        MenuId_ProxyDetails, MenuId_Privacy, MenuId_ProxyProfiles, MenuId_ToggleProxy,
        MenuId_DnsLeak, MenuId_WebRTC, MenuId_ShowFloating, MenuId_AlwaysOnTop,
        MenuId_CheckUpdate, MenuId_AutoUpdate, MenuId_Settings, MenuId_About, MenuId_Exit,
    };

    public static readonly string[] FloatingMenuDefaults =
    {
        MenuId_ProxyProfiles, MenuId_ToggleProxy, MenuId_Privacy, MenuId_DnsLeak,
        MenuId_WebRTC, MenuId_Settings, MenuId_ShowFloating,
    };

    public static HashSet<string> GetFloatingMenuIdSet()
    {
        var raw = (AppSettings.FloatingMenuItems ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        var set = new HashSet<string>(raw, StringComparer.OrdinalIgnoreCase);
        if (set.Count == 0)
            set = new HashSet<string>(FloatingMenuDefaults, StringComparer.OrdinalIgnoreCase);
        return set;
    }


    /// <summary>
    /// Shows or hides shortcut hints according to AppSettings.ShowMenuShortcuts.
    /// Clearing ShortcutKeyDisplayString alone is not enough: WinForms still paints
    /// the shortcut from ShortcutKeys unless ShowShortcutKeys is false.
    /// ShortcutKeys stay set so keyboard accelerators continue to work.
    /// </summary>
    private void ApplyShortcutVisibility(ContextMenuStrip? menu = null)
    {
        menu ??= trayIcon.ContextMenuStrip;
        if (menu == null) return;
        bool show = AppSettings.ShowMenuShortcuts;

        if (show && ReferenceEquals(menu, trayIcon.ContextMenuStrip))
            RestoreShortcutDisplayStrings();

        void walk(ToolStripItemCollection items)
        {
            foreach (ToolStripItem it in items)
            {
                if (it is ToolStripMenuItem mi)
                {
                    mi.ShowShortcutKeys = show;
                    if (!show)
                        mi.ShortcutKeyDisplayString = "";
                    if (mi.HasDropDownItems)
                        walk(mi.DropDownItems);
                }
            }
        }
        walk(menu.Items);
    }

    private void RestoreShortcutDisplayStrings()
    {
        if (offItem != null)
        {
            offItem.ShowShortcutKeys = true;
            offItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_ToggleProxy");
        }
        if (showDetailsItem != null)
        {
            showDetailsItem.ShowShortcutKeys = true;
            showDetailsItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_ProxyDetails");
        }
        if (dnsLeakItem != null)
        {
            dnsLeakItem.ShowShortcutKeys = true;
            dnsLeakItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_DnsLeak");
        }
        if (checkUpdatesItem != null)
        {
            checkUpdatesItem.ShowShortcutKeys = true;
            checkUpdatesItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_CheckUpdates");
        }
    }


    public TrayAndFloatingAdapter()
    {
        trayIcon = new NotifyIcon { Visible = true };

        try
        {
            var info = ProxyInfo.Read();
            bool manualIconContext = info.State == PacState.Manual
                || ((info.State is PacState.Mixed or PacState.Disabled or PacState.Unknown)
                    && ProxyProfileManager.DefaultMode == ProxyMode.Manual);
            lastPacUrl = info.PacUrl;
            trayIcon.Text = TrayText(info.PacUrl ?? Strings.Proxy_Status_DISABLED);
            trayIcon.Icon = IconStore.GetTrayIcon(info.State, manualIconContext);
        }
        catch (Exception ex)
        {
            Exception("RefreshStatus", ex);
        }

        trayIcon.ContextMenuStrip = BuildMenu();
        ApplyShortcutVisibility();
        LanguageManager.Register(this);
        traySingleClickTimer.Tick += (_, _) =>
        {
            traySingleClickTimer.Stop();
            BringOpenDialogToFront();
        };
        trayIcon.MouseClick += (_, e) =>
        {
            if (e.Button != MouseButtons.Left)
                return;
            traySingleClickTimer.Stop();
            traySingleClickTimer.Start();
        };
        trayIcon.DoubleClick += (_, _) =>
        {
            traySingleClickTimer.Stop();
            ToggleEnablePacRequested?.Invoke();
        };

        floatingForm = new FloatingForm();
        floatingForm.PrivacySettingsRequested += () => PrivacySettingsRequested?.Invoke();
        floatingForm.BringOpenDialogToFrontRequested += BringOpenDialogToFront;
        PrivacyCheckHistory.Changed += UpdatePrivacyStatus;
        floatingForm.MenuRequested += ShowFloatingContextMenu;
        floatingForm.ShowDetailsRequested += () => ShowDetailsRequested?.Invoke();
        var ownerArea = (Screen.PrimaryScreen ?? Screen.FromPoint(Cursor.Position)).WorkingArea;
        dialogOwner.Location = new Point(ownerArea.Left + ownerArea.Width / 2, ownerArea.Top + ownerArea.Height / 2);
        _ = dialogOwner.Handle;
        floatingForm.Show();
    }

    private static string TrayText(string text) =>
        text.Length <= MaxTrayTextLength ? text : text[..(MaxTrayTextLength - 3)] + "...";

    public void ApplyLanguage()
    {
        if (offItem != null)
        {
            bool proxyActive = pacEnabled || !string.IsNullOrWhiteSpace(detectedSystemManualProxy);
            offItem.Text = proxyActive
                ? Strings.Menu_ProxyOff
                : Localization.Get("Menu_ProxyOn");
            offItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_ToggleProxy");
        }
        if (aboutItem != null) aboutItem.Text = Strings.Menu_About;
        if (showDetailsItem != null)
        {
            showDetailsItem.Text = Strings.Menu_ProxyDetails;
            showDetailsItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_ProxyDetails");
        }
        if (dnsLeakItem != null)
        {
            dnsLeakItem.Text = Localization.Get("DnsLeak_Menu");
            dnsLeakItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_DnsLeak");
        }
        if (webrtcItem != null)
        {
            webrtcItem.Text = Localization.Get("WebRTC_Menu");
        }
        if (alwaysOnTopItem != null) alwaysOnTopItem.Text = Strings.Menu_AlwaysOnTop;
        if (floatingItem != null) floatingItem.Text = Strings.Menu_ShowFloatingWindow;
        if (autoCheckItem != null) autoCheckItem.Text = Strings.Menu_AutoCheckUpdates;
        if (checkUpdatesItem != null)
        {
            checkUpdatesItem.Text = Strings.Menu_CheckForUpdates;
            checkUpdatesItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_CheckUpdates");
        }
        if (exitItem != null) exitItem.Text = Strings.Menu_Exit;
        if (settingsItem != null) settingsItem.Text = Strings.Menu_Settings;
        if (proxyProfilesItem != null) proxyProfilesItem.Text = Localization.Get("Menu_ProxyProfiles");
        if (systemProxyItem != null) UpdateDetectedSystemProxyMenuItem();
        if (floatingForm != null) UpdatePrivacyStatus();
        ApplyShortcutVisibility();
    }

    private ContextMenuStrip BuildMenu()
    {
        var menu = new ContextMenuStrip();
        menu.ShowCheckMargin = true;
        menu.Margin = MENU_ITEM_PADDING;

        offItem = CreateMenuItem(Strings.Menu_ProxyOff, () => ToggleEnablePacRequested?.Invoke());
        offItem.ShortcutKeys = Keys.Control | Keys.Shift | Keys.P;
        offItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_ToggleProxy");
        aboutItem = CreateMenuItem(Strings.Menu_About, () => ShowAboutRequested?.Invoke());
        showDetailsItem = CreateMenuItem(Strings.Menu_ProxyDetails, () => ShowDetailsRequested?.Invoke());
        showDetailsItem.ShortcutKeys = Keys.Control | Keys.Shift | Keys.I;
        showDetailsItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_ProxyDetails");
        // Status caption under Proxy Details (hint style, not a clickable item).
        proxyStatusCaptionItem = new ToolStripLabel("—")
        {
            Enabled = false,
            ForeColor = SystemColors.GrayText,
            Margin = MENU_ITEM_PADDING,
            // Same catalog id as Proxy Details so the floating subset keeps this caption
            // directly under that item (tray order: Details → status → Privacy).
            Tag = MenuId_ProxyDetails,
        };
        // Privacy at the same level and style as Proxy Details.
        privacyStatusItem = CreateMenuItem(
            Localization.Get("Privacy_StatusLabel") + ": " + Localization.Get("Privacy_Unknown"),
            () => PrivacySettingsRequested?.Invoke());
        privacyStatusItem.ToolTipText =
            $"{Localization.Get("Privacy_DnsLeak")}: {Localization.Get("Privacy_NotChecked")}\n{Localization.Get("Privacy_WebRTC")}: {Localization.Get("Privacy_NotChecked")}";
        dnsLeakItem = CreateMenuItem(Localization.Get("DnsLeak_Menu"), () => DnsLeakCheckRequested?.Invoke());
        webrtcItem = CreateMenuItem(Localization.Get("WebRTC_Menu"), () => AppSettings.OpenWebRTCTest());
        dnsLeakItem.ShortcutKeys = Keys.Control | Keys.Shift | Keys.L;
        dnsLeakItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_DnsLeak");
        alwaysOnTopItem = CreateMenuItem(Strings.Menu_AlwaysOnTop, () => ToggleAlwaysOnTopRequested?.Invoke());
        floatingItem = CreateMenuItem(Strings.Menu_ShowFloatingWindow, () => ToggleFloatingRequested?.Invoke());
        autoCheckItem = CreateMenuItem(Strings.Menu_AutoCheckUpdates, () => ToggleAutoCheckRequested?.Invoke());
        settingsItem = CreateMenuItem(Strings.Menu_Settings, () => SettingsRequested?.Invoke());
        checkUpdatesItem = CreateMenuItem(Strings.Menu_CheckForUpdates, () => CheckUpdateRequested?.Invoke());
        checkUpdatesItem.ShortcutKeys = Keys.Control | Keys.Shift | Keys.U;
        checkUpdatesItem.ShortcutKeyDisplayString = Localization.Get("Shortcut_CheckUpdates");
        exitItem = CreateMenuItem(Strings.Menu_Exit, () => ExitRequested?.Invoke());
        profilesOffSeparator = new ToolStripSeparator { Visible = false };
        profilesEndSeparator = new ToolStripSeparator();
        proxyProfilesItem = CreateMenuItem(Localization.Get("Menu_ProxyProfiles"));
        proxyProfilesItem.Visible = false;
        systemProxyItem = CreateMenuItem("");
        systemProxyItem.Enabled = false;
        systemProxyItem.Visible = false;
        systemProxyHintItem = CreateMenuItem(Localization.Get("ExternalProxy_DnsHint"));
        systemProxyHintItem.Enabled = false;
        systemProxyHintItem.Visible = false;
        systemProxyHintItem.ForeColor = Color.DarkOrange;
        saveExternalItem = CreateMenuItem(
            Localization.Get("ExternalProxy_SaveAsProfile"),
            () => SaveExternalAsProfileRequested?.Invoke());
        saveExternalItem.Visible = false;

        // Expected order:
        //   Proxy Details...          Ctrl+Shift+I
        //     <status caption>          (hint under Proxy Details)
        //   Privacy: xxx                (same level/style as Proxy Details)
        //   ──────── separator ────────
        //   profiles / Off / rest

        showDetailsItem.Tag = MenuId_ProxyDetails;
        privacyStatusItem.Tag = MenuId_Privacy;
        proxyProfilesItem.Tag = MenuId_ProxyProfiles;
        offItem.Tag = MenuId_ToggleProxy;
        dnsLeakItem.Tag = MenuId_DnsLeak;
        webrtcItem.Tag = MenuId_WebRTC;
        floatingItem.Tag = MenuId_ShowFloating;
        alwaysOnTopItem.Tag = MenuId_AlwaysOnTop;
        checkUpdatesItem.Tag = MenuId_CheckUpdate;
        autoCheckItem.Tag = MenuId_AutoUpdate;
        settingsItem.Tag = MenuId_Settings;
        aboutItem.Tag = MenuId_About;
        exitItem.Tag = MenuId_Exit;

        menu.Items.Add(showDetailsItem);
        menu.Items.Add(proxyStatusCaptionItem);
        menu.Items.Add(privacyStatusItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(profilesOffSeparator);
        menu.Items.Add(proxyProfilesItem);
        menu.Items.Add(offItem);
        menu.Items.Add(profilesEndSeparator);
        menu.AutoClose = true;
        menu.Items.Add(dnsLeakItem);
        menu.Items.Add(webrtcItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(floatingItem);
        menu.Items.Add(alwaysOnTopItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(checkUpdatesItem);
        menu.Items.Add(autoCheckItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(settingsItem);
        menu.Items.Add(aboutItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(exitItem);

        menu.Opening += (_, _) => RebuildProfiles(ProxyProfileManager.Profiles);
        UiFont.ApplyTo(menu, size: 9.5f);
        // Privacy uses the same font/colour as other primary items (not a muted sub-item).
        // Status caption stays muted under Proxy Details.
        proxyStatusCaptionItem.Font = privacyMenuFont;
        return menu;
    }



    /// <summary>
    /// FloatingForm uses WS_EX_NOACTIVATE, so ContextMenuStrip AutoClose / focus tracking is
    /// unreliable. Show at screen coords and install a message filter that closes the menu on
    /// any mouse-down outside the menu (and its drop-downs).
    /// </summary>
    private OutsideClickMenuFilter? _floatingMenuFilter;
    private ContextMenuStrip? _floatingContextMenu;
    private OutsideClickMenuMonitor? _floatingMenuMonitor;

    /// <summary>
    /// Builds an independent floating-window menu from the live tray menu. The tray menu must
    /// never be filtered in place: NotifyIcon and the floating window share that menu, and a
    /// close/cancel path can otherwise leave the tray permanently reduced to the last subset.
    /// </summary>
    /// <summary>
    /// Tray section groups (same boundaries as separators in BuildMenu). Used so the floating
    /// menu keeps a separator whenever consecutive visible items belong to different groups.
    /// </summary>
    private static int FloatingMenuGroup(string? id) => id switch
    {
        MenuId_ProxyDetails or MenuId_Privacy => 0,
        MenuId_ProxyProfiles or MenuId_ToggleProxy => 1,
        MenuId_DnsLeak or MenuId_WebRTC => 2,
        MenuId_ShowFloating or MenuId_AlwaysOnTop => 3,
        MenuId_CheckUpdate or MenuId_AutoUpdate => 4,
        MenuId_Settings or MenuId_About => 5,
        MenuId_Exit => 6,
        _ => -1,
    };

    private ContextMenuStrip BuildFloatingContextMenu()
    {
        var source = trayIcon.ContextMenuStrip;
        var menu = new ContextMenuStrip
        {
            ShowCheckMargin = true,
            Margin = MENU_ITEM_PADDING,
            AutoClose = true,
        };
        if (source == null) return menu;

        var visible = GetFloatingMenuIdSet();
        int lastGroup = -1;
        bool anyItem = false;

        foreach (ToolStripItem item in source.Items)
        {
            if (item is ToolStripSeparator)
                continue; // separators are re-inserted from group boundaries below

            bool show;
            string? tagId = item.Tag as string;
            bool isStatusCaption = ReferenceEquals(item, proxyStatusCaptionItem);

            if (isStatusCaption)
            {
                // Status line under Proxy Details (tray: Details → caption → Privacy).
                show = visible.Contains(MenuId_ProxyDetails);
                tagId = MenuId_ProxyDetails;
            }
            else if (tagId != null)
                show = visible.Contains(tagId);
            else
                // External-proxy detail rows follow the profiles group.
                show = item.Visible && (item == systemProxyItem || item == systemProxyHintItem || item == saveExternalItem)
                       && visible.Contains(MenuId_ProxyProfiles);

            if (!show) continue;

            int group = FloatingMenuGroup(tagId);
            // External rows share profiles group.
            if (group < 0 && (item == systemProxyItem || item == systemProxyHintItem || item == saveExternalItem))
                group = FloatingMenuGroup(MenuId_ProxyProfiles);

            if (anyItem && group >= 0 && lastGroup >= 0 && group != lastGroup)
                menu.Items.Add(new ToolStripSeparator());

            // Caption must not participate in group-change separators against the
            // preceding Proxy Details item (same group, same section).
            var cloned = CloneFloatingMenuItem(item);
            if (isStatusCaption && cloned is ToolStripLabel label)
                StyleProxyStatusCaption(label);
            menu.Items.Add(cloned);
            if (group >= 0)
                lastGroup = group;
            anyItem = true;
        }

        UiFont.ApplyTo(menu, size: 9.5f);
        // UiFont.ApplyTo resets every item to 9.5f — restore tray hint style on status captions.
        foreach (ToolStripItem it in menu.Items)
        {
            if (it is ToolStripLabel lbl && IsProxyStatusCaptionLabel(lbl))
                StyleProxyStatusCaption(lbl);
        }
        ApplyShortcutVisibility(menu);
        return menu;
    }

    /// <summary>Same look as tray: disabled gray label, smaller hint font, menu padding.</summary>
    private void StyleProxyStatusCaption(ToolStripLabel label)
    {
        label.Enabled = false;
        label.Visible = true;
        label.ForeColor = SystemColors.GrayText;
        label.Font = privacyMenuFont; // 8.5f — matches tray proxyStatusCaptionItem
        label.Margin = MENU_ITEM_PADDING;
    }

    private static bool IsProxyStatusCaptionLabel(ToolStripLabel label) =>
        label.Tag is string id && string.Equals(id, MenuId_ProxyDetails, StringComparison.OrdinalIgnoreCase);

    private static ToolStripItem CloneFloatingMenuItem(ToolStripItem source)
    {
        if (source is ToolStripLabel sourceLabel)
        {
            return new ToolStripLabel(sourceLabel.Text)
            {
                Enabled = sourceLabel.Enabled,
                Visible = true, // independent menu; do not inherit a stale Visible=false
                ForeColor = sourceLabel.ForeColor,
                Font = sourceLabel.Font,
                Margin = sourceLabel.Margin,
                ToolTipText = sourceLabel.ToolTipText,
                Tag = sourceLabel.Tag,
            };
        }

        if (source is not ToolStripMenuItem sourceMenuItem)
            return new ToolStripLabel(source.Text) { Enabled = source.Enabled, Margin = source.Margin };

        bool showShortcuts = AppSettings.ShowMenuShortcuts;
        var clone = new ToolStripMenuItem(sourceMenuItem.Text)
        {
            Enabled = sourceMenuItem.Enabled,
            Checked = sourceMenuItem.Checked,
            CheckOnClick = sourceMenuItem.CheckOnClick,
            CheckState = sourceMenuItem.CheckState,
            ForeColor = sourceMenuItem.ForeColor,
            Font = sourceMenuItem.Font,
            Margin = sourceMenuItem.Margin,
            ToolTipText = sourceMenuItem.ToolTipText,
            ShortcutKeys = sourceMenuItem.ShortcutKeys,
            ShowShortcutKeys = showShortcuts,
            ShortcutKeyDisplayString = showShortcuts ? sourceMenuItem.ShortcutKeyDisplayString : "",
            Tag = sourceMenuItem.Tag,
        };
        clone.Click += (_, _) => sourceMenuItem.PerformClick();
        foreach (ToolStripItem child in sourceMenuItem.DropDownItems)
        {
            if (child is ToolStripSeparator)
                clone.DropDownItems.Add(new ToolStripSeparator { Margin = child.Margin });
            else
                clone.DropDownItems.Add(CloneFloatingMenuItem(child));
        }
        return clone;
    }

    // FIX-v0.0.15-floating-filtered-menu: independent filtered menu + Show(screenPoint)
    // Outside-click: GetAsyncKeyState timer only (no IMessageFilter — it caused tray double-click).
    private void ShowFloatingContextMenu(Point screenPoint)
    {
        if (_floatingContextMenu is { IsDisposed: false, Visible: true } openMenu)
        {
            DismissFloatingMenu(openMenu);
            return;
        }

        TeardownFloatingMenuExtras();
        if (_floatingContextMenu != null)
        {
            try { _floatingContextMenu.Dispose(); } catch { }
            _floatingContextMenu = null;
        }

        try { RebuildProfiles(ProxyProfileManager.Profiles); } catch { }

        ContextMenuStrip menu;
        try { menu = BuildFloatingContextMenu(); }
        catch (Exception ex)
        {
            Exception("BuildFloatingContextMenu", ex);
            return;
        }

        if (menu.Items.Count == 0)
        {
            menu.Dispose();
            return;
        }

        _floatingContextMenu = menu;

        if (screenPoint.IsEmpty)
            screenPoint = Control.MousePosition;

        IntPtr notifyIconHwnd = IntPtr.Zero;
        try
        {
            notifyIconHwnd = GetNotifyIconWindowHandle(trayIcon);
            if (notifyIconHwnd != IntPtr.Zero)
                SetForegroundWindow(notifyIconHwnd);

            // Match NotifyIcon.ShowContextMenu: use its callback HWND as foreground
            // owner and ContextMenuStrip.ShowInTaskbar for the native tray-popup path.
            ShowAsTrayPopup(menu, screenPoint);
        }
        catch (Exception ex)
        {
            Exception("ShowFloatingContextMenu", ex);
            menu.Dispose();
            _floatingContextMenu = null;
            return;
        }

        _floatingMenuMonitor = new OutsideClickMenuMonitor(menu);

        void onClosed(object? s, ToolStripDropDownClosedEventArgs e)
        {
            menu.Closed -= onClosed;
            TeardownFloatingMenuExtras();
            if (ReferenceEquals(_floatingContextMenu, menu))
                _floatingContextMenu = null;
            // Shell/WinForms popup lifecycle: post WM_NULL to the NotifyIcon callback
            // window after the popup has closed so the next tray click is not consumed
            // as the task-switch/dismissal message for this popup.
            if (notifyIconHwnd != IntPtr.Zero)
            {
                try { PostMessage(notifyIconHwnd, WM_NULL, IntPtr.Zero, IntPtr.Zero); } catch { }
            }
            // Do not detach/reattach the NotifyIcon menu while the floating popup's
            // dismissal is still unwinding. Rebinding here can race the shell's
            // notification-area mouse-up processing and consume the next tray click.
            try
            {
                if (!menu.IsDisposed)
                    menu.BeginInvoke(new Action(() =>
                    {
                        try { if (!menu.IsDisposed) menu.Dispose(); } catch { }
                    }));
            }
            catch
            {
                try { if (!menu.IsDisposed) menu.Dispose(); } catch { }
            }
        }
        menu.Closed += onClosed;
    }

    private void TeardownFloatingMenuExtras()
    {
        if (_floatingMenuFilter != null)
        {
            try { Application.RemoveMessageFilter(_floatingMenuFilter); } catch { }
            _floatingMenuFilter = null;
        }
        if (_floatingMenuMonitor != null)
        {
            try { _floatingMenuMonitor.Dispose(); } catch { }
            _floatingMenuMonitor = null;
        }
    }

    private static void DismissFloatingMenu(ContextMenuStrip menu)
    {
        if (menu.IsDisposed || !menu.Visible) return;
        try { menu.Close(ToolStripDropDownCloseReason.AppClicked); } catch { }
    }

    /// <summary>
    /// Global mouse-button edge detect. Arms only after all buttons are released.
    /// No IMessageFilter (avoids tray needing two right-clicks after floating menu).
    /// </summary>
    private sealed class OutsideClickMenuMonitor : IDisposable
    {
        private const int VK_LBUTTON = 0x01;
        private const int VK_RBUTTON = 0x02;
        private const int VK_MBUTTON = 0x04;

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);

        private readonly ContextMenuStrip _menu;
        private readonly System.Windows.Forms.Timer _timer;
        private bool _armed;
        private bool _leftDown;
        private bool _rightDown;
        private bool _middleDown;
        private bool _pendingOutsideDismissal;
        private bool _closePosted;
        private bool _disposed;

        public OutsideClickMenuMonitor(ContextMenuStrip menu)
        {
            _menu = menu;
            _timer = new System.Windows.Forms.Timer { Interval = 25 };
            _timer.Tick += CheckMouseButtons;
            _timer.Start();
        }

        private void CheckMouseButtons(object? sender, EventArgs e)
        {
            if (_disposed || _menu.IsDisposed || !_menu.Visible)
                return;

            bool leftDown = IsDown(VK_LBUTTON);
            bool rightDown = IsDown(VK_RBUTTON);
            bool middleDown = IsDown(VK_MBUTTON);

            if (!_armed)
            {
                if (!leftDown && !rightDown && !middleDown)
                {
                    _armed = true;
                    _leftDown = _rightDown = _middleDown = false;
                }
                return;
            }

            bool pressed = (leftDown && !_leftDown)
                || (rightDown && !_rightDown)
                || (middleDown && !_middleDown);

            _leftDown = leftDown;
            _rightDown = rightDown;
            _middleDown = middleDown;

            // Record an outside press, but let the complete mouse click (including
            // mouse-up and shell notification-area processing) finish before closing
            // the popup. Closing from the polling tick while the button is still down
            // can race the tray icon and leave its next click acting as a dismiss click.
            if (pressed && !IsPointOnMenuTree(_menu, Control.MousePosition))
                _pendingOutsideDismissal = true;

            if (!_pendingOutsideDismissal || leftDown || rightDown || middleDown || _closePosted)
                return;

            _closePosted = true;
            try
            {
                _menu.BeginInvoke(new Action(() =>
                {
                    if (_menu.IsDisposed || !_menu.Visible) return;
                    _disposed = true;
                    try { _timer.Stop(); } catch { }
                    try { _menu.Close(ToolStripDropDownCloseReason.AppClicked); }
                    catch { }
                }));
            }
            catch
            {
                _disposed = true;
                try { _timer.Stop(); } catch { }
                try { _menu.Close(ToolStripDropDownCloseReason.AppClicked); }
                catch { }
            }
        }

        private static bool IsDown(int vKey) => (GetAsyncKeyState(vKey) & 0x8000) != 0;

        private static bool IsPointOnMenuTree(ToolStripDropDown root, Point screenPt)
        {
            try
            {
                if (root.IsHandleCreated && root.Visible
                    && root.RectangleToScreen(root.ClientRectangle).Contains(screenPt))
                    return true;
                foreach (ToolStripItem item in root.Items)
                {
                    if (item is ToolStripMenuItem mi && mi.DropDown is { Visible: true } sub
                        && IsPointOnMenuTree(sub, screenPt))
                        return true;
                }
            }
            catch { }
            return false;
        }

        public void Dispose()
        {
            if (_disposed)
            {
                try { _timer.Dispose(); } catch { }
                return;
            }
            _disposed = true;
            try
            {
                _timer.Stop();
                _timer.Tick -= CheckMouseButtons;
                _timer.Dispose();
            }
            catch { }
        }
    }

    /// <summary>Unused stub — IMessageFilter removed due to tray regression.</summary>
    private sealed class OutsideClickMenuFilter : IMessageFilter
    {
        public bool PreFilterMessage(ref Message m) => false;
    }

    private ToolStripMenuItem CreateMenuItem(string text, Action? onClick = null)
    {
        var item = new ToolStripMenuItem(text);
        item.Margin = MENU_ITEM_PADDING;
        if (onClick != null)
            item.Click += (_, _) => onClick();
        return item;
    }

    private void RefreshChecks()
    {
        // When the live system proxy is external (not in Settings → Proxies), only the
        // EXTERNAL row is selected — never also a saved profile from a previous session.
        bool externalActive = !string.IsNullOrWhiteSpace(externalProxyType)
            || !string.IsNullOrWhiteSpace(detectedSystemManualProxy);
        foreach (var item in profileItems)
            item.Checked = pacEnabled
                           && !externalActive
                           && item.Tag is ProfileTag tag
                           && tag.Id.Equals(currentProfileId)
                           && tag.Mode == currentMode;
        systemProxyItem.Checked = externalActive;
        offItem.Checked = !pacEnabled && !externalActive;
        // Toggle label: Turn Off when proxy is active, Turn On when idle.
        bool canTurnOff = pacEnabled || externalActive;
        offItem.Text = canTurnOff
            ? Strings.Menu_ProxyOff
            : Localization.Get("Menu_ProxyOn");
        // No special highlight for on/off — same style as other menu items.
        offItem.ForeColor = SystemColors.ControlText;
        try
        {
            offItem.Font = new Font(offItem.Font ?? SystemFonts.MenuFont, FontStyle.Regular);
        }
        catch { /* font may be disposed during rebuild */ }
        ApplyShortcutVisibility();
    }

    public void ApplyEnablePac(bool enabled)
    {
        pacEnabled = enabled;
        RefreshChecks();
    }

    public void ApplyAlwaysOnTop(bool onTop)
    {
        alwaysOnTopItem.Checked = onTop;
        floatingForm.SetAlwaysOnTop(onTop);
    }

    public IWin32Window DialogOwner => dialogOwner;

    public void ShowWindow(Form dialog)
    {
        ArgumentNullException.ThrowIfNull(dialog);
        openDialogs.Add(dialog);
        FormClosedEventHandler onFormClosed = (_, _) =>
        {
            openDialogs.Remove(dialog);
        };
        dialog.FormClosed += onFormClosed;
        try
        {
            dialog.Show(dialogOwner);
            BringOpenDialogToFront();
        }
        catch
        {
            openDialogs.Remove(dialog);
            dialog.FormClosed -= onFormClosed;
            throw;
        }
    }

    public bool BringOpenDialogToFront()
    {
        Form? rootDialog = openDialogs.LastOrDefault(form => !form.IsDisposed && form.Visible);
        IntPtr owner = rootDialog?.Handle ?? dialogOwner.Handle;
        IntPtr popup = owner;
        for (int i = 0; i < 16; i++)
        {
            IntPtr lastActive = GetLastActivePopup(popup);
            if (lastActive == IntPtr.Zero || lastActive == popup)
                break;
            popup = lastActive;
        }

        if (popup == dialogOwner.Handle || !IsWindowVisible(popup))
        {
            if (rootDialog == null || !IsWindowVisible(rootDialog.Handle))
                return false;
            popup = rootDialog.Handle;
        }

        if (popup == IntPtr.Zero)
            return false;

        if (IsIconic(popup))
            ShowWindow(popup, SW_RESTORE);

        bool activated = SetForegroundWindow(popup);
        bool raised = BringWindowToTop(popup);
        if (!activated && !raised)
            Warn($"Could not bring open dialog window {popup} to the foreground.");
        return true;
    }

    public void ApplyFloatingVisible(bool visible)
    {
        floatingItem.Checked = visible;
        floatingForm.Visible = visible;
    }

    public void ApplyDefaultProfile(string profileId, ProxyMode mode)
    {
        currentProfileId = profileId;
        currentMode = mode;
        RefreshChecks();
        floatingForm.SetCurrentProfile(profileId);
    }

    public void ApplyAutoCheck(bool enabled) => autoCheckItem.Checked = enabled;

    public void UpdateProxyStatus(ProxyStatus status)
    {
        try
        {
            currentProxyState = status.State;
            detectedSystemManualProxy = status.DetectedSystemManualProxy;
            externalProxyType = status.ExternalProxyType;
            externalProxyDetails = status.ExternalProxyDetails;
            UpdateDetectedSystemProxyMenuItem();

            bool externalActive = !string.IsNullOrWhiteSpace(status.ExternalProxyType)
                || !string.IsNullOrWhiteSpace(status.DetectedSystemManualProxy);
            string name;
            string? endpoint = status.PacUrl;
            if (externalActive)
            {
                name = $"EXTERNAL · {status.ExternalProxyType ?? "MANUAL"}";
                if (string.IsNullOrWhiteSpace(endpoint))
                    endpoint = status.ExternalProxyDetails ?? status.DetectedSystemManualProxy;
            }
            else
            {
                var profile = ProxyProfileManager.DefaultProfile;
                name = profile?.Name ?? "PAC";
                if (status.State == PacState.Manual)
                    name = $"{name} (Manual)";
                else if (status.State == PacState.Enabled && profile?.HasManual == true)
                    name = $"{name} (PAC)";
                if (status.State == PacState.Manual && string.IsNullOrWhiteSpace(endpoint))
                    endpoint = profile?.EndpointFor(ProxyMode.Manual);
            }
            string text = $"{name}: {StateText(status.State)}" + (endpoint != null ? $"\n{endpoint}" : "");
            if (externalActive)
            {
                text += "\n" + Localization.Get("ExternalProxy_DnsHint");
                if (!string.IsNullOrWhiteSpace(status.ExternalProxyDetails)
                    && status.ExternalProxyDetails != endpoint)
                    text += "\n" + status.ExternalProxyDetails;
            }
            text += "\n" + NetworkInfoProvider.CurrentDnsHintLine();
            currentTrayIconState = externalActive ? PacState.Mixed : status.State;
            currentManualIconContext = status.UsesManualStateIcon || externalActive;
            baseTrayTooltip = text;
            // Caption under Proxy Details — short status, same role as macOS activeSummary.
            if (proxyStatusCaptionItem != null)
            {
                string caption = externalActive
                    ? name
                    : (status.State == PacState.Disabled
                        ? StateText(status.State)
                        : name);
                proxyStatusCaptionItem.Text = caption;
                proxyStatusCaptionItem.ToolTipText = text;
            }
            // Warn icon while external is live (same Mixed/warn artwork as reachability issues).
            var iconState = currentTrayIconState;
            floatingForm.UpdateStatus(iconState, endpoint, currentManualIconContext);
            trayIcon.Icon = IconStore.GetTrayIcon(iconState, currentManualIconContext, PrivacyCheckHistory.LatestOverallResult);
            UpdatePrivacyStatus();
        }
        catch (Exception ex)
        {
            Exception("RefreshStatus", ex);
        }
    }

    private void UpdatePrivacyStatus()
    {
        if (floatingForm.IsHandleCreated && floatingForm.InvokeRequired)
        {
            try { floatingForm.BeginInvoke(new Action(UpdatePrivacyStatus)); } catch { }
            return;
        }
        string aggregate = PrivacyCheckHistory.AggregateStatus;
        string latest = PrivacyCheckHistory.LatestOverallResult;
        bool abnormal = latest is "failed" or "error";
        if (privacyStatusItem != null)
        {
            // Emoji + colour so an abnormal privacy state is hard to miss.
            privacyStatusItem.Text = (abnormal ? "⚠️ " : "")
                + Localization.Get("Privacy_StatusLabel") + ": " + aggregate;
            privacyStatusItem.ToolTipText = PrivacyCheckHistory.TooltipDetails;
            privacyStatusItem.ForeColor = abnormal ? Color.OrangeRed : SystemColors.ControlText;
            try
            {
                privacyStatusItem.Font = abnormal
                    ? new Font(privacyStatusItem.Font, FontStyle.Bold)
                    : UiFont.Create(9.5f);
            }
            catch { /* best effort */ }
        }
        string statuses = $"{Localization.Get("Privacy_DnsLeak")}: {PrivacyCheckHistory.StatusFor("dns_leak")} | {Localization.Get("Privacy_WebRTC")}: {PrivacyCheckHistory.StatusFor("webrtc")}";
        string last = PrivacyCheckHistory.LastCheckAt?.ToLocalTime().ToString("HH:mm:ss") ?? Localization.Get("Privacy_Never");
        string suffix = statuses + "\n" + Localization.Get("Privacy_LastCheck") + ": " + last;
        int available = Math.Max(0, MaxTrayTextLength - suffix.Length - 1);
        string baseText = baseTrayTooltip;
        if (baseText.Length > available)
            baseText = available <= 3 ? baseText[..available] : baseText[..(available - 3)] + "...";
        trayIcon.Text = baseText.Length == 0 ? TrayText(suffix) : baseText + "\n" + suffix;
        trayIcon.Icon = IconStore.GetTrayIcon(currentTrayIconState, currentManualIconContext, PrivacyCheckHistory.LatestOverallResult);
        floatingForm.UpdatePrivacyStatus(aggregate, PrivacyCheckHistory.TooltipDetails, PrivacyCheckHistory.LatestOverallResult, last);
    }

    private static string StateText(PacState s) => s switch
    {
        PacState.Enabled => Strings.Proxy_Status_ENABLED,
        PacState.Manual => Strings.Proxy_Status_MANUAL,
        PacState.Mixed => Strings.Proxy_Status_MIXED,
        PacState.Disabled => Strings.Proxy_Status_DISABLED,
        _ => Strings.Proxy_Status_UNKNOWN,
    };

    private void UpdateDetectedSystemProxyMenuItem()
    {
        var menu = trayIcon.ContextMenuStrip;
        if (menu == null) return;

        menu.Items.Remove(systemProxyItem);
        menu.Items.Remove(systemProxyHintItem);
        menu.Items.Remove(saveExternalItem);

        bool detected = !string.IsNullOrWhiteSpace(externalProxyType)
            || !string.IsNullOrWhiteSpace(detectedSystemManualProxy);
        systemProxyItem.Visible = detected;
        systemProxyItem.Enabled = false;
        systemProxyItem.Checked = detected;
        systemProxyHintItem.Visible = detected;
        systemProxyHintItem.Enabled = false;
        saveExternalItem.Visible = detected;
        saveExternalItem.Enabled = detected && CanSaveExternalAsProfile();

        if (detected)
        {
            string type = externalProxyType ?? "MANUAL";
            string details = externalProxyDetails ?? detectedSystemManualProxy ?? "";
            // Line 1: EXTERNAL · AUTO|MANUAL
            systemProxyItem.Text = $"EXTERNAL · {type}";
            // Line 2: short DNS action (i18n); full warning + endpoint in tooltip
            systemProxyHintItem.Text = "    " + Localization.Get("ExternalProxy_DnsHint");
            systemProxyHintItem.ForeColor = Color.DarkOrange;
            string tip = Localization.Get("ExternalProxy_DnsWarning");
            if (!string.IsNullOrWhiteSpace(details))
                tip = tip + Environment.NewLine + details;
            systemProxyItem.ToolTipText = tip;
            systemProxyHintItem.ToolTipText = tip;
            saveExternalItem.Text = Localization.Get("ExternalProxy_SaveAsProfile");
            saveExternalItem.ToolTipText = tip;

            int insertAt = menu.Items.IndexOf(profilesOffSeparator);
            if (insertAt >= 0)
            {
                menu.Items.Insert(insertAt, systemProxyItem);
                menu.Items.Insert(insertAt + 1, systemProxyHintItem);
                menu.Items.Insert(insertAt + 2, saveExternalItem);
            }
        }

        profilesOffSeparator.Visible = proxyProfilesItem.Visible || detected;
        RefreshChecks();
    }

    /// <summary>True when external details include a PAC URL or manual host:port we can store.</summary>
    private bool CanSaveExternalAsProfile()
    {
        string details = externalProxyDetails ?? detectedSystemManualProxy ?? "";
        if (string.IsNullOrWhiteSpace(details))
            return false;
        // WPAD-only has no concrete endpoint to save.
        if (details.Contains("WPAD", StringComparison.OrdinalIgnoreCase)
            && !details.Contains("http", StringComparison.OrdinalIgnoreCase))
            return false;
        return true;
    }

    public void ShowPacChanged(string? oldUrl, string? newUrl)
    {
        trayIcon.ShowBalloonTip(2000, Strings.Notification_PacUrlChanged, $"{oldUrl}\n->\n{newUrl}", ToolTipIcon.Info);
    }

    public void ShowNotification(string title, string message)
    {
        try { trayIcon.ShowBalloonTip(3000, title, message, ToolTipIcon.Info); }
        catch (Exception ex) { Exception("ShowNotification", ex); }
    }

    public void RebuildProfiles(IReadOnlyDictionary<string, ProxyProfile> profiles)
    {
        var menu = trayIcon.ContextMenuStrip;
        if (menu == null) return;
        menu.Items.Remove(systemProxyItem);
        menu.Items.Remove(systemProxyHintItem);
        menu.Items.Remove(saveExternalItem);

        foreach (var old in profileItems)
        {
            proxyProfilesItem.DropDownItems.Remove(old);
            old.Dispose();
        }
        profileItems.Clear();
        foreach (var old in captionItems)
        {
            proxyProfilesItem.DropDownItems.Remove(old);
            old.Dispose();
        }
        captionItems.Clear();
        foreach (var old in profileGroupSeparators)
        {
            proxyProfilesItem.DropDownItems.Remove(old);
            old.Dispose();
        }
        profileGroupSeparators.Clear();

        // PAC entries first, then manual ones, like the macOS menu. A profile that has both a PAC URL and a
        // manual proxy is listed in both sections. Captions only when both kinds exist.
        // Master Enabled plus per-mode PacEnabled / ManualEnabled control menu visibility.
        var pacProfiles = profiles.Where(kv => kv.Value.Enabled && kv.Value.PacEnabled && kv.Value.HasPac).ToList();
        var manualProfiles = profiles.Where(kv => kv.Value.Enabled && kv.Value.ManualEnabled && kv.Value.HasManual).ToList();
        bool showCaptions = pacProfiles.Count > 0 && manualProfiles.Count > 0;

        int insertAt = 0;
        bool firstGroup = true;
        foreach (var (caption, group, mode) in new[]
                 {
                     (Strings.Menu_Section_Pac, pacProfiles, ProxyMode.Pac),
                     (Strings.Menu_Section_Manual, manualProfiles, ProxyMode.Manual),
                 })
        {
            if (group.Count == 0) continue;

            if (showCaptions)
            {
                if (!firstGroup)
                {
                    var separator = new ToolStripSeparator();
                    proxyProfilesItem.DropDownItems.Insert(insertAt++, separator);
                    profileGroupSeparators.Add(separator);
                }
                var label = new ToolStripLabel(caption) { Enabled = false, Margin = MENU_ITEM_PADDING };
                proxyProfilesItem.DropDownItems.Insert(insertAt++, label);
                captionItems.Add(label);
            }

            foreach (var kv in group)
            {
                var profileId = kv.Key;
                var invalid = ProfileValidator.Validate(kv.Value);

                // Same profile can appear under PAC and Manual with the same Name.
                // Selection is by (id, mode), not name — but label the mode when dual so
                // the two rows are not confused as a name conflict.
                string baseName = kv.Value.Name.Length > 0 ? kv.Value.Name : profileId;
                bool dual = kv.Value.HasPac && kv.Value.HasManual;
                string itemCaption = dual
                    ? (mode == ProxyMode.Manual ? $"{baseName} [Manual]" : $"{baseName} [PAC]")
                    : baseName;

                var item = CreateMenuItem(itemCaption);
                item.Tag = new ProfileTag(profileId, mode);
                item.Enabled = invalid == null;
                string endpointTip = kv.Value.EndpointFor(mode);
                string dnsTip = !string.IsNullOrWhiteSpace(kv.Value.Dns)
                    ? Localization.Get("Label_Dns") + ": " + kv.Value.Dns.Trim()
                    : NetworkInfoProvider.CurrentDnsHintLine();
                item.ToolTipText = invalid ?? (string.IsNullOrWhiteSpace(endpointTip)
                    ? dnsTip
                    : endpointTip + Environment.NewLine + dnsTip);
                item.Click += (_, _) => DefaultProfileSelected?.Invoke(profileId, mode);

                proxyProfilesItem.DropDownItems.Insert(insertAt++, item);
                profileItems.Add(item);
            }
            firstGroup = false;
        }

        proxyProfilesItem.Visible = pacProfiles.Count > 0 || manualProfiles.Count > 0;
        proxyProfilesItem.Text = Localization.Get("Menu_ProxyProfiles");
        profilesOffSeparator.Visible = proxyProfilesItem.Visible || !string.IsNullOrWhiteSpace(externalProxyType)
            || !string.IsNullOrWhiteSpace(detectedSystemManualProxy);
        UpdateDetectedSystemProxyMenuItem();
        UiFont.ApplyTo(menu, size: 9.5f);
        // Keep Privacy as a primary item; only the status caption under Proxy Details is muted.
        if (proxyStatusCaptionItem != null)
            proxyStatusCaptionItem.Font = privacyMenuFont;
    }

    public void Dispose()
    {
        TeardownFloatingMenuExtras();
        _floatingContextMenu?.Dispose();
        _floatingContextMenu = null;
        PrivacyCheckHistory.Changed -= UpdatePrivacyStatus;
        LanguageManager.Unregister(this);
        trayIcon.Visible = false;
        traySingleClickTimer.Stop();
        traySingleClickTimer.Dispose();
        trayIcon.Dispose();
        floatingForm.Visible = false;
        floatingForm.Dispose();
        dialogOwner.Dispose();
    }
}
