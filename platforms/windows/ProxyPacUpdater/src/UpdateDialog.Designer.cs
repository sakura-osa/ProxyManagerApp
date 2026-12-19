using System.Windows.Forms;
using Markdig;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Shared.Lang;

partial class UpdateDialog
{
    private WebView2 notesView;
    private Label lblCurrentVersion;
    private Label lblVersion;
    private CheckBox chkSkip;
    private CheckBox chkAuto;
    private Button btnUpdate;
    private Button btnConfirm;
    private ProgressBar progressBar;
    private Label lblStatus;
    private Button btnRestart;
    private Button btnExit;

    private void InitializeComponent()
    {
        lblCurrentVersion = new Label();
        lblVersion = new Label();
        chkSkip = new CheckBox();
        chkAuto = new CheckBox();
        btnUpdate = new Button();
        btnConfirm = new Button();
        progressBar = new ProgressBar();
        lblStatus = new Label();
        btnRestart = new Button();
        btnExit = new Button();

        progressBar.Visible = false;
        btnRestart.Visible = false;
        btnExit.Visible = false;

        lblCurrentVersion.AutoSize = true;
        lblCurrentVersion.Location = new Point(12, 9);

        lblVersion.AutoSize = true;
        lblVersion.Location = new Point(12, 29);

        chkSkip.Text = Strings.Update_SkipThisVersion;
        chkSkip.Location = new Point(12, 225);
        chkSkip.CheckedChanged += chkSkip_CheckedChanged;
        chkSkip.AutoSize = true;
        // chkSkip.Font = new Font(SystemFonts.MessageBoxFont.FontFamily, 9.5f);

        chkAuto.Text = Strings.Update_EnableAutoCheck;
        chkAuto.Location = new Point(12, 255);
        chkAuto.CheckedChanged += chkAuto_CheckedChanged;
        chkAuto.AutoSize = true;
        // chkAuto.Font = new Font(SystemFonts.MessageBoxFont.FontFamily, 9.5f);

        btnUpdate.Text = Strings.Update_UpdateNow;
        btnUpdate.Location = new Point(150, 290);
        btnUpdate.Click += btnUpdate_Click;
        btnUpdate.AutoSize = true;
        // btnUpdate.Font = new Font(SystemFonts.MessageBoxFont.FontFamily, 9.5f);

        btnConfirm.Text = Strings.Button_Cancel;
        btnConfirm.Location = new Point(260, 290);
        btnConfirm.DialogResult = DialogResult.Cancel;
        btnConfirm.AutoSize = true;
        // btnCancel.Font = new Font(SystemFonts.MessageBoxFont.FontFamily, 9.5f);

        ClientSize = new Size(484, 340);

        notesView = new WebView2
        {
            Location = new Point(12, 55),
            Size = new Size(460, 160),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };

        Controls.AddRange(new Control[]
        {
    lblCurrentVersion, lblVersion, notesView, chkSkip, chkAuto, btnUpdate, btnConfirm
        });

        Text = Strings.Update_DialogTitle;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        StartPosition = FormStartPosition.CenterParent;
    }
}
// }
