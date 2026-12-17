using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Windows.Forms;
using Shared.Lang;
using Shared.Logging;
using Shared.Settings;
using Shared.Utils;
using static Shared.Logging.Logger;

partial class AboutDialog : Form, ILanguageAware
{
    private readonly AssemblyVersionInfo info;
    private readonly Icon? appIcon;

    public AboutDialog(AssemblyVersionInfo info, Icon? appIcon)
    {
        this.info = info;
        this.appIcon = appIcon;
        InitializeComponent();
        UiFont.ApplyTo(this);
        txtProduct.Font = new Font(Font.FontFamily, 16F, FontStyle.Bold);
        LanguageManager.Register(this);
    }

    public void ApplyLanguage()
    {
        Text = Strings.Form_About_Title;
        txtProduct.Text = info.Product;
        txtVersion.Text = $"{Strings.About_Version} {ParseVersionSafe(info.InformationalVersion)}";
        txtDescription.Text = info.Description;
        btnClose.Text = Strings.Button_OK;
        SetLink(lnkReleaseNotes, Strings.About_ReleaseNotes, "release-notes");
        SetLink(lnkShowLogs, Strings.About_ShowLogs, "show-logs");
        SetLink(lnkOpenConfig, Strings.About_OpenConfig, "open-config");
        FillDetailsText();
    }

    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        picIconBox.Image = appIcon?.ToBitmap();
        lnkReleaseNotes.LinkClicked += AboutLink_Clicked;
        lnkShowLogs.LinkClicked += AboutLink_Clicked;
        lnkOpenConfig.LinkClicked += AboutLink_Clicked;
        ApplyLanguage();
    }

    private void FillDetailsText()
    {
        rtb.Rtf =
            $@"{{\rtf1\ansi\uc1
\b {TextHelper.EscapeRtf(Strings.About_Company)}:\b0\~ {TextHelper.EscapeRtf(info.Company)}\par
\b {TextHelper.EscapeRtf(Strings.About_Copyright)}:\b0\~ {TextHelper.EscapeRtf(info.Copyright)}\par
\b {TextHelper.EscapeRtf(Strings.About_TargetFramework)}:\b0\~ {TextHelper.EscapeRtf(info.TargetFramework)}
}}";
    }

    private static void SetLink(LinkLabel link, string text, string action)
    {
        link.Text = text;
        link.Links.Clear();
        link.Links.Add(0, text.Length, action);
    }

    private void AboutLink_Clicked(object? sender, LinkLabelLinkClickedEventArgs e)
    {
        if (e.Link?.LinkData is not string action)
            return;

        switch (action)
        {
            case "release-notes":
                UpdateUtils.ShowReleaseNotes(sender ?? this, e);
                break;
            case "show-logs":
                OpenLogFile();
                break;
            case "open-config":
                OpenConfigFile();
                break;
        }
    }

    private void OpenLogFile()
    {
        try
        {
            Logger.Flush();
            string logFilePath = Logger.CurrentLogFilePath;
            string logDirectory = Path.GetDirectoryName(logFilePath) ?? AppContext.BaseDirectory;
            Directory.CreateDirectory(logDirectory);
            if (!File.Exists(logFilePath))
                File.WriteAllText(logFilePath, string.Empty);
            Process.Start(new ProcessStartInfo(logFilePath) { UseShellExecute = true });
        }
        catch (Exception ex)
        {
            Exception("Could not open the log directory.", ex);
            MessageBox.Show(this, ex.Message, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private void OpenConfigFile()
    {
        try
        {
            ConfigManager.Save();
            ConfigManager.Flush();
            string configPath = ConfigPaths.ConfigFile;
            if (!File.Exists(configPath))
                throw new FileNotFoundException("The configuration file was not created.", configPath);

            Process.Start(new ProcessStartInfo(configPath) { UseShellExecute = true });
        }
        catch (Exception ex)
        {
            Exception("Could not open the configuration file.", ex);
            MessageBox.Show(this, ex.Message, Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    public static void Show(AssemblyVersionInfo info, Icon? icon = null)
    {
        using var dialog = new AboutDialog(info, icon);
        dialog.ShowDialog();
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        LanguageManager.Unregister(this);
        base.OnFormClosed(e);
    }

    private static Version ParseVersionSafe(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
            return new Version(0, 0, 0);

        var match = System.Text.RegularExpressions.Regex.Match(value, @"\d+(\.\d+){1,3}");
        return match.Success && Version.TryParse(match.Value, out var version)
            ? version
            : new Version(0, 0, 0);
    }
}
