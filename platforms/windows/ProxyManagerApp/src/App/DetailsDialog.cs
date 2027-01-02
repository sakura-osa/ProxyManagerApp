using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Drawing;
using System.Reflection;
using System.Windows.Forms;
using Shared.Lang;
using Shared.Utils;


partial class DetailsDialog : Form, ILanguageAware
{
    public DetailsDialog()
    {
        InitializeComponent();
        okButton.Click += (_, _) => Close();
        UiFont.ApplyTo(this);
        FillDetails();
        LanguageManager.Register(this);
    }

    public void ApplyLanguage()
    {
        this.Text = Strings.Form_Details_Title;
        lblProxyRaw.Text = Strings.Details_ProxyRaw;
        lblProxyURL.Text = Strings.Details_AutoProxyURL;
        lblProxyStatus.Text = Strings.Details_ProxyStatus;
        okButton.Text = Strings.Button_OK;
        rtbDetails.Rtf = NetworkInfoProvider.GetActiveIPv4NetworkDetails().ToRtf();
    }
    private void FillDetails()
    {
        ProxySnapshot snapshot = ProxyInfo.GetProxySnapshot();


        PacState state = snapshot.State;
        string? pacUrl = snapshot.PacUrl;
        bool proxyEnabled = snapshot.ProxyEnableRaw;

        txtProxyRaw.Text = proxyEnabled.ToString();
        txtProxyURL.Text = pacUrl ?? Strings.Global_NA;

        string desc = state switch
        {
            PacState.Enabled => Strings.Proxy_Status_ENABLED,
            PacState.Manual => Strings.Proxy_Status_MANUAL,
            PacState.Disabled => Strings.Proxy_Status_DISABLED,
            PacState.Mixed => Strings.Proxy_Status_MIXED,
            _ => Strings.Proxy_Status_UNKNOWN
        };
        txtProxyStatus.Text = desc;

        rtbDetails.Rtf = NetworkInfoProvider.GetActiveIPv4NetworkDetails().ToRtf();
    }

    [Obsolete]
    protected override void OnClosed(EventArgs e)
    {
        LanguageManager.Unregister(this);
        base.OnClosed(e);
    }
}

