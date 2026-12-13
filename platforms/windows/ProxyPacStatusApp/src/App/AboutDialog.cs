using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Drawing;
using System.Reflection;
using System.Windows.Forms;
using Shared.Lang;

using Shared.Utils;
using static Shared.Logging.Logger;


partial class AboutDialog : Form, ILanguageAware
{
    private readonly AssemblyVersionInfo info;
    private Icon picIcon;

    public AboutDialog(AssemblyVersionInfo info, Icon picIcon)
    {
        this.info = info;
        this.picIcon = picIcon;
        InitializeComponent();
        UiFont.ApplyTo(this);
        LanguageManager.Register(this);
    }

    public void ApplyLanguage()
    {
        this.Text = Strings.Form_About_Title;
        if (rtb != null)
            FillMessageText();
    }


    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        rtb.LinkClicked += VersionLink_Clicked;
        FillMessageText();
        picIconBox.Image = picIcon?.ToBitmap();
        txtProduct.Text = info.Product;
        txtVersion.Text = $"{Strings.About_Version}: {ParseVersionSafe(info.InformationalVersion)}";
    }

    private void FillMessageText()
    {
        Version version = ParseVersionSafe(info.InformationalVersion);

        rtb.Rtf =
    $@"{{\rtf1\ansi\uc1
\b {TextHelper.EscapeRtf(info.Product)}\b0\~
{{\field{{\*\fldinst HYPERLINK ""release-notes"" }}{{\fldrslt \ul\cf1 ({version})}}}}
\par\par
\b {TextHelper.EscapeRtf(Strings.About_Description)}:\b0\~ {TextHelper.EscapeRtf(info.Description)}\par
\b {TextHelper.EscapeRtf(Strings.About_Company)}:\b0\~ {TextHelper.EscapeRtf(info.Company)}\par
\b {TextHelper.EscapeRtf(Strings.About_Product)}:\b0\~ {TextHelper.EscapeRtf(info.Product)}\par
\b {TextHelper.EscapeRtf(Strings.About_TargetFramework)}:\b0\~ {TextHelper.EscapeRtf(info.TargetFramework)}\par
\b {TextHelper.EscapeRtf(Strings.About_Copyright)}:\b0\~ {TextHelper.EscapeRtf(info.Copyright)}
}}";

    }

    private void VersionLink_Clicked(object? sender, LinkClickedEventArgs e)
    {
        UpdateUtils.ShowReleaseNotes(null!, null!);
    }


    public static void Show(AssemblyVersionInfo info, Icon? icon = null)
    {
        using (var dlg = new AboutDialog(info, icon!))
        {
            dlg.ShowDialog();
        }
    }

    [Obsolete]
    protected override void OnClosed(EventArgs e)
    {
        LanguageManager.Unregister(this);
        base.OnClosed(e);
    }

    private static Version ParseVersionSafe(string? s)
    {
        if (string.IsNullOrWhiteSpace(s))
        {
            Warn("[UPDATE][WARN] empty version, fallback to 0.0.0");
            return new Version(0, 0, 0);
        }

        var match = System.Text.RegularExpressions.Regex.Match(s, @"\d+(\.\d+){1,3}");

        if (!match.Success)
        {
            Warn($"[UPDATE][WARN] version regex failed: '{s}'");
            return new Version(0, 0, 0);
        }

        if (Version.TryParse(match.Value, out var v))
            return v;

        Warn($"[UPDATE][WARN] Version.TryParse failed: '{match.Value}'");
        return new Version(0, 0, 0);
    }

}
