using Shared.Lang;
using Shared.Update;
using Shared.Utils;


public class ProgressDialog : Form, ILanguageAware
{
    private ProgressBar progressBar;
    private Label lblStatus;
    private Label lblStage;
    private Button btnCancel;


    public ProgressDialog()
    {
        Text = Strings.Update_Updating;
        Width = 400;
        Height = 180;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        StartPosition = FormStartPosition.CenterParent;

        lblStage = new Label
        {
            Left = 10,
            Top = 10,
            Width = 360,
            Height = 25,
            Text = Strings.Update_Starting
        };
        Controls.Add(lblStage);

        lblStatus = new Label
        {
            Left = 10,
            Top = 40,
            Width = 360,
            Height = 25,
            Text = Strings.Update_Initializing
        };
        Controls.Add(lblStatus);

        progressBar = new ProgressBar
        {
            Left = 10,
            Top = 70,
            Width = 360,
            Height = 25,
            Minimum = 0,
            Maximum = 100,
            Value = 0
        };
        Controls.Add(progressBar);

        btnCancel = new Button
        {
            Text = Strings.Button_Cancel,
            Left = 300,
            Top = 100,
            Width = 70,
            Height = 25,
        };
        btnCancel.Click += (_, _) => Close();
        Controls.Add(btnCancel);

        UiFont.ApplyTo(this);

        LanguageManager.Register(this);

        StartPosition = FormStartPosition.CenterScreen;
    }

    public void ApplyLanguage()
    {
        this.Text = Strings.Update_Updating;
        lblStage.Text = Strings.Update_Starting;
        lblStatus.Text = Strings.Update_Initializing;
        btnCancel.Text = Strings.Button_Cancel;
    }

    public void UpdateProgress(UpdateProgress progress)
    {
        if (InvokeRequired)
        {
            Invoke(new Action(() => UpdateProgress(progress)));
            return;
        }

        progressBar.Value = Math.Clamp(progress.Percent, 0, 100);
        lblStatus.Text = progress.Message;
        lblStage.Text = progress.Stage switch
        {
            UpdateStage.Downloading => Strings.Update_Downloading,
            UpdateStage.Extracting => Strings.Update_Extracting,
            UpdateStage.Installing => Strings.Update_Installing,
            UpdateStage.Completed => Strings.Update_Completed,
            UpdateStage.Failed => Strings.Update_Failed,
            _ => Strings.Update_Processing
        };

        if (progress.Stage == UpdateStage.Completed)
            lblStage.ForeColor = Color.Green;
        else if (progress.Stage == UpdateStage.Failed)
            lblStage.ForeColor = Color.Red;
        else
            lblStage.ForeColor = Color.Black;
    }

    [Obsolete]
    protected override void OnClosed(EventArgs e)
    {
        LanguageManager.Unregister(this);
        base.OnClosed(e);
    }
}
