// namespace ProxyPacStatusApp.src.App;
using Shared.Lang;

partial class AboutDialog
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
        picIconBox = new PictureBox();
        txtProduct = new Label();
        txtVersion = new Label();
        rtb = new RichTextBox();
        tableLayoutPanel.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)picIconBox).BeginInit();
        SuspendLayout();
        // 
        // tableLayoutPanel
        // 
        tableLayoutPanel.Anchor = AnchorStyles.Top;
        tableLayoutPanel.ColumnCount = 4;
        tableLayoutPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 25F));
        tableLayoutPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 15F));
        tableLayoutPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 30F));
        tableLayoutPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 30F));
        tableLayoutPanel.Controls.Add(rtb, 1, 2);
        tableLayoutPanel.Controls.Add(picIconBox, 1, 0);
        tableLayoutPanel.Controls.Add(txtProduct, 2, 0);
        tableLayoutPanel.Controls.Add(txtVersion, 2, 1);
        tableLayoutPanel.Location = new Point(20, 26);
        tableLayoutPanel.Margin = new Padding(0, 8, 6, 0);
        tableLayoutPanel.Name = "tableLayoutPanel";
        tableLayoutPanel.RowCount = 3;
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 10F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 10F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 10F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 35F));
        tableLayoutPanel.RowStyles.Add(new RowStyle(SizeType.Percent, 35F));
        tableLayoutPanel.Size = new Size(702, 417);
        tableLayoutPanel.TabIndex = 0;
        // 
        // picIconBox
        // 
        picIconBox.Anchor = AnchorStyles.Top;
        picIconBox.Location = new Point(179, 0);
        picIconBox.Margin = new Padding(0);
        picIconBox.Name = "picIconBox";
        picIconBox.Padding = new Padding(0, 0, 0, 5);
        tableLayoutPanel.SetRowSpan(picIconBox, 3);
        picIconBox.Size = new Size(96, 102);
        picIconBox.SizeMode = PictureBoxSizeMode.Zoom;
        picIconBox.TabIndex = 12;
        picIconBox.TabStop = false;
        // 
        // txtProduct
        // 
        txtProduct.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        txtProduct.AutoSize = true;
        tableLayoutPanel.SetColumnSpan(txtProduct, 2);
        txtProduct.Font = new Font("Segoe UI", 10F, FontStyle.Bold);
        txtProduct.Location = new Point(283, 6);
        txtProduct.Margin = new Padding(3, 6, 3, 0);
        txtProduct.Name = "txtProduct";
        txtProduct.Size = new Size(0, 35);
        txtProduct.TabIndex = 26;
        txtProduct.TextAlign = ContentAlignment.MiddleCenter;
        // 
        // txtVersion
        // 
        txtVersion.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        txtVersion.AutoSize = true;
        tableLayoutPanel.SetColumnSpan(txtVersion, 2);
        txtVersion.Location = new Point(283, 50);
        txtVersion.Margin = new Padding(3, 6, 3, 0);
        txtVersion.Name = "txtVersion";
        txtVersion.Size = new Size(75, 32);
        txtVersion.TabIndex = 27;
        txtVersion.Text = "v1.0.0";
        // 
        // rtb
        // 
        tableLayoutPanel.SetColumnSpan(rtb, 5);
        rtb.Dock = DockStyle.Fill;
        rtb.Location = new Point(2, 125);
        rtb.Margin = new Padding(2);
        rtb.Name = "rtb";
        rtb.ReadOnly = true;
        tableLayoutPanel.SetRowSpan(rtb, 2);
        rtb.Size = new Size(698, 290);
        rtb.TabIndex = 25;
        rtb.Text = "";
        // 
        // AboutDialog
        // 
        AutoScaleDimensions = new SizeF(13F, 32F);
        AutoScaleMode = AutoScaleMode.Font;
        ClientSize = new Size(742, 465);
        Controls.Add(tableLayoutPanel);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        Margin = new Padding(6, 7, 6, 7);
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "AboutDialog";
        Padding = new Padding(20, 22, 20, 22);
        ShowIcon = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterScreen;
        tableLayoutPanel.ResumeLayout(false);
        tableLayoutPanel.PerformLayout();
        ((System.ComponentModel.ISupportInitialize)picIconBox).EndInit();
        ResumeLayout(false);

    }

    #endregion

    private System.Windows.Forms.TableLayoutPanel tableLayoutPanel;
    private PictureBox picIconBox;
    private Label txtProduct;
    private Label txtVersion;
    private RichTextBox rtb;
}
