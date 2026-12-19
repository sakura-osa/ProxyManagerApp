#nullable enable

partial class AboutDialog
{
    private System.ComponentModel.IContainer? components = null;
    private TableLayoutPanel rootLayout = null!;
    private TableLayoutPanel identityLayout = null!;
    private PictureBox picIconBox = null!;
    private FlowLayoutPanel titleLayout = null!;
    private Label txtProduct = null!;
    private Label txtVersion = null!;
    private Label txtDescription = null!;
    private RichTextBox rtb = null!;
    private FlowLayoutPanel linksLayout = null!;
    private LinkLabel lnkReleaseNotes = null!;
    private LinkLabel lnkShowLogs = null!;
    private LinkLabel lnkOpenConfig = null!;
    private TableLayoutPanel footerLayout = null!;
    private Button btnClose = null!;

    protected override void Dispose(bool disposing)
    {
        if (disposing)
            components?.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        components = new System.ComponentModel.Container();
        rootLayout = new TableLayoutPanel();
        identityLayout = new TableLayoutPanel();
        picIconBox = new PictureBox();
        titleLayout = new FlowLayoutPanel();
        txtProduct = new Label();
        txtVersion = new Label();
        txtDescription = new Label();
        rtb = new RichTextBox();
        linksLayout = new FlowLayoutPanel();
        lnkReleaseNotes = new LinkLabel();
        lnkShowLogs = new LinkLabel();
        lnkOpenConfig = new LinkLabel();
        footerLayout = new TableLayoutPanel();
        btnClose = new Button();

        SuspendLayout();

        rootLayout.AutoSize = true;
        rootLayout.AutoSizeMode = AutoSizeMode.GrowAndShrink;
        rootLayout.ColumnCount = 1;
        rootLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100F));
        rootLayout.Dock = DockStyle.Fill;
        rootLayout.Padding = new Padding(10);
        rootLayout.RowCount = 4;
        for (int i = 0; i < rootLayout.RowCount; i++)
            rootLayout.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        identityLayout.AutoSize = true;
        identityLayout.ColumnCount = 2;
        identityLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 64F));
        identityLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100F));
        identityLayout.Dock = DockStyle.Fill;
        identityLayout.Margin = new Padding(0, 0, 0, 10);
        identityLayout.RowCount = 1;
        identityLayout.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        picIconBox.Anchor = AnchorStyles.Left | AnchorStyles.Top;
        picIconBox.Margin = new Padding(0, 0, 8, 0);
        picIconBox.Size = new Size(56, 56);
        picIconBox.SizeMode = PictureBoxSizeMode.Zoom;
        picIconBox.TabStop = false;

        titleLayout.AutoSize = true;
        titleLayout.Dock = DockStyle.Fill;
        titleLayout.FlowDirection = FlowDirection.TopDown;
        titleLayout.Margin = new Padding(0);
        titleLayout.WrapContents = false;

        txtProduct.AutoSize = true;
        txtProduct.Margin = new Padding(0, 0, 0, 2);
        txtProduct.Name = "txtProduct";
        txtProduct.Text = "ProxyManagerApp";

        txtVersion.AutoSize = true;
        txtVersion.Margin = new Padding(0);
        txtVersion.Name = "txtVersion";

        titleLayout.Controls.Add(txtProduct);
        titleLayout.Controls.Add(txtVersion);
        identityLayout.Controls.Add(picIconBox, 0, 0);
        identityLayout.Controls.Add(titleLayout, 1, 0);
        rootLayout.Controls.Add(identityLayout, 0, 0);

        txtDescription.AutoSize = true;
        txtDescription.Dock = DockStyle.Fill;
        txtDescription.Margin = new Padding(0, 0, 0, 8);
        txtDescription.MaximumSize = new Size(420, 0);
        rootLayout.Controls.Add(txtDescription, 0, 1);

        rtb.BackColor = SystemColors.Control;
        rtb.BorderStyle = BorderStyle.None;
        rtb.DetectUrls = false;
        rtb.Dock = DockStyle.Fill;
        rtb.Margin = new Padding(0, 0, 0, 10);
        rtb.Name = "rtb";
        rtb.ReadOnly = true;
        rtb.ScrollBars = RichTextBoxScrollBars.None;
        rtb.TabStop = false;
        rtb.Height = 72;
        rootLayout.Controls.Add(rtb, 0, 2);

        linksLayout.AutoSize = true;
        linksLayout.Dock = DockStyle.Fill;
        linksLayout.FlowDirection = FlowDirection.LeftToRight;
        linksLayout.Margin = new Padding(0);
        linksLayout.WrapContents = true;

        lnkReleaseNotes.AutoSize = true;
        lnkReleaseNotes.Margin = new Padding(0, 0, 12, 0);
        lnkReleaseNotes.Name = "lnkReleaseNotes";
        lnkShowLogs.AutoSize = true;
        lnkShowLogs.Margin = new Padding(0, 0, 12, 0);
        lnkShowLogs.Name = "lnkShowLogs";
        lnkOpenConfig.AutoSize = true;
        lnkOpenConfig.Margin = new Padding(0);
        lnkOpenConfig.Name = "lnkOpenConfig";
        linksLayout.Controls.Add(lnkReleaseNotes);
        linksLayout.Controls.Add(lnkShowLogs);
        linksLayout.Controls.Add(lnkOpenConfig);

        footerLayout.AutoSize = true;
        footerLayout.ColumnCount = 2;
        footerLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100F));
        footerLayout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        footerLayout.Dock = DockStyle.Fill;
        footerLayout.Margin = new Padding(0);
        footerLayout.RowCount = 1;
        footerLayout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        footerLayout.Controls.Add(linksLayout, 0, 0);

        btnClose.AutoSize = true;

        btnClose.Anchor = AnchorStyles.Right | AnchorStyles.Bottom;
        btnClose.MinimumSize = new Size(88, 0);
        btnClose.Name = "btnClose";
        btnClose.Text = "OK";
        btnClose.UseVisualStyleBackColor = true;
        btnClose.DialogResult = DialogResult.OK;
        footerLayout.Controls.Add(btnClose, 1, 0);
        rootLayout.Controls.Add(footerLayout, 0, 3);

        AcceptButton = btnClose;
        AutoScaleDimensions = new SizeF(96F, 96F);
        AutoScaleMode = AutoScaleMode.Dpi;
        CancelButton = btnClose;
        ClientSize = new Size(480, 250);
        Controls.Add(rootLayout);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "AboutDialog";
        ShowIcon = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterScreen;
        Text = "About ProxyManagerApp";
        ResumeLayout(false);
        PerformLayout();
    }
}
