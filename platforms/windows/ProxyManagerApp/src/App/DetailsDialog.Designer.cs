
using Shared.Lang;
using Shared.Utils;

partial class DetailsDialog
{
    /// <summary>
    /// Required designer variable.
    /// </summary>
    private System.ComponentModel.IContainer components = null;

    /// <summary>
    /// Clean up any resources being used.
    /// </summary>
    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null))
        {
            components.Dispose();
        }
        base.Dispose(disposing);
    }

    #region Windows Form Designer generated code

    /// <summary>
    /// Required method for Designer support - do not modify
    /// the contents of this method with the code editor.
    /// </summary>
    private void InitializeComponent()
    {
        tableLayoutPanel = new TableLayoutPanel();
        txtProxyRaw = new TextBox();
        txtProxyURL = new TextBox();
        lblProxyRaw = new Label();
        lblProxyURL = new Label();
        lblProxyStatus = new Label();
        okButton = new Button();
        rtbDetails = new RichTextBox();
        txtProxyStatus = new TextBox();
        tableLayoutPanel.SuspendLayout();
        SuspendLayout();
        // 
        // tableLayoutPanel
        // 
        tableLayoutPanel.ColumnCount = 2;
        tableLayoutPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 24F));
        tableLayoutPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 76F));
        tableLayoutPanel.Controls.Add(txtProxyRaw, 1, 2);
        tableLayoutPanel.Controls.Add(txtProxyURL, 1, 1);
        tableLayoutPanel.Controls.Add(lblProxyRaw, 0, 2);
        tableLayoutPanel.Controls.Add(lblProxyURL, 0, 1);
        tableLayoutPanel.Controls.Add(lblProxyStatus, 0, 0);
        tableLayoutPanel.Controls.Add(okButton, 1, 4);
        tableLayoutPanel.Controls.Add(rtbDetails, 0, 3);
        tableLayoutPanel.Controls.Add(txtProxyStatus, 1, 0);
        tableLayoutPanel.Dock = DockStyle.Fill;
        tableLayoutPanel.Location = new Point(20, 22);
        tableLayoutPanel.Margin = new Padding(6, 7, 6, 7);
        tableLayoutPanel.Name = "tableLayoutPanel";
        tableLayoutPanel.RowCount = 5;
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 8F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 8F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 8F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 66F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 10F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Absolute, 20F));
        tableLayoutPanel.Size = new Size(903, 653);
        tableLayoutPanel.TabIndex = 0;
        // 
        // txtProxyRaw
        // 
        txtProxyRaw.BorderStyle = BorderStyle.None;
        txtProxyRaw.Location = new Point(219, 107);
        txtProxyRaw.Name = "txtProxyRaw";
        txtProxyRaw.ReadOnly = true;
        txtProxyRaw.Size = new Size(678, 32);
        txtProxyRaw.TabIndex = 33;
        // 
        // txtProxyURL
        // 
        txtProxyURL.BorderStyle = BorderStyle.None;
        txtProxyURL.Location = new Point(219, 55);
        txtProxyURL.Name = "txtProxyURL";
        txtProxyURL.ReadOnly = true;
        txtProxyURL.Size = new Size(678, 32);
        txtProxyURL.TabIndex = 32;
        // 
        // lblProxyRaw
        // 
        lblProxyRaw.Dock = DockStyle.Fill;
        lblProxyRaw.Location = new Point(13, 104);
        lblProxyRaw.Margin = new Padding(13, 0, 6, 0);
        lblProxyRaw.MaximumSize = new Size(0, 42);
        lblProxyRaw.Name = "lblProxyRaw";
        lblProxyRaw.Size = new Size(197, 42);
        lblProxyRaw.TabIndex = 29;
        lblProxyRaw.Text = "Proxy Raw";
        lblProxyRaw.TextAlign = ContentAlignment.MiddleLeft;
        // 
        // lblProxyURL
        // 
        lblProxyURL.Dock = DockStyle.Fill;
        lblProxyURL.Location = new Point(13, 52);
        lblProxyURL.Margin = new Padding(13, 0, 6, 0);
        lblProxyURL.MaximumSize = new Size(0, 42);
        lblProxyURL.Name = "lblProxyURL";
        lblProxyURL.Size = new Size(197, 42);
        lblProxyURL.TabIndex = 27;
        lblProxyURL.Text = "Auto Proxy URL";
        lblProxyURL.TextAlign = ContentAlignment.MiddleLeft;
        // 
        // lblProxyStatus
        // 
        lblProxyStatus.Dock = DockStyle.Fill;
        lblProxyStatus.Location = new Point(13, 0);
        lblProxyStatus.Margin = new Padding(13, 0, 6, 0);
        lblProxyStatus.MaximumSize = new Size(0, 42);
        lblProxyStatus.Name = "lblProxyStatus";
        lblProxyStatus.Size = new Size(197, 42);
        lblProxyStatus.TabIndex = 25;
        lblProxyStatus.Text = "Proxy Status";
        lblProxyStatus.TextAlign = ContentAlignment.MiddleLeft;
        // 
        // okButton
        // 
        okButton.Anchor = AnchorStyles.Right;
        okButton.DialogResult = DialogResult.Cancel;
        okButton.Location = new Point(735, 593);
        okButton.Margin = new Padding(6, 7, 6, 7);
        okButton.Name = "okButton";
        okButton.Size = new Size(162, UiFont.StandardButtonHeight);
        okButton.TabIndex = 24;
        okButton.Text = "&OK";
        // 
        // rtbDetails
        // 
        tableLayoutPanel.SetColumnSpan(rtbDetails, 2);
        rtbDetails.Location = new Point(3, 159);
        rtbDetails.Name = "rtbDetails";
        rtbDetails.ReadOnly = true;
        rtbDetails.Size = new Size(894, 396);
        rtbDetails.TabIndex = 30;
        rtbDetails.Text = "";
        // 
        // txtProxyStatus
        // 
        txtProxyStatus.BorderStyle = BorderStyle.None;
        txtProxyStatus.Location = new Point(219, 3);
        txtProxyStatus.Name = "txtProxyStatus";
        txtProxyStatus.ReadOnly = true;
        txtProxyStatus.Size = new Size(678, 32);
        txtProxyStatus.TabIndex = 31;
        // 
        // DetailsDialog
        // 
        AcceptButton = okButton;
        AutoScaleDimensions = new SizeF(13F, 32F);
        AutoScaleMode = AutoScaleMode.Font;
        ClientSize = new Size(943, 697);
        Controls.Add(tableLayoutPanel);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        Margin = new Padding(6, 7, 6, 7);
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "DetailsDialog";
        Padding = new Padding(20, 22, 20, 22);
        ShowIcon = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterScreen;
        Text = "About Proxy and Networks";
        tableLayoutPanel.ResumeLayout(false);
        tableLayoutPanel.PerformLayout();
        ResumeLayout(false);

    }

    #endregion

    private System.Windows.Forms.TableLayoutPanel tableLayoutPanel;
    private System.Windows.Forms.Button okButton;
    private Label lblProxyRaw;
    private Label lblProxyURL;
    private Label lblProxyStatus;
    private TextBox txtProxyRaw;
    private TextBox txtProxyURL;
    private RichTextBox rtbDetails;
    private TextBox txtProxyStatus;
}
