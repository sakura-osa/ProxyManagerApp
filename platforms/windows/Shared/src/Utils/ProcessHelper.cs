using System.Diagnostics;
using static Shared.Logging.Logger;

namespace Shared.Utils;

public static class ProcessHelper
{
    public static async Task KillAllByNameAfterDelayAsync(string processName, int delaySeconds)
    {
        if (delaySeconds < 0)
            return;

        await Task.Delay(TimeSpan.FromSeconds(delaySeconds));

        KillAllByName(processName);
    }

    public static async Task KillAllByNamePrefixAfterDelayAsync(
        string processNamePrefix,
        int delaySeconds
    )
    {
        if (delaySeconds < 0)
            return;

        await Task.Delay(TimeSpan.FromSeconds(delaySeconds));

        KillAllByNamePrefix(processNamePrefix);
    }

    public static int KillAllByName(string processName)
    {
        int killed = 0;

        if (string.IsNullOrWhiteSpace(processName))
            return 0;

        var name = processName.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)
            ? processName[..^4]
            : processName;

        foreach (var process in Process.GetProcessesByName(name))
        {
            try
            {
                process.Kill(true);
                process.WaitForExit();
                killed++;
            }
            catch
            {
                // Optionally record the error.
                // Possible causes: insufficient permissions, an exited process, or a system process.
                Info($"{killed} updaters got killed");
            }
        }

        return killed;
    }

    public static List<string> KillAllByNamePrefix(string prefix)
    {
        var killed = new List<string>();

        foreach (var p in Process.GetProcesses())
        {
            try
            {
                if (p.ProcessName.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
                {
                    p.Kill(true);
                    p.WaitForExit();
                    killed.Add($"{p.ProcessName} ({p.Id})");
                }
            }
            catch { }
        }

        return killed;
    }
}
