using System.Linq;
using Shared.Lang;
using System.Diagnostics;
using Shared.Settings;
using Shared.Update;
using Shared.Utils;
using static Shared.Logging.Logger;

public partial class SettingsDialog : Form, ILanguageAware
{
    private readonly Action<SettingsResult>? onSaved;

    private const string AutoStartupTaskName = "ProxyManagerApp_AutoStart";
    private const string LegacyAutoStartupTaskName = "ProxyPacStatusApp_AutoStart";

    private readonly string _langOnOpen;
    private bool _langPreviewed;
    private bool _suppressLangEvent;
    private readonly bool _autoStartOnOpen;

    private readonly TabPage _tabNetwork = new(); // DNS Leak tab (renamed)
    private readonly TabPage _tabBypass = new();
    private readonly TabPage _tabProfiles = new();
    private readonly ProfilesEditor _profilesEditor = new();
    private readonly Label labelDefaultProfile = new();
    private readonly Label labelLanguage = new();
    private readonly Label labelLogLevel = new();
    private readonly ComboBox cmbLogLevel = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly Button btnOpenLogFile = new();
    private readonly Button btnOpenConfigFolder = new();
    private GroupBox? supportSection;
    private readonly Label labelBypass = new();
    private readonly Button btnResetBypass = new();
    private readonly Label labelDnsHint = new();
    private readonly Label labelDnsBlacklist = new();
    private readonly Label labelDnsTestUrl = new();
    private readonly TextBox txtDnsBlacklist = new();
    // Editable drop-down: pick a known test site or type a custom URL.
    private readonly ComboBox cmbDnsTestUrl = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly CheckBox chkDnsScheduleEnabled = new();
    private readonly Label labelDnsScheduleEvery = new();
    private readonly NumericUpDown nudDnsScheduleValue = new() { Minimum = 1, Maximum = 168, Value = 6 };
    private readonly ComboBox cmbDnsScheduleUnit = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly CheckBox chkDnsCheckOnSwitch = new();
    private readonly Label labelDnsScheduleHint = new();
    private GroupBox? dnsScheduleSection;
    private readonly ComboBox cmbLanguage = new();
    private readonly TextBox txtBypass = new()
    {
        Multiline = true,
        // Show a bar only when text overflows (updated in UpdateBypassScrollBars).
        ScrollBars = ScrollBars.None,
        AcceptsReturn = true,
        WordWrap = false,
    };
    // DNS leak interactive controls (macOS-parity layout in Settings → DNS Leak).
    private Button? _dnsRunButton;
    private Button? _dnsCancelButton;
    private Button? _dnsOpenBrowserButton;
    private Panel? _dnsResultBanner;
    private Label? _dnsResultTitle;
    private Label? _dnsResultSummary;
    private Label? _dnsResultMatched;
    private Panel? _dnsWebHost;
    private Microsoft.Web.WebView2.WinForms.WebView2? _dnsWeb;
    private ProgressBar? _dnsProgress;
    private GroupBox? _dnsActionsSection;
    private GroupBox? _dnsPageSection;
    private Panel? _dnsPageHeader;
    private Label? _dnsPageArrowLabel;
    private Label? _dnsPageTitleLabel;
    private bool _dnsPageExpanded;
    private bool _dnsTestRunning;
    private DnsLeakWebDialog? _openDnsLeakWebDialog;
    private bool _dnsWebReady;
    private int _dnsScrapeGeneration;
    private CancellationTokenSource? _dnsTimeoutCts;
    private GroupBox? proxySection;
    private GroupBox? windowSection;
    private GroupBox? systemSection;
    private GroupBox? bypassSection;
    private GroupBox? dnsLeakSection;
    private GroupBox? checksSection;
    private readonly Label labelAutoCheckInterval = new();
    private readonly ComboBox cmbAutoCheckInterval = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly Label labelAutoCheckTime = new();
    private readonly DateTimePicker dtpAutoCheckTime = new()
    {
        Format = DateTimePickerFormat.Custom,
        CustomFormat = "HH:mm",
        ShowUpDown = true,
        Width = 80,
    };
    private readonly Label labelAutoUpdateHelp = new()
    {
        AutoSize = true,
        MaximumSize = new Size(480, 0),
        ForeColor = SystemColors.GrayText,
    };
    private GroupBox? versionSection;
    private GroupBox? githubSection;

    private const int LabelColW = 180; // room for CJK + Floating window menu

    public SettingsDialog(Action<SettingsResult>? onSaved, bool openPrivacy = false)
    {
        this.onSaved = onSaved;
        _langOnOpen = AppSettings.Lang ?? "en-US";
        _autoStartOnOpen = AppSettings.AutoStartup;

        InitializeComponent();
        UiFont.ApplyTo(this);

        BuildRelaxedLayout();

        txtGitHubToken.UseSystemPasswordChar = true;

        LanguageManager.Register(this);

        LoadSettings();
        WireEvents();
        if (openPrivacy) tabControl.SelectedTab = _tabNetwork;
    }

    /// <summary>Select the Privacy tab (used when reactivating an existing Settings instance).</summary>
    public void SelectPrivacyTab()
    {
        if (!IsDisposed && tabControl != null)
            tabControl.SelectedTab = _tabNetwork;
    }

    private int Dp(int logical) => LogicalToDeviceUnits(logical);

    private void BuildRelaxedLayout()
    {
        SuspendLayout();

        AutoScaleMode = AutoScaleMode.Dpi;
        FormBorderStyle = FormBorderStyle.Sizable;
        MaximizeBox = false;
        MinimizeBox = false;
        StartPosition = FormStartPosition.CenterParent;
        // Prefer a compact default that still fits tab content without scrollbars.
        // Users can enlarge; MinimumSize is a soft floor for usable controls.
        ClientSize = new Size(Dp(550), Dp(680));
        MinimumSize = new Size(Dp(500), Dp(540));

        var footer = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.RightToLeft,
            WrapContents = false,
            Padding = new Padding(0, Dp(8), 0, 0),
            Margin = Padding.Empty,
        };
        foreach (var b in new[] { btnCancel, btnSave })
        {
            b.AutoSize = false;
            b.Size = new Size(Dp(96), Dp(UiFont.StandardButtonHeight));
            b.Margin = new Padding(Dp(8), 0, 0, 0);
            footer.Controls.Add(b);
        }
        AcceptButton = btnSave;
        CancelButton = btnCancel;

        tabControl.Dock = DockStyle.Fill;
        tabControl.Margin = Padding.Empty;
        tabControl.Padding = new Point(Dp(12), Dp(4));
        tabControl.Appearance = TabAppearance.Normal;

        BuildGeneralTab();
        BuildNetworkTab();
        BuildBypassTab();
        BuildProfilesTab();
        BuildUpdaterTab();

        tabControl.TabPages.Clear();
        tabControl.TabPages.Add(tabGeneral);
        tabControl.TabPages.Add(_tabProfiles);
        tabControl.TabPages.Add(_tabBypass);
        tabControl.TabPages.Add(_tabNetwork);
        tabControl.TabPages.Add(tabUpdater);

