using System.Security.Cryptography;

namespace Shared.Update;

/// <summary>
/// Verifies a downloaded release zip against the "&lt;hash&gt;  &lt;file&gt;" text produced by CI.
/// This detects corrupt or truncated downloads and mismatched assets. It does not prove authenticity:
/// the hash and the zip come from the same release, so a compromised release is out of scope.
/// </summary>
public static class UpdateChecksum
{
    /// <summary>Extracts the 64-hex-char SHA-256 from checksum file content, or null if it is malformed.</summary>
    public static string? ParseExpected(string? content)
    {
        if (string.IsNullOrWhiteSpace(content))
            return null;

        string first = content.Trim().Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)[0];
        if (first.Length != 64 || !first.All(Uri.IsHexDigit))
            return null;
        return first.ToLowerInvariant();
    }

    public static async Task<string> ComputeAsync(string path, CancellationToken ct = default)
    {
        await using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 81920, useAsync: true);
        byte[] hash = await SHA256.HashDataAsync(fs, ct);
        return Convert.ToHexString(hash).ToLowerInvariant();
    }

    /// <summary>Throws InvalidDataException unless the file matches the expected checksum text.</summary>
    public static async Task VerifyAsync(string zipPath, string? checksumFileContent, CancellationToken ct = default)
    {
        string? expected = ParseExpected(checksumFileContent);
        if (expected == null)
            throw new InvalidDataException("The release checksum file is missing or malformed; refusing to install.");

        string actual = await ComputeAsync(zipPath, ct);
        if (!string.Equals(actual, expected, StringComparison.Ordinal))
            throw new InvalidDataException("The downloaded update does not match its published SHA-256 checksum; it was discarded.");
    }
}
