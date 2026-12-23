using Shared.Lang;
using System.Diagnostics;
using System.IO.Compression;
using System.Net.Http.Headers;
using System.Reflection;
using Shared.IPC;
using Shared.Update;
using Shared.Utils;
using static Shared.Logging.Logger;

public static class UpdateService
{

    private const string CHANGELOG_FILE = "CHANGELOG.md";

    public static async Task CheckAndUpdateAsync(
        bool? forceShowDialog = false,
        IWin32Window? owner = null
    )
    {
        UpdateCheckResult? result;

        Info("Starting quiet update check.");

        try
        {
            result = await CheckForUpdateAsync();
        }
        catch (Exception ex)
        {
            Exception("Update check failed", ex);
            return;
        }

        if (result == null || !result.HasUpdate)
        {
            Info("No update available; already on the latest version.");
            try {
                AppCommandSender.Send(AppCommand.UpdateNotAvailable);
            } catch { }
            return;
        }

        // Notify main app that update is available (best-effort)
        try { AppCommandSender.Send(AppCommand.UpdateAvailable); } catch { }

        if (UpdaterSettings.IsVersionSkipped(result.LatestVersion))
        {
            Info($"Update {result.LatestVersion} is skipped by user preference; not installing.");
            return;
        }

        Exception? workerEx = null;

        try
        {
            string targetExe = VersionHelper.GetTargetExePath();

            await Task.Run(async () =>
            {
                await UpdateService.UpgradeAsync(
                    targetExe,
                    result,
                    progress: null,
                    ct: CancellationToken.None
                );
            }).ConfigureAwait(true);
        }
        catch (Exception ex)
        {
            workerEx = ex;
            Exception("Update failed", ex);
        }

        if (workerEx == null)
            Info("Update completed successfully.");
        else
            Error($"Update failed: {workerEx.Message}");
    }


