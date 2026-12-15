using System.Security.Cryptography;
using System.Text;

namespace Shared.Utils;

/// <summary>
/// LEGACY (config schema v1). The key and IV below are public in the source, so this is obfuscation, not
/// protection. It exists only so ConfigMigrator can read tokens written by 2.1.x and re-protect them with
/// DPAPI. Do not use it for anything new.
/// </summary>
public static class Crypter
{
    private static readonly byte[] Key = Encoding.UTF8.GetBytes("12345678901234561234567890123456"); // 32 bytes = 256-bit key
    private static readonly byte[] IV = Encoding.UTF8.GetBytes("1234567890123456"); // 16 bytes = 128-bit IV

    public static string Encrypt(string plainText)
    {
        using Aes aes = Aes.Create();
        aes.Key = Key;
        aes.IV = IV;
        aes.Padding = PaddingMode.PKCS7;

        ICryptoTransform encryptor = aes.CreateEncryptor(aes.Key, aes.IV);
        using MemoryStream ms = new MemoryStream();
        using (CryptoStream cs = new CryptoStream(ms, encryptor, CryptoStreamMode.Write))
        using (StreamWriter sw = new StreamWriter(cs))
        {
            sw.Write(plainText);
        }
        return Convert.ToBase64String(ms.ToArray());
    }

    public static string Decrypt(string cipherText)
    {
        try
        {
            using Aes aes = Aes.Create();
            aes.Key = Key;
            aes.IV = IV;
            aes.Padding = PaddingMode.PKCS7;

            ICryptoTransform decryptor = aes.CreateDecryptor(aes.Key, aes.IV);
            using MemoryStream ms = new MemoryStream(Convert.FromBase64String(cipherText));
            using CryptoStream cs = new CryptoStream(ms, decryptor, CryptoStreamMode.Read);
            using StreamReader sr = new StreamReader(cs);
            return sr.ReadToEnd();
        }
        catch
        {
            return ""; // Return an empty value when decryption fails.
        }
    }
}
