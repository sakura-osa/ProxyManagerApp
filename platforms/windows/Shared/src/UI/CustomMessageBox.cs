
using Shared.Lang;
using Shared.Utils;

namespace Shared.UI;


public class CustomMessageBox : Form
{
    private CustomMessageBox(string text, string caption, Size? size = null)
    {
        Text = caption;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = size ?? new Size(240, 100);
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = false;

        var layout = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 2,
        };

        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 45f));

        Controls.Add(layout);

        var textPanel = new Panel
        {
            Dock = DockStyle.Fill,
            Padding = new Padding(10)
        };

        var label = new Label
        {
            Text = text,
            Dock = DockStyle.Fill,
            TextAlign = ContentAlignment.MiddleCenter,
            AutoSize = false
        };

        textPanel.Controls.Add(label);
        layout.Controls.Add(textPanel, 0, 0);

        var buttonPanel = new Panel
        {
            Dock = DockStyle.Fill,
            Padding = new Padding(0, 0, 0, 6)
        };

        var buttonOk = new Button
        {
            Text = Strings.Button_OK,
            Width = 60,
            Height = 28,
            Anchor = AnchorStyles.Bottom,
            DialogResult = DialogResult.OK
        };

        buttonOk.Left = (ClientSize.Width - buttonOk.Width) / 2;
        buttonOk.Top = buttonPanel.Height - buttonOk.Height / 2 - 16;

        buttonPanel.Controls.Add(buttonOk);
        layout.Controls.Add(buttonPanel, 0, 1);

        AcceptButton = buttonOk;

        // CJK-consistent font for this popup and all children
        UiFont.ApplyTo(this);
    }

    public static void Show(string text, string caption, Size? size = null)
    {
        using var box = new CustomMessageBox(text, caption, size);
        box.ShowDialog();
    }
}