    public static async Task CheckAndUpdateFromUIAsync(
       bool forceShowDialog,
       IWin32Window? owner = null
   )
    {
        UpdateCheckResult? result;
        Info(forceShowDialog
            ? "Manual update check started."
            : "Background update check started.");

        try
        {
            result = await CheckForUpdateAsync();
        }
        catch (Exception ex)
        {
            Exception("Update check failed", ex);
            if (forceShowDialog)
            {
                MessageBox.Show(
                    string.Format(Strings.Msg_UpdateCheckFailed_Format, ex.Message),
                    Strings.Title_Update,
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
            }
            return;
        }

        if (result == null || !result.HasUpdate)
        {
            Info("No update available; already on the latest version.");
            if (forceShowDialog)
            {
                MessageBox.Show(
                    UpdateMessageFormatter.AlreadyUpToDate(
                        result?.CurrentVersion ?? VersionHelper.GetCurrentVersion()),
                    Strings.Title_Update,
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information
                );
            }
            else
            {
                try { AppCommandSender.Send(AppCommand.UpdateNotAvailable); } catch { }
            }
            return;
        }

        Info($"Update available: {result.LatestVersion} (current {result.CurrentVersion}).");

        if (UpdaterSettings.IsVersionSkipped(result.LatestVersion))
        {
            Info($"Update {result.LatestVersion} is skipped by user preference; not offering install.");
            if (forceShowDialog)
            {
                MessageBox.Show(
                    String.Format(Strings.Msg_ThisVersionSkipped, result.LatestVersion),
                    Strings.Title_Update,
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information
                );
            }
            return;
        }

        using var dlg = new UpdateDialog(result);
        // Force the dialog to open at the screen center.
        dlg.StartPosition = System.Windows.Forms.FormStartPosition.CenterScreen;

        // When an owner is provided, show the dialog modally on the UI thread and window hierarchy.
        if (owner != null)
            dlg.ShowDialog(owner);
        else
            dlg.ShowDialog(); // The user chooses to update or cancel.
    }



    private static async Task<UpdateCheckResult?> CheckForUpdateAsync()
    {
        UpdateCheckResult? result;

        // Record the check time after an attempt is made.
        UpdaterSettings.LastCheck = DateTime.Now;

        try
        {
            string? token = UpdaterSettings.GitHubToken;
            Debug($"Querying GitHub releases for {UpdaterSettings.GitHubRepository} (token present={!string.IsNullOrEmpty(token)}).");
            result = await GitHubUpdateChecker.CheckAsync(token, UpdaterSettings.GitHubRepository);

            if (result?.HasUpdate == true)
                Info($"Update check found {result.LatestVersion} (current {result.CurrentVersion}).");
            else
                Debug($"Update check completed: no newer release (current {result?.CurrentVersion}).");
        }
        catch
        {
            throw;
        }
        finally
        {
            UpdaterSettings.LastCheck = DateTime.Now;
        }

        return result;
    }


    private static void EnsureProcessExitedByKilling(string targetExe, CancellationToken ct, int timeoutMs = 10000)
    {
        string processName = Path.GetFileNameWithoutExtension(targetExe);
        var sw = Stopwatch.StartNew();

        while (Process.GetProcessesByName(processName).Length > 0)
        {
            if (ct.IsCancellationRequested)
                return;

            if (sw.ElapsedMilliseconds > timeoutMs)
            {
                // Force remaining processes to exit after a timeout.
                foreach (var p in Process.GetProcessesByName(processName))
                {
                    try
                    {
                        p.Kill();
                    }
                    catch { }
                }
                break;
            }
            Thread.Sleep(300);
        }
    }

    private static void EnsureProcessExited(
        string targetExe,
        CancellationToken ct,
        int timeoutMs = 10000)
    {
        string exeName = Path.GetFileName(targetExe);
        Debug($"Waiting for process to exit: {exeName} (path={targetExe})");
        string processName = Path.GetFileNameWithoutExtension(targetExe);

        var sw = Stopwatch.StartNew();
        bool exitCommandSent = false;

        while (true)
        {
            if (ct.IsCancellationRequested)
                return;

            var processes = Process.GetProcessesByName(processName);

            if (processes.Length == 0)
                return;

            if (!exitCommandSent)
            {
                // Use IPC event to request the running instance to exit instead of
                // launching a new process which may trigger elevation/UI and cause races.
                try
                {
                    if (Shared.IPC.AppCommandSender.Send(Shared.IPC.AppCommand.Exit))
                    {
                        Info($"Sent IPC exit command to {exeName}.");
                    }
                    else
                    {
                        Warn($"IPC exit command to {exeName} failed (no running instance detected).");
                    }
                }
                catch (Exception ex)
                {
                    Warn($"Exception while sending IPC exit: {ex.Message}");
                }

                exitCommandSent = true;
            }

            if (sw.ElapsedMilliseconds > timeoutMs)
            {
                // Do not force-kill here; only report the timeout.
                Warn($"Timeout waiting for {exeName} to exit after {timeoutMs}ms.");
                return;
            }

            Thread.Sleep(300);
        }
    }
    /// <param name="progress">
    /// Optional. When null, the upgrade runs silently without UI progress reporting.
    /// </param>
    public static async Task UpgradeAsync(
        string targetExe,
        UpdateCheckResult r,
        IProgress<UpdateProgress>? progress,
        CancellationToken ct,
        bool startAfterUpdate = true
    )
    {
        string tmpDir = Path.Combine(
            Path.GetTempPath(),
            "ProxyPacUpdater",
            Guid.NewGuid().ToString()
        );
        Directory.CreateDirectory(tmpDir);

        string zipFile = Path.Combine(tmpDir, "update.zip");

        try
        {
            Info($"Upgrading to {r.LatestVersion} (current {r.CurrentVersion}, repo {r.Repository}).");

            // ===== Download =====
            ReportStep(
                progress,
                UpdateStage.Downloading,
                0,
                "Downloading update..."
            );

            Debug($"Downloading release asset id={r.AssetId} to {zipFile}");
            await DownloadAssetAsync(
                r.AssetId,
                zipFile,
                UpdaterSettings.GitHubToken!,
                r.Repository,
                progress,
                ct
            );
            long zipBytes = new FileInfo(zipFile).Length;
            Info($"Download finished ({zipBytes:N0} bytes).");

            // ===== Verify + Extract =====
            // Verify before anything from the zip is used (detects corrupt/truncated/mismatched downloads).
            ReportStep(progress, UpdateStage.Downloading, 100, "Verifying download...", alwaysLog: true);
            if (r.ChecksumAssetId == 0)
            {
                Error("Release has no .sha256 checksum asset; refusing to install.");
                throw new InvalidDataException("This release has no .sha256 checksum file; refusing to install.");
            }
            Debug($"Fetching checksum asset id={r.ChecksumAssetId}");
            string checksumText = await DownloadAssetTextAsync(r.ChecksumAssetId, UpdaterSettings.GitHubToken, r.Repository, ct);
            await UpdateChecksum.VerifyAsync(zipFile, checksumText, ct);
            Info("SHA-256 checksum verified.");

            ReportStep(
                progress,
                UpdateStage.Extracting,
                0,
                "Extracting files..."
            );
            ZipFile.ExtractToDirectory(zipFile, tmpDir, true);
            Info($"Extracted package to {tmpDir}");

            // ===== Process updater and changelog =====
            try
            {
                var updaterFiles = Directory.GetFiles(
                    tmpDir,
                    "ProxyPacUpdater.exe",
                    SearchOption.AllDirectories
                );
                if (updaterFiles.Length > 0)
                {
                    string updaterSrc = updaterFiles[0];
                    string destNew = Path.Combine(
                        AppContext.BaseDirectory,
                        "ProxyPacUpdater.new.exe"
                    );
                    File.Copy(updaterSrc, destNew, overwrite: true);
                    Info($"Staged updater replacement from package: {destNew}");
                }

                var changelogFiles = Directory.GetFiles(
                    tmpDir,
                    CHANGELOG_FILE,
                    SearchOption.AllDirectories
                );
                if (changelogFiles.Length > 0)
                {
                    string changelogSrc = changelogFiles[0];
                    string changelogDest = Path.Combine(
                        Path.GetDirectoryName(targetExe)
                            ?? AppContext.BaseDirectory,
                        CHANGELOG_FILE
                    );

                    File.Copy(changelogSrc, changelogDest, overwrite: true);
                    Info($"Copied changelog to: {changelogDest}");
                }

                // Shipped defaults are replaced on every update. The user's config.json lives in %AppData% and is never touched here.
                var defaultsFiles = Directory.GetFiles(
                    tmpDir,
                    "config.default.json",
                    SearchOption.AllDirectories
                );
                if (defaultsFiles.Length > 0)
                {
                    string defaultsDest = Path.Combine(
                        Path.GetDirectoryName(targetExe) ?? AppContext.BaseDirectory,
                        "config.default.json"
                    );
                    File.Copy(defaultsFiles[0], defaultsDest, overwrite: true);
                    Info($"Updated shipped defaults: {defaultsDest}");
                }
            }
            catch (Exception ex)
            {
                Warn($"Failed to stage updater replacement: {ex.Message}");
            }

            // ===== Install =====
            ReportStep(
                progress,
                UpdateStage.Installing,
                100,
                "Installing update..."
            );
            Info($"Installing update to {targetExe} (startAfterUpdate={startAfterUpdate}).");

            ct.ThrowIfCancellationRequested();
            // Exit Main app and start update
            StartReplaceAndRestart(targetExe, tmpDir, ct, startAfterUpdate);

            // ===== Complete =====
            ReportStep(
                progress,
                UpdateStage.Completed,
                100,
                "Update completed"
            );
            Info("Update install stage finished.");
        }
        catch (OperationCanceledException)
        {
            Info("Update canceled.");
            throw;
        }
        catch (Exception ex)
        {
            Info($"Update failed: {ex.Message}");

            progress?.Report(
                new UpdateProgress
                {
                    Stage = UpdateStage.Failed,
                    Percent = 0,
                    Message = ex.Message,
                }
            );
            throw;
        }
    }


    private static void ReportStep_old(
        IProgress<UpdateProgress> progress,
        UpdateStage stage,
        int percent,
        string message
    )
    {
        Info(message);

        progress?.Report(
            new UpdateProgress
            {
                Stage = stage,
                Percent = percent,
                Message = message,
            }
        );
    }
    private static int _lastPctLogged = -1;

    private static void ReportStep(
        IProgress<UpdateProgress>? progress,
        UpdateStage stage,
        int percent,
        string message,
        bool alwaysLog = false // Controls whether the step is always written to the log.
    )
    {
        // Throttle log writes to every 5% or whenever alwaysLog is true.
        if (alwaysLog || percent >= _lastPctLogged + 5 || percent == 100)
        {
            Info(message);
            _lastPctLogged = percent;
        }

        progress?.Report(
            new UpdateProgress
            {
                Stage = stage,
                Percent = percent,
                Message = message,
            }
        );
    }


    // Replace the main application and restart.
    private static void StartReplaceAndRestart_old(string targetExe, string tmpDir, CancellationToken ct)
    {

        Info("Start applying updates");
        // EnsureProcessExited(targetExe, ct);
        string processName = Path.GetFileNameWithoutExtension(targetExe);

        // Wait for the target process to exit and respond to cancellation.
        while (Process.GetProcessesByName(processName).Length > 0)
        {
            if (ct.IsCancellationRequested)
                return;
            Thread.Sleep(300);
        }

        if (ct.IsCancellationRequested)
            return;

        string newExe = Path.Combine(tmpDir, Path.GetFileName(targetExe));

        // The running executable cannot replace itself directly.
        // Write the new executable as "<name>.new.exe" for replacement after the next launch.
        try
        {
            string currentExePath = Process.GetCurrentProcess().MainModule?.FileName ?? string.Empty;
            if (!string.IsNullOrEmpty(currentExePath)
                && string.Equals(
                    Path.GetFullPath(targetExe),
                    Path.GetFullPath(currentExePath),
                    StringComparison.OrdinalIgnoreCase
                ))
            {
                string dir = Path.GetDirectoryName(targetExe) ?? AppContext.BaseDirectory;
                string newName = Path.Combine(dir, Path.GetFileNameWithoutExtension(targetExe) + ".new.exe");
                File.Copy(newExe, newName, overwrite: true);
                Info($"Self-update: wrote updater replacement to {newName}");
                return;
            }
        }
        catch (Exception ex)
        {
            Warn($"Self-update check failed: {ex.Message}");
            // fall through to normal replace attempt
        }

        File.Copy(newExe, targetExe, overwrite: true);

        // Start the new application.
        Process.Start(new ProcessStartInfo { FileName = targetExe, UseShellExecute = true });
        // ProcessRunner.Run(targetExe, out _);
        // Environment.Exit(0);
    }

    /// <param name="progress">
    /// Optional. When null, the upgrade runs silently without UI progress reporting.
    /// </param>
    private static async Task DownloadAssetAsync(
        long assetId,
        string output,
        string token,
        string repository,
        IProgress<UpdateProgress>? progress,
        CancellationToken ct
    )
    {
        string url =
            $"https://api.github.com/repos/{repository}/releases/assets/{assetId}";

        using var http = new HttpClient();
        http.DefaultRequestHeaders.UserAgent.ParseAdd($"ProxyManagerApp/{VersionHelper.GetCurrentVersion()}");
        // An empty token must not send "Authorization: token " (GitHub answers 401 even for public assets).
        if (!string.IsNullOrWhiteSpace(token))
            http.DefaultRequestHeaders.Authorization =
                new AuthenticationHeaderValue("Bearer", token.Trim());
        http.DefaultRequestHeaders.Accept.ParseAdd("application/octet-stream");

        using var resp = await http.GetAsync(
            url,
            HttpCompletionOption.ResponseHeadersRead,
            ct
        );
        resp.EnsureSuccessStatusCode();

        var total = resp.Content.Headers.ContentLength ?? -1L;
        long read = 0;

        await using var src = await resp.Content.ReadAsStreamAsync(ct);
        await using var dst = File.Create(output);

        var buf = new byte[81920];
        int n;

        while ((n = await src.ReadAsync(buf.AsMemory(0, buf.Length), ct)) > 0)
        {
            await dst.WriteAsync(buf.AsMemory(0, n), ct);
            read += n;

            if (total > 0)
            {
                int pct = (int)(read * 100 / total);

                // Record progress in the log; UI reporting is optional.
                ReportStep(
                    progress,
                    UpdateStage.Downloading,
                    pct,
                    $"Downloading... {pct}%"
                );
            }
        }
    }
    private static async Task<string> DownloadAssetTextAsync(long assetId, string? token, string repository, CancellationToken ct)
    {
        string url = $"https://api.github.com/repos/{repository}/releases/assets/{assetId}";

        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(30) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd($"ProxyManagerApp/{VersionHelper.GetCurrentVersion()}");
        if (!string.IsNullOrWhiteSpace(token))
            http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token.Trim());
        http.DefaultRequestHeaders.Accept.ParseAdd("application/octet-stream");

        using var resp = await http.GetAsync(url, ct);
        resp.EnsureSuccessStatusCode();
        return await resp.Content.ReadAsStringAsync(ct);
    }

