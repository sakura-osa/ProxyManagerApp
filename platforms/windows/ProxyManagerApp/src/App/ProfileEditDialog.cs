using Shared.Lang;
using Shared.Settings;
using Shared.Utils;

internal sealed class ProfileEditDialog : Form
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(4) };

    private readonly ProxyProfile originalProfile;
    private readonly Func<string, string?> validateId;
    private readonly TableLayoutPanel fields = new();
    private readonly TextBox txtId = new();
    private readonly TextBox txtName = new();
    private readonly TextBox txtPacUrl = new();
    private readonly TextBox txtManualProxy = new();
    private readonly TextBox txtWinHttpProxy = new();
    private readonly TextBox txtDns = new();
    private readonly CheckBox chkPacEnabled = new() { AutoSize = true };
    private readonly CheckBox chkManualEnabled = new() { AutoSize = true };
    private readonly Button btnTest = new() { AutoSize = true };
    private readonly TextBox txtEvalUrl = new();
    private readonly Button btnEval = new() { AutoSize = true };
    private readonly Label lblEval = new() { AutoSize = true, UseMnemonic = false, MaximumSize = new Size(420, 0) };
    private bool evaluating;
    private readonly Button btnSave = new() { AutoSize = true };
    private readonly Button btnCancel = new() { AutoSize = true, DialogResult = DialogResult.Cancel };
    private readonly Label lblStatus = new() { AutoSize = true, UseMnemonic = false };
    private int nextFieldTabIndex;
    private string? automaticWinHttp;
    private string? automaticDns;
    private bool testingPac;

    public string ProfileId { get; private set; } = "";
    public ProxyProfile Profile { get; private set; } = new();

    private int Dp(int logical) => LogicalToDeviceUnits(logical);

    public ProfileEditDialog(string id, ProxyProfile profile, bool isNew, Func<string, string?> validateId)
    {
        this.originalProfile = ProfilesEditor.Clone(profile);
        this.validateId = validateId;

        Text = Localization.Get(isNew ? "Profile_AddTitle" : "Profile_EditTitle");
        FormBorderStyle = FormBorderStyle.FixedDialog;
        StartPosition = FormStartPosition.CenterParent;
        ShowInTaskbar = false;
        MinimizeBox = false;
        MaximizeBox = false;
        AutoScaleMode = AutoScaleMode.Dpi;
        // Slightly taller so fields + actions fit without cramped spacing.
        ClientSize = new Size(Dp(560), Dp(400));

        txtId.Text = id;
        txtId.ReadOnly = !isNew;
        txtName.Text = profile.Name;
        txtPacUrl.Text = profile.PacUrl ?? "";
        txtManualProxy.Text = profile.ManualProxy ?? "";
        txtWinHttpProxy.Text = profile.WinHttpProxy ?? "";
        txtDns.Text = profile.Dns ?? "";
        // Per-mode Enabled checkboxes. Overall Profile.Enabled is the table column:
        // when false, both modes are forced off and the checkboxes are disabled.
        bool masterOn = profile.Enabled;
        chkPacEnabled.Text = Localization.Get("Profile_Mode_Enabled");
        chkManualEnabled.Text = Localization.Get("Profile_Mode_Enabled");
        if (masterOn)
        {
            chkPacEnabled.Checked = profile.PacEnabled;
            chkManualEnabled.Checked = profile.ManualEnabled;
            chkPacEnabled.Enabled = true;
            chkManualEnabled.Enabled = true;
        }
        else
        {
            chkPacEnabled.Checked = false;
            chkManualEnabled.Checked = false;
            chkPacEnabled.Enabled = false;
            chkManualEnabled.Enabled = false;
        }

        // Match Settings dialog InnerGrid: label column + expanding field column.
        fields.Dock = DockStyle.Top;
        fields.AutoSize = true;
        fields.AutoSizeMode = AutoSizeMode.GrowAndShrink;
        fields.TabIndex = 0;
        fields.ColumnCount = 2;
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, Dp(140)));
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        fields.Padding = Padding.Empty;
        fields.Margin = Padding.Empty;

        AddField(Strings.Profile_Field_Id, txtId);
        AddField(Strings.Profile_Field_Name, txtName);
        AddFieldWithTrailingCheck(Localization.Get("Profile_Field_PacUrlFull"), txtPacUrl, chkPacEnabled);
        AddFieldWithTrailingCheck(Localization.Get("Profile_Field_ManualProxy"), txtManualProxy, chkManualEnabled);
        AddField(Strings.Profile_Field_WinHttp, txtWinHttpProxy);
        AddField(Strings.Profile_Field_Dns, txtDns);
        AddField(Localization.Get("Pac_Eval_Section"), txtEvalUrl);

        var testArea = new FlowLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Dock = DockStyle.Fill,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = true,
            Margin = Padding.Empty,
            Padding = Padding.Empty,
        };
        btnTest.Text = Strings.Profile_TestPac;
        btnEval.Text = Localization.Get("Pac_Eval_Button");
        btnTest.TabIndex = 0;
        btnEval.TabIndex = 1;
        btnTest.MinimumSize = new Size(Dp(96), Dp(UiFont.StandardButtonHeight));
        btnEval.MinimumSize = new Size(Dp(96), Dp(UiFont.StandardButtonHeight));
        btnTest.Margin = new Padding(0, 0, Dp(8), 0);
        btnEval.Margin = Padding.Empty;
        lblStatus.MaximumSize = new Size(Dp(480), 0);
        lblStatus.AutoSize = true;
        lblStatus.Margin = new Padding(0, Dp(4), 0, 0);
        testArea.Controls.Add(btnTest);
        testArea.Controls.Add(btnEval);
        AddControlRow(testArea);
        // Status on its own row so long evaluate results can wrap fully
        AddControlRow(lblStatus);

        var scroll = new Panel
        {
            Dock = DockStyle.Fill,
            AutoScroll = true,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
            TabIndex = 0,
        };
        scroll.Controls.Add(fields);
        scroll.SizeChanged += (_, _) =>
        {
            // Full client width — no extra inset beyond dialog edge padding.
            fields.Width = Math.Max(Dp(300), scroll.ClientSize.Width);
        };

        btnSave.Text = Strings.Button_Save;
        btnCancel.Text = Strings.Button_Cancel;
        btnSave.AutoSize = false;
        btnCancel.AutoSize = false;
        btnSave.Size = new Size(Dp(96), Dp(UiFont.StandardButtonHeight));
        btnCancel.Size = new Size(Dp(96), Dp(UiFont.StandardButtonHeight));
        btnSave.Click += (_, _) => SaveProfile();
        btnCancel.Click += (_, _) => Close();
        btnTest.Click += async (_, _) => await TestPacAsync();
        btnEval.Click += async (_, _) => await EvaluateUrlAsync();
        txtPacUrl.TextChanged += (_, _) =>
        {
            SetStatus("", SystemColors.GrayText);
            UpdateTestButton();
        };
        txtManualProxy.TextChanged += (_, _) => UpdateManualProxyDefaults();
        txtWinHttpProxy.TextChanged += (_, _) => MarkAsCustom(txtWinHttpProxy, ref automaticWinHttp);
        txtDns.TextChanged += (_, _) => MarkAsCustom(txtDns, ref automaticDns);
        UpdateManualProxyDefaults();
        UpdateTestButton();
        // Default evaluate URL + auto-run when PAC URL is present
        if (string.IsNullOrWhiteSpace(txtEvalUrl.Text))
            txtEvalUrl.Text = "https://www.google.com/";
        Shown += async (_, _) =>
        {
            if (!string.IsNullOrWhiteSpace(txtPacUrl.Text))
                await EvaluateUrlAsync();
        };

        // Footer matches Settings dialog: right-aligned Save/Cancel, consistent sizes.
        var footer = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.RightToLeft,
            WrapContents = false,
            Margin = Padding.Empty,
            Padding = new Padding(0, Dp(8), 0, 0),
            TabIndex = 1,
        };
        btnSave.TabIndex = 0;
        btnCancel.TabIndex = 1;
        btnSave.Margin = new Padding(Dp(8), 0, 0, 0);
        btnCancel.Margin = Padding.Empty;
        footer.Controls.Add(btnSave);
        footer.Controls.Add(btnCancel);

        // Outer edge padding matches Settings tab content pad (12).
        var root = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 2,
            Padding = new Padding(Dp(12)),
            Margin = Padding.Empty,
        };
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.Controls.Add(scroll, 0, 0);
        root.Controls.Add(footer, 0, 1);
        Controls.Add(root);

        AcceptButton = btnSave;
        CancelButton = btnCancel;
        UiFont.ApplyTo(this);
    }

    private void AddField(string labelText, TextBox input)
    {
        // Same margins as SettingsDialog.AddLabeled.
        var label = new Label
        {
            Text = labelText,
            AutoSize = false,
            UseMnemonic = false,
            TabIndex = nextFieldTabIndex++,
            TextAlign = ContentAlignment.MiddleLeft,
            Dock = DockStyle.Fill,
            Margin = new Padding(0, Dp(4), Dp(8), Dp(4)),
            Height = Dp(24),
        };
        input.Dock = DockStyle.Fill;
        input.TabIndex = nextFieldTabIndex++;
        input.Margin = new Padding(0, Dp(4), 0, Dp(4));
        int row = AddRow();
        fields.Controls.Add(label, 0, row);
        fields.Controls.Add(input, 1, row);
    }

    /// <summary>
    /// Label | [text box expanding] [Enable checkbox] — for PAC URL and Manual proxy rows.
    /// </summary>
    private void AddFieldWithTrailingCheck(string labelText, TextBox input, CheckBox trailing)
    {
        var label = new Label
        {
            Text = labelText,
            AutoSize = false,
            UseMnemonic = false,
            TabIndex = nextFieldTabIndex++,
            TextAlign = ContentAlignment.MiddleLeft,
            Dock = DockStyle.Fill,
            Margin = new Padding(0, Dp(4), Dp(8), Dp(4)),
            Height = Dp(24),
        };
        var rowHost = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 2,
            Margin = new Padding(0, Dp(4), 0, Dp(4)),
            Padding = Padding.Empty,
            TabIndex = nextFieldTabIndex++,
        };
        rowHost.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        rowHost.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        input.Dock = DockStyle.Fill;
        input.TabIndex = 0;
        input.Margin = new Padding(0, 0, Dp(8), 0);
        trailing.TabIndex = 1;
        trailing.Margin = new Padding(0, Dp(2), 0, 0);
        trailing.Anchor = AnchorStyles.Left;
        rowHost.Controls.Add(input, 0, 0);
        rowHost.Controls.Add(trailing, 1, 0);
        int row = AddRow();
        fields.Controls.Add(label, 0, row);
        fields.Controls.Add(rowHost, 1, row);
    }

    private void AddControlRow(Control control)
    {
        int row = AddRow();
        control.TabIndex = nextFieldTabIndex++;
        control.Margin = new Padding(0, Dp(4), 0, Dp(4));
        fields.Controls.Add(new Panel { Margin = Padding.Empty, TabIndex = nextFieldTabIndex++ }, 0, row);
        fields.Controls.Add(control, 1, row);
    }

    private int AddRow()
    {
        fields.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        return fields.RowCount++;
    }

    private void SaveProfile()
    {
        string id = txtId.Text.Trim();
        if (validateId(id) is { } idError)
        {
            MessageBox.Show(this, idError, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            txtId.Focus();
            return;
        }

        var updated = ProfilesEditor.Clone(originalProfile);
        updated.Name = txtName.Text.Trim();
        updated.PacUrl = txtPacUrl.Text.Trim();
        updated.ManualProxy = txtManualProxy.Text.Trim();
        updated.WinHttpProxy = NullIfEmpty(txtWinHttpProxy.Text);
        updated.Dns = NullIfEmpty(txtDns.Text);
        updated.PacEnabled = chkPacEnabled.Checked;
        updated.ManualEnabled = chkManualEnabled.Checked;
        // Overall Enabled follows the modes: any mode on → on; both off → off.
        updated.Enabled = updated.PacEnabled || updated.ManualEnabled;
        updated.Normalize();

        if (ProfileValidator.Validate(updated) is { } profileError)
        {
            MessageBox.Show(this, profileError, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }

        ProfileId = id;
        Profile = updated;
        DialogResult = DialogResult.OK;
        Close();
    }

    private async Task EvaluateUrlAsync()
    {
        evaluating = true;
        btnEval.Enabled = false;
        SetStatus(Localization.Get("Pac_Eval_Running"), Color.Gray);
        try
        {
            var (ok, message) = await PacEvaluate.EvaluateAsync(txtPacUrl.Text, txtEvalUrl.Text);
            SetStatus(message, ok ? Color.DarkGreen : Color.Firebrick);
        }
        finally
        {
            evaluating = false;
            if (!IsDisposed)
            {
                btnEval.Enabled = !string.IsNullOrWhiteSpace(txtPacUrl.Text);
                UpdateTestButton();
            }
        }
    }

    private async Task TestPacAsync()
    {
        string url = txtPacUrl.Text.Trim();
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)
            || uri.Scheme is not ("http" or "https")
            || string.IsNullOrWhiteSpace(uri.Host))
        {
            SetStatus(Strings.Profile_Test_NeedUrl, Color.Firebrick);
            return;
        }

        testingPac = true;
        UpdateTestButton();
        SetStatus(Strings.Profile_Test_Testing, SystemColors.GrayText);
        try
        {
            using var response = await Http.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead);
            if (!response.IsSuccessStatusCode)
            {
                SetStatus(
                    string.Format(Strings.Profile_Test_Http, (int)response.StatusCode, response.ReasonPhrase),
                    Color.Firebrick);
                return;
            }

            await using var stream = await response.Content.ReadAsStreamAsync();
            var buffer = new byte[256 * 1024];
            int total = 0, read;
            while (total < buffer.Length
                   && (read = await stream.ReadAsync(buffer.AsMemory(total, buffer.Length - total))) > 0)
                total += read;
            string content = System.Text.Encoding.UTF8.GetString(buffer, 0, total);
            bool looksLikePac = content.Contains("FindProxyForURL", StringComparison.Ordinal);

            SetStatus(
                looksLikePac ? Strings.Profile_Test_Ok : Strings.Profile_Test_NotPac,
                looksLikePac ? Color.DarkGreen : Color.DarkOrange);
        }
        catch (Exception ex)
        {
            SetStatus(
                string.Format(
                    Strings.Profile_Test_Failed,
                    ex is TaskCanceledException ? Strings.Profile_Test_Timeout : ex.Message),
                Color.Firebrick);
        }
        finally
        {
            testingPac = false;
            if (!IsDisposed)
                UpdateTestButton();
        }
    }

    private void UpdateTestButton() =>
        btnTest.Enabled = !testingPac && !string.IsNullOrWhiteSpace(txtPacUrl.Text);

    private void UpdateManualProxyDefaults()
    {
        var defaults = ProfileValidator.GetManualProxyDefaults(txtManualProxy.Text);
        UpdateAutomaticDefault(txtWinHttpProxy, ref automaticWinHttp, defaults.WinHttpProxy);
        UpdateAutomaticDefault(txtDns, ref automaticDns, defaults.Dns);
    }

    private static void UpdateAutomaticDefault(TextBox input, ref string? automaticValue, string? nextValue)
    {
        string current = input.Text.Trim();
        bool followsDefault = string.IsNullOrEmpty(current)
                              || automaticValue != null
                              && current.Equals(automaticValue, StringComparison.OrdinalIgnoreCase);
        if (!followsDefault)
        {
            automaticValue = null;
            return;
        }

        automaticValue = nextValue;
        string nextText = nextValue ?? "";
        if (!input.Text.Equals(nextText, StringComparison.Ordinal))
            input.Text = nextText;
    }

    private static void MarkAsCustom(TextBox input, ref string? automaticValue)
    {
        if (automaticValue != null
            && !input.Text.Trim().Equals(automaticValue, StringComparison.OrdinalIgnoreCase))
            automaticValue = null;
    }

    private void SetStatus(string text, Color color)
    {
        if (IsDisposed)
            return;
        lblStatus.ForeColor = color;
        lblStatus.Text = text;
    }

    private static string? NullIfEmpty(string value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}
