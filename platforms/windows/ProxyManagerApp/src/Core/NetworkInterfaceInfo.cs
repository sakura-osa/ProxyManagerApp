using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using Shared.Lang;
using Shared.Utils;

// Represents a single IPv4 address and subnet mask.
public class IPv4Info
{
    public IPAddress? Address { get; set; }
    public IPAddress? Mask { get; set; }

    public override string ToString()
        => $"{Address} / {Mask}";
}

// Represents a network interface.
public class NetworkInterfaceInfo
{
    public string Name { get; set; } = "";
    public string Description { get; set; } = "";
    public string MACAddress { get; set; } = "";
    public bool DhcpEnabled { get; set; }
    public List<IPv4Info> IPv4Addresses { get; set; } = new();
    public List<IPAddress> Gateways { get; set; } = new();
    public List<IPAddress> DnsServers { get; set; } = new();
    public NetworkInterfaceType InterfaceType { get; set; }

    // ===== TEXT =====
    public override string ToString()
    {
        var sb = new System.Text.StringBuilder();

        sb.AppendLine($"[{Name}] ({InterfaceType})");
        sb.AppendLine($"  {Localization.Get("Network_Description")}: {Description}");
        sb.AppendLine($"  {Localization.Get("Network_MacAddress")}: {MACAddress}");
        sb.AppendLine($"  {Localization.Get("Network_DhcpEnabled")}: {(DhcpEnabled ? Localization.Get("Network_DhcpYes") : Localization.Get("Network_DhcpNo"))}");

        foreach (var ip in IPv4Addresses)
            sb.AppendLine($"  {Localization.Get("Network_IpAddress")}: {ip}");

        foreach (var gw in Gateways)
            sb.AppendLine($"  {Localization.Get("Network_Gateway")}: {gw}");

        if (DnsServers.Count > 0)
        {
            sb.AppendLine($"  {Localization.Get("Network_DnsServers")}:");
            foreach (var dns in DnsServers)
                sb.AppendLine($"    {dns}");
        }

        return sb.ToString().TrimEnd();
    }

    // ===== RTF =====
    public string ToRtf()
    {
        var sb = new System.Text.StringBuilder();

        sb.Append(@"\b ");
        sb.Append(TextHelper.EscapeRtf(Name));
        sb.Append(@" \b0\~(");
        sb.Append(TextHelper.EscapeRtf(InterfaceType.ToString()));
        sb.Append(@")\par");
        // sb.Append(TextHelper.RtfHorizontalLine());
        sb.Append(@"----------------------------------------------------------\par");
        sb.Append(@"\b " + TextHelper.EscapeRtf(Localization.Get("Network_Description")) + @":\b0\~ ");
        sb.Append(TextHelper.EscapeRtf(Description));
        sb.Append(@"\par");

        sb.Append(@"\b " + TextHelper.EscapeRtf(Localization.Get("Network_MacAddress")) + @":\b0\~ ");
        sb.Append(TextHelper.EscapeRtf(MACAddress));
        sb.Append(@"\par");

        sb.Append(@"\b " + TextHelper.EscapeRtf(Localization.Get("Network_DhcpEnabled")) + @":\b0\~ ");
        sb.Append(TextHelper.EscapeRtf(DhcpEnabled ? Localization.Get("Network_DhcpYes") : Localization.Get("Network_DhcpNo")));
        sb.Append(@"\par");

        sb.Append(@"\b " + TextHelper.EscapeRtf(Localization.Get("Network_Ipv4Addresses")) + @":\b0\par");
        foreach (var ip in IPv4Addresses)
        {
            sb.Append(@"\tab ");
            sb.Append(TextHelper.EscapeRtf(ip.ToString()));
            sb.Append(@"\par");
        }

        if (Gateways.Count > 0)
        {
            sb.Append(@"\b " + TextHelper.EscapeRtf(Localization.Get("Network_Gateways")) + @":\b0\par");
            foreach (var gw in Gateways)
            {
                sb.Append(@"\tab ");
                sb.Append(TextHelper.EscapeRtf(gw.ToString()));
                // sb.Append(@"\par");
                sb.Append(@"\line");
            }
        }

        if (DnsServers.Count > 0)
        {
            sb.Append(@"\b " + TextHelper.EscapeRtf(Localization.Get("Network_DnsServers")) + @":\b0\par");
            foreach (var dns in DnsServers)
            {
                sb.Append(@"\tab ");
                sb.Append(TextHelper.EscapeRtf(dns.ToString()));
                // sb.Append(@"\par");
                sb.Append(@"\line");
            }
        }

        return sb.ToString();
    }
}
public static class NetworkRtfExtensions
{
    public static string ToRtf(this IEnumerable<NetworkInterfaceInfo> interfaces)
    {
        var sb = new System.Text.StringBuilder();

        sb.Append(@"{\rtf1\ansi\uc1\deff0 ");
        sb.Append(@"\fs20 "); // 10pt

        foreach (var ni in interfaces)
        {
            sb.Append(ni.ToRtf());
            sb.Append(@"\line ");
            // sb.Append(TextHelper.RtfHorizontalLine());
            sb.Append(@"=============================\par");
        }

        sb.Append("}");
        return sb.ToString();
    }
}


// Primary utility class.
public static class NetworkInfoProvider
{
    public static List<NetworkInterfaceInfo> GetActiveIPv4NetworkDetails()
    {
        var result = new List<NetworkInterfaceInfo>();

        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != OperationalStatus.Up)
                continue;
            if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback ||
                ni.NetworkInterfaceType == NetworkInterfaceType.Tunnel)
                continue;

            try
            {
                var props = ni.GetIPProperties();
                var ipv4Unicast = props.UnicastAddresses
                                        .Where(ip => ip.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork)
                                        .ToList();

                if (ipv4Unicast.Count == 0)
                    continue;

                var niInfo = new NetworkInterfaceInfo
                {
                    Name = ni.Name,
                    Description = ni.Description,
                    MACAddress = ni.GetPhysicalAddress().ToString(),
                    InterfaceType = ni.NetworkInterfaceType
                };

                // DHCP state.
                var ipv4Props = props.GetIPv4Properties();
                if (ipv4Props != null)
                    niInfo.DhcpEnabled = ipv4Props.IsDhcpEnabled;

                // IPv4 address.
                foreach (var ip in ipv4Unicast)
                    niInfo.IPv4Addresses.Add(new IPv4Info { Address = ip.Address, Mask = ip.IPv4Mask });

                // Gateway.
                foreach (var gw in props.GatewayAddresses.Where(g => g.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork))
                    niInfo.Gateways.Add(gw.Address);

                // DNS
                foreach (var dns in props.DnsAddresses.Where(d => d.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork))
                    niInfo.DnsServers.Add(dns);

                result.Add(niInfo);
            }
            catch
            {
                continue;
            }
        }

        return result;
    }

    /// <summary>Distinct IPv4 DNS servers across active interfaces, or empty if none / automatic.</summary>
    public static string CurrentDnsSummary()
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var list = new List<string>();
        foreach (var ni in GetActiveIPv4NetworkDetails())
        {
            foreach (var dns in ni.DnsServers)
            {
                string s = dns.ToString();
                if (seen.Add(s))
                    list.Add(s);
            }
        }
        return list.Count == 0 ? "" : string.Join(", ", list);
    }

    public static string CurrentDnsHintLine()
    {
        string summary = CurrentDnsSummary();
        if (string.IsNullOrEmpty(summary))
            summary = Localization.Get("Dns_Automatic");
        return Localization.Get("Label_Dns") + ": " + summary;
    }

}
