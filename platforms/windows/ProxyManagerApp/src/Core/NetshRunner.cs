using System.Diagnostics;
using static Shared.Logging.Logger;

/// <summary>Runs netsh with output captured (no deadlock on large output) and a hard timeout.</summary>
internal static class NetshRunner
{
    public static bool Run(string args, int timeoutMs = 4000)
    {
        try
        {
            using var p = new Process
            {
                StartInfo = new ProcessStartInfo("netsh", args)
                {
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true,
                },
            };
            p.Start();
            var stdout = p.StandardOutput.ReadToEndAsync();
            var stderr = p.StandardError.ReadToEndAsync();

            if (!p.WaitForExit(timeoutMs))
            {
                try { p.Kill(entireProcessTree: true); } catch { /* ignore */ }
                Warn($"netsh timed out: {args}");
                return false;
            }

            if (p.ExitCode != 0)
            {
                Warn($"netsh failed ({p.ExitCode}): {args} :: {stdout.Result.Trim()} {stderr.Result.Trim()}");
                return false;
            }
            return true;
        }
        catch (Exception ex)
        {
            Exception($"netsh {args}", ex);
            return false;
        }
    }
}
