using Microsoft.Win32;
using System.Net.NetworkInformation;
using Shared.Settings;
using static Shared.Logging.Logger;

/// <summary>
/// Optional per-profile DNS. Before the first change to an adapter its original DNS configuration is
/// recorded in state.json (DHCP vs. static servers), and Restore puts exactly that back. Nothing is
/// restored that this app did not change, and nothing is hardcoded.
/// </summary>
internal static class DnsManager
{
    private const string InterfacesKey = @"SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces";

    private static readonly string[] ExcludedNameParts =
        { "Virtual", "VMware", "Hyper-V", "vEthernet", "Tailscale", "WireGuard", "WAP", "TAP", "TUN", "VPN", "Loopback", "Docker", "WSL", "ZeroTier" };

    public static void Apply(string dns)
    {
        var adapters = GetActiveAdapters();
        var adaptersToChange = adapters.Where(nic =>
        {
            try
            {
                var current = nic.GetIPProperties().DnsAddresses;
                return current.Count != 1 || !current[0].ToString().Equals(dns, StringComparison.OrdinalIgnoreCase);
            }
            catch (NetworkInformationException ex)
            {
                Warn($"Could not inspect DNS for adapter {nic.Name}: {ex.Message}");
                return true;
            }
        }).ToArray();
        if (adaptersToChange.Length == 0)
            return;

        var state = ConfigManager.State;
        lock (state.DnsBackup)
        {
            foreach (var nic in adaptersToChange)
            {
                if (state.DnsBackup.ContainsKey(nic.Id))
                    continue;
                state.DnsBackup[nic.Id] = ReadOriginal(nic.Id);
            }
        }
        ConfigManager.SaveState();
        ConfigManager.Flush();

        Parallel.ForEach(adaptersToChange, nic =>
        {
            if (!IsSafeName(nic.Name)) { Warn($"Skipping adapter with unsupported name: {nic.Name}"); return; }
            try
            {
                var current = nic.GetIPProperties().DnsAddresses;
                if (current.Count == 1 && current[0].ToString().Equals(dns, StringComparison.OrdinalIgnoreCase))
                    return;
            }
            catch (NetworkInformationException ex)
            {
                Warn($"Could not inspect DNS for adapter {nic.Name}: {ex.Message}");
            }
            NetshRunner.Run($"interface ip set dns name=\"{nic.Name}\" static {dns} validate=no");
        });
    }

    public static void Restore()
    {
        var state = ConfigManager.State;
        Dictionary<string, DnsBackupEntry> backup;
        lock (state.DnsBackup)
            backup = new Dictionary<string, DnsBackupEntry>(state.DnsBackup);
        if (backup.Count == 0)
            return;

        var byId = GetActiveAdapters().ToDictionary(n => n.Id, n => n);
        var restored = new List<string>();

        Parallel.ForEach(backup, kv =>
        {
            if (!byId.TryGetValue(kv.Key, out var nic) || !IsSafeName(nic.Name))
                return; // adapter not present now; keep the backup for later
            if (RestoreOne(nic.Name, kv.Value))
                lock (restored) restored.Add(kv.Key);
        });

        if (restored.Count > 0)
        {
            lock (state.DnsBackup)
                foreach (var id in restored)
                    state.DnsBackup.Remove(id);
            ConfigManager.SaveState();
        }
    }

    private static bool RestoreOne(string name, DnsBackupEntry original)
    {
        if (original.Dhcp || original.Servers.Count == 0)
            return NetshRunner.Run($"interface ip set dns name=\"{name}\" source=dhcp");

        bool ok = NetshRunner.Run($"interface ip set dns name=\"{name}\" static {original.Servers[0]} validate=no");
        for (int i = 1; i < original.Servers.Count && ok; i++)
            ok = NetshRunner.Run($"interface ip add dns name=\"{name}\" addr={original.Servers[i]} index={i + 1} validate=no");
        return ok;
    }

    /// <summary>Empty/missing NameServer value means DNS comes from DHCP.</summary>
    internal static DnsBackupEntry ReadOriginal(string interfaceGuid)
    {
        try
        {
            using var key = Registry.LocalMachine.OpenSubKey($@"{InterfacesKey}\{interfaceGuid}");
            return ParseNameServer(key?.GetValue("NameServer") as string);
        }
        catch (Exception ex)
        {
            Warn($"Could not read DNS of {interfaceGuid}: {ex.Message}");
            return new DnsBackupEntry { Dhcp = true };
        }
    }

    internal static DnsBackupEntry ParseNameServer(string? raw)
    {
        var servers = (raw ?? "")
            .Split(new[] { ',', ' ', ';' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(s => System.Net.IPAddress.TryParse(s, out _))
            .ToList();
        return new DnsBackupEntry { Dhcp = servers.Count == 0, Servers = servers };
    }

    private static bool IsSafeName(string name) => name.Length > 0 && !name.Contains('"');

    private static NetworkInterface[] GetActiveAdapters() =>
        NetworkInterface.GetAllNetworkInterfaces()
            .Where(nic =>
                nic.OperationalStatus == OperationalStatus.Up &&
                nic.NetworkInterfaceType != NetworkInterfaceType.Loopback &&
                nic.NetworkInterfaceType != NetworkInterfaceType.Tunnel &&
                nic.NetworkInterfaceType != NetworkInterfaceType.Ppp &&
                !ExcludedNameParts.Any(x =>
                    nic.Name.Contains(x, StringComparison.OrdinalIgnoreCase) ||
                    nic.Description.Contains(x, StringComparison.OrdinalIgnoreCase)))
            .ToArray();
}
