using Shared.Lang;
using Shared.Utils;

/// <summary>Shown while the DNS leak check runs; closing it or pressing Cancel stops the check.</summary>
internal sealed class DnsLeakProgressDialog : Form
{
    private readonly Action onCancel;

    /// <summary>Set before closing the dialog programmatically so that it does not count as a cancel.</summary>
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public bool Finished { get; set; }

    public DnsLeakProgressDialog(Action onCancel)
    {
        this.onCancel = onCancel;
        Text = Localization.Get("DnsLeak_Title");
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = false;
        TopMost = true;
        AutoScaleMode = AutoScaleMode.Dpi;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;

        var root = new TableLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 1,
            RowCount = 3,
            Padding = new Padding(20, 16, 20, 16),
            Dock = DockStyle.Fill,
            TabIndex = 0,
        };
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        var label = new Label
        {
            Text = Localization.Get("DnsLeak_Running"),
            AutoSize = true,
            MaximumSize = new Size(400, 0),
            Margin = new Padding(0, 0, 0, 12),
            TabIndex = 0,
        };
        var bar = new ProgressBar
        {
            Style = ProgressBarStyle.Marquee,
            Width = 400,
            Height = 18,
            Margin = new Padding(0, 0, 0, 16),
            Anchor = AnchorStyles.Left | AnchorStyles.Right,
            TabIndex = 1,
        };
        var cancel = new Button
        {
            Text = Localization.Get("Button_Cancel"),
            AutoSize = true,
            MinimumSize = new Size(100, 0),
            DialogResult = DialogResult.Cancel,
            Margin = new Padding(0),
            Anchor = AnchorStyles.Right,
            TabIndex = 0,
        };
        var buttonRow = new FlowLayoutPanel
        {
            AutoSize = true,
            FlowDirection = FlowDirection.RightToLeft,
            Dock = DockStyle.Fill,
            WrapContents = false,
            Margin = new Padding(0),
            TabIndex = 0,
        };
        buttonRow.Controls.Add(cancel);

        root.Controls.Add(label, 0, 0);
        root.Controls.Add(bar, 0, 1);
        buttonRow.TabIndex = 2;
        root.Controls.Add(buttonRow, 0, 2);
        // Stretch the progress bar to the panel width
        root.SetColumnSpan(bar, 1);
        bar.Dock = DockStyle.Top;

        Controls.Add(root);
        AcceptButton = cancel;
        CancelButton = cancel;
        UiFont.ApplyTo(this);

        // Ensure a comfortable minimum client size after AutoSize
        MinimumSize = new Size(360, 0);

        FormClosed += (_, _) =>
        {
            if (!Finished) this.onCancel();
        };
    }
}
