using Shared.Lang;
using Shared.Utils;

/// <summary>Shown while the DNS leak check runs; closing it or pressing Cancel stops the check.</summary>
internal sealed class DnsLeakProgressDialog : Form
{
    private readonly Action onCancel;

    /// <summary>Set before closing the dialog programmatically so that it does not count as a cancel.</summary>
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
        ClientSize = new Size(360, 112);

        var label = new Label
        {
            Text = Localization.Get("DnsLeak_Running"),
            AutoSize = false,
            Left = 16, Top = 14, Width = 328, Height = 22,
        };
        var bar = new ProgressBar
        {
            Style = ProgressBarStyle.Marquee,
            Left = 16, Top = 42, Width = 328, Height = 14,
        };
        var cancel = new Button
        {
            Text = Localization.Get("Button_Cancel"),
            Left = 244, Top = 72, Width = 100, Height = 28,
            DialogResult = DialogResult.Cancel,
        };
        Controls.AddRange(new Control[] { label, bar, cancel });
        CancelButton = cancel;
        UiFont.ApplyTo(this);

        FormClosed += (_, _) =>
        {
            if (!Finished) this.onCancel();
        };
    }
}
