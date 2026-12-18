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
    private readonly Button btnTest = new() { AutoSize = true };
    private readonly Button btnSave = new() { AutoSize = true };
    private readonly Button btnCancel = new() { AutoSize = true, DialogResult = DialogResult.Cancel };
    private readonly Label lblStatus = new() { AutoSize = true, UseMnemonic = false };
    private readonly Label hintId = new() { AutoSize = true, UseMnemonic = false };
    private readonly Label hintPac = new() { AutoSize = true, UseMnemonic = false };
    private readonly Label hintManual = new() { AutoSize = true, UseMnemonic = false };
    private readonly Label hintWinHttp = new() { AutoSize = true, UseMnemonic = false };
    private readonly Label hintDns = new() { AutoSize = true, UseMnemonic = false };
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
        ClientSize = new Size(Dp(600), Dp(470));

        txtId.Text = id;
        txtId.ReadOnly = !isNew;
        txtName.Text = profile.Name;
        txtPacUrl.Text = profile.PacUrl ?? "";
        txtManualProxy.Text = profile.ManualProxy ?? "";
        txtWinHttpProxy.Text = profile.WinHttpProxy ?? "";
        txtDns.Text = profile.Dns ?? "";

        fields.Dock = DockStyle.Top;
        fields.AutoSize = true;
        fields.AutoSizeMode = AutoSizeMode.GrowAndShrink;
        fields.ColumnCount = 2;
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, Dp(120)));
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        fields.Padding = new Padding(0, 0, Dp(4), 0);

        AddField(Strings.Profile_Field_Id, txtId, hintId);
        AddField(Strings.Profile_Field_Name, txtName, null);
        AddField(Localization.Get("Profile_Field_PacUrlFull"), txtPacUrl, hintPac);
        AddField(Localization.Get("Profile_Field_ManualProxy"), txtManualProxy, hintManual);
        AddField(Strings.Profile_Field_WinHttp, txtWinHttpProxy, hintWinHttp);
        AddField(Strings.Profile_Field_Dns, txtDns, hintDns);

        var testArea = new FlowLayoutPanel
        {
            AutoSize = true,
            Dock = DockStyle.Fill,
            FlowDirection = FlowDirection.TopDown,
            WrapContents = false,
            Margin = Padding.Empty,
        };
        btnTest.Text = Strings.Profile_TestPac;
        btnTest.MinimumSize = new Size(Dp(120), 0);
        btnTest.Margin = new Padding(0, Dp(4), 0, Dp(2));
        lblStatus.MaximumSize = new Size(Dp(440), 0);
        lblStatus.Margin = new Padding(0);
        testArea.Controls.Add(btnTest);
        testArea.Controls.Add(lblStatus);
        AddControlRow(testArea);

        var scroll = new Panel { Dock = DockStyle.Fill, AutoScroll = true };
        scroll.Controls.Add(fields);
        scroll.SizeChanged += (_, _) =>
        {
            fields.Width = Math.Max(Dp(300), scroll.ClientSize.Width - Dp(4));
            int hintWidth = Math.Max(Dp(120), fields.ClientSize.Width - Dp(130));
            foreach (var hint in new[] { hintId, hintPac, hintManual, hintWinHttp, hintDns })
                hint.MaximumSize = new Size(hintWidth, 0);
        };

        btnSave.Text = Strings.Button_Save;
        btnCancel.Text = Strings.Button_Cancel;
        btnSave.Click += (_, _) => SaveProfile();
        btnTest.Click += async (_, _) => await TestPacAsync();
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

        var footer = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.RightToLeft,
            WrapContents = false,
            Margin = new Padding(0, Dp(4), 0, 0),
        };
        btnSave.Margin = new Padding(Dp(8), 0, 0, 0);
        btnCancel.Margin = new Padding(0);
        footer.Controls.Add(btnSave);
        footer.Controls.Add(btnCancel);

        var root = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 2,
            Padding = new Padding(Dp(12)),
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

    private void AddField(string labelText, TextBox input, Label? hint)
    {
        var label = new Label
        {
            Text = labelText,
            AutoSize = false,
            UseMnemonic = false,
            TextAlign = ContentAlignment.MiddleLeft,
            Dock = DockStyle.Fill,
            Margin = new Padding(0, Dp(4), Dp(8), Dp(4)),
        };
        input.Dock = DockStyle.Fill;
        input.Margin = new Padding(0, Dp(4), 0, Dp(4));
        int row = AddRow();
        fields.Controls.Add(label, 0, row);
        fields.Controls.Add(input, 1, row);

        if (hint == null)
            return;

        hint.ForeColor = SystemColors.GrayText;
        hint.Margin = new Padding(0, Dp(1), 0, 0);
        row = AddRow();
        fields.Controls.Add(new Panel { Margin = Padding.Empty }, 0, row);
        fields.Controls.Add(hint, 1, row);
    }

    private void AddControlRow(Control control)
    {
        int row = AddRow();
        fields.Controls.Add(new Panel { Margin = Padding.Empty }, 0, row);
        fields.Controls.Add(control, 1, row);
    }

    private int AddRow()
    {
        int row = fields.RowCount++;
        fields.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        return row;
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
