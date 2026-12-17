using Shared.Lang;
using Shared.Settings;

/// <summary>
/// Profile editor: always shows PAC URL + Manual proxy forms (no Kind selector).
/// A filled field puts the profile in the matching tray-menu section; filling both lists it in both.
/// </summary>
internal sealed class ProfilesEditor : UserControl
{
    private sealed class RowListBox : ListBox
    {
        public RowListBox() => DrawMode = DrawMode.OwnerDrawFixed;

        public void RefreshRow(int index)
        {
            if (index >= 0 && index < Items.Count)
                Invalidate(GetItemRectangle(index));
        }
    }

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(4) };

    private sealed class Item
    {
        public string Id = "";
        public bool IsNew;
        public ProxyProfile Profile = new();
        public override string ToString() => string.IsNullOrWhiteSpace(Profile.Name) ? Id : Profile.Name;
    }

    private readonly List<Item> items = new();
    private readonly RowListBox list = new() { Dock = DockStyle.Fill, IntegralHeight = false, BorderStyle = BorderStyle.FixedSingle };
    private readonly TextBox txtId = new() { Dock = DockStyle.Fill };
    private readonly TextBox txtName = new() { Dock = DockStyle.Fill };
    private readonly TextBox txtPacUrl = new() { Dock = DockStyle.Fill };
    private readonly TextBox txtManual = new() { Dock = DockStyle.Fill };
    private readonly TextBox txtWinHttp = new() { Dock = DockStyle.Fill };
    private readonly TextBox txtDns = new() { Dock = DockStyle.Fill };
    private readonly Button btnAdd = new() { AutoSize = true };
    private readonly Button btnDelete = new() { AutoSize = true };
    private readonly Button btnTest = new() { AutoSize = true };
    private readonly Label lblId = new(), lblName = new();
    private readonly Label lblPac = new(), lblManual = new(), lblWinHttp = new(), lblDns = new();
    private readonly Label hintId = new(), hintPac = new(), hintManual = new(), hintWinHttp = new(), hintDns = new();
    private readonly Label lblStatus = new() { AutoSize = true, UseMnemonic = false };
    private readonly TableLayoutPanel form = new();

    private bool loading;
    private bool dirty;
    private int _loadedIndex = -1;

    public bool IsDirty => dirty;
    public event Action? ProfilesChanged;

    private int Dp(int logical) => LogicalToDeviceUnits(logical);

    public ProfilesEditor()
    {
        Dock = DockStyle.Fill;

        foreach (var kv in ProxyProfileManager.Profiles)
            items.Add(FromProfile(kv.Key, kv.Value, isNew: false));

        var root = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 2 };
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, Dp(190)));
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        list.Margin = new Padding(0, 0, Dp(18), 0);
        root.Controls.Add(list, 0, 0);

        var right = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 2, Margin = Padding.Empty };
        right.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        right.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        var scroll = new Panel { Dock = DockStyle.Fill, AutoScroll = true };
        form.Dock = DockStyle.Top;
        form.AutoSize = true;
        form.AutoSizeMode = AutoSizeMode.GrowAndShrink;
        form.ColumnCount = 1;
        form.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        form.Padding = new Padding(0, 0, Dp(4), 0);

        AddField(lblId, txtId, hintId);
        AddField(lblName, txtName, null);
        AddField(lblPac, txtPacUrl, hintPac);
        AddField(lblManual, txtManual, hintManual);
        AddField(lblWinHttp, txtWinHttp, hintWinHttp);
        AddField(lblDns, txtDns, hintDns);

        form.SizeChanged += (_, _) =>
        {
            int w = Math.Max(Dp(120), form.ClientSize.Width - form.Padding.Horizontal);
            foreach (var h in new[] { hintId, hintPac, hintManual, hintWinHttp, hintDns })
                h.MaximumSize = new Size(w, 0);
        };
        scroll.Controls.Add(form);
        right.Controls.Add(scroll, 0, 0);

        var testRow = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            Margin = new Padding(0, Dp(8), 0, 0),
        };
        btnTest.MinimumSize = new Size(Dp(150), Dp(32));
        btnTest.Margin = new Padding(0, 0, Dp(14), 0);
        lblStatus.Margin = new Padding(0, Dp(7), 0, 0);
        testRow.Controls.Add(btnTest);
        testRow.Controls.Add(lblStatus);
        right.Controls.Add(testRow, 0, 1);
        root.Controls.Add(right, 1, 0);

        var leftButtons = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            Margin = new Padding(0, Dp(8), Dp(18), 0),
        };
        foreach (var b in new[] { btnAdd, btnDelete })
        {
            b.MinimumSize = new Size(Dp(84), Dp(32));
            b.Margin = new Padding(0, 0, Dp(8), 0);
            leftButtons.Controls.Add(b);
        }
        root.Controls.Add(leftButtons, 0, 1);
        Controls.Add(root);

        ApplyLanguage();
        RefreshList(selectIndex: items.Count > 0 ? 0 : -1);

        list.DrawItem += DrawProfileRow;
        list.SelectedIndexChanged += (_, _) =>
        {
            if (loading) return;
            FlushLoadedIntoModel();
            LoadSelected();
        };
        foreach (var tb in new[] { txtId, txtName, txtPacUrl, txtManual, txtWinHttp, txtDns })
            tb.TextChanged += (_, _) => SaveSelectedToModel();
        btnAdd.Click += (_, _) => AddProfile();
        btnDelete.Click += (_, _) => DeleteProfile();
        btnTest.Click += async (_, _) => await TestPacAsync();
    }

    private static Item FromProfile(string id, ProxyProfile p, bool isNew)
    {
        var clone = Clone(p);
        clone.Normalize();
        return new Item { Id = id, IsNew = isNew, Profile = clone };
    }

    public void ApplyLanguage()
    {
        btnAdd.Text = Strings.Profile_Add;
        btnDelete.Text = Strings.Profile_Delete;
        btnTest.Text = Strings.Profile_TestPac;
        lblId.Text = Strings.Profile_Field_Id;
        lblName.Text = Strings.Profile_Field_Name;
        lblPac.Text = Localization.Get("Profile_Field_PacUrlFull");
        lblManual.Text = Localization.Get("Profile_Field_ManualProxy");
        lblWinHttp.Text = Strings.Profile_Field_WinHttp;
        lblDns.Text = Strings.Profile_Field_Dns;
        hintId.Text = Strings.Profile_Hint_Id;
        hintPac.Text = Localization.Get("Profile_Hint_Pac");
        hintManual.Text = Localization.Get("Profile_Hint_Manual");
        hintWinHttp.Text = Strings.Profile_Hint_WinHttp;
        hintDns.Text = Strings.Profile_Hint_Dns;
    }

    private void AddRow(Control c)
    {
        form.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        form.Controls.Add(c, 0, form.RowStyles.Count - 1);
    }

    private void AddField(Label label, Control input, Label? hint)
    {
        label.AutoSize = true;
        label.UseMnemonic = false;
        label.Margin = new Padding(0, Dp(8), 0, Dp(3));
        AddRow(label);
        input.Margin = new Padding(0);
        input.Dock = DockStyle.Fill;
        AddRow(input);
        if (hint != null)
        {
            hint.AutoSize = true;
            hint.UseMnemonic = false;
            hint.ForeColor = SystemColors.GrayText;
            hint.Margin = new Padding(0, Dp(2), 0, 0);
            AddRow(hint);
        }
    }

    private static ProxyProfile Clone(ProxyProfile p)
    {
        var c = new ProxyProfile
        {
            Name = p.Name,
            Kind = p.Kind,
            PacUrl = p.PacUrl ?? "",
            ManualProxy = p.ManualProxy ?? "",
            Endpoint = p.Endpoint ?? "",
            WinHttpProxy = p.WinHttpProxy,
            Dns = p.Dns,
            Icon = p.Icon,
            Extra = p.Extra == null ? null : new Dictionary<string, System.Text.Json.JsonElement>(p.Extra),
        };
        c.Normalize();
        return c;
    }

    private Item? Selected =>
        list.SelectedIndex >= 0 && list.SelectedIndex < items.Count ? items[list.SelectedIndex] : null;

    private void RefreshList(int selectIndex)
    {
        loading = true;
        try
        {
            list.Items.Clear();
            foreach (var it in items) list.Items.Add(it);
            list.SelectedIndex = selectIndex >= 0 && selectIndex < items.Count ? selectIndex : -1;
            _loadedIndex = -1;
        }
        finally { loading = false; }
        LoadSelected();
    }

    private void DrawProfileRow(object? sender, DrawItemEventArgs e)
    {
        if (e.Index < 0 || e.Index >= items.Count) return;
        e.DrawBackground();
        Color textColor = (e.State & DrawItemState.Selected) != 0
            ? SystemColors.HighlightText
            : list.ForeColor;
        TextRenderer.DrawText(
            e.Graphics,
            items[e.Index].ToString(),
            list.Font,
            e.Bounds,
            textColor,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter |
            TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        e.DrawFocusRectangle();
    }

    private void FlushLoadedIntoModel()
    {
        if (_loadedIndex < 0 || _loadedIndex >= items.Count) return;
        WriteFormToItem(items[_loadedIndex]);
    }

    private void SaveSelectedToModel()
    {
        if (loading || Selected is not { } it) return;
        WriteFormToItem(it);
        dirty = true;
        list.RefreshRow(list.SelectedIndex);
        ProfilesChanged?.Invoke();
    }

    private void WriteFormToItem(Item it)
    {
        if (it.IsNew) it.Id = txtId.Text.Trim();
        it.Profile.Name = txtName.Text.Trim();
        it.Profile.PacUrl = txtPacUrl.Text.Trim();
        it.Profile.ManualProxy = txtManual.Text.Trim();
        it.Profile.WinHttpProxy = NullIfEmpty(txtWinHttp.Text);
        it.Profile.Dns = NullIfEmpty(txtDns.Text);
        it.Profile.Normalize();
    }

    private void LoadSelected()
    {
        var it = Selected;
        loading = true;
        try
        {
            bool has = it != null;
            foreach (var c in new Control[] { txtId, txtName, txtPacUrl, txtManual, txtWinHttp, txtDns, btnDelete, btnTest })
                c.Enabled = has;

            txtId.Text = it?.Id ?? "";
            txtId.ReadOnly = it is { IsNew: false };
            txtName.Text = it?.Profile.Name ?? "";
            txtPacUrl.Text = it?.Profile.PacUrl ?? "";
            txtManual.Text = it?.Profile.ManualProxy ?? "";
            txtWinHttp.Text = it?.Profile.WinHttpProxy ?? "";
            txtDns.Text = it?.Profile.Dns ?? "";
            lblStatus.Text = "";
            _loadedIndex = list.SelectedIndex;
        }
        finally { loading = false; }
    }

    private static string? NullIfEmpty(string s) => string.IsNullOrWhiteSpace(s) ? null : s.Trim();

    private void AddProfile()
    {
        FlushLoadedIntoModel();
        int n = 1;
        while (items.Any(i => i.Id.Equals($"profile_{n}", StringComparison.OrdinalIgnoreCase))) n++;

        items.Add(new Item
        {
            Id = $"profile_{n}",
            IsNew = true,
            Profile = new ProxyProfile
            {
                Name = Strings.Profile_NewName,
                PacUrl = "http://",
                ManualProxy = "",
            },
        });
        dirty = true;
        RefreshList(items.Count - 1);
        txtName.Focus();
        txtName.SelectAll();
        ProfilesChanged?.Invoke();
    }

    private void DeleteProfile()
    {
        if (Selected is not { } it) return;
        var answer = MessageBox.Show(this, string.Format(Strings.Profile_DeleteConfirm, it), Strings.Profile_DeleteTitle,
            MessageBoxButtons.YesNo, MessageBoxIcon.Question);
        if (answer != DialogResult.Yes) return;

        int idx = list.SelectedIndex;
        items.Remove(it);
        dirty = true;
        _loadedIndex = -1;
        RefreshList(Math.Min(idx, items.Count - 1));
        ProfilesChanged?.Invoke();
    }

    private async Task TestPacAsync()
    {
        string url = txtPacUrl.Text.Trim();
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) || uri.Scheme is not ("http" or "https"))
        {
            SetStatus(Strings.Profile_Test_NeedUrl, Color.Firebrick);
            return;
        }

        btnTest.Enabled = false;
        SetStatus(Strings.Profile_Test_Testing, SystemColors.GrayText);
        try
        {
            using var resp = await Http.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead);
            if (!resp.IsSuccessStatusCode)
            {
                SetStatus(string.Format(Strings.Profile_Test_Http, (int)resp.StatusCode, resp.ReasonPhrase), Color.Firebrick);
                return;
            }

            await using var stream = await resp.Content.ReadAsStreamAsync();
            var buf = new byte[256 * 1024];
            int total = 0, n;
            while (total < buf.Length && (n = await stream.ReadAsync(buf.AsMemory(total, buf.Length - total))) > 0)
                total += n;
            string text = System.Text.Encoding.UTF8.GetString(buf, 0, total);

            if (text.Contains("FindProxyForURL", StringComparison.Ordinal))
                SetStatus(Strings.Profile_Test_Ok, Color.DarkGreen);
            else
                SetStatus(Strings.Profile_Test_NotPac, Color.DarkOrange);
        }
        catch (Exception ex)
        {
            SetStatus(string.Format(Strings.Profile_Test_Failed, ex is TaskCanceledException ? Strings.Profile_Test_Timeout : ex.Message), Color.Firebrick);
        }
        finally
        {
            btnTest.Enabled = Selected != null;
        }
    }

    private void SetStatus(string text, Color color)
    {
        lblStatus.ForeColor = color;
        lblStatus.Text = text;
    }

    public bool TryCommit(out Dictionary<string, ProxyProfile> profiles, out string error)
    {
        FlushLoadedIntoModel();

        profiles = new Dictionary<string, ProxyProfile>();
        error = "";

        foreach (var it in items)
        {
            it.Profile.Normalize();
            var idError = ProfileValidator.ValidateId(it.Id);
            if (idError != null) { error = $"{it}: {idError}"; return false; }

            if (profiles.Keys.Any(k => k.Equals(it.Id, StringComparison.OrdinalIgnoreCase)))
            { error = string.Format(Localization.Get("Profile_Validation_DuplicateId"), it.Id); return false; }

            var invalid = ProfileValidator.Validate(it.Profile);
            if (invalid != null) { error = $"{it}: {invalid}"; return false; }

            profiles[it.Id] = Clone(it.Profile);
        }
        return true;
    }

    public IEnumerable<(string Id, string Name)> Snapshot()
    {
        FlushLoadedIntoModel();
        return items.Select(i => (i.Id, i.ToString()));
    }
}