        var root = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 2,
            Padding = new Padding(Dp(12), Dp(10), Dp(12), Dp(10)),
        };
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.Controls.Add(tabControl, 0, 0);
        root.Controls.Add(footer, 0, 1);
        Controls.Clear();
        Controls.Add(root);
        AssignTabOrder(this);

        // When the selected tab changes (mouse or Ctrl+Tab), move keyboard focus into
        // the new page's first focusable control so Tab order continues inside content
        // rather than staying on the tab header or previous page.
        tabControl.SelectedIndexChanged += (_, _) => FocusSelectedTabContent();

        ResumeLayout(performLayout: true);
        UiFont.ApplyTo(this);
    }

    private static void AssignTabOrder(Control parent)
    {
        for (int i = 0; i < parent.Controls.Count; i++)
        {
            var child = parent.Controls[i];
            child.TabIndex = i;
            AssignTabOrder(child);
        }
    }

    /// <summary>
    /// Moves focus into the currently selected tab page so keyboard navigation
    /// (Tab / Shift+Tab) operates on that page's controls after a tab change.
    /// </summary>
    private void FocusSelectedTabContent()
    {
        if (tabControl?.SelectedTab is not { } page || !page.IsHandleCreated)
            return;

        // Prefer an explicit first focusable descendant; fall back to SelectNextControl.
        var target = FindFirstFocusable(page);
        if (target != null)
        {
            try
            {
                if (!target.CanFocus)
                    return;
                page.Select();
                ActiveControl = target;
                target.Focus();
            }
            catch
            {
                // Ignore focus failures during layout / dispose transitions.
            }
            return;
        }

        try
        {
            page.SelectNextControl(page, forward: true, tabStopOnly: true, nested: true, wrap: false);
        }
        catch
        {
            // Ignore focus failures during layout / dispose transitions.
        }
    }

    private static Control? FindFirstFocusable(Control parent)
    {
        // Depth-first in control collection order (matches typical TabIndex assignment).
        foreach (Control child in parent.Controls)
        {
            if (child.Visible && child.Enabled && child.TabStop && child.CanFocus
                && child is not Label and not Panel and not GroupBox and not TableLayoutPanel
                and not FlowLayoutPanel and not TabControl and not TabPage)
            {
                return child;
            }

            var nested = FindFirstFocusable(child);
            if (nested != null)
                return nested;
        }
        return null;
    }

    /// <summary>Outer inset from tab edge to the outermost GroupBox — same on every tab.</summary>
    private const int TabContentPad = 12;

    private void PrepareTab(TabPage tab, Control content, int pad = TabContentPad, bool fill = false)
    {
        tab.Controls.Clear();
        tab.BorderStyle = BorderStyle.None;
        tab.Padding = new Padding(Dp(pad));
        tab.AutoScroll = !fill;
        tab.UseVisualStyleBackColor = true;

        content.Dock = fill ? DockStyle.Fill : DockStyle.Top;
        if (!fill)
            content.AutoSize = true;
        tab.Controls.Add(content);
    }

    private GroupBox Section(string title)
    {
        return new GroupBox
        {
            Text = title,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Dock = DockStyle.Fill,
            // Symmetric inset; no side margin that creates a light fringe beside the panel.
            Padding = new Padding(Dp(10), Dp(14), Dp(10), Dp(8)),
            Margin = new Padding(0, 0, 0, Dp(8)),
        };
    }

    private TableLayoutPanel InnerGrid()
    {
        var t = new TableLayoutPanel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 2,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
        };
        t.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, Dp(LabelColW)));
        t.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        return t;
    }

    private void AddCheck(TableLayoutPanel grid, CheckBox cb)
    {
        cb.AutoSize = true;
        cb.Margin = new Padding(0, Dp(4), 0, Dp(4));
        cb.Padding = Padding.Empty;
        grid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        int row = grid.RowCount++;
        grid.Controls.Add(cb, 0, row);
        grid.SetColumnSpan(cb, 2);
    }

    private void AddLabeled(TableLayoutPanel grid, Label label, Control input)
    {
        grid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        int row = grid.RowCount++;

        label.AutoSize = false;
        label.TextAlign = ContentAlignment.MiddleLeft;
        label.Dock = DockStyle.Fill;
        label.Margin = new Padding(0, Dp(4), Dp(8), Dp(4));
        label.Height = Dp(24);
        grid.Controls.Add(label, 0, row);

        input.Dock = DockStyle.Fill;
        input.Margin = new Padding(0, Dp(4), 0, Dp(4));
        grid.Controls.Add(input, 1, row);
    }

    private void BuildGeneralTab()
    {
        cmbLanguage.DropDownStyle = ComboBoxStyle.DropDownList;

        var uiBox = windowSection = Section(Localization.Get("Settings_Section_Window"));
        var uiGrid = InnerGrid();
        AddCheck(uiGrid, chkShowFloatingForm);
        AddCheck(uiGrid, chkAlwaysOnTop);
        chkShowMenuShortcuts ??= new CheckBox();
        chkShowMenuShortcuts.AutoSize = true;
        AddCheck(uiGrid, chkShowMenuShortcuts);

        // Floating menu: same UX as macOS — summary (Default/Custom/All) + standard dropdown
        // with Default first, item toggles, All items last. No separate Restore button.
        labelFloatingMenuItems = new Label
        {
            // AutoSize + no Dock.Fill so long CJK / English labels are not clipped in the label column.
            AutoSize = true,
            Text = Localization.Get("Settings_FloatingMenuItems"),
        };
        // ComboBox gives the OS-standard dropdown chrome (border + V arrow). The native list
        // is never shown: we swallow DropDown and open a ToolStrip checklist instead.
        // Avoid Items.Clear() on every refresh (that caused a Default↔Custom flash).
        cmbFloatingMenuPicker = new ComboBox
        {
            DropDownStyle = ComboBoxStyle.DropDownList,
            MinimumSize = new Size(Dp(160), Dp(28)),
            Width = Dp(200),
            Height = Dp(28),
            Margin = new Padding(0, Dp(2), 0, Dp(2)),
            // Keep the native list height at 1 so any accidental open is invisible.
            DropDownHeight = 1,
            IntegralHeight = false,
        };
        cmbFloatingMenuPicker.DropDown += (_, _) =>
        {
            // Close native list immediately (no visible flash) then show our checklist.
            var box = cmbFloatingMenuPicker!;
            if (box.DroppedDown)
                box.DroppedDown = false;
            // Defer so the ComboBox finishes cancelling its list before we show the menu.
            BeginInvoke(new Action(ShowFloatingMenuPickerDropdown));
        };
        cmbFloatingMenuPicker.KeyDown += (_, e) =>
        {
            if (e.KeyCode is Keys.Down or Keys.Enter or Keys.Space)
            {
                e.Handled = true;
                e.SuppressKeyPress = true;
                ShowFloatingMenuPickerDropdown();
            }
        };
        _floatingMenuSelected = new HashSet<string>(
            TrayAndFloatingAdapter.GetFloatingMenuIdSet(), StringComparer.OrdinalIgnoreCase);
        UpdateFloatingMenuPickerSummary();
        // Use AddLabeled so column/row placement matches the rest of the grid (raw Add
        // was packing both controls into the wrong cells and squeezing the label).
        AddLabeled(uiGrid, labelFloatingMenuItems, cmbFloatingMenuPicker);
        // After AddLabeled, allow the label to grow vertically if text wraps.
        labelFloatingMenuItems.AutoSize = false;
        labelFloatingMenuItems.Dock = DockStyle.Fill;
        labelFloatingMenuItems.TextAlign = ContentAlignment.MiddleLeft;
        uiBox.Controls.Add(uiGrid);

        var systemBox = systemSection = Section(Localization.Get("Settings_Section_System"));
        systemBox.Dock = DockStyle.Top;
        systemBox.Margin = new Padding(0, 0, 0, Dp(8));
        var systemGrid = InnerGrid();
        AddCheck(systemGrid, chkAutoStartup);
        AddLabeled(systemGrid, labelLanguage, cmbLanguage);
        AddLabeled(systemGrid, labelLogLevel, cmbLogLevel);
        systemBox.Controls.Add(systemGrid);

        var supportBox = supportSection = Section(Localization.Get("Settings_Section_Support"));
        supportBox.Dock = DockStyle.Top;
        supportBox.Margin = new Padding(0, 0, 0, Dp(8));
        var supportFlow = new FlowLayoutPanel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = true,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
        };
        btnOpenLogFile.AutoSize = true;
        btnOpenLogFile.Margin = new Padding(0, 0, Dp(8), 0);
        btnOpenConfigFolder.AutoSize = true;
        btnOpenConfigFolder.Margin = new Padding(0);
        btnPrivacyHistory = new Button { AutoSize = true, Text = Localization.Get("Privacy_HistoryButton"), Margin = new Padding(Dp(8), 0, 0, 0) };
        btnPrivacyHistory.Click += (_, _) => OpenPrivacyHistoryDialog();
        supportFlow.Controls.Add(btnOpenLogFile);
        supportFlow.Controls.Add(btnOpenConfigFolder);
        supportFlow.Controls.Add(btnPrivacyHistory);
        supportBox.Controls.Add(supportFlow);

        var host = new TableLayoutPanel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 1,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
        };
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.Controls.Add(uiBox, 0, 0);
        host.Controls.Add(systemBox, 0, 1);
        host.Controls.Add(supportBox, 0, 2);
        PrepareTab(tabGeneral, host);
    }

    private CheckBox? chkShowMenuShortcuts;
    private Label? labelFloatingMenuItems;
    private ComboBox? cmbFloatingMenuPicker;
    private HashSet<string> _floatingMenuSelected = new(StringComparer.OrdinalIgnoreCase);
    private ContextMenuStrip? _floatingMenuDropDown;
    private bool _floatingMenuOpening;

    private static readonly (string Id, string LabelKey)[] FloatingMenuChoices =
    {
        (TrayAndFloatingAdapter.MenuId_ProxyDetails, "Menu_ProxyDetails"),
        (TrayAndFloatingAdapter.MenuId_Privacy, "Privacy_StatusLabel"),
        (TrayAndFloatingAdapter.MenuId_ProxyProfiles, "Menu_ProxyProfiles"),
        (TrayAndFloatingAdapter.MenuId_ToggleProxy, "Menu_ProxyOff"),
        (TrayAndFloatingAdapter.MenuId_DnsLeak, "DnsLeak_Menu"),
        (TrayAndFloatingAdapter.MenuId_WebRTC, "WebRTC_Menu"),
        (TrayAndFloatingAdapter.MenuId_ShowFloating, "Menu_ShowFloatingWindow"),
        (TrayAndFloatingAdapter.MenuId_AlwaysOnTop, "Menu_AlwaysOnTop"),
        (TrayAndFloatingAdapter.MenuId_CheckUpdate, "Menu_CheckForUpdates"),
        (TrayAndFloatingAdapter.MenuId_AutoUpdate, "Menu_AutoCheckUpdates"),
        (TrayAndFloatingAdapter.MenuId_Settings, "Menu_Settings"),
        (TrayAndFloatingAdapter.MenuId_About, "Menu_About"),
        (TrayAndFloatingAdapter.MenuId_Exit, "Menu_Exit"),
    };

    private void PopulateFloatingMenuChecklist()
    {
        _floatingMenuSelected = new HashSet<string>(
            TrayAndFloatingAdapter.GetFloatingMenuIdSet(), StringComparer.OrdinalIgnoreCase);
        UpdateFloatingMenuPickerSummary();
    }

    private void UpdateFloatingMenuPickerSummary()
    {
        if (cmbFloatingMenuPicker == null) return;
        var defaults = new HashSet<string>(TrayAndFloatingAdapter.FloatingMenuDefaults, StringComparer.OrdinalIgnoreCase);
        string summary;
        if (_floatingMenuSelected.SetEquals(defaults))
            summary = Localization.Get("Settings_FloatingMenuDefault");
        else if (_floatingMenuSelected.Count >= FloatingMenuChoices.Length)
            summary = Localization.Get("Settings_FloatingMenuAll");
        else if (_floatingMenuSelected.Count == 0)
            summary = Localization.Get("Settings_FloatingMenuNone");
        else
            summary = Localization.Get("Settings_FloatingMenuCustom");
        // Mutate the single display item in place — never Clear() (avoids Default↔Custom flash).
        if (cmbFloatingMenuPicker.Items.Count == 0)
            cmbFloatingMenuPicker.Items.Add(summary);
        else if (!Equals(cmbFloatingMenuPicker.Items[0], summary))
            cmbFloatingMenuPicker.Items[0] = summary;
        if (cmbFloatingMenuPicker.SelectedIndex != 0)
            cmbFloatingMenuPicker.SelectedIndex = 0;
    }

    private const string FloatingMenuTagDefault = "__default__";
    private const string FloatingMenuTagAll = "__all__";
    private bool _floatingMenuSyncingChecks;

    /// <summary>
    /// Push current <see cref="_floatingMenuSelected"/> onto every checklist row
    /// (Default / choices / All) while the menu stays open.
    /// </summary>
    private void SyncFloatingMenuCheckmarks(ContextMenuStrip menu)
    {
        if (menu.IsDisposed) return;
        var defaults = new HashSet<string>(TrayAndFloatingAdapter.FloatingMenuDefaults, StringComparer.OrdinalIgnoreCase);
        bool isDefault = _floatingMenuSelected.SetEquals(defaults);
        bool isAll = _floatingMenuSelected.Count >= FloatingMenuChoices.Length
                     && FloatingMenuChoices.All(c => _floatingMenuSelected.Contains(c.Id));

        _floatingMenuSyncingChecks = true;
        try
        {
            foreach (ToolStripItem raw in menu.Items)
            {
                if (raw is not ToolStripMenuItem item || item.Tag is not string tag)
                    continue;
                if (tag == FloatingMenuTagDefault)
                    item.Checked = isDefault;
                else if (tag == FloatingMenuTagAll)
                    item.Checked = isAll;
                else
                    item.Checked = _floatingMenuSelected.Contains(tag);
            }
        }
        finally
        {
            _floatingMenuSyncingChecks = false;
        }
    }

    private void ShowFloatingMenuPickerDropdown()
    {
        if (cmbFloatingMenuPicker == null || cmbFloatingMenuPicker.IsDisposed) return;
        // Ignore re-entrant opens (DropDown + deferred BeginInvoke, or KeyDown while open).
        if (_floatingMenuOpening) return;
        if (_floatingMenuDropDown is { IsDisposed: false, Visible: true }) return;
        _floatingMenuOpening = true;
        try
        {
            // Reuse one strip for the lifetime of the dialog. Disposing on Closed races
            // WinForms internal cleanup and throws "Cannot access a disposed object".
            var menu = _floatingMenuDropDown;
            if (menu == null || menu.IsDisposed)
            {
                menu = new ContextMenuStrip { ShowImageMargin = true };
                _floatingMenuDropDown = menu;
                // Keep the checklist open while the user toggles items; close on outside click.
                menu.Closing += (_, e) =>
                {
                    if (e.CloseReason == ToolStripDropDownCloseReason.ItemClicked)
                        e.Cancel = true;
                };
            }
            else
            {
                menu.Items.Clear();
            }

            // First: Default — applying it must tick the matching choice rows immediately.
            var defaults = new HashSet<string>(TrayAndFloatingAdapter.FloatingMenuDefaults, StringComparer.OrdinalIgnoreCase);
            var defaultItem = new ToolStripMenuItem(Localization.Get("Settings_FloatingMenuDefault"))
            {
                Tag = FloatingMenuTagDefault,
                Checked = _floatingMenuSelected.SetEquals(defaults),
            };
            defaultItem.Click += (_, _) =>
            {
                _floatingMenuSelected = new HashSet<string>(defaults, StringComparer.OrdinalIgnoreCase);
                SyncFloatingMenuCheckmarks(menu);
                UpdateFloatingMenuPickerSummary();
            };
            menu.Items.Add(defaultItem);
            menu.Items.Add(new ToolStripSeparator());

            foreach (var (id, key) in FloatingMenuChoices)
            {
                var label = Localization.Get(key);
                if (string.IsNullOrEmpty(label) || label == key)
                {
                    try { label = Strings.ResourceManager.GetString(key) ?? id; }
                    catch { label = id; }
                }
                var itemId = id;
                var item = new ToolStripMenuItem(label)
                {
                    Tag = itemId,
                    Checked = _floatingMenuSelected.Contains(id),
                    CheckOnClick = true,
                };
                item.CheckedChanged += (_, _) =>
                {
                    if (_floatingMenuSyncingChecks) return;
                    if (item.Checked) _floatingMenuSelected.Add(itemId);
                    else _floatingMenuSelected.Remove(itemId);
                    // Refresh Default / All markers without closing the list.
                    SyncFloatingMenuCheckmarks(menu);
                    UpdateFloatingMenuPickerSummary();
                };
                menu.Items.Add(item);
            }

            menu.Items.Add(new ToolStripSeparator());
            // Last: All items — same live refresh as Default.
            var allItem = new ToolStripMenuItem(Localization.Get("Settings_FloatingMenuAll"))
            {
                Tag = FloatingMenuTagAll,
                Checked = _floatingMenuSelected.Count >= FloatingMenuChoices.Length
                          && FloatingMenuChoices.All(c => _floatingMenuSelected.Contains(c.Id)),
            };
            allItem.Click += (_, _) =>
            {
                _floatingMenuSelected = new HashSet<string>(
                    TrayAndFloatingAdapter.FloatingMenuCatalogOrder, StringComparer.OrdinalIgnoreCase);
                SyncFloatingMenuCheckmarks(menu);
                UpdateFloatingMenuPickerSummary();
            };
            menu.Items.Add(allItem);

            var screen = cmbFloatingMenuPicker.PointToScreen(new Point(0, cmbFloatingMenuPicker.Height));
            menu.Show(screen);
        }
        finally
        {
            _floatingMenuOpening = false;
        }
    }

    private string CollectFloatingMenuItems()
    {
        if (_floatingMenuSelected == null || _floatingMenuSelected.Count == 0)
            return string.Join(",", TrayAndFloatingAdapter.FloatingMenuDefaults);
        return string.Join(",",
            TrayAndFloatingAdapter.FloatingMenuCatalogOrder.Where(id =>
                _floatingMenuSelected.Contains(id)));
    }

    private GroupBox? _dnsOuterSection;
    private GroupBox? _webrtcSection;

    private void BuildNetworkTab()
    {
        // Privacy tab: one DNS group (flat controls — no nested GroupBoxes) + WebRTC.
        // Nested GroupBoxes inside GroupBox/FlowLayout collapse under WinForms docking.

        var dnsOuter = _dnsOuterSection = Section(Localization.Get("DnsLeak_SectionDns"));
        dnsOuter.Dock = DockStyle.Top;
        var dnsGrid = InnerGrid();

        int r;

        labelDnsBlacklist.Text = Strings.Settings_DnsLeakBlacklist;
        labelDnsTestUrl.Text = Strings.Settings_DnsLeakTestUrl;
        AddLabeled(dnsGrid, labelDnsBlacklist, txtDnsBlacklist);
        cmbDnsTestUrl.Items.Clear();
        foreach (var site in DnsLeakSites.All) cmbDnsTestUrl.Items.Add(site.Name);
        AddLabeled(dnsGrid, labelDnsTestUrl, cmbDnsTestUrl);
        labelDnsHint.AutoSize = true;
        labelDnsHint.MaximumSize = new Size(Dp(560), 0);
        labelDnsHint.Margin = new Padding(0, Dp(2), 0, Dp(6));
        labelDnsHint.ForeColor = SystemColors.GrayText;
        labelDnsHint.Text = Strings.Settings_DnsLeakHint;
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        dnsGrid.Controls.Add(labelDnsHint, 0, r);
        dnsGrid.SetColumnSpan(labelDnsHint, 2);

        // --- Separator ---
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        var separator = new Panel
        {
            Height = Dp(1),
            Dock = DockStyle.Top,
            BackColor = SystemColors.ControlLight,
            Margin = new Padding(0, Dp(8), 0, Dp(8)),
        };
        dnsGrid.Controls.Add(separator, 0, r);
        dnsGrid.SetColumnSpan(separator, 2);

        // --- Automatic ---
        var lblAuto = new Label
        {
            Text = Localization.Get("DnsLeak_ScheduleSection"),
            AutoSize = true,
            Font = new Font(Font, FontStyle.Bold),
            Margin = new Padding(0, Dp(8), 0, Dp(4)),
        };
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        dnsGrid.Controls.Add(lblAuto, 0, r);
        dnsGrid.SetColumnSpan(lblAuto, 2);
        _dnsAutomaticHeader = lblAuto;

        chkDnsScheduleEnabled.Text = Localization.Get("DnsLeak_ScheduleEnabled");
        AddCheck(dnsGrid, chkDnsScheduleEnabled);
        // "Every [n] [Hours|Days]" — one row, left-aligned with checkbox *text*
        // (same indent as the switch-check hint below), not the checkbox glyph.
        labelDnsScheduleEvery.Text = Localization.Get("DnsLeak_ScheduleEvery");
        labelDnsScheduleEvery.AutoSize = true;
        labelDnsScheduleEvery.Margin = new Padding(0, Dp(6), Dp(8), Dp(4));
        var everyPanel = new FlowLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            Margin = new Padding(Dp(18), Dp(2), 0, Dp(2)),
            Padding = Padding.Empty,
        };
        nudDnsScheduleValue.Width = Dp(64);
        nudDnsScheduleValue.Margin = new Padding(0, 0, Dp(8), 0);
        cmbDnsScheduleUnit.Items.Clear();
        cmbDnsScheduleUnit.Items.Add(new ComboboxItem { Text = Localization.Get("DnsLeak_UnitHours"), Value = "hours" });
        cmbDnsScheduleUnit.Items.Add(new ComboboxItem { Text = Localization.Get("DnsLeak_UnitDays"), Value = "days" });
        cmbDnsScheduleUnit.Width = Dp(100);
        cmbDnsScheduleUnit.Margin = Padding.Empty;
        everyPanel.Controls.Add(labelDnsScheduleEvery);
        everyPanel.Controls.Add(nudDnsScheduleValue);
        everyPanel.Controls.Add(cmbDnsScheduleUnit);
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        dnsGrid.Controls.Add(everyPanel, 0, r);
        dnsGrid.SetColumnSpan(everyPanel, 2);
        chkDnsCheckOnSwitch.Text = Localization.Get("DnsLeak_CheckOnSwitch");
        AddCheck(dnsGrid, chkDnsCheckOnSwitch);
        labelDnsScheduleHint.AutoSize = true;
        labelDnsScheduleHint.MaximumSize = new Size(Dp(520), 0);
        labelDnsScheduleHint.Margin = new Padding(Dp(18), 0, 0, Dp(6));
        labelDnsScheduleHint.ForeColor = SystemColors.GrayText;
        labelDnsScheduleHint.Text = Localization.Get("DnsLeak_ScheduleHint");
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        dnsGrid.Controls.Add(labelDnsScheduleHint, 0, r);
        dnsGrid.SetColumnSpan(labelDnsScheduleHint, 2);
        chkDnsScheduleEnabled.CheckedChanged += (_, _) =>
        {
            bool on = chkDnsScheduleEnabled.Checked;
            nudDnsScheduleValue.Enabled = on;
            cmbDnsScheduleUnit.Enabled = on;
            labelDnsScheduleEvery.Enabled = on;
        };

        // --- Separator ---
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        var separator1 = new Panel
        {
            Height = Dp(1),
            Dock = DockStyle.Top,
            BackColor = SystemColors.ControlLight,
            Margin = new Padding(0, Dp(8), 0, Dp(8)),
        };
        dnsGrid.Controls.Add(separator1, 0, r);
        dnsGrid.SetColumnSpan(separator1, 2);

        // --- Manual ---
        var lblMan = new Label
        {
            Text = Localization.Get("DnsLeak_SectionManual"),
            AutoSize = true,
            Font = new Font(Font, FontStyle.Bold),
            Margin = new Padding(0, Dp(8), 0, Dp(4)),
        };
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        dnsGrid.Controls.Add(lblMan, 0, r);
        dnsGrid.SetColumnSpan(lblMan, 2);
        _dnsManualHeader = lblMan;

        var buttonRow = new FlowLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            Margin = new Padding(0, Dp(2), 0, Dp(2)),
            Padding = Padding.Empty,
        };
        _dnsRunButton = new Button
        {
            AutoSize = true,
            Text = Localization.Get("DnsLeak_RunCheck"),
            Margin = new Padding(0, 0, Dp(8), 0),
        };
        _dnsOpenBrowserButton = new Button
        {
            AutoSize = true,
            Text = Localization.Get("DnsLeak_OpenTestPage"),
            Margin = new Padding(0, 0, Dp(8), 0),
        };
        buttonRow.Controls.Add(_dnsRunButton);
        buttonRow.Controls.Add(_dnsOpenBrowserButton);
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        dnsGrid.Controls.Add(buttonRow, 0, r);
        dnsGrid.SetColumnSpan(buttonRow, 2);

        _dnsLastCheckLabel = new Label
        {
            AutoSize = true,
            ForeColor = SystemColors.GrayText,
            Margin = new Padding(0, Dp(4), 0, Dp(2)),
        };
        dnsGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = dnsGrid.RowCount++;
        dnsGrid.Controls.Add(_dnsLastCheckLabel, 0, r);
        dnsGrid.SetColumnSpan(_dnsLastCheckLabel, 2);

        dnsOuter.Controls.Add(dnsGrid);

        // --- WebRTC ---
        var webrtcBox = _webrtcSection = Section(Localization.Get("WebRTC_Section"));
        webrtcBox.Dock = DockStyle.Top;
        var webrtcGrid = InnerGrid();
        labelWebRTCUrl = new Label { Text = Localization.Get("WebRTC_TestUrl"), AutoSize = true };
        txtWebRTCUrl = new TextBox { Width = Dp(360) };
        AddLabeled(webrtcGrid, labelWebRTCUrl, txtWebRTCUrl);
        labelWebRTCHint = new Label
        {
            AutoSize = true,
            MaximumSize = new Size(Dp(560), 0),
            ForeColor = SystemColors.GrayText,
            Margin = new Padding(0, Dp(4), 0, Dp(2)),
            Text = Localization.Get("WebRTC_Hint"),
        };

        btnOpenWebRTC = new Button
        {
            AutoSize = true,
            Text = Localization.Get("WebRTC_OpenTest"),
            Margin = new Padding(0, Dp(2), 0, Dp(2)),
        };
        var webrtcBtnRow = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = true,
            Margin = new Padding(0, Dp(2), 0, Dp(2)),
            Padding = Padding.Empty,
        };
        webrtcBtnRow.Controls.Add(btnOpenWebRTC);
        btnWebRTCPassed = new Button { AutoSize = true, Text = Localization.Get("Privacy_RecordPassed"), Margin = new Padding(Dp(8), Dp(2), Dp(4), Dp(2)) };
        btnWebRTCFailed = new Button { AutoSize = true, Text = Localization.Get("Privacy_RecordFailed"), Margin = new Padding(Dp(4), Dp(2), Dp(4), Dp(2)) };
        btnWebRTCError = new Button { AutoSize = true, Text = Localization.Get("Privacy_RecordError"), Margin = new Padding(Dp(4), Dp(2), Dp(4), Dp(2)) };
        webrtcBtnRow.Controls.Add(btnWebRTCPassed);
        webrtcBtnRow.Controls.Add(btnWebRTCFailed);
        webrtcBtnRow.Controls.Add(btnWebRTCError);
        btnWebRTCPassed.Click += (_, _) => RecordWebRTCResult("passed");
        btnWebRTCFailed.Click += (_, _) => RecordWebRTCResult("failed");
        btnWebRTCError.Click += (_, _) => RecordWebRTCResult("error");
        webrtcGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = webrtcGrid.RowCount++;
        webrtcGrid.Controls.Add(webrtcBtnRow, 0, r);
        webrtcGrid.SetColumnSpan(webrtcBtnRow, 2);

        _webrtcLastLabel = new Label
        {
            AutoSize = true,
            ForeColor = SystemColors.GrayText,
            Margin = new Padding(0, Dp(4), 0, 0),
        };
        webrtcGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = webrtcGrid.RowCount++;
        webrtcGrid.Controls.Add(_webrtcLastLabel, 0, r);
        webrtcGrid.SetColumnSpan(_webrtcLastLabel, 2);

        webrtcGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        r = webrtcGrid.RowCount++;
        webrtcGrid.Controls.Add(labelWebRTCHint, 0, r);
        webrtcGrid.SetColumnSpan(labelWebRTCHint, 2);

        webrtcBox.Controls.Add(webrtcGrid);

        var historyBox = _privacyHistorySection = Section(Localization.Get("Privacy_HistorySection"));
        historyBox.Dock = DockStyle.Top;
        var historyGrid = InnerGrid();
        var retentionLabel = _privacyRetentionLabel = new Label
        {
            Text = Localization.Get("Privacy_Retention"),
            AutoSize = true,
            Anchor = AnchorStyles.Left,
        };
        var retentionInput = txtPrivacyHistoryRetention = new TextBox
        {
            Text = AppSettings.PrivacyHistoryRetentionDays.ToString(),
            Width = Dp(90),
        };
        var retentionPanel = new FlowLayoutPanel
        {
            AutoSize = true,
            WrapContents = false,
            FlowDirection = FlowDirection.LeftToRight,
            Margin = Padding.Empty,
            Padding = Padding.Empty,
        };
        retentionPanel.Controls.Add(retentionInput);
        _privacyRetentionDaysLabel = new Label
        {
            Text = Localization.Get("Privacy_Days"),
            AutoSize = true,
            Anchor = AnchorStyles.Left,
            Margin = new Padding(Dp(6), Dp(7), 0, 0),
        };
        retentionPanel.Controls.Add(_privacyRetentionDaysLabel);
        AddLabeled(historyGrid, retentionLabel, retentionPanel);
        historyBox.Controls.Add(historyGrid);

        // --- Remote notifications (Bark / Telegram) ---
        var remoteBox = _remoteNotifySection = Section(Localization.Get("Privacy_RemoteNotifications"));
        remoteBox.Dock = DockStyle.Top;
        var remoteGrid = InnerGrid();

        chkRemoteNotifications = new CheckBox
        {
            Text = Localization.Get("Privacy_RemoteNotificationsEnable"),
            AutoSize = true,
        };
        AddCheck(remoteGrid, chkRemoteNotifications);

        // Bark
        var lblBark = new Label
        {
            Text = Localization.Get("Privacy_Bark"),
            AutoSize = true,
            Font = new Font(Font, FontStyle.Bold),
            Margin = new Padding(0, Dp(8), 0, Dp(4)),
        };
        remoteGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        int rr = remoteGrid.RowCount++;
        remoteGrid.Controls.Add(lblBark, 0, rr);
        remoteGrid.SetColumnSpan(lblBark, 2);
        _barkHeader = lblBark;

        chkBarkEnabled = new CheckBox
        {
            Text = Localization.Get("Privacy_BarkEnable"),
            AutoSize = true,
        };
        AddCheck(remoteGrid, chkBarkEnabled);

        labelBarkServer = new Label { Text = Localization.Get("Privacy_BarkServerUrl"), AutoSize = true };
        txtBarkServerUrl = new TextBox { Width = Dp(360) };
        AddLabeled(remoteGrid, labelBarkServer, txtBarkServerUrl);

        labelBarkKey = new Label { Text = Localization.Get("Privacy_BarkDeviceKey"), AutoSize = true };
        txtBarkDeviceKey = new TextBox { Width = Dp(360), UseSystemPasswordChar = true };
        AddLabeled(remoteGrid, labelBarkKey, txtBarkDeviceKey);

        chkBarkInsecureTLS = new CheckBox
        {
            Text = Localization.Get("Privacy_BarkInsecureTLS"),
            AutoSize = true,
        };
        AddCheck(remoteGrid, chkBarkInsecureTLS);

        // Telegram
        var lblTg = new Label
        {
            Text = Localization.Get("Privacy_Telegram"),
            AutoSize = true,
            Font = new Font(Font, FontStyle.Bold),
            Margin = new Padding(0, Dp(8), 0, Dp(4)),
        };
        remoteGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        rr = remoteGrid.RowCount++;
        remoteGrid.Controls.Add(lblTg, 0, rr);
        remoteGrid.SetColumnSpan(lblTg, 2);
        _telegramHeader = lblTg;

        chkTelegramEnabled = new CheckBox
        {
            Text = Localization.Get("Privacy_TelegramEnable"),
            AutoSize = true,
        };
        AddCheck(remoteGrid, chkTelegramEnabled);

        labelTelegramToken = new Label { Text = Localization.Get("Privacy_TelegramBotToken"), AutoSize = true };
        txtTelegramBotToken = new TextBox { Width = Dp(360), UseSystemPasswordChar = true };
        AddLabeled(remoteGrid, labelTelegramToken, txtTelegramBotToken);

        labelTelegramChatId = new Label { Text = Localization.Get("Privacy_TelegramChatId"), AutoSize = true };
        txtTelegramChatId = new TextBox { Width = Dp(360) };
        AddLabeled(remoteGrid, labelTelegramChatId, txtTelegramChatId);

        btnTestRemoteNotify = new Button
        {
            AutoSize = true,
            Text = Localization.Get("Privacy_TestNotification"),
            Margin = new Padding(0, Dp(8), 0, Dp(2)),
        };
        remoteGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        rr = remoteGrid.RowCount++;
        remoteGrid.Controls.Add(btnTestRemoteNotify, 0, rr);
        remoteGrid.SetColumnSpan(btnTestRemoteNotify, 2);

        labelRemoteNotifyHint = new Label
        {
            AutoSize = true,
            MaximumSize = new Size(Dp(560), 0),
            ForeColor = SystemColors.GrayText,
            Margin = new Padding(0, Dp(4), 0, Dp(2)),
            Text = Localization.Get("Privacy_RemoteNotifyHint"),
        };
        remoteGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        rr = remoteGrid.RowCount++;
        remoteGrid.Controls.Add(labelRemoteNotifyHint, 0, rr);
        remoteGrid.SetColumnSpan(labelRemoteNotifyHint, 2);

        remoteBox.Controls.Add(remoteGrid);

        void UpdateRemoteEnabledState()
        {
            bool master = chkRemoteNotifications.Checked;
            chkBarkEnabled.Enabled = master;
            txtBarkServerUrl.Enabled = master && chkBarkEnabled.Checked;
            txtBarkDeviceKey.Enabled = master && chkBarkEnabled.Checked;
            if (chkBarkInsecureTLS != null)
                chkBarkInsecureTLS.Enabled = master && chkBarkEnabled.Checked;
            chkTelegramEnabled.Enabled = master;
            txtTelegramBotToken.Enabled = master && chkTelegramEnabled.Checked;
            txtTelegramChatId.Enabled = master && chkTelegramEnabled.Checked;
            btnTestRemoteNotify.Enabled = master && (chkBarkEnabled.Checked || chkTelegramEnabled.Checked);
        }
        chkRemoteNotifications.CheckedChanged += (_, _) => UpdateRemoteEnabledState();
        chkBarkEnabled.CheckedChanged += (_, _) => UpdateRemoteEnabledState();
        chkTelegramEnabled.CheckedChanged += (_, _) => UpdateRemoteEnabledState();
        btnTestRemoteNotify.Click += async (_, _) =>
        {
            // Persist current form values before testing (without closing the dialog).
            AppSettings.RemoteNotificationsEnabled = chkRemoteNotifications.Checked;
            AppSettings.BarkEnabled = chkBarkEnabled.Checked;
            AppSettings.BarkServerUrl = txtBarkServerUrl.Text.Trim();
            AppSettings.BarkDeviceKey = txtBarkDeviceKey.Text;
            AppSettings.BarkAllowInsecureTLS = chkBarkInsecureTLS?.Checked ?? false;
            AppSettings.TelegramEnabled = chkTelegramEnabled.Checked;
            AppSettings.TelegramBotToken = txtTelegramBotToken.Text;
            AppSettings.TelegramChatId = txtTelegramChatId.Text.Trim();

            btnTestRemoteNotify.Enabled = false;
            try
            {
                var results = await Shared.Notifications.PrivacyNotificationDispatcher.TestAsync(
                    Shared.Settings.ConfigManager.Current.App,
                    Shared.Settings.ConfigManager.Protector);
                if (results.Count == 0)
                {
                    MessageBox.Show(this, Localization.Get("Privacy_TestNoProviders"),
                        Localization.Get("Privacy_TestNotification"), MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
                var lines = results.Select(r =>
                    r.Provider + ": " + (r.Result.Success
                        ? Localization.Get("Privacy_TestSuccess")
                        : (Localization.Get("Privacy_TestFailed") + " — " + (r.Result.Error ?? "")))).ToArray();
                MessageBox.Show(this, string.Join("\n", lines),
                    Localization.Get("Privacy_TestNotification"), MessageBoxButtons.OK,
                    results.All(r => r.Result.Success) ? MessageBoxIcon.Information : MessageBoxIcon.Warning);
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, ex.Message, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally
            {
                UpdateRemoteEnabledState();
            }
        };

        // Same host pattern as Updates/General: no extra panel padding (that left a
        // light fringe around the GroupBoxes and made the panel look darker).
        var host = new TableLayoutPanel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 1,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
        };
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.Controls.Add(dnsOuter, 0, 0);
        host.Controls.Add(webrtcBox, 0, 1);
        host.Controls.Add(historyBox, 0, 2);
        host.Controls.Add(remoteBox, 0, 3);

        PrepareTab(_tabNetwork, host);

        _dnsRunButton.Click += (_, _) =>
        {
            string url = DnsLeakSites.UrlForText(cmbDnsTestUrl.Text).Trim();
            if (url.Length > 0) AppSettings.DnsLeakTestUrl = url;
            AppSettings.DnsLeakBlacklist = txtDnsBlacklist.Text.Trim();
            OpenDnsLeakWebDialog();
        };
        _dnsOpenBrowserButton.Click += (_, _) =>
        {
            string url = DnsLeakSites.UrlForText(cmbDnsTestUrl.Text).Trim();
            if (url.Length == 0) url = AppSettings.DnsLeakTestUrl;
            try
            {
                System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
                {
                    FileName = url,
                    UseShellExecute = true,
                });
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, ex.Message, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        };
        btnOpenWebRTC.Click += (_, _) =>
        {
            AppSettings.WebRTCTestUrl = txtWebRTCUrl.Text.Trim();
            AppSettings.OpenWebRTCTest();
            RefreshPrivacyStatusLabels();
        };
    }

    private Label? _dnsLastCheckLabel;
    private Label? _webrtcLastLabel;
    private Label? labelWebRTCUrl;
    private TextBox? txtWebRTCUrl;
    private Label? labelWebRTCHint;
    private Button? btnOpenWebRTC;
    private TextBox? txtPrivacyHistoryRetention;
    private Button? btnWebRTCPassed;
    private Button? btnWebRTCFailed;
    private Button? btnWebRTCError;
    private Button? btnPrivacyHistory;
    private GroupBox? _privacyHistorySection;
    private Label? _privacyRetentionLabel;
    private Label? _privacyRetentionDaysLabel;
    private Label? _dnsAutomaticHeader;
    private Label? _dnsManualHeader;
    private GroupBox? _remoteNotifySection;
    private CheckBox? chkRemoteNotifications;
    private CheckBox? chkBarkEnabled;
    private CheckBox? chkTelegramEnabled;
    private Label? labelBarkServer;
    private TextBox? txtBarkServerUrl;
    private Label? labelBarkKey;
    private TextBox? txtBarkDeviceKey;
    private CheckBox? chkBarkInsecureTLS;
    private Label? labelTelegramToken;
    private TextBox? txtTelegramBotToken;
    private Label? labelTelegramChatId;
    private TextBox? txtTelegramChatId;
    private Button? btnTestRemoteNotify;
    private Label? labelRemoteNotifyHint;
    private Label? _barkHeader;
    private Label? _telegramHeader;

    private PrivacyCheckHistoryDialog? _openPrivacyHistoryDialog;

    private void OpenPrivacyHistoryDialog()
    {
        if (_openPrivacyHistoryDialog != null && !_openPrivacyHistoryDialog.IsDisposed)
        {
            if (_openPrivacyHistoryDialog.WindowState == FormWindowState.Minimized)
                _openPrivacyHistoryDialog.WindowState = FormWindowState.Normal;
            _openPrivacyHistoryDialog.Activate();
            _openPrivacyHistoryDialog.BringToFront();
            return;
        }

        var dlg = new PrivacyCheckHistoryDialog();
        _openPrivacyHistoryDialog = dlg;
        dlg.FormClosed += (_, _) =>
        {
            if (ReferenceEquals(_openPrivacyHistoryDialog, dlg))
                _openPrivacyHistoryDialog = null;
        };
        dlg.Show(this);
    }

    private void OpenDnsLeakWebDialog()
    {
        if (_openDnsLeakWebDialog != null && !_openDnsLeakWebDialog.IsDisposed)
        {
            if (_openDnsLeakWebDialog.WindowState == FormWindowState.Minimized)
                _openDnsLeakWebDialog.WindowState = FormWindowState.Normal;
            _openDnsLeakWebDialog.Activate();
            _openDnsLeakWebDialog.BringToFront();
            return;
        }

        var web = new DnsLeakWebDialog();
        _openDnsLeakWebDialog = web;
        web.FormClosed += (_, _) =>
        {
            if (ReferenceEquals(_openDnsLeakWebDialog, web))
                _openDnsLeakWebDialog = null;
            RefreshPrivacyStatusLabels();
        };
        web.Show(this);
    }

    private DateTime _webrtcLastRecordClick = DateTime.MinValue;

    private void RecordWebRTCResult(string result)
    {
        // Ignore rapid multi-clicks (accidental double-click / spam).
        if ((DateTime.UtcNow - _webrtcLastRecordClick).TotalMilliseconds < 800)
            return;
        _webrtcLastRecordClick = DateTime.UtcNow;

        string resultLabel = result switch
        {
            "passed" => Localization.Get("Privacy_Passed"),
            "failed" => Localization.Get("Privacy_Failed"),
            _ => Localization.Get("Privacy_Error"),
        };
        string summary = string.Format(Localization.Get("Privacy_ResultRecorded"), resultLabel);
        bool corrected = AppSettings.RecordWebRTCCheck(result, summary, source: "manual");
        RefreshPrivacyStatusLabels();
        string feedback = corrected
            ? string.Format(Localization.Get("Privacy_ResultCorrected"), resultLabel)
            : string.Format(Localization.Get("Privacy_ResultRecorded"), resultLabel);
        if (_webrtcLastLabel != null)
        {
            // Show brief confirmation on the status line; RefreshPrivacyStatusLabels already updated time/result.
            _webrtcLastLabel.Text = feedback + "  ·  " + _webrtcLastLabel.Text;
        }
        // Re-enable is implicit (no disable); cooldown above prevents duplicates.
    }

    private void RefreshPrivacyStatusLabels()
    {
        if (_dnsLastCheckLabel != null)
        {
            string when = string.IsNullOrWhiteSpace(AppSettings.DnsLeakLastCheckAt)
                ? Localization.Get("DnsLeak_LastNever")
                : AppSettings.DnsLeakLastCheckAt;
            string result = AppSettings.DnsLeakLastResult switch
            {
                "leak" => Localization.Get("DnsLeak_ResultLeak"),
                "clear" => Localization.Get("DnsLeak_ResultClear"),
                "failed" => Localization.Get("Privacy_Error"),
                _ => "",
            };
            string source = AppSettings.DnsLeakLastSource switch
            {
                "manual" => Localization.Get("DnsLeak_SourceManual"),
                "scheduled" => Localization.Get("DnsLeak_SourceScheduled"),
                "switch" => Localization.Get("DnsLeak_SourceSwitch"),
                "automatic" => Localization.Get("Privacy_Automatic"),
                _ => AppSettings.DnsLeakLastSource,
            };
            string line = Localization.Get("DnsLeak_LastCheck") + ": " + when;
            if (!string.IsNullOrEmpty(result)) line += "  " + result;
            if (!string.IsNullOrEmpty(source) && when != Localization.Get("DnsLeak_LastNever"))
                line += "  ·  " + source;
            _dnsLastCheckLabel.Text = line;
        }
        if (_webrtcLastLabel != null)
        {
            string when = string.IsNullOrWhiteSpace(AppSettings.WebRTCLastTestedAt)
                ? Localization.Get("DnsLeak_LastNever")
                : AppSettings.WebRTCLastTestedAt;
            _webrtcLastLabel.Text = Localization.Get("WebRTC_LastTested") + ": " + when
                + "    " + PrivacyCheckHistory.StatusFor("webrtc");
        }
    }

    private void UpdateDnsPageToggleText()
    {
        string title = Localization.Get("DnsLeak_PageSection");
        if (_dnsPageArrowLabel != null)
            _dnsPageArrowLabel.Text = _dnsPageExpanded ? "▼" : "▶";
        if (_dnsPageTitleLabel != null)
            _dnsPageTitleLabel.Text = title;
        // Accessible name for the whole header.
        if (_dnsPageHeader != null)
            _dnsPageHeader.AccessibleName = title;
    }

    private void SetDnsPageExpanded(bool expanded)
    {
        _dnsPageExpanded = expanded;
        if (_dnsWebHost != null)
            _dnsWebHost.Visible = expanded;
        UpdateDnsPageToggleText();
    }

    private void BuildBypassTab()
    {
        var bypassBox = bypassSection = Section(Localization.Get("Settings_Section_Bypass"));
        bypassBox.Dock = DockStyle.Fill;
        bypassBox.Margin = new Padding(0);

        var bypassInner = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 3,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
        };
        bypassInner.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        bypassInner.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        bypassInner.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        labelBypass.AutoSize = true;
        labelBypass.Margin = new Padding(0, 0, 0, Dp(4));
        labelBypass.Text = Localization.Get("Settings_BypassHint");
        bypassInner.Controls.Add(labelBypass, 0, 0);

        txtBypass.Dock = DockStyle.Fill;
        txtBypass.Font = new Font(FontFamily.GenericMonospace, 9f);
        txtBypass.Margin = new Padding(0);
        txtBypass.TextChanged += (_, _) => UpdateBypassScrollBars();
        txtBypass.SizeChanged += (_, _) => UpdateBypassScrollBars();
        bypassInner.Controls.Add(txtBypass, 0, 1);

        var bypassActions = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            Margin = new Padding(0, Dp(8), 0, 0),
        };
        btnResetBypass.AutoSize = true;
        bypassActions.Controls.Add(btnResetBypass);
        bypassInner.Controls.Add(bypassActions, 0, 2);

        bypassBox.Controls.Add(bypassInner);

        var host = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
        };
        host.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        host.Controls.Add(bypassBox, 0, 0);

        _tabBypass.Name = "tabBypass";
        PrepareTab(_tabBypass, host, fill: true);
        // After layout, hide the vertical bar when the list fits.
        UpdateBypassScrollBars();
    }

    /// <summary>
    /// Vertical scrollbar only when the bypass text is taller than the text box.
    /// </summary>
    private void UpdateBypassScrollBars()
    {
        if (txtBypass.IsDisposed || !txtBypass.IsHandleCreated)
            return;

        // Prefer no bar; TextBox has no built-in auto-hide.
        bool need = false;
        try
        {
            int lineHeight = TextRenderer.MeasureText("Ag", txtBypass.Font).Height;
            int lineCount = Math.Max(1, txtBypass.GetLineFromCharIndex(Math.Max(0, txtBypass.TextLength - 1)) + 1);
            // Extra line for the caret row.
            need = lineCount * lineHeight + Dp(4) > txtBypass.ClientSize.Height;
        }
        catch
        {
            need = txtBypass.TextLength > 0 && txtBypass.ClientSize.Height < Dp(80);
        }

        var want = need ? ScrollBars.Vertical : ScrollBars.None;
        if (txtBypass.ScrollBars != want)
            txtBypass.ScrollBars = want;
    }

    private void BuildProfilesTab()
    {
        // The profile table fills the tab; profile details open in a separate dialog.
        _tabProfiles.Name = "tabProfiles";
        PrepareTab(_tabProfiles, _profilesEditor, fill: true);
        _profilesEditor.ProfilesChanged += RefreshDefaultProfileCombo;
    }

    private void BuildUpdaterTab()
    {
        var checkBox = checksSection = Section(Localization.Get("Settings_Section_Checks"));
        checkBox.Dock = DockStyle.Top;
        var checkGrid = InnerGrid();
        // Match other Settings sections: full-width checkboxes, then labeled rows.
        AddCheck(checkGrid, chkAutoCheck);
        AddCheck(checkGrid, chkAutoUpdate);
        // Help sits under the background-updates checkbox (caption style used elsewhere).
        labelAutoUpdateHelp.AutoSize = true;
        labelAutoUpdateHelp.MaximumSize = new Size(Dp(420), 0);
        labelAutoUpdateHelp.Margin = new Padding(Dp(18), 0, 0, Dp(6));
        labelAutoUpdateHelp.ForeColor = SystemColors.GrayText;
        checkGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        int helpRow = checkGrid.RowCount++;
        checkGrid.Controls.Add(labelAutoUpdateHelp, 0, helpRow);
        checkGrid.SetColumnSpan(labelAutoUpdateHelp, 2);
        // Schedule row: same label column as Version/GitHub sections.
        var schedulePanel = new FlowLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            Margin = new Padding(0, Dp(2), 0, Dp(2)),
            Padding = Padding.Empty,
        };
        cmbAutoCheckInterval.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbAutoCheckInterval.Width = Dp(130);
        cmbAutoCheckInterval.Margin = new Padding(0, 0, Dp(8), 0);
        dtpAutoCheckTime.Width = Dp(80);
        dtpAutoCheckTime.Margin = Padding.Empty;
        schedulePanel.Controls.Add(cmbAutoCheckInterval);
        schedulePanel.Controls.Add(dtpAutoCheckTime);
        AddLabeled(checkGrid, labelAutoCheckInterval, schedulePanel);
        // Repository is update-related — under Schedule (macOS parity), not a separate panel.
        AddLabeled(checkGrid, label4, txtGitHubRepo);
        AddLabeled(checkGrid, label3, txtGitHubToken);
        checkBox.Controls.Add(checkGrid);
        githubSection = null; // folded into Automatic updates

        // Skipped version (optional preference) — separate from current version status.
        var versionBox = versionSection = Section(Localization.Get("Settings_Section_Version"));
        versionBox.Dock = DockStyle.Top;
        var versionGrid = InnerGrid();
        AddLabeled(versionGrid, label1, txtSkipVersion);
        AddCheck(versionGrid, chkUndoSkip);
        versionBox.Controls.Add(versionGrid);

        if (txtLastCheck != null)
        {
            txtLastCheck.ReadOnly = true;
            txtLastCheck.Visible = false;
        }
        // Display-only: skip is cleared via "Clean Skipped Version", not by editing.
        txtSkipVersion.ReadOnly = true;
        txtSkipVersion.TabStop = false;

        var host = new TableLayoutPanel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 1,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
        };
        host.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        host.Controls.Add(checkBox, 0, 0);
        host.Controls.Add(versionBox, 0, 1);

        PrepareTab(tabUpdater, host);
    }

    private void WireEvents()
    {
        cmbLanguage.SelectedIndexChanged += (s, e) =>
        {
            if (_suppressLangEvent)
                return;

            var selected = (cmbLanguage.SelectedItem as ComboboxItem)?.Value;
            if (string.IsNullOrEmpty(selected))
                return;

            _langPreviewed = true;
            LanguageManager.ChangeLanguage(selected);
        };

        btnOpenLogFile.Click += (_, _) => AboutDialog.OpenLogFile(this);
        btnOpenConfigFolder.Click += (_, _) => AboutDialog.OpenConfigFolder(this);
    }

    public void ApplyLanguage()
    {
        this.Text = Strings.Settings_Title;
        tabGeneral.Text = Strings.Tab_General;
        _tabProfiles.Text = Strings.Tab_Profiles;
        _tabBypass.Text = TryTab("Tab_Bypass", "Bypass");
        _tabNetwork.Text = TryTab("Tab_Privacy", Localization.Get("Tab_Privacy"));
        if (_dnsOuterSection != null)
            _dnsOuterSection.Text = Localization.Get("DnsLeak_SectionDns");
        if (_dnsAutomaticHeader != null)
            _dnsAutomaticHeader.Text = Localization.Get("DnsLeak_ScheduleSection");
        if (_dnsManualHeader != null)
            _dnsManualHeader.Text = Localization.Get("DnsLeak_SectionManual");
        if (_webrtcSection != null)
            _webrtcSection.Text = Localization.Get("WebRTC_Section");
        if (_privacyHistorySection != null)
            _privacyHistorySection.Text = Localization.Get("Privacy_HistorySection");
        if (_remoteNotifySection != null)
            _remoteNotifySection.Text = Localization.Get("Privacy_RemoteNotifications");
        if (chkRemoteNotifications != null)
            chkRemoteNotifications.Text = Localization.Get("Privacy_RemoteNotificationsEnable");
        if (_barkHeader != null)
            _barkHeader.Text = Localization.Get("Privacy_Bark");
        if (chkBarkEnabled != null)
            chkBarkEnabled.Text = Localization.Get("Privacy_BarkEnable");
        if (labelBarkServer != null)
            labelBarkServer.Text = Localization.Get("Privacy_BarkServerUrl");
        if (labelBarkKey != null)
            labelBarkKey.Text = Localization.Get("Privacy_BarkDeviceKey");
        if (chkBarkInsecureTLS != null)
            chkBarkInsecureTLS.Text = Localization.Get("Privacy_BarkInsecureTLS");
        if (_telegramHeader != null)
            _telegramHeader.Text = Localization.Get("Privacy_Telegram");
        if (chkTelegramEnabled != null)
            chkTelegramEnabled.Text = Localization.Get("Privacy_TelegramEnable");
        if (labelTelegramToken != null)
            labelTelegramToken.Text = Localization.Get("Privacy_TelegramBotToken");
        if (labelTelegramChatId != null)
            labelTelegramChatId.Text = Localization.Get("Privacy_TelegramChatId");
        if (btnTestRemoteNotify != null)
            btnTestRemoteNotify.Text = Localization.Get("Privacy_TestNotification");
        if (labelRemoteNotifyHint != null)
            labelRemoteNotifyHint.Text = Localization.Get("Privacy_RemoteNotifyHint");
        if (_privacyRetentionLabel != null)
            _privacyRetentionLabel.Text = Localization.Get("Privacy_Retention");
        if (_privacyRetentionDaysLabel != null)
            _privacyRetentionDaysLabel.Text = Localization.Get("Privacy_Days");
        if (btnPrivacyHistory != null)
            btnPrivacyHistory.Text = Localization.Get("Privacy_HistoryButton");
        if (btnWebRTCPassed != null)
            btnWebRTCPassed.Text = Localization.Get("Privacy_RecordPassed");
        if (btnWebRTCFailed != null)
            btnWebRTCFailed.Text = Localization.Get("Privacy_RecordFailed");
        if (btnWebRTCError != null)
            btnWebRTCError.Text = Localization.Get("Privacy_RecordError");
        labelDnsBlacklist.Text = Strings.Settings_DnsLeakBlacklist;
        labelDnsTestUrl.Text = Strings.Settings_DnsLeakTestUrl;
        labelDnsHint.Text = Strings.Settings_DnsLeakHint;
        chkDnsScheduleEnabled.Text = Localization.Get("DnsLeak_ScheduleEnabled");
        labelDnsScheduleEvery.Text = Localization.Get("DnsLeak_ScheduleEvery");
        chkDnsCheckOnSwitch.Text = Localization.Get("DnsLeak_CheckOnSwitch");
        labelDnsScheduleHint.Text = Localization.Get("DnsLeak_ScheduleHint");
        if (_dnsRunButton != null)
            _dnsRunButton.Text = Localization.Get("DnsLeak_RunCheck");
        if (_dnsOpenBrowserButton != null)
            _dnsOpenBrowserButton.Text = Localization.Get("DnsLeak_OpenTestPage");
        if (labelWebRTCUrl != null)
            labelWebRTCUrl.Text = Localization.Get("WebRTC_TestUrl");
        if (labelWebRTCHint != null)
            labelWebRTCHint.Text = Localization.Get("WebRTC_Hint");
        if (btnOpenWebRTC != null)
            btnOpenWebRTC.Text = Localization.Get("WebRTC_OpenTest");
        // Refresh unit combo display texts
        if (cmbDnsScheduleUnit.Items.Count >= 2)
        {
            string unitVal = (cmbDnsScheduleUnit.SelectedItem as ComboboxItem)?.Value ?? "hours";
            cmbDnsScheduleUnit.Items.Clear();
            cmbDnsScheduleUnit.Items.Add(new ComboboxItem { Text = Localization.Get("DnsLeak_UnitHours"), Value = "hours" });
            cmbDnsScheduleUnit.Items.Add(new ComboboxItem { Text = Localization.Get("DnsLeak_UnitDays"), Value = "days" });
            for (int i = 0; i < cmbDnsScheduleUnit.Items.Count; i++)
            {
                if ((cmbDnsScheduleUnit.Items[i] as ComboboxItem)?.Value == unitVal)
                {
                    cmbDnsScheduleUnit.SelectedIndex = i;
                    break;
                }
            }
        }
        RefreshPrivacyStatusLabels();

        tabUpdater.Text = Strings.Tab_Updater;
        chkAutoUpdate.Text = Strings.Settings_AutomaticallyUpdate;
        chkAutoStartup.Text = Strings.Settings_AutoStartup;
        chkShowFloatingForm.Text = Strings.Settings_ShowFloating;
        chkAlwaysOnTop.Text = Strings.Settings_AlwaysOnTop;
        if (chkShowMenuShortcuts != null)
            chkShowMenuShortcuts.Text = Localization.Get("Settings_ShowMenuShortcuts");
        chkEnablePac.Text = Strings.Settings_EnablePac;
        chkAutoCheck.Text = Strings.Update_EnableAutoCheck;
        labelAutoUpdateHelp.Text = Localization.Get("Settings_AutomaticallyUpdate_Help");
        labelAutoCheckInterval.Text = Localization.Get("Update_Schedule");
        FillAutoCheckIntervalCombo(UpdaterSettings.AutoCheckInterval);
        chkUndoSkip.Text = Strings.Update_UndoSkip;
        btnSave.Text = Strings.Button_Save;
        btnCancel.Text = Strings.Button_Cancel;
        label4.Text = Localization.Get("Settings_RepositoryLabel");
        label3.Text = Strings.Label_GithubToken;
        label2.Text = Strings.Label_LastChecked;
        label1.Text = Strings.Label_SkippedVersion;
        labelDefaultProfile.Text = Strings.Menu_DefaultProfile;
        labelLanguage.Text = Strings.Label_Language;
        labelLogLevel.Text = Localization.Get("Label_LogLevel");
        if (supportSection != null)
            supportSection.Text = Localization.Get("Settings_Section_Support");
        btnOpenLogFile.Text = Localization.Get("Settings_OpenLogFile");
        btnOpenConfigFolder.Text = Localization.Get("Settings_OpenConfigFolder");
        labelBypass.Text = Localization.Get("Settings_BypassHint");
        // proxy section removed from Settings (Apply/Disable live on Proxies tab)
        windowSection!.Text = Localization.Get("Settings_Section_Window");
        if (labelFloatingMenuItems != null)
            labelFloatingMenuItems.Text = Localization.Get("Settings_FloatingMenuItems");
        UpdateFloatingMenuPickerSummary();

        systemSection!.Text = Localization.Get("Settings_Section_System");
        if (bypassSection != null) bypassSection.Text = Localization.Get("Settings_Section_Bypass");
        btnResetBypass.Text = Strings.Settings_BypassReset;
        if (dnsLeakSection != null) dnsLeakSection.Text = Localization.Get("DnsLeak_SectionDetection");
        labelDnsHint.Text = Strings.Settings_DnsLeakHint;
        labelDnsBlacklist.Text = Strings.Settings_DnsLeakBlacklist;
        labelDnsTestUrl.Text = Strings.Settings_DnsLeakTestUrl;
        if (dnsScheduleSection != null)
            dnsScheduleSection.Text = Localization.Get("DnsLeak_ScheduleSection");
        chkDnsScheduleEnabled.Text = Localization.Get("DnsLeak_ScheduleEnabled");
        labelDnsScheduleEvery.Text = Localization.Get("DnsLeak_ScheduleEvery");
        chkDnsCheckOnSwitch.Text = Localization.Get("DnsLeak_CheckOnSwitch");
        labelDnsScheduleHint.Text = Localization.Get("DnsLeak_ScheduleHint");
        if (cmbDnsScheduleUnit.Items.Count >= 2)
        {
            string? unitVal = (cmbDnsScheduleUnit.SelectedItem as ComboboxItem)?.Value;
            cmbDnsScheduleUnit.Items.Clear();
            cmbDnsScheduleUnit.Items.Add(new ComboboxItem { Text = Localization.Get("DnsLeak_UnitHours"), Value = "hours" });
            cmbDnsScheduleUnit.Items.Add(new ComboboxItem { Text = Localization.Get("DnsLeak_UnitDays"), Value = "days" });
            int uidx = 0;
            for (int i = 0; i < cmbDnsScheduleUnit.Items.Count; i++)
            {
                if (cmbDnsScheduleUnit.Items[i] is ComboboxItem ci &&
                    string.Equals(ci.Value, unitVal, StringComparison.OrdinalIgnoreCase))
                { uidx = i; break; }
            }
            cmbDnsScheduleUnit.SelectedIndex = uidx;
        }
        if (_dnsActionsSection != null)
            _dnsActionsSection.Text = Localization.Get("DnsLeak_SectionManual");
        if (_dnsRunButton != null)
            _dnsRunButton.Text = Localization.Get("DnsLeak_RunCheck");
        checksSection!.Text = Localization.Get("Settings_Section_Checks");
        versionSection!.Text = Localization.Get("Settings_Section_Version");
        if (githubSection != null)
            githubSection.Text = Localization.Get("Settings_Section_GitHub");
        _profilesEditor.ApplyLanguage();
        ApplyFeatureTabLanguage();
        // Refresh log-level display names for the current language
        if (cmbLogLevel.Items.Count > 0)
        {
            var cur = (cmbLogLevel.SelectedItem as ComboboxItem)?.Value ?? AppSettings.LogLevel.ToString();
            FillLogLevelCombo(cur);
        }

        _suppressLangEvent = true;
        try
        {
            string? selectedValue = (cmbLanguage.SelectedItem as ComboboxItem)?.Value;

            foreach (var item in cmbLanguage.Items.Cast<ComboboxItem>())
            {
                if (item.Value == "en-US")
                    item.Text = Strings.Lang_English_Display;
                else if (item.Value == "zh-CN")
                    item.Text = Strings.Lang_ZhCN_Display;
                else if (item.Value == "zh-TW")
                    item.Text = Strings.Lang_ZhTW_Display;
                else if (item.Value == "ja")
                    item.Text = Strings.Lang_Ja_Display;
            }

            cmbLanguage.DisplayMember = "";
            cmbLanguage.DisplayMember = "Text";

            if (!string.IsNullOrEmpty(selectedValue))
            {
                int idx = cmbLanguage.Items.Cast<ComboboxItem>().ToList().FindIndex(x => x.Value == selectedValue);
                if (idx >= 0)
                    cmbLanguage.SelectedIndex = idx;
            }
        }
        finally
        {
            _suppressLangEvent = false;
        }
    }

    private void LoadSettings()
    {
        _suppressLangEvent = true;
        try
        {
            chkEnablePac!.Checked = AppSettings.EnablePac;
            chkAlwaysOnTop!.Checked = AppSettings.AlwaysOnTop;
            chkShowFloatingForm!.Checked = AppSettings.ShowFloatingForm;
            if (chkShowMenuShortcuts != null)
                chkShowMenuShortcuts.Checked = AppSettings.ShowMenuShortcuts;
            PopulateFloatingMenuChecklist();

            chkAutoCheck!.Checked = UpdaterSettings.AutoCheckEnabled;
            FillAutoCheckIntervalCombo(UpdaterSettings.AutoCheckInterval);
            var t = DateTime.Today.AddHours(UpdaterSettings.AutoCheckHour).AddMinutes(UpdaterSettings.AutoCheckMinute);
            dtpAutoCheckTime.Value = t;
            UpdateAutoCheckScheduleEnabled();
            chkAutoCheck.CheckedChanged -= ChkAutoCheck_CheckedChanged;
            chkAutoCheck.CheckedChanged += ChkAutoCheck_CheckedChanged;
            chkAutoStartup!.Checked = AppSettings.AutoStartup;
            chkAutoUpdate!.Checked = UpdaterSettings.AutoUpdate;

            RefreshDefaultProfileCombo(AppSettings.DefaultProfileId);

            cmbLanguage.Items.Clear();
            cmbLanguage.Items.Add(new ComboboxItem { Text = Strings.Lang_English_Display, Value = "en-US" });
            cmbLanguage.Items.Add(new ComboboxItem { Text = Strings.Lang_ZhCN_Display, Value = "zh-CN" });
            cmbLanguage.Items.Add(new ComboboxItem { Text = Strings.Lang_ZhTW_Display, Value = "zh-TW" });
            cmbLanguage.Items.Add(new ComboboxItem { Text = Strings.Lang_Ja_Display, Value = "ja" });
            var curLang = AppSettings.Lang ?? "en-US";
            var langIndex = cmbLanguage.Items.Cast<ComboboxItem>().ToList().FindIndex(x => x.Value == curLang);
            if (langIndex >= 0)
                cmbLanguage.SelectedIndex = langIndex;

                        FillLogLevelCombo(AppSettings.LogLevel.ToString());

            txtSkipVersion.Text = UpdaterSettings.SkipVersion;
            RefreshLastCheckedLabel();
            txtGitHubRepo!.Text = UpdaterSettings.GitHubRepository;
            txtGitHubToken!.Text = UpdaterSettings.GitHubToken ?? "";
            txtGitHubRepo.TextChanged -= GitHubRepo_TextChanged;
            txtGitHubRepo.TextChanged += GitHubRepo_TextChanged;
            _ = CheckAndToggleGitHubTokenVisibilityAsync();

            var bypass = ConfigManager.Current.BypassDomains;
            if (bypass == null || bypass.Count == 0)
                bypass = new List<string>(BypassDefaults.List);
            txtBypass.Text = string.Join(Environment.NewLine, bypass);
            // Handle may not exist yet during construction; OnShown/SizeChanged will refresh.
            if (IsHandleCreated)
                UpdateBypassScrollBars();

            txtDnsBlacklist.Text = AppSettings.DnsLeakBlacklist;
            if (txtWebRTCUrl != null)
                txtWebRTCUrl.Text = AppSettings.WebRTCTestUrl;
            if (chkRemoteNotifications != null)
            {
                chkRemoteNotifications.Checked = AppSettings.RemoteNotificationsEnabled;
                chkBarkEnabled!.Checked = AppSettings.BarkEnabled;
                txtBarkServerUrl!.Text = AppSettings.BarkServerUrl;
                txtBarkDeviceKey!.Text = AppSettings.BarkDeviceKey;
                chkBarkInsecureTLS!.Checked = AppSettings.BarkAllowInsecureTLS;
                chkTelegramEnabled!.Checked = AppSettings.TelegramEnabled;
                txtTelegramBotToken!.Text = AppSettings.TelegramBotToken;
                txtTelegramChatId!.Text = AppSettings.TelegramChatId;
                bool master = chkRemoteNotifications.Checked;
                chkBarkEnabled.Enabled = master;
                txtBarkServerUrl.Enabled = master && chkBarkEnabled.Checked;
                txtBarkDeviceKey.Enabled = master && chkBarkEnabled.Checked;
                chkTelegramEnabled.Enabled = master;
                txtTelegramBotToken.Enabled = master && chkTelegramEnabled.Checked;
                txtTelegramChatId.Enabled = master && chkTelegramEnabled.Checked;
                btnTestRemoteNotify!.Enabled = master && (chkBarkEnabled.Checked || chkTelegramEnabled.Checked);
            }
            RefreshPrivacyStatusLabels();
            // Drop-down is list-only: map stored URL to a catalog site, else default to first entry.
            {
                var site = DnsLeakSites.FindByUrl(AppSettings.DnsLeakTestUrl);
                string label = site?.Name ?? (DnsLeakSites.All.Count > 0 ? DnsLeakSites.All[0].Name : "");
                int idx = cmbDnsTestUrl.Items.IndexOf(label);
                cmbDnsTestUrl.SelectedIndex = idx >= 0 ? idx : (cmbDnsTestUrl.Items.Count > 0 ? 0 : -1);
            }

            chkDnsScheduleEnabled.Checked = AppSettings.DnsLeakScheduleEnabled;
            int sv = AppSettings.DnsLeakScheduleValue;
            if (sv < (int)nudDnsScheduleValue.Minimum) sv = (int)nudDnsScheduleValue.Minimum;
            if (sv > (int)nudDnsScheduleValue.Maximum) sv = (int)nudDnsScheduleValue.Maximum;
            nudDnsScheduleValue.Value = sv;
            {
                string unit = AppSettings.DnsLeakScheduleUnit ?? "hours";
                int uidx = -1;
                for (int i = 0; i < cmbDnsScheduleUnit.Items.Count; i++)
                {
                    if (cmbDnsScheduleUnit.Items[i] is ComboboxItem ci &&
                        string.Equals(ci.Value, unit, StringComparison.OrdinalIgnoreCase))
                    { uidx = i; break; }
                }
                cmbDnsScheduleUnit.SelectedIndex = uidx >= 0 ? uidx : 0;
            }
            chkDnsCheckOnSwitch.Checked = AppSettings.DnsLeakCheckOnSwitch;
            nudDnsScheduleValue.Enabled = chkDnsScheduleEnabled.Checked;
            cmbDnsScheduleUnit.Enabled = chkDnsScheduleEnabled.Checked;
        }
        finally
        {
            _suppressLangEvent = false;
        }
    }


    private void GitHubRepo_TextChanged(object? sender, EventArgs e)
    {
        _ = CheckAndToggleGitHubTokenVisibilityAsync();
    }

    private async Task CheckAndToggleGitHubTokenVisibilityAsync()
    {
        string repo = (txtGitHubRepo?.Text ?? "").Trim().Trim('/');
        bool show = true; // default show until we know it is public
        if (repo.Length > 0 && System.Text.RegularExpressions.Regex.IsMatch(repo, @"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"))
        {
            try
            {
                using var client = new System.Net.Http.HttpClient { Timeout = TimeSpan.FromSeconds(8) };
                client.DefaultRequestHeaders.UserAgent.ParseAdd("ProxyManagerApp");
                client.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
                var resp = await client.GetAsync($"https://api.github.com/repos/{repo}");
                // 200 without auth => public; 404/401/403 => treat as private (show PAT)
                if (resp.StatusCode == System.Net.HttpStatusCode.OK)
                    show = false;
            }
            catch { /* keep show = true */ }
        }
        if (IsDisposed || !IsHandleCreated) return;
        void apply() {
            if (label3 != null) label3.Visible = show;
            if (txtGitHubToken != null) txtGitHubToken.Visible = show;
        }
        if (InvokeRequired) BeginInvoke(apply); else apply();
    }

    private void RefreshDefaultProfileCombo() =>
        RefreshDefaultProfileCombo((cmbDefaultProfile.SelectedItem as ComboboxItem)?.Value);

    private void RefreshDefaultProfileCombo(string? selectId)
    {
        cmbDefaultProfile.Items.Clear();
        foreach (var (id, name) in _profilesEditor.Snapshot())
            cmbDefaultProfile.Items.Add(new ComboboxItem { Text = name, Value = id });

        if (!string.IsNullOrEmpty(selectId))
        {
            int index = cmbDefaultProfile.Items.Cast<ComboboxItem>().ToList().FindIndex(x => x.Value == selectId);
            if (index >= 0)
                cmbDefaultProfile.SelectedIndex = index;
        }
    }

    private static void EnableAutoStart()
    {
        string exePath = Process.GetCurrentProcess().MainModule!.FileName!;
        string cmd = $"schtasks /create /f /rl highest /sc onlogon /tn \"{AutoStartupTaskName}\" /tr \"\\\"{exePath}\\\"\"";

        try
        {
            ProcessRunner.Run(cmd, out _);
            ProcessRunner.Run($"schtasks /delete /f /tn \"{LegacyAutoStartupTaskName}\"", out _);
        }
        catch (Exception ex) { Debug($"Failed to enable auto start: {ex}"); }
    }

    private static void DisableAutoStart()
    {
        try
        {
            ProcessRunner.Run($"schtasks /delete /f /tn \"{AutoStartupTaskName}\"", out _);
            ProcessRunner.Run($"schtasks /delete /f /tn \"{LegacyAutoStartupTaskName}\"", out _);
        }
        catch (Exception ex) { Debug($"Failed to disable auto start: {ex}"); }
    }

    private void btnSave_Click(object sender, EventArgs e)
    {
        if (!_profilesEditor.TryCommit(out var profiles, out var error))
        {
            tabControl.SelectedTab = _tabProfiles;
            MessageBox.Show(this, error, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }

        var repository = txtGitHubRepo!.Text.Trim().Trim('/');
        if (repository.Length == 0)
            repository = ReleaseAssets.DefaultRepository;
        if (repository.Length > 0 &&
            !System.Text.RegularExpressions.Regex.IsMatch(repository, @"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"))
        {
            tabControl.SelectedTab = tabUpdater;
            MessageBox.Show(this, Localization.Get("Msg_RepositoryFormat"), Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            txtGitHubRepo.Focus();
            return;
        }

        string currentRepository = UpdaterSettings.GitHubRepository.Trim().Trim('/');
        if (!repository.Equals(currentRepository, StringComparison.OrdinalIgnoreCase)
            && MessageBox.Show(
                this,
                string.Format(Localization.Get("Msg_RepositoryChangeConfirm"), currentRepository, repository),
                Localization.Get("Msg_RepositoryChangeTitle"),
                MessageBoxButtons.YesNo,
                MessageBoxIcon.Question) != DialogResult.Yes)
        {
            tabControl.SelectedTab = tabUpdater;
            txtGitHubRepo.Focus();
            return;
        }

        var dnsTestUrl = DnsLeakSites.UrlForText(cmbDnsTestUrl.Text);
        if (dnsTestUrl.Length > 0 &&
            !(Uri.TryCreate(dnsTestUrl, UriKind.Absolute, out var dnsUri) &&
              (dnsUri.Scheme == Uri.UriSchemeHttp || dnsUri.Scheme == Uri.UriSchemeHttps)))
        {
            tabControl.SelectedTab = _tabNetwork;
            MessageBox.Show(this, Strings.Msg_DnsLeakUrlFormat, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            cmbDnsTestUrl.Focus();
            return;
        }

        var selectedLang = (cmbLanguage?.SelectedItem as ComboboxItem)?.Value;
        if (txtPrivacyHistoryRetention == null
            || !int.TryParse(txtPrivacyHistoryRetention.Text.Trim(), System.Globalization.NumberStyles.None,
                System.Globalization.CultureInfo.InvariantCulture, out int retentionDays)
            || retentionDays <= 0)
        {
            tabControl.SelectedTab = _tabNetwork;
            MessageBox.Show(this, Localization.Get("Privacy_InvalidRetention"),
                Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            txtPrivacyHistoryRetention?.Focus();
            return;
        }
        AppSettings.PrivacyHistoryRetentionDays = retentionDays;

        // Remote privacy notifications (persisted immediately like retention).
        if (chkRemoteNotifications != null)
        {
            AppSettings.RemoteNotificationsEnabled = chkRemoteNotifications.Checked;
            AppSettings.BarkEnabled = chkBarkEnabled?.Checked ?? false;
            AppSettings.BarkServerUrl = txtBarkServerUrl?.Text.Trim() ?? AppSettings.BarkServerUrl;
            AppSettings.BarkDeviceKey = txtBarkDeviceKey?.Text ?? "";
            AppSettings.BarkAllowInsecureTLS = chkBarkInsecureTLS?.Checked ?? false;
            AppSettings.TelegramEnabled = chkTelegramEnabled?.Checked ?? false;
            AppSettings.TelegramBotToken = txtTelegramBotToken?.Text ?? "";
            AppSettings.TelegramChatId = txtTelegramChatId?.Text.Trim() ?? "";
        }

        // Log level is applied immediately (hot) via AppSettings setter.
        var selectedLog = (cmbLogLevel?.SelectedItem as ComboboxItem)?.Value;
        if (!string.IsNullOrWhiteSpace(selectedLog) &&
            Enum.TryParse<Shared.Logging.LogLevel>(selectedLog, true, out var parsedLevel))
        {
            AppSettings.LogLevel = parsedLevel;
        }

        var result = new SettingsResult
        {
            EnablePac = AppSettings.EnablePac,  // toggled via Proxies tab Apply / Disable proxy
            AlwaysOnTop = chkAlwaysOnTop!.Checked,
            ShowFloating = chkShowFloatingForm!.Checked,
            ShowMenuShortcuts = chkShowMenuShortcuts?.Checked ?? false,
            FloatingMenuItems = CollectFloatingMenuItems(),
            DefaultProfileId = AppSettings.DefaultProfileId, // set via Proxies tab Apply
            AutoCheck = chkAutoCheck!.Checked,
            AutoCheckInterval = (cmbAutoCheckInterval.SelectedItem as ComboboxItem)?.Value ?? "daily",
            AutoCheckHour = dtpAutoCheckTime.Value.Hour,
            AutoCheckMinute = dtpAutoCheckTime.Value.Minute,
            GitHubRepository = repository,
            GitHubToken = txtGitHubToken!.Text.Trim(),
            AutoStartup = chkAutoStartup!.Checked,
            AutoUpdate = chkAutoUpdate!.Checked,
            Lang = selectedLang ?? _langOnOpen,
            Profiles = profiles,
            BypassDomains = BypassDefaults.ParseOverrideString(txtBypass.Text),
            DnsLeakBlacklist = txtDnsBlacklist.Text.Trim(),
            WebRTCTestUrl = txtWebRTCUrl?.Text.Trim() ?? AppSettings.WebRTCTestUrl,
            DnsLeakTestUrl = dnsTestUrl,
            DnsLeakScheduleEnabled = chkDnsScheduleEnabled.Checked,
            DnsLeakScheduleUnit = (cmbDnsScheduleUnit.SelectedItem as ComboboxItem)?.Value ?? "hours",
            DnsLeakScheduleValue = (int)nudDnsScheduleValue.Value,
            DnsLeakCheckOnSwitch = chkDnsCheckOnSwitch.Checked,
        };

        if (chkUndoSkip.Checked)
            UpdaterSettings.SkipVersion = "";

        if (result.AutoStartup != _autoStartOnOpen)
        {
            Debug(result.AutoStartup ? "Enabling auto start" : "Disabling auto start");
            _ = Task.Run(result.AutoStartup ? EnableAutoStart : DisableAutoStart);
        }

        _langPreviewed = false;
        onSaved?.Invoke(result);
        Close();
    }

    private void btnCancel_Click(object sender, EventArgs e) => Close();

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (_langPreviewed)
        {
            LanguageManager.ChangeLanguage(_langOnOpen);
            _langPreviewed = false;
        }
        base.OnFormClosing(e);
    }

    [Obsolete]
    protected override void OnClosed(EventArgs e)
    {
        LanguageManager.Unregister(this);
        if (_floatingMenuDropDown is { IsDisposed: false } menu)
        {
            _floatingMenuDropDown = null;
            menu.Close();
            menu.Dispose();
        }
        base.OnClosed(e);
    }


    private void ChkAutoCheck_CheckedChanged(object? sender, EventArgs e) =>
        UpdateAutoCheckScheduleEnabled();

    private void UpdateAutoCheckScheduleEnabled()
    {
        bool on = chkAutoCheck?.Checked == true;
        cmbAutoCheckInterval.Enabled = on;
        dtpAutoCheckTime.Enabled = on;
        labelAutoCheckInterval.Enabled = on;
    }

    private void FillAutoCheckIntervalCombo(string? selectValue)
    {
        string selected = (selectValue ?? "daily").ToLowerInvariant();
        cmbAutoCheckInterval.Items.Clear();
        foreach (var (key, labelKey) in new[]
                 {
                     ("daily", "Update_Interval_Daily"),
                     ("weekly", "Update_Interval_Weekly"),
                     ("monthly", "Update_Interval_Monthly"),
                 })
        {
            cmbAutoCheckInterval.Items.Add(new ComboboxItem
            {
                Text = Localization.Get(labelKey),
                Value = key,
            });
        }
        int idx = cmbAutoCheckInterval.Items.Cast<ComboboxItem>().ToList()
            .FindIndex(x => string.Equals(x.Value, selected, StringComparison.OrdinalIgnoreCase));
        cmbAutoCheckInterval.DisplayMember = "Text";
        cmbAutoCheckInterval.SelectedIndex = idx >= 0 ? idx : 0;
    }

    private void FillLogLevelCombo(string? selectValue)
    {
        string selected = selectValue ?? AppSettings.LogLevel.ToString();
        cmbLogLevel.Items.Clear();
        foreach (var level in new[] { "Trace", "Debug", "Info", "Warn", "Error", "Off" })
        {
            cmbLogLevel.Items.Add(new ComboboxItem
            {
                Text = Localization.Get("LogLevel_" + level),
                Value = level,
            });
        }
        var levelIndex = cmbLogLevel.Items.Cast<ComboboxItem>().ToList().FindIndex(x =>
            string.Equals(x.Value, selected, StringComparison.OrdinalIgnoreCase));
        cmbLogLevel.SelectedIndex = levelIndex >= 0 ? levelIndex : 2; // default Info
    }

    private static string TryTab(string key, string fallback)
    {
        try
        {
            var s = Localization.Get(key);
            if (!string.IsNullOrEmpty(s) && s != key) return s;
        }
        catch { /* ignore */ }
        return fallback;
    }
}

public class ComboboxItem
{
    public string Text { get; set; } = "";
    public string Value { get; set; } = "";
    public override string ToString() => Text;

}