    private static void EnsureOldProcessExited(string targetExe, CancellationToken ct, int timeoutMs = 10000)
    {
        Debug("Ensuring previous application process has exited before restart");
        string exeName = Path.GetFileName(targetExe);
        string processName = Path.GetFileNameWithoutExtension(targetExe);

        // Record the PIDs of the existing processes before startup.
        var oldPids = Process.GetProcessesByName(processName).Select(p => p.Id).ToHashSet();

        var sw = Stopwatch.StartNew();
        bool exitCommandSent = false;

        while (true)
        {
            if (ct.IsCancellationRequested) return;

            // Only process PIDs from the old process set.
            var processes = Process.GetProcessesByName(processName)
                                   .Where(p => oldPids.Contains(p.Id))
                                   .ToArray();

            if (processes.Length == 0) return;

            if (!exitCommandSent)
            {
                // Prefer IPC to request exit. If the IPC Send returns false, no running instance
                // is detected via event handle; still mark as sent to avoid repeatedly trying.
                try
                {
                    if (Shared.IPC.AppCommandSender.Send(Shared.IPC.AppCommand.Exit))
                        Info($"Sent IPC exit command to {exeName} (old PIDs: {string.Join(',', oldPids)})");
                    else
                        Warn($"IPC exit command to {exeName} failed (maybe no listener). Old PIDs: {string.Join(',', oldPids)}");
                }
                catch (Exception ex)
                {
                    Warn($"Exception while sending IPC exit: {ex.Message}");
                }

                exitCommandSent = true;
            }

            if (sw.ElapsedMilliseconds > timeoutMs)
            {
                Warn($"Timeout waiting for {exeName} to exit after {timeoutMs}ms. Attempting to kill remaining processes.");

                // As a last resort, attempt to kill remaining old processes (best-effort)
                foreach (var p in processes)
                {
                    try
                    {
                        p.Kill(entireProcessTree: true);
                        Info($"Killed process {p.ProcessName} (PID {p.Id}) as last resort.");
                    }
                    catch (Exception ex)
                    {
                        Warn($"Failed to kill process {p.ProcessName} (PID {p.Id}): {ex.Message}");
                    }
                }

                return;
            }

            Thread.Sleep(300);
        }
    }

