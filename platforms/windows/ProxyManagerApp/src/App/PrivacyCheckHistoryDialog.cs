using System.ComponentModel;
using Shared.Lang;
using Shared.Utils;

internal sealed class PrivacyCheckHistoryDialog : Form
{
    private readonly ComboBox typeFilter = Filter(Localization.Get("Privacy_AllTypes"), Localization.Get("Privacy_DnsLeak"), Localization.Get("Privacy_WebRTC"));
    private readonly ComboBox sourceFilter = Filter(Localization.Get("Privacy_AllSources"), Localization.Get("Privacy_Manual"), Localization.Get("Privacy_Automatic"));
    private readonly ComboBox resultFilter = Filter(Localization.Get("Privacy_AllResults"), Localization.Get("Privacy_Passed"), Localization.Get("Privacy_Failed"), Localization.Get("Privacy_Error"));
    private readonly ComboBox dateFilter = Filter(Localization.Get("Privacy_AllTime"), Localization.Get("Privacy_Last24Hours"), Localization.Get("Privacy_Last7Days"), Localization.Get("Privacy_Last30Days"), Localization.Get("Privacy_CustomRange"));
    private readonly DateTimePicker fromDate = new() { Format = DateTimePickerFormat.Short, Width = 110, Value = DateTime.Today.AddDays(-7) };
    private readonly DateTimePicker toDate = new() { Format = DateTimePickerFormat.Short, Width = 110, Value = DateTime.Today };
    private readonly FlowLayoutPanel dateRangePanel = new() { AutoSize = true, WrapContents = false, Visible = false };
    private readonly DataGridView grid = new();
    private readonly Label countLabel = new() { AutoSize = true, ForeColor = SystemColors.GrayText };
    private readonly Button clearFilters = new() { Text = Localization.Get("Privacy_ClearFilters"), AutoSize = true, Visible = false };
    private readonly BindingSource binding = new();

