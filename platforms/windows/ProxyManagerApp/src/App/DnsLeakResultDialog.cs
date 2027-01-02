using Shared.Lang;
using Shared.Utils;

internal sealed class DnsLeakResultDialog : Form
{
    public DnsLeakResultDialog(DnsLeakChecker.Result result)
    {
        Text = Localization.Get("DnsLeak_Title");
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.Sizable;
        MaximizeBox = true;
        MinimizeBox = false;
        ShowInTaskbar = false;
        ClientSize = new Size(760, 560);
        MinimumSize = new Size(680, 480);

        bool isError = !result.Ran;
        Color accent = isError
            ? Color.FromArgb(180, 110, 0)
            : result.PossibleLeak ? Color.FromArgb(180, 35, 35) : Color.FromArgb(0, 120, 60);
        Color background = isError
            ? Color.FromArgb(255, 247, 224)
            : result.PossibleLeak ? Color.FromArgb(255, 235, 235) : Color.FromArgb(230, 247, 237);
        string title = isError
            ? Localization.Get("DnsLeak_FailedTitle")
            : result.PossibleLeak
                ? Localization.Get("DnsLeak_LeakTitle")
                : Localization.Get("DnsLeak_ClearTitle");

        var root = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            Padding = new Padding(18),
            ColumnCount = 1,
            RowCount = 3,
        };
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 72));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        var banner = new Panel
        {
            Dock = DockStyle.Fill,
            BackColor = background,
            Padding = new Padding(14, 8, 12, 8),
            TabIndex = 0,
        };
        var statusIcon = new Label
        {
            Dock = DockStyle.Left,
            Width = 42,
            Text = isError ? "!" : result.PossibleLeak ? "!" : "✓",
            TextAlign = ContentAlignment.MiddleCenter,
            ForeColor = accent,
            Font = new Font(SystemFonts.DefaultFont.FontFamily, 22, FontStyle.Bold),
        };
        var statusTitle = new Label
        {
            Dock = DockStyle.Fill,
            Text = title,
            TextAlign = ContentAlignment.MiddleLeft,
            ForeColor = accent,
            Font = new Font(SystemFonts.DefaultFont.FontFamily, 15, FontStyle.Bold),
        };
        banner.Controls.Add(statusTitle);
        banner.Controls.Add(statusIcon);
        root.Controls.Add(banner, 0, 0);

        var details = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            Padding = new Padding(0, 14, 0, 12),
            ColumnCount = 1,
            RowCount = 3,
            TabIndex = 1,
        };
        details.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        details.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        details.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        details.Controls.Add(new Label
        {
            AutoSize = true,
            Text = result.Summary,
            Font = new Font(SystemFonts.DefaultFont, FontStyle.Bold),
            MaximumSize = new Size(680, 0),
            Margin = new Padding(0, 0, 0, 12),
        }, 0, 0);

        var blacklist = new Label
        {
            AutoSize = true,
            Text = $"{Localization.Get("DnsLeak_Blacklist")}: {result.BlacklistUsed}",
            MaximumSize = new Size(680, 0),
            Margin = new Padding(0, 0, 0, 10),
        };
        details.Controls.Add(blacklist, 0, 1);

        var detailText = new TextBox
        {
            Dock = DockStyle.Fill,
            Text = result.Detail,
            Multiline = true,
            ReadOnly = true,
            ScrollBars = ScrollBars.Vertical,
            WordWrap = true,
            BorderStyle = BorderStyle.None,
            BackColor = SystemColors.Window,
            TabIndex = 0,
        };
        var detailContainer = new Panel
        {
            Dock = DockStyle.Fill,
            BorderStyle = BorderStyle.FixedSingle,
            BackColor = SystemColors.Window,
            TabIndex = 0,
        };
        detailContainer.Controls.Add(detailText);
        details.Controls.Add(detailContainer, 0, 2);
        root.Controls.Add(details, 0, 1);

        var buttons = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.RightToLeft,
            WrapContents = false,
            TabIndex = 2,
        };
        var close = new Button
        {
            AutoSize = true,
            Text = Localization.Get("DnsLeak_Close"),
            DialogResult = DialogResult.Cancel,
            TabIndex = 1,
        };
        var openTest = new Button
        {
            AutoSize = true,
            Text = Localization.Get("DnsLeak_OpenInteractive"),
            TabIndex = 0,
        };
        openTest.Click += (_, _) =>
        {
            DnsLeakChecker.OpenInteractiveTest();
            DialogResult = DialogResult.OK;
            Close();
        };
        buttons.Controls.Add(close);
        buttons.Controls.Add(openTest);
        root.Controls.Add(buttons, 0, 2);

        Controls.Add(root);
        AcceptButton = close;
        CancelButton = close;
        UiFont.ApplyTo(this);
    }
}
