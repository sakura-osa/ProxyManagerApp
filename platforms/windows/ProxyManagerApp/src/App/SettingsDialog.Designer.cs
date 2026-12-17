// namespace ProxyManagerApp.src.App;
using Shared.Utils;

partial class SettingsDialog
{
    /// <summary>
    /// Required designer variable.
    /// </summary>
    private System.ComponentModel.IContainer components = null;

    /// <summary>
    /// Clean up any resources being used.
    /// </summary>
    /// <param name="disposing">true if managed resources should be disposed; otherwise, false.</param>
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
        tabControl = new TabControl();
        tabGeneral = new TabPage();
        chkAutoStartup = new CheckBox();
        cmbDefaultProfile = new ComboBox();
        chkShowFloatingForm = new CheckBox();
        chkAlwaysOnTop = new CheckBox();
        chkEnablePac = new CheckBox();
        tabUpdater = new TabPage();
        chkUndoSkip = new CheckBox();
        chkAutoUpdate = new CheckBox();
        txtGitHubToken = new TextBox();
        txtGitHubRepo = new TextBox();
        label4 = new Label();
        txtLastCheck = new TextBox();
        label3 = new Label();
        label2 = new Label();
        label1 = new Label();
        txtSkipVersion = new TextBox();
        chkAutoCheck = new CheckBox();
        btnSave = new Button();
        btnCancel = new Button();
        footerPanel = new Panel();
        flowLayoutPanel1 = new FlowLayoutPanel();
        tabControl.SuspendLayout();
        tabGeneral.SuspendLayout();
        tabUpdater.SuspendLayout();
        footerPanel.SuspendLayout();
        flowLayoutPanel1.SuspendLayout();
        SuspendLayout();
        // 
        // tabControl
        // 
        tabControl.Controls.Add(tabGeneral);
        tabControl.Controls.Add(tabUpdater);
        tabControl.Location = new Point(0, 0);
        tabControl.Name = "tabControl";
        tabControl.SelectedIndex = 0;
        tabControl.Size = new Size(800, 328);
        tabControl.TabIndex = 0;
        // 
        // tabGeneral
        // 
        tabGeneral.BorderStyle = BorderStyle.FixedSingle;
        tabGeneral.Controls.Add(chkAutoStartup);
        tabGeneral.Controls.Add(cmbDefaultProfile);
        tabGeneral.Controls.Add(chkShowFloatingForm);
        tabGeneral.Controls.Add(chkAlwaysOnTop);
        tabGeneral.Controls.Add(chkEnablePac);
        tabGeneral.Location = new Point(8, 46);
        tabGeneral.Name = "tabGeneral";
        tabGeneral.Padding = new Padding(3);
        tabGeneral.Size = new Size(784, 274);
        tabGeneral.TabIndex = 0;
        tabGeneral.Text = "General";
        tabGeneral.UseVisualStyleBackColor = true;
        // 
        // chkAutoStartup
        // 
        chkAutoStartup.AutoSize = true;
        chkAutoStartup.Location = new Point(445, 20);
        chkAutoStartup.Name = "chkAutoStartup";
        chkAutoStartup.Size = new Size(278, 36);
        chkAutoStartup.TabIndex = 4;
        chkAutoStartup.Text = "Startup with Windows";
        chkAutoStartup.UseVisualStyleBackColor = true;
        // 
        // cmbDefaultProfile
        // 
        cmbDefaultProfile.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbDefaultProfile.FormattingEnabled = true;
        cmbDefaultProfile.Location = new Point(20, 201);
        cmbDefaultProfile.Name = "cmbDefaultProfile";
        cmbDefaultProfile.Size = new Size(242, 40);
        cmbDefaultProfile.TabIndex = 3;
        // 
        // chkShowFloatingForm
        // 
        chkShowFloatingForm.AutoSize = true;
        chkShowFloatingForm.Location = new Point(20, 140);
        chkShowFloatingForm.Name = "chkShowFloatingForm";
        chkShowFloatingForm.Size = new Size(238, 36);
        chkShowFloatingForm.TabIndex = 2;
        chkShowFloatingForm.Text = "Show Floating Bar";
        chkShowFloatingForm.UseVisualStyleBackColor = true;
        // 
        // chkAlwaysOnTop
        // 
        chkAlwaysOnTop.AutoSize = true;
        chkAlwaysOnTop.Location = new Point(20, 80);
        chkAlwaysOnTop.Name = "chkAlwaysOnTop";
        chkAlwaysOnTop.Size = new Size(203, 36);
        chkAlwaysOnTop.TabIndex = 1;
        chkAlwaysOnTop.Text = "Always On Top";
        chkAlwaysOnTop.UseVisualStyleBackColor = true;
        // 
        // chkEnablePac
        // 
        chkEnablePac.AutoSize = true;
        chkEnablePac.Location = new Point(20, 20);
        chkEnablePac.Name = "chkEnablePac";
        chkEnablePac.Size = new Size(182, 36);
        chkEnablePac.TabIndex = 0;
        chkEnablePac.Text = "Enable Proxy";
        chkEnablePac.UseVisualStyleBackColor = true;
        // 
        // tabUpdater
        // 
        tabUpdater.BorderStyle = BorderStyle.FixedSingle;
        tabUpdater.Controls.Add(chkUndoSkip);
        tabUpdater.Controls.Add(chkAutoUpdate);
        tabUpdater.Controls.Add(txtGitHubToken);
        tabUpdater.Controls.Add(txtLastCheck);
        tabUpdater.Controls.Add(label3);
        tabUpdater.Controls.Add(label2);
        tabUpdater.Controls.Add(label1);
        tabUpdater.Controls.Add(txtSkipVersion);
        tabUpdater.Controls.Add(chkAutoCheck);
        tabUpdater.Location = new Point(8, 46);
        tabUpdater.Name = "tabUpdater";
        tabUpdater.Padding = new Padding(3);
        tabUpdater.Size = new Size(784, 274);
        tabUpdater.TabIndex = 1;
        tabUpdater.Text = "Updater";
        tabUpdater.UseVisualStyleBackColor = true;
        // 
        // chkUndoSkip
        // 
        chkUndoSkip.AutoSize = true;
        chkUndoSkip.Location = new Point(485, 80);
        chkUndoSkip.Name = "chkUndoSkip";
        chkUndoSkip.Size = new Size(241, 36);
        chkUndoSkip.TabIndex = 8;
        chkUndoSkip.Text = "Undo Skip Version";
        chkUndoSkip.UseVisualStyleBackColor = true;
        // 
        // chkAutoUpdate
        // 
        chkAutoUpdate.AutoSize = true;
        chkAutoUpdate.Location = new Point(485, 20);
        chkAutoUpdate.Name = "chkAutoUpdate";
        chkAutoUpdate.Size = new Size(275, 36);
        chkAutoUpdate.TabIndex = 7;
        chkAutoUpdate.Text = "Automatically Update";
        chkAutoUpdate.UseVisualStyleBackColor = true;
        // 
        // txtGitHubToken
        // 
        txtGitHubToken.Location = new Point(218, 197);
        txtGitHubToken.Name = "txtGitHubToken";
        txtGitHubToken.PasswordChar = '*';
        txtGitHubToken.Size = new Size(539, 39);
        txtGitHubToken.TabIndex = 6;
        // 
        // txtLastCheck
        // 
        txtLastCheck.Location = new Point(218, 137);
        txtLastCheck.Name = "txtLastCheck";
        txtLastCheck.ReadOnly = true;
        txtLastCheck.ShortcutsEnabled = false;
        txtLastCheck.Size = new Size(245, 39);
        txtLastCheck.TabIndex = 5;
        // 
        // label3
        // 
        label3.AutoSize = true;
        label3.Location = new Point(20, 200);
        label3.Name = "label3";
        label3.Size = new Size(165, 32);
        label3.TabIndex = 4;
        label3.Text = "GitHub Token:";
        // 
        // label2
        // 
        label2.AutoSize = true;
        label2.Location = new Point(20, 140);
        label2.Name = "label2";
        label2.Size = new Size(159, 32);
        label2.TabIndex = 3;
        label2.Text = "Last Checked:";
        // 
        // label1
        // 
        label1.AutoSize = true;
        label1.Location = new Point(20, 80);
        label1.Name = "label1";
        label1.Size = new Size(190, 32);
        label1.TabIndex = 2;
        label1.Text = "Skipped Version:";
        // 
        // txtSkipVersion
        // 
        txtSkipVersion.Location = new Point(218, 77);
        txtSkipVersion.Name = "txtSkipVersion";
        txtSkipVersion.ReadOnly = true;
        txtSkipVersion.ShortcutsEnabled = false;
        txtSkipVersion.Size = new Size(245, 39);
        txtSkipVersion.TabIndex = 1;
        // 
        // chkAutoCheck
        // 
        chkAutoCheck.AutoSize = true;
        chkAutoCheck.Location = new Point(20, 20);
        chkAutoCheck.Name = "chkAutoCheck";
        chkAutoCheck.Size = new Size(263, 36);
        chkAutoCheck.TabIndex = 0;
        chkAutoCheck.Text = "Auto Updates Check";
        chkAutoCheck.UseVisualStyleBackColor = true;
        // 
        // btnSave
        // 
        btnSave.Location = new Point(3, 3);
        btnSave.Name = "btnSave";
        btnSave.Size = new Size(150, UiFont.StandardButtonHeight);
        btnSave.TabIndex = 4;
        btnSave.Text = "Save";
        btnSave.UseVisualStyleBackColor = true;
        btnSave.Click += btnSave_Click;
        // 
        // btnCancel
        // 
        btnCancel.Location = new Point(159, 3);
        btnCancel.Name = "btnCancel";
        btnCancel.Size = new Size(150, UiFont.StandardButtonHeight);
        btnCancel.TabIndex = 5;
        btnCancel.Text = "Cancel";
        btnCancel.UseVisualStyleBackColor = true;
        btnCancel.Click += btnCancel_Click;
        // 
        // footerPanel
        // 
        footerPanel.Controls.Add(flowLayoutPanel1);
        footerPanel.Dock = DockStyle.Bottom;
        footerPanel.Location = new Point(0, 329);
        footerPanel.Name = "footerPanel";
        footerPanel.Size = new Size(800, 100);
        footerPanel.TabIndex = 1;
        // 
        // flowLayoutPanel1
        // 
        flowLayoutPanel1.Anchor = AnchorStyles.None;
        flowLayoutPanel1.AutoSize = true;
        flowLayoutPanel1.Controls.Add(btnSave);
        flowLayoutPanel1.Controls.Add(btnCancel);
        flowLayoutPanel1.Location = new Point(246, 22);
        flowLayoutPanel1.Name = "flowLayoutPanel1";
        flowLayoutPanel1.Size = new Size(312, 62);
        flowLayoutPanel1.TabIndex = 0;
        flowLayoutPanel1.WrapContents = false;
        // 
        // SettingsDialog
        // 
        AutoScaleDimensions = new SizeF(13F, 32F);
        AutoScaleMode = AutoScaleMode.Font;
        ClientSize = new Size(800, 429);
        Controls.Add(footerPanel);
        Controls.Add(tabControl);
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "SettingsDialog";
        tabControl.ResumeLayout(false);
        tabGeneral.ResumeLayout(false);
        tabGeneral.PerformLayout();
        tabUpdater.ResumeLayout(false);
        tabUpdater.PerformLayout();
        footerPanel.ResumeLayout(false);
        footerPanel.PerformLayout();
        flowLayoutPanel1.ResumeLayout(false);
        ResumeLayout(false);
    }

    #endregion

    private TabControl tabControl;
    private TabPage tabGeneral;
    private CheckBox chkEnablePac;
    private TabPage tabUpdater;
    private ComboBox cmbDefaultProfile;
    private CheckBox chkShowFloatingForm;
    private CheckBox chkAlwaysOnTop;
    private Button btnSave;
    private Button btnCancel;
    private Label label1;
    private TextBox txtSkipVersion;
    private CheckBox chkAutoCheck;
    private TextBox txtGitHubToken;
    private TextBox txtGitHubRepo;
    private Label label4;
    private Label label3;
    private TextBox txtLastCheck;
    private Label label2;
    private Panel footerPanel;
    private FlowLayoutPanel flowLayoutPanel1;
    private CheckBox chkAutoStartup;
    private CheckBox chkAutoUpdate;
    private CheckBox chkUndoSkip;
}