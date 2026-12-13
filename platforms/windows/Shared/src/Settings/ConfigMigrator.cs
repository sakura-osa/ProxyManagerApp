using System.Text.Json.Nodes;
using Shared.Utils;

namespace Shared.Settings;

public sealed class NewerSchemaException : Exception
{
    public int FoundVersion { get; }

    public NewerSchemaException(int found)
        : base($"config.json uses schema {found}, this version understands up to {ConfigMigrator.CurrentSchema}.")
        => FoundVersion = found;
}

public sealed class LegacyState
{
    public int? WindowX { get; set; }
    public int? WindowY { get; set; }
    public bool? EnablePac { get; set; }
}

public static class ConfigMigrator
{
    public const int CurrentSchema = 4;

    private delegate void Step(JsonObject root, ISecretProtector protector, LegacyState legacy);

    private static readonly (int From, Step Run)[] Steps =
    {
        (1, V1ToV2),
        (2, V2ToV3),
        (3, V3ToV4),
    };

    public static int GetSchema(JsonObject root)
    {
        try { return root["SchemaVersion"]?.GetValue<int>() ?? 1; }
        catch { return 1; }
    }

    public static bool Upgrade(JsonObject root, ISecretProtector protector, LegacyState legacy)
    {
        int version = GetSchema(root);
        if (version > CurrentSchema)
            throw new NewerSchemaException(version);

        bool changed = false;
        foreach (var step in Steps.Where(s => s.From >= version).OrderBy(s => s.From))
        {
            step.Run(root, protector, legacy);
            root["SchemaVersion"] = step.From + 1;
            changed = true;
        }
        return changed;
    }

    private static readonly (string Suffix, string DnsHost)[] LegacyDnsBySuffix =
    {
        ("m.pac", "192.168.79.5"),
        ("h.pac", "192.168.79.6"),
        ("p.pac", "192.168.79.7"),
        ("x.pac", "192.168.79.13"),
    };

    private static void V1ToV2(JsonObject root, ISecretProtector protector, LegacyState legacy)
    {
        var app = root["App"] as JsonObject ?? new JsonObject();
        legacy.WindowX = ReadInt(app, "WindowX");
        legacy.WindowY = ReadInt(app, "WindowY");
        legacy.EnablePac = ReadBool(app, "EnablePac");
        app.Remove("WindowX");
        app.Remove("WindowY");
        app.Remove("EnablePac");
        root["App"] = app.Parent == null ? app : app.DeepClone();

        var upd = root["Updater"] as JsonObject ?? new JsonObject();
        string oldToken = ReadString(upd, "GitHubToken");
        if (oldToken.Length > 0 && !oldToken.StartsWith("plain:", StringComparison.Ordinal)
                                && !oldToken.StartsWith("dpapi:", StringComparison.Ordinal))
        {
            string clear = Crypter.Decrypt(oldToken);
            upd["GitHubToken"] = clear.Length == 0 ? "" : protector.Protect(clear);
        }
        root["Updater"] = upd.Parent == null ? upd : upd.DeepClone();

        var profiles = new JsonObject();
        var seeded = new JsonArray();
        if (root["Proxies"] is JsonObject proxies)
        {
            foreach (var kv in proxies.ToList())
            {
                if (kv.Value is not JsonObject old)
                    continue;

                string id = kv.Key;
                string description = ReadString(old, "Description");
                string url = ReadString(old, "Url");

                var p = new JsonObject
                {
                    ["Name"] = description.Length > 0 ? description : id,
                    ["PacUrl"] = url,
                    ["Icon"] = id,
                };

                foreach (var (suffix, host) in LegacyDnsBySuffix)
                {
                    if (url.EndsWith(suffix, StringComparison.OrdinalIgnoreCase))
                    {
                        p["Dns"] = host;
                        break;
                    }
                }

                profiles[id] = p;
                seeded.Add(id);
            }
        }
        root.Remove("Proxies");
        root["Profiles"] = profiles;
        root["SeededProfileIds"] = seeded;
    }

    private static void V2ToV3(JsonObject root, ISecretProtector protector, LegacyState legacy)
    {
        if (root["Profiles"] is not JsonObject profiles)
            return;

        foreach (var kv in profiles.ToList())
        {
            if (kv.Value is not JsonObject p)
                continue;

            string pacUrl = ReadString(p, "PacUrl");
            string endpoint = ReadString(p, "Endpoint");
            string kind = ReadString(p, "Kind");

            if (string.IsNullOrWhiteSpace(kind))
                p["Kind"] = "pac";

            if (string.IsNullOrWhiteSpace(endpoint) && pacUrl.Length > 0)
                p["Endpoint"] = pacUrl;

            if (pacUrl.Length == 0 && !string.IsNullOrWhiteSpace(ReadString(p, "Endpoint")))
                p["PacUrl"] = ReadString(p, "Endpoint");

            profiles[kv.Key] = p.Parent == null ? p : p.DeepClone();
        }

        root["Profiles"] = profiles;
    }

    private static void V3ToV4(JsonObject root, ISecretProtector protector, LegacyState legacy)
    {
        if (root["BypassDomains"] is JsonArray existing && existing.Count > 0)
            return;

        var arr = new JsonArray();
        foreach (var d in BypassDefaults.List)
            arr.Add(d);
        root["BypassDomains"] = arr;
    }

    private static string ReadString(JsonObject o, string name)
    {
        try { return o[name]?.GetValue<string>() ?? ""; }
        catch { return ""; }
    }

    private static int? ReadInt(JsonObject o, string name)
    {
        try { return o[name]?.GetValue<int>(); }
        catch { return null; }
    }

    private static bool? ReadBool(JsonObject o, string name)
    {
        try { return o[name]?.GetValue<bool>(); }
        catch { return null; }
    }
}
