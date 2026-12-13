using System.Security.Cryptography;

namespace Shared.Settings;

/// <summary>Crash-safe file writes and small helpers shared by the config store.</summary>
public static class AtomicFile
{
    /// <summary>Write to a unique temp file, flush to disk, then swap it into place.</summary>
    public static void WriteAllBytes(string path, byte[] data)
    {
        var dir = Path.GetDirectoryName(path)!;
        Directory.CreateDirectory(dir);

        // Unique name: the app and the updater may both save.
        var tmp = Path.Combine(dir, $"{Path.GetFileName(path)}.{Environment.ProcessId}.{Guid.NewGuid():N}.tmp");
        try
        {
            using (var fs = new FileStream(tmp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                fs.Write(data, 0, data.Length);
                fs.Flush(flushToDisk: true); // survive power loss, not just a process crash
            }

            if (File.Exists(path))
                File.Replace(tmp, path, null, ignoreMetadataErrors: true);
            else
                File.Move(tmp, path);
        }
        finally
        {
            try { if (File.Exists(tmp)) File.Delete(tmp); } catch { /* best effort */ }
        }
    }

    public static byte[] ReadAllBytesShared(string path)
    {
        using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        using var ms = new MemoryStream();
        fs.CopyTo(ms);
        return ms.ToArray();
    }

    public static string Hash(byte[] data) => Convert.ToHexString(SHA256.HashData(data));

    /// <summary>Keep path.1 .. path.N as rolling backups; rotates at most once per minInterval.</summary>
    public static void RotateBackups(string path, int keep, TimeSpan minInterval)
    {
        if (!File.Exists(path))
            return;

        var newest = path + ".1";
        if (File.Exists(newest) && DateTime.UtcNow - File.GetLastWriteTimeUtc(newest) < minInterval)
            return;

        for (int i = keep; i >= 2; i--)
        {
            var from = $"{path}.{i - 1}";
            var to = $"{path}.{i}";
            if (File.Exists(from))
                File.Move(from, to, overwrite: true);
        }
        File.Copy(path, newest, overwrite: true);
    }
}