    private static ComboBox Filter(params string[] items)
    {
        var combo = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 132 };
        combo.Items.AddRange(items);
        combo.SelectedIndex = 0;
        return combo;
    }

    public PrivacyCheckHistoryDialog()
    {
        Text = Localization.Get("Privacy_HistoryTitle");
        StartPosition = FormStartPosition.CenterParent;
        MinimumSize = new Size(720, 420);
        ClientSize = new Size(900, 580);
        AutoScaleMode = AutoScaleMode.Dpi;

        var filters = new FlowLayoutPanel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            WrapContents = true,
            Padding = new Padding(0, 0, 0, 8),
        };
        AddFilter(filters, Localization.Get("Privacy_CheckType"), typeFilter);
        AddFilter(filters, Localization.Get("Privacy_Source"), sourceFilter);
        AddFilter(filters, Localization.Get("Privacy_Result"), resultFilter);
        AddFilter(filters, Localization.Get("Privacy_DateTime"), dateFilter);
        dateRangePanel.Controls.Add(new Label { Text = Localization.Get("Privacy_From"), AutoSize = true, Margin = new Padding(0, 7, 4, 0) });
        dateRangePanel.Controls.Add(fromDate);
        dateRangePanel.Controls.Add(new Label { Text = Localization.Get("Privacy_To"), AutoSize = true, Margin = new Padding(8, 7, 4, 0) });
        dateRangePanel.Controls.Add(toDate);
        filters.Controls.Add(dateRangePanel);

        grid.Dock = DockStyle.Fill;
        grid.ReadOnly = true;
        grid.AllowUserToAddRows = false;
        grid.AllowUserToDeleteRows = false;
        grid.AllowUserToResizeRows = false;
        grid.AutoGenerateColumns = false;
        grid.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
        grid.MultiSelect = false;
        grid.RowHeadersVisible = false;
        grid.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
        grid.Columns.Add(new DataGridViewTextBoxColumn { HeaderText = Localization.Get("Privacy_CheckType"), DataPropertyName = "TypeLabel", FillWeight = 22 });
        grid.Columns.Add(new DataGridViewTextBoxColumn { HeaderText = Localization.Get("Privacy_Source"), DataPropertyName = "SourceLabel", FillWeight = 18 });
        grid.Columns.Add(new DataGridViewTextBoxColumn { HeaderText = Localization.Get("Privacy_DateTime"), DataPropertyName = "LocalTime", FillWeight = 32 });
        grid.Columns.Add(new DataGridViewTextBoxColumn { HeaderText = Localization.Get("Privacy_Result"), DataPropertyName = "ResultLabel", FillWeight = 18 });
        grid.CellDoubleClick += (_, e) => ShowDetails(e.RowIndex);

        var footer = new TableLayoutPanel { Dock = DockStyle.Bottom, Height = 56, ColumnCount = 2, Padding = new Padding(8, 10, 8, 10) };
        footer.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        footer.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        var close = new Button { Text = Localization.Get("Privacy_Close"), DialogResult = DialogResult.Cancel, AutoSize = true };
        var actions = new FlowLayoutPanel { AutoSize = true, WrapContents = false, FlowDirection = FlowDirection.LeftToRight };
        actions.Controls.Add(clearFilters);
        actions.Controls.Add(close);
        footer.Controls.Add(countLabel, 0, 0);
        footer.Controls.Add(actions, 1, 0);
        clearFilters.Click += (_, _) =>
        {
            typeFilter.SelectedIndex = 0;
            sourceFilter.SelectedIndex = 0;
            resultFilter.SelectedIndex = 0;
            dateFilter.SelectedIndex = 0;
        };
        Controls.Add(grid);
        Controls.Add(footer);
        Controls.Add(filters);
        CancelButton = close;

        foreach (var combo in new[] { typeFilter, sourceFilter, resultFilter, dateFilter })
            combo.SelectedIndexChanged += (_, _) => RefreshRows();
        fromDate.ValueChanged += (_, _) => RefreshRows();
        toDate.ValueChanged += (_, _) => RefreshRows();
        PrivacyCheckHistory.Changed += OnHistoryChanged;
        FormClosed += (_, _) => PrivacyCheckHistory.Changed -= OnHistoryChanged;
        UiFont.ApplyTo(this);
        RefreshRows();
    }

    private static void AddFilter(Control parent, string label, ComboBox combo)
    {
        var panel = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0, 0, 12, 0) };
        panel.Controls.Add(new Label { Text = label, AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(0, 7, 5, 0) });
        panel.Controls.Add(combo);
        parent.Controls.Add(panel);
    }

    private void OnHistoryChanged()
    {
        if (IsDisposed || !IsHandleCreated) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(RefreshRows)); } catch { }
            return;
        }
        RefreshRows();
    }

    private void RefreshRows()
    {
        if (IsDisposed) return;
        dateRangePanel.Visible = dateFilter.SelectedIndex == 4;
        DateTime? cutoff = dateFilter.SelectedIndex switch
        {
            1 => DateTime.UtcNow.AddHours(-24),
            2 => DateTime.UtcNow.AddDays(-7),
            3 => DateTime.UtcNow.AddDays(-30),
            _ => null,
        };
        var rows = PrivacyCheckHistory.Records
            .Where(r => typeFilter.SelectedIndex == 0 || r.CheckType == (typeFilter.SelectedIndex == 1 ? "dns_leak" : "webrtc"))
            .Where(r => sourceFilter.SelectedIndex == 0 || r.TriggerSource == (sourceFilter.SelectedIndex == 1 ? "manual" : "automatic"))
            .Where(r => resultFilter.SelectedIndex == 0 || r.Result == (resultFilter.SelectedIndex switch
            {
                1 => "passed",
                2 => "failed",
                _ => "error",
            }))
            .Where(r => cutoff == null || r.CompletedAtUtc >= cutoff.Value)
            .Where(r => dateFilter.SelectedIndex != 4 ||
                (r.CompletedAtUtc.ToLocalTime() >= fromDate.Value.Date
                 && r.CompletedAtUtc.ToLocalTime() < toDate.Value.Date.AddDays(1)))
            .Select(r => new HistoryRow(r))
            .ToList();
        binding.DataSource = new BindingList<HistoryRow>(rows);
        grid.DataSource = binding;
        countLabel.Text = rows.Count == 0
            ? (PrivacyCheckHistory.Records.Count == 0
                ? Localization.Get("Privacy_NoRecords")
                : Localization.Get("Privacy_NoMatches"))
            : string.Format(Localization.Get("Privacy_ShowingRecords"), rows.Count);
        clearFilters.Visible = rows.Count == 0 && PrivacyCheckHistory.Records.Count > 0;
    }

    private void ShowDetails(int rowIndex)
    {
        if (rowIndex < 0 || rowIndex >= grid.Rows.Count || grid.Rows[rowIndex].DataBoundItem is not HistoryRow row)
            return;
        var record = row.Record;
        string text = $"{Localization.Get("Privacy_CheckType")}: {row.TypeLabel}\n{Localization.Get("Privacy_Source")}: {row.SourceLabel}\n{Localization.Get("Privacy_Result")}: {row.ResultLabel}\n"
            + $"{Localization.Get("Privacy_Completed")}: {record.CompletedAtUtc.ToLocalTime():yyyy-MM-dd HH:mm:ss}\n"
            + $"{Localization.Get("Privacy_Duration")}: {(record.DurationMs.HasValue ? record.DurationMs + " ms" : "—")}\n\n"
            + record.Summary + (string.IsNullOrWhiteSpace(record.Details) ? "" : "\n\n" + record.Details);
        MessageBox.Show(this, text, Localization.Get("Privacy_DetailsTitle"), MessageBoxButtons.OK, MessageBoxIcon.Information);
    }

    private sealed class HistoryRow
    {
        public PrivacyCheckRecord Record { get; }
        public string TypeLabel => Record.CheckType == "dns_leak" ? Localization.Get("Privacy_DnsLeak") : Localization.Get("Privacy_WebRTC");
        public string SourceLabel => Record.TriggerSource == "manual" ? Localization.Get("Privacy_Manual") : Localization.Get("Privacy_Automatic");
        public string ResultLabel => Record.Result switch
        {
            "passed" => Localization.Get("Privacy_Passed"),
            "failed" => Localization.Get("Privacy_Failed"),
            _ => Localization.Get("Privacy_Error"),
        };
        public string LocalTime => Record.CompletedAtUtc.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss");
        public HistoryRow(PrivacyCheckRecord record) => Record = record;
    }
}