    private static void StartReplaceAndRestart(string targetExe, string tmpDir, CancellationToken ct, bool startAfterUpdate = true)
    {
        Info("Start applying updates");

        // 1. Wait for the old process to exit.
        EnsureOldProcessExited(targetExe, ct);

        // 2. Copy the update files.
        string newExe = Path.Combine(tmpDir, Path.GetFileName(targetExe));
        string currentExePath = Process.GetCurrentProcess().MainModule?.FileName ?? string.Empty;

        try
        {
            // Self-update logic: replace the updater itself.
            if (!string.IsNullOrEmpty(currentExePath) &&
                string.Equals(Path.GetFullPath(targetExe), Path.GetFullPath(currentExePath), StringComparison.OrdinalIgnoreCase))
            {
                string dir = Path.GetDirectoryName(targetExe) ?? AppContext.BaseDirectory;
                string newName = Path.Combine(dir, Path.GetFileNameWithoutExtension(targetExe) + ".new.exe");

                File.Copy(newExe, newName, overwrite: true);
                Info($"Self-update: wrote updater replacement to {newName}");

                // Start the new updater version, then exit the current updater.
                UpdaterLauncher.StartTargetExe(newName);
                return;
            }
        }
        catch (Exception ex)
        {
            Warn($"Self-update check failed: {ex.Message}");
        }

        // 3 Replace the exe safely: stage next to the target, keep the previous exe as ".old.exe",
        //   and put it back if the swap fails. The app deletes ".old.exe" after a clean start.
        string installDir = Path.GetDirectoryName(targetExe) ?? AppContext.BaseDirectory;
        string baseName = Path.GetFileNameWithoutExtension(targetExe);
        string staged = Path.Combine(installDir, baseName + ".staged.exe");
        string oldExe = Path.Combine(installDir, baseName + ".old.exe");
        try
        {
            File.Copy(newExe, staged, overwrite: true);
            if (new FileInfo(staged).Length != new FileInfo(newExe).Length)
                throw new IOException("Staged file size does not match the downloaded file.");

            if (File.Exists(targetExe))
                File.Move(targetExe, oldExe, overwrite: true);

            try
            {
                File.Move(staged, targetExe);
            }
            catch
            {
                if (File.Exists(oldExe) && !File.Exists(targetExe))
                    File.Move(oldExe, targetExe);
                throw;
            }

            Info($"Updated {targetExe} with new version (previous kept as {Path.GetFileName(oldExe)})");
        }
        catch (Exception ex)
        {
            Error($"Failed to replace {targetExe}: {ex.Message}");
            try { if (File.Exists(staged)) File.Delete(staged); } catch { /* best effort */ }

            // The old version is still in place: start it again rather than leaving the user without the app.
            if (startAfterUpdate && File.Exists(targetExe))
                UpdaterLauncher.StartTargetExe(targetExe);
            return;
        }

        // 4. Start the new application and exit the updater when requested.
        if (startAfterUpdate)
        {
            UpdaterLauncher.StartTargetExe(targetExe);
        }
        else
        {
            Info($"Update applied to {targetExe}. Not auto-starting per caller request.");
        }
    }

    // Start the new application and exit the updater.
    private static class UpdaterLauncher
    {
        public static void StartTargetExe(string targetExe)
        {
            Process.Start(new ProcessStartInfo
            {
                FileName = targetExe,
                UseShellExecute = true
            });
            Info($"Started {targetExe}, exiting updater.");
            Environment.Exit(0);
        }
    }

}


