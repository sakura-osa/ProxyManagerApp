using System.Net;
using System.Text.Json;
using System.Text.Json.Nodes;
using Shared.Logging;
using Shared.Notifications;
using Shared.Settings;
using Shared.Update;
using Shared.Utils;

// Plain harness: each Test(...) runs in a fresh temp install/data dir; any exception or failed Check fails the run.
internal static class Program
{
    private static int _failed, _passed;
    private static string _fix = "";

    private static int Main()
    {
        Logger.Configure(minLevel: LogLevel.Off);
        _fix = Path.Combine(AppContext.BaseDirectory, "fixtures");

        Test("fresh install seeds defaults and writes config + state", FreshInstall);
        Test("v1 config migrates: profiles, dns backfill, token, state, backup", MigrateV1);
        Test("migration is idempotent across restarts", MigrationIdempotent);
        Test("legacy config beside the exe is imported and preserved", LegacyImport);
        Test("truncated config.json restores from rolling backup", CorruptRestoresBackup);
        Test("garbage config with no backup falls back to defaults, file is kept", GarbageNoBackup);
        Test("pre-upgrade snapshot is used when everything else fails", SnapshotRestore);
        Test("newer schema is read-only and never overwritten", NewerSchemaReadOnly);
        Test("unknown fields survive a load/save round trip", UnknownFieldsPreserved);
        Test("safe mode after repeated startup failures", SafeModeAfterCrashLoop);
        Test("new built-in profile is added once; deleted ones stay deleted", BuiltInsOnce);
        Test("external edit reloads; bad edit is rejected and keeps old settings", ExternalEdit);
        Test("concurrent saves never produce a corrupt file", ConcurrentSaves);
        Test("profile validator", Validator);
        Test("manual proxy defaults for WinHTTP and DNS", ManualProxyDefaults);
        Test("external local manual proxy detection", LocalManualProxyDetection);
        Test("profile with PAC + manual can be applied in either mode", ProfileModes);
        Test("update checksum parse/verify", Checksum);
        Test("dns original-state parsing (dhcp vs static)", DnsParsing);
        Test("privacy notification message includes host details", PrivacyNotificationMessage);
        Test("token can be set, changed and cleared", TokenRoundTrip);
        Test("semver comparison matches shared fixture", SemVerFixture);
        Test("release asset names follow the contract", AssetNames);
        Test("release json: asset, checksum, prerelease handling", ReleaseJson);
        Test("up-to-date update message includes current version", UpToDateMessageIncludesCurrentVersion);
        Test("bypass CIDR expands to WinINET wildcards", BypassExpansion);
        Test("RTF escaping preserves Unicode text", RtfUnicode);
        Test("DNS leak blacklist setting defaults and round-trips", DnsBlacklistSetting);
        Test("shipped default profiles are valid and include manual ones", DefaultProfilesValid);
        Test("upgrade offers new manual profiles once; deleted ones stay deleted", UpgradeOffersManualProfilesOnce);

        Console.WriteLine($"\n{_passed} passed, {_failed} failed");
        return _failed == 0 ? 0 : 1;
    }

    // ------------------------------------------------------------------ infrastructure

    private sealed class Env : IDisposable
    {
        public string Root = Path.Combine(Path.GetTempPath(), "pm-tests-" + Guid.NewGuid().ToString("N"));
        public string Install => Path.Combine(Root, "install");
        public string Data => Path.Combine(Root, "data");

        public Env(bool withDefaults = true)
        {
            Directory.CreateDirectory(Install);
            Directory.CreateDirectory(Data);
            if (withDefaults)
                File.Copy(Path.Combine(_fix, "config.default.json"), Path.Combine(Install, "config.default.json"));
            ConfigPaths.Override(Install, Data);
            ConfigManager.ResetForTests();
            ConfigManager.Protector = new PlainSecretProtector();
            ConfigManager.BackupMinInterval = TimeSpan.Zero;
        }

        public string ConfigFile => Path.Combine(Data, "config.json");
        public string StateFile => Path.Combine(Data, "state.json");
        public JsonObject ReadConfigJson() => JsonNode.Parse(File.ReadAllText(ConfigFile))!.AsObject();
        public void Restart() => ConfigManager.ResetForTests();

        public void Dispose()
        {
            ConfigManager.ResetForTests();
            ConfigPaths.Override(null, null);
            try { Directory.Delete(Root, true); } catch { }
        }
    }

    private static void Test(string name, Action body)
    {
        try { body(); _passed++; Console.WriteLine("  PASS  " + name); }
        catch (Exception ex) { _failed++; Console.WriteLine("  FAIL  " + name + "\n        " + ex.Message.Replace("\n", "\n        ")); }
    }

    private static void Check(bool ok, string what) { if (!ok) throw new Exception("check failed: " + what); }
    private static void Eq<T>(T expected, T actual, string what)
    {
        if (!EqualityComparer<T>.Default.Equals(expected, actual))
            throw new Exception($"{what}: expected '{expected}', got '{actual}'");
    }

    private static void PrivacyNotificationMessage()
    {
        var notification = new PrivacyNotification
        {
            CheckType = "dns_leak",
            Result = "failed",
            CompletedAtLocal = new DateTime(2027, 1, 2, 20, 0, 0),
            HostName = "test-host",
            IpAddress = "192.0.2.10",
        };
        string message = notification.FormatMessage();
        Check(message.Contains("Check: DNS Leak Check", StringComparison.Ordinal), "localized check label");
        Check(message.Contains("Result: Failed", StringComparison.Ordinal), "localized result label");
        Check(message.Contains("Hostname: test-host", StringComparison.Ordinal), "hostname included");
        Check(message.Contains("IP: 192.0.2.10", StringComparison.Ordinal), "IP included");

        notification = new PrivacyNotification
        {
            CheckType = "dns_leak",
            Result = "error",
            CompletedAtLocal = new DateTime(2027, 1, 2, 20, 0, 0),
            HostName = "test-host",
            IpAddress = "192.0.2.10",
        };
        Check(notification.FormatMessage().Contains("The check encountered an error.", StringComparison.Ordinal), "error body template");
    }

    private static void Install(Env e, string fixture) => File.Copy(Path.Combine(_fix, fixture), e.ConfigFile, true);

    // ------------------------------------------------------------------ tests

    /// <summary>Number of profiles in the shipped config.default.json (so tests do not hard-code it).</summary>
    private static int DefaultProfileCount =>
        JsonDocument.Parse(File.ReadAllText(Path.Combine(_fix, "config.default.json")))
            .RootElement.GetProperty("Profiles").EnumerateObject().Count();

    private static int DefaultManualProfileCount =>
        JsonDocument.Parse(File.ReadAllText(Path.Combine(_fix, "config.default.json")))
            .RootElement.GetProperty("Profiles").EnumerateObject()
            .Count(p => p.Name.StartsWith("manual_", StringComparison.Ordinal));

    private static void DefaultProfilesValid()
    {
        using var e = new Env();
        var cfg = ConfigManager.Current;
        Check(cfg.Profiles.Values.All(p => ProfileValidator.Validate(p) == null), "every shipped profile validates");
        var manual = cfg.Profiles.Where(kv => !kv.Value.IsPac).ToList();
        Check(manual.Count >= 1, "manual-only profiles ship by default");
        Check(manual.All(kv => kv.Value.ResolvedEndpoint() == kv.Value.ManualProxy), "manual profiles resolve to host:port");
        Check(manual.All(kv => !string.IsNullOrWhiteSpace(kv.Value.Dns)), "manual profiles carry the proxy host as DNS");
        Eq("https://browserleaks.com/dns", cfg.App.DnsLeakTestUrl, "interactive test URL default");
    }

    private static void UpgradeOffersManualProfilesOnce()
    {
        using var e = new Env();
        _ = ConfigManager.Current;
        // Simulate an install from before the manual defaults existed.
        ConfigManager.Mutate(c =>
        {
            foreach (var id in c.Profiles.Keys.Where(k => k.StartsWith("manual_")).ToList())
            {
                c.Profiles.Remove(id);
                c.SeededProfileIds.Remove(id);
            }
        });
        ConfigManager.Flush();
        e.Restart();

        var upgraded = ConfigManager.Current;
        Check(upgraded.Profiles.Keys.Count(k => k.StartsWith("manual_")) == DefaultManualProfileCount,
            "all shipped manual defaults offered on upgrade");
        Check(ConfigManager.TakeNotices().Count >= 1, "user is told about the new profiles");

        // A profile the user deletes must stay deleted.
        ConfigManager.Mutate(c => c.Profiles.Remove("manual_default"));
        ConfigManager.Flush();
        e.Restart();
        Check(!ConfigManager.Current.Profiles.ContainsKey("manual_default"), "deleted profile is not offered again");
        Eq(0, ConfigManager.TakeNotices().Count, "no notice the second time");
    }

    private static void FreshInstall()
    {
        using var e = new Env();
        var cfg = ConfigManager.Current;
        Eq(ConfigMigrator.CurrentSchema, cfg.SchemaVersion, "schema");
        Eq(DefaultProfileCount, cfg.Profiles.Count, "profile count");
        Eq(DefaultProfileCount, cfg.SeededProfileIds.Count, "seeded ids");
        Check(File.Exists(e.ConfigFile), "config.json written on first run");
        Check(File.Exists(e.StateFile) || !ConfigManager.State.EnablePac, "state ok");
        Eq("", cfg.Updater.GitHubToken, "no token shipped");
        Eq(0, ConfigManager.TakeNotices().Count, "no notices on clean first run");
    }

    private static void MigrateV1()
    {
        using var e = new Env();
        Install(e, "v1.json");
        var cfg = ConfigManager.Current;

        Eq(ConfigMigrator.CurrentSchema, cfg.SchemaVersion, "schema");
        Eq(4, cfg.Profiles.Count, "profiles carried over");
        Eq("Hosted Proxy", cfg.Profiles["auto_hosted"].Name, "Description -> Name");
        Eq("http://192.168.79.10/h.pac", cfg.Profiles["auto_hosted"].PacUrl, "Url -> PacUrl");
        Eq("192.168.79.6", cfg.Profiles["auto_hosted"].Dns, "dns backfilled like the old hardcoded table");
        Eq("192.168.79.5", cfg.Profiles["auto_hostedx"].Dns, "m.pac dns");
        Check(cfg.Profiles.Values.All(p => ProfileValidator.Validate(p) == null), "all migrated profiles valid");

        Eq("test-token-1234", ConfigManager.Protector.Unprotect(cfg.Updater.GitHubToken), "token re-protected");
        Check(!File.ReadAllText(e.ConfigFile).Contains("test-token-1234"), "token never in clear text");
        Eq("zh-CN", cfg.App.Lang, "language preference survives the migration");

        Eq(462, ConfigManager.State.WindowX, "WindowX moved to state");
        Eq(263, ConfigManager.State.WindowY, "WindowY moved to state");
        Eq(true, ConfigManager.State.EnablePac, "EnablePac moved to state");
        Check(File.Exists(e.ConfigFile + ".v1.bak"), "pre-migration backup kept");
        int migratedProfileCount = JsonDocument.Parse(File.ReadAllText(Path.Combine(_fix, "v1.json")))
            .RootElement.GetProperty("Proxies").EnumerateObject().Count();
        Eq(migratedProfileCount + DefaultProfileCount, cfg.SeededProfileIds.Count, "seeded legacy + shipped ids");
        Eq("auto_hosted", cfg.App.DefaultProfileId, "default profile kept");
    }

    private static void MigrationIdempotent()
    {
        using var e = new Env();
        Install(e, "v1.json");
        _ = ConfigManager.Current; ConfigManager.Flush();
        string first = File.ReadAllText(e.ConfigFile);

        e.Restart();
        _ = ConfigManager.Current; ConfigManager.Flush();
        e.Restart();
        _ = ConfigManager.Current; ConfigManager.Flush();
        Eq(first, File.ReadAllText(e.ConfigFile), "config stable after reloads");
        Eq(0, ConfigManager.TakeNotices().Count, "no notices when nothing happened");
    }

    private static void LegacyImport()
    {
        using var e = new Env();
        File.Copy(Path.Combine(_fix, "v1.json"), Path.Combine(e.Install, "config.json"));
        var cfg = ConfigManager.Current;
        Eq(4, cfg.Profiles.Count, "imported");
        Check(File.Exists(e.ConfigFile), "new config in data dir");
        Check(!File.Exists(Path.Combine(e.Install, "config.json")), "legacy original moved away");
        Check(File.Exists(Path.Combine(e.Install, "config.json.v1.bak")), "legacy original preserved");
    }

    private static void CorruptRestoresBackup()
    {
        using var e = new Env();
        var cfg = ConfigManager.Current;
        ConfigManager.Mutate(c => c.App.AlwaysOnTop = false);      // save #2 -> rotates #1 into .1
        ConfigManager.Flush();
        ConfigManager.Mutate(c => c.App.ShowFloatingForm = false);
        ConfigManager.Flush();
        Check(File.Exists(e.ConfigFile + ".1"), "rolling backup exists");

        File.WriteAllText(e.ConfigFile, File.ReadAllText(e.ConfigFile)[..40]); // truncate
        e.Restart();
        var again = ConfigManager.Current;
        Eq(DefaultProfileCount, again.Profiles.Count, "profiles restored");
        Check(ConfigManager.TakeNotices().Any(n => n.Contains("restored from a backup")), "user told about restore");
        Check(Directory.GetFiles(e.Data, "config.corrupt-*.json").Length == 1, "broken file quarantined");
        ConfigManager.Flush();
        Check(JsonNode.Parse(File.ReadAllText(e.ConfigFile)) != null, "main file valid again");
    }

    private static void GarbageNoBackup()
    {
        using var e = new Env();
        File.WriteAllText(e.ConfigFile, "{{{ not json");
        var cfg = ConfigManager.Current;
        Eq(DefaultProfileCount, cfg.Profiles.Count, "defaults loaded");
        Check(ConfigManager.TakeNotices().Any(n => n.Contains("default settings were loaded")), "notice");
        Check(Directory.GetFiles(e.Data, "config.corrupt-*.json").Length == 1, "garbage kept for inspection");
    }

    private static void SnapshotRestore()
    {
        using var e = new Env();
        _ = ConfigManager.Current;
        ConfigManager.Mutate(c => c.Profiles["manual_default"].Name = "My Manual");
        ConfigManager.SnapshotForUpgrade("2.1.2");
        Check(File.Exists(Path.Combine(e.Data, "backups", "2.1.2", "config.json")), "snapshot written");

        foreach (var f in Directory.GetFiles(e.Data, "config.json*")) File.Delete(f);   // lose main + rolling backups
        File.WriteAllText(e.ConfigFile, "garbage");
        e.Restart();
        Eq("My Manual", ConfigManager.Current.Profiles["manual_default"].Name, "restored from snapshot");
    }

    private static void NewerSchemaReadOnly()
    {
        using var e = new Env();
        var json = JsonNode.Parse(File.ReadAllText(Path.Combine(_fix, "config.default.json")))!.AsObject();
        json["SchemaVersion"] = 99;
        json["FutureThing"] = "keep me";
        File.WriteAllText(e.ConfigFile, json.ToJsonString());
        string before = File.ReadAllText(e.ConfigFile);

        var cfg = ConfigManager.Current;
        Check(ConfigManager.IsReadOnly, "read-only flag");
        ConfigManager.Mutate(c => c.App.AlwaysOnTop = false);
        ConfigManager.Flush();
        Eq(before, File.ReadAllText(e.ConfigFile), "file untouched");
        Check(Directory.GetFiles(e.Data, "config.corrupt-*").Length == 0, "not quarantined");
    }

    private static void UnknownFieldsPreserved()
    {
        using var e = new Env();
        _ = ConfigManager.Current; ConfigManager.Flush();
        var json = e.ReadConfigJson();
        json["NewTopLevel"] = new JsonObject { ["x"] = 1 };
        json["App"]!["NewAppSetting"] = "v";
        json["Profiles"]!["auto_default"]!["NewProfileField"] = 7;
        File.WriteAllText(e.ConfigFile, json.ToJsonString());

        e.Restart();
        ConfigManager.Mutate(c => c.App.AlwaysOnTop = false);
        ConfigManager.Flush();
        var after = e.ReadConfigJson();
        Check(after["NewTopLevel"] != null, "top-level unknown kept");
        Eq("v", after["App"]!["NewAppSetting"]!.GetValue<string>(), "section unknown kept");
        Eq(7, after["Profiles"]!["auto_default"]!["NewProfileField"]!.GetValue<int>(), "profile unknown kept");
    }

    private static void SafeModeAfterCrashLoop()
    {
        using var e = new Env();
        _ = ConfigManager.Current;
        ConfigManager.Mutate(c => c.Profiles["manual_default"].Name = "Customised");
        ConfigManager.Flush();

        for (int i = 0; i < 3; i++) { ConfigManager.BeginStartup(); e.Restart(); } // 3 starts that never finished
        var cfg = ConfigManager.Current;
        Check(ConfigManager.SafeMode, "safe mode on");
        Eq("Default Proxy (Manual)", cfg.Profiles["manual_default"].Name, "defaults loaded");
        Check(Directory.GetFiles(e.Data, "config.safemode-*.json").Length == 1, "user config kept aside");
        Eq(0, ConfigManager.State.StartupAttempts, "counter reset so the next start is normal");
    }

    private static void BuiltInsOnce()
    {
        using var e = new Env();
        _ = ConfigManager.Current;
        ConfigManager.Mutate(c => c.Profiles.Remove("manual_default")); // user deletes a built-in
        ConfigManager.Flush();

        // a newer release ships one more built-in
        var defaults = JsonNode.Parse(File.ReadAllText(Path.Combine(e.Install, "config.default.json")))!.AsObject();
        defaults["Profiles"]!["office"] = new JsonObject { ["Name"] = "Office", ["PacUrl"] = "http://10.0.0.1/o.pac" };
        File.WriteAllText(Path.Combine(e.Install, "config.default.json"), defaults.ToJsonString());

        e.Restart();
        var cfg = ConfigManager.Current;
        Check(cfg.Profiles.ContainsKey("office"), "new built-in added");
        Check(!cfg.Profiles.ContainsKey("manual_default"), "deleted built-in not resurrected");
        Check(ConfigManager.TakeNotices().Any(n => n.Contains("Office")), "user told");
        ConfigManager.Flush();

        e.Restart();
        ConfigManager.Mutate(c => c.Profiles.Remove("office"));
        ConfigManager.Flush();
        e.Restart();
        Check(!ConfigManager.Current.Profiles.ContainsKey("office"), "offered only once");
    }

    private static void ExternalEdit()
    {
        using var e = new Env();
        _ = ConfigManager.Current; ConfigManager.Flush();
        int changed = 0; string? failed = null;
        ConfigManager.Changed += () => changed++;
        ConfigManager.ReloadFailed += m => failed = m;

        var json = e.ReadConfigJson();
        json["Profiles"]!["auto_default"]!["Name"] = "Edited By Hand";
        File.WriteAllText(e.ConfigFile, json.ToJsonString());
        ConfigManager.OnExternalChange();
        Eq("Edited By Hand", ConfigManager.Current.Profiles["auto_default"].Name, "hand edit applied");
        Eq(1, changed, "Changed raised");

        File.WriteAllText(e.ConfigFile, "{ broken");
        ConfigManager.OnExternalChange();
        Check(failed != null, "ReloadFailed raised");
        Eq("Edited By Hand", ConfigManager.Current.Profiles["auto_default"].Name, "old settings kept");

        ConfigManager.Flush();   // our own write must not trigger a reload
        int before = changed;
        _ = ConfigManager.Current; ConfigManager.Mutate(c => c.App.AlwaysOnTop = false); ConfigManager.Flush();
        ConfigManager.OnExternalChange();
        Eq(before, changed, "own write ignored");
    }

    private static void ConcurrentSaves()
    {
        using var e = new Env();
        _ = ConfigManager.Current;
        var errors = new List<Exception>();
        var threads = Enumerable.Range(0, 8).Select(t => new Thread(() =>
        {
            try
            {
                for (int i = 0; i < 60; i++)
                {
                    ConfigManager.Mutate(c => c.Profiles[$"p{t}_{i % 5}"] = new ProxyProfile { Name = "n", PacUrl = "http://h/p.pac" });
                    ConfigManager.SaveState();
                    ConfigManager.Flush();
                    if (i % 7 == 0) ConfigManager.Mutate(c => c.Profiles.Remove($"p{t}_{(i + 1) % 5}"));
                }
            }
            catch (Exception ex) { lock (errors) errors.Add(ex); }
        })).ToList();
        threads.ForEach(t => t.Start());
        threads.ForEach(t => t.Join());

        Eq(0, errors.Count, "no exceptions: " + string.Join("; ", errors.Select(x => x.Message)));
        ConfigManager.Flush();
        Check(JsonNode.Parse(File.ReadAllText(e.ConfigFile)) != null, "config.json valid");
        Check(JsonNode.Parse(File.ReadAllText(e.StateFile)) != null, "state.json valid");
        Check(Directory.GetFiles(e.Data, "*.tmp").Length == 0, "no temp files left");
    }

    private static void Validator()
    {
        var ok = new ProxyProfile { Name = "x", PacUrl = "http://a/b.pac", WinHttpProxy = "10.0.0.1:7890", Dns = "10.0.0.1" };
        Check(ProfileValidator.Validate(ok) == null, "valid profile");
        Check(ProfileValidator.Validate(new ProxyProfile { Name = "", PacUrl = "http://a/b.pac" }) != null, "name required");
        Check(ProfileValidator.Validate(new ProxyProfile { Name = "x", PacUrl = "ftp://a/b.pac" }) != null, "scheme");
        Check(ProfileValidator.Validate(new ProxyProfile { Name = "x", PacUrl = "not a url" }) != null, "garbage url");
        Check(ProfileValidator.Validate(new ProxyProfile { Name = "x", PacUrl = "http://a/b.pac", WinHttpProxy = "nohostport" }) != null, "host:port");
        Check(ProfileValidator.Validate(new ProxyProfile { Name = "x", PacUrl = "http://a/b.pac", WinHttpProxy = "h:99999" }) != null, "port range");
        Check(ProfileValidator.Validate(new ProxyProfile { Name = "x", PacUrl = "http://a/b.pac", Dns = "300.1.1.1" }) != null, "dns");
        Check(ProfileValidator.ValidateId("auto_hosted-2") == null, "id ok");
        Check(ProfileValidator.ValidateId("bad id!") != null, "id chars");
    }

    private static void ManualProxyDefaults()
    {
        var ipv4 = ProfileValidator.GetManualProxyDefaults(" 192.168.1.4:7890 ");
        Eq("192.168.1.4:7890", ipv4.WinHttpProxy, "WinHTTP uses manual endpoint");
        Eq("192.168.1.4", ipv4.Dns, "DNS uses manual IPv4 host");

        var hostname = ProfileValidator.GetManualProxyDefaults("proxy.example:7890");
        Eq("proxy.example:7890", hostname.WinHttpProxy, "WinHTTP uses hostname endpoint");
        Check(hostname.Dns == null, "hostname does not become DNS IP");

        var ipv6 = ProfileValidator.GetManualProxyDefaults("[2001:db8::1]:7890");
        Eq("[2001:db8::1]:7890", ipv6.WinHttpProxy, "WinHTTP keeps bracketed IPv6 endpoint");
        Eq("2001:db8::1", ipv6.Dns, "DNS uses unbracketed IPv6 host");

        var invalid = ProfileValidator.GetManualProxyDefaults("not-a-proxy");
        Check(invalid.WinHttpProxy == null && invalid.Dns == null, "invalid endpoint has no defaults");
    }

    private static void LocalManualProxyDetection()
    {
        var localAddresses = new[] { IPAddress.Parse("192.168.79.5") };
        Eq("127.0.0.1:7890", ProxyInfo.DetectLocalManualProxy("127.0.0.1:7890", localAddresses), "loopback endpoint");
        Eq("http=localhost:7890; https=192.168.79.5:443",
            ProxyInfo.DetectLocalManualProxy("http=localhost:7890;https=192.168.79.5:443", localAddresses),
            "mapped local endpoints");
        Eq("socks=[::1]:1080", ProxyInfo.DetectLocalManualProxy("socks=[::1]:1080", localAddresses), "IPv6 loopback");
        Eq<string?>(null, ProxyInfo.DetectLocalManualProxy("proxy.example:7890", localAddresses), "remote hostname");
        Eq<string?>(null, ProxyInfo.DetectLocalManualProxy("192.168.79.6:7890", localAddresses), "other machine");
        Eq<string?>(null, ProxyInfo.DetectLocalManualProxy("127.invalid:7890", localAddresses), "invalid address");
    }

    private static void ProfileModes()
    {
        var both = new ProxyProfile { Name = "x", PacUrl = "http://a/b.pac", ManualProxy = "127.0.0.1:7890" };
        both.Normalize();
        Check(both.HasPac && both.HasManual, "both set");
        Eq(ProxyMode.Pac, both.ResolveMode(null), "no preference: PAC wins");
        Eq(ProxyMode.Manual, both.ResolveMode(ProxyMode.Manual), "manual honoured when available");
        Eq("127.0.0.1:7890", both.EndpointFor(ProxyMode.Manual), "manual endpoint");
        Eq("http://a/b.pac", both.EndpointFor(ProxyMode.Pac), "pac endpoint");

        var pacOnly = new ProxyProfile { Name = "x", PacUrl = "http://a/b.pac" };
        pacOnly.Normalize();
        Eq(ProxyMode.Pac, pacOnly.ResolveMode(ProxyMode.Manual), "unsupported preference falls back");

        var manualOnly = new ProxyProfile { Name = "x", ManualProxy = "127.0.0.1:7890" };
        manualOnly.Normalize();
        Eq(ProxyMode.Manual, manualOnly.ResolveMode(ProxyMode.Pac), "manual-only falls back to manual");
    }

    private static void SemVerFixture()
    {
        using var doc = JsonDocument.Parse(File.ReadAllText(Path.Combine(_fix, "semver-cases.json")));
        foreach (var c in doc.RootElement.GetProperty("cases").EnumerateArray())
        {
            string a = c.GetProperty("a").GetString()!, b = c.GetProperty("b").GetString()!;
            int expect = c.GetProperty("expect").GetInt32();
            Eq(expect, Math.Sign(SemVer.ParseOrZero(a).CompareTo(SemVer.ParseOrZero(b))), $"{a} vs {b}");
        }
        Eq("0.1.4-rc.1", SemVer.ParseOrZero("v0.1.4-rc.1+sha").ToString(), "normalized text");
        Check(!SemVer.TryParse("not-a-version", out _), "garbage rejected");
    }

    private static void AssetNames()
    {
        using var doc = JsonDocument.Parse(File.ReadAllText(Path.Combine(_fix, "release-contract.json")));
        var root = doc.RootElement;
        var assets = root.GetProperty("assets");
        Eq(assets.GetProperty("win-x64").GetString(), ReleaseAssets.WinZipName(System.Runtime.InteropServices.Architecture.X64), "win-x64");
        Eq(assets.GetProperty("win-arm64").GetString(), ReleaseAssets.WinZipName(System.Runtime.InteropServices.Architecture.Arm64), "win-arm64");
        Check(ReleaseAssets.WinZipName(System.Runtime.InteropServices.Architecture.X86) == null, "x86 has no package");
        Eq(root.GetProperty("repository").GetString(), ReleaseAssets.DefaultRepository, "repository");
        Eq(root.GetProperty("checksumSuffix").GetString(), ReleaseAssets.ChecksumSuffix, "checksum suffix");
    }

    private static string ReleasePayload(string tag, bool withChecksum = true, bool withZip = true)
    {
        var assets = new List<string>();
        if (withZip) assets.Add("{\"name\":\"ProxyManagerApp-win-x64.zip\",\"id\":11,\"browser_download_url\":\"https://x/z\"}");
        if (withChecksum) assets.Add("{\"name\":\"ProxyManagerApp-win-x64.zip.sha256\",\"id\":12,\"browser_download_url\":\"https://x/s\"}");
        assets.Add("{\"name\":\"ProxyManagerApp-macos-universal.app.zip\",\"id\":13,\"browser_download_url\":\"https://x/m\"}");
        return "{\"tag_name\":\"" + tag + "\",\"body\":\"notes\",\"published_at\":\"2026-12-11T00:00:00Z\",\"assets\":[" + string.Join(",", assets) + "]}";
    }

    private static void ReleaseJson()
    {
        const string zip = "ProxyManagerApp-win-x64.zip";
        var r = ReleaseParser.Parse(ReleasePayload("v0.1.4"), "o/r", zip, "0.1.3");
        Check(r.HasUpdate, "newer tag offers update");
        Eq(11L, r.AssetId, "zip id");
        Eq(12L, r.ChecksumAssetId, "checksum id");
        Eq("0.1.4", r.LatestVersion, "latest text");

        Check(!ReleaseParser.Parse(ReleasePayload("v0.1.4"), "o/r", zip, "0.1.4").HasUpdate, "same version: no update");
        Check(ReleaseParser.Parse(ReleasePayload("v0.1.4"), "o/r", zip, "0.1.4-rc.1").HasUpdate, "rc build is offered the final release");
        Check(!ReleaseParser.Parse(ReleasePayload("v0.1.4"), "o/r", zip, "0.1.5").HasUpdate, "newer local build: no downgrade");
        Eq(0L, ReleaseParser.Parse(ReleasePayload("v0.1.4", withChecksum: false), "o/r", zip, "0.1.3").ChecksumAssetId, "missing checksum reported as 0");
        Check(Throws(() => ReleaseParser.Parse(ReleasePayload("v0.1.4", withZip: false), "o/r", zip, "0.1.3")), "missing zip throws");
        Check(Throws(() => ReleaseParser.Parse(ReleasePayload("nightly"), "o/r", zip, "0.1.3")), "non-version tag throws");
    }

    private static void UpToDateMessageIncludesCurrentVersion()
    {
        const string currentVersion = "0.1.3";
        Eq(
            $"{Shared.Lang.Strings.Msg_AlreadyUpToDate}{Environment.NewLine}{Shared.Lang.Strings.About_Version} {currentVersion}",
            UpdateMessageFormatter.AlreadyUpToDate(currentVersion),
            "up-to-date message includes localized version label and current version"
        );
    }

    private static void BypassExpansion()
    {
        Eq("10.*", string.Join(";", BypassCidr.ExpandForWinInet("10.0.0.0/8")), "/8");
        Eq("192.168.*", string.Join(";", BypassCidr.ExpandForWinInet("192.168.0.0/16")), "/16");
        Eq("169.254.*", string.Join(";", BypassCidr.ExpandForWinInet("169.254.0.0/16")), "link-local");
        var p12 = BypassCidr.ExpandForWinInet("172.16.0.0/12").ToList();
        Eq(16, p12.Count, "/12 count");
        Eq("172.16.*", p12[0], "/12 first");
        Eq("172.31.*", p12[^1], "/12 last");
        var cgnat = BypassCidr.ExpandForWinInet("100.64.0.0/10").ToList();
        Eq(64, cgnat.Count, "/10 count");
        Eq("100.127.*", cgnat[^1], "/10 last");
        Eq("10.1.2.3", string.Join(";", BypassCidr.ExpandForWinInet("10.1.2.3/32")), "/32");
        Eq("10.0.0.0/7", string.Join(";", BypassCidr.ExpandForWinInet("10.0.0.0/7")), "too wide stays as is");
        Eq("*.local", string.Join(";", BypassCidr.ExpandForWinInet("*.local")), "wildcard untouched");
        Eq("<local>", string.Join(";", BypassCidr.ExpandForWinInet("<local>")), "<local> untouched");
        Eq("localhost;10.*", BypassDefaults.ToOverrideString(new[] { "localhost", "10.0.0.0/8", "10.*" }), "expanded entries are de-duplicated");
    }

    private static void DnsBlacklistSetting()
    {
        Eq("cn, jp, china, japan", JsonSerializer.Deserialize<AppSection>("{}")!.DnsLeakBlacklist, "default when missing");
        var custom = JsonSerializer.Deserialize<AppSection>("{\"DnsLeakBlacklist\":\"ru, ir\"}")!;
        Eq("ru, ir", custom.DnsLeakBlacklist, "custom value read");
        Eq("ru, ir", JsonSerializer.Deserialize<AppSection>(JsonSerializer.Serialize(custom))!.DnsLeakBlacklist, "round trip");
    }

    private static void RtfUnicode()
    {
        string actual = TextHelper.EscapeRtf("汉字 © {test}\\");
        Eq(@"\u27721?\u23383? \u169? \{test\}\\", actual, "RTF-escaped Unicode");
    }

    private static void Checksum()
    {
        string f = Path.GetTempFileName();
        try
        {
            File.WriteAllText(f, "hello");
            string hash = UpdateChecksum.ComputeAsync(f).Result;
            Eq("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824", hash, "sha256(hello)");
            UpdateChecksum.VerifyAsync(f, hash.ToUpper() + "  ProxyManager-win-x64.zip").Wait();   // CI format, any case

            Check(Throws(() => UpdateChecksum.VerifyAsync(f, new string('0', 64) + "  x.zip").Wait()), "mismatch rejected");
            Check(Throws(() => UpdateChecksum.VerifyAsync(f, null).Wait()), "missing rejected");
            Check(Throws(() => UpdateChecksum.VerifyAsync(f, "<html>404</html>").Wait()), "malformed rejected");
        }
        finally { File.Delete(f); }
    }

    private static void DnsParsing()
    {
        Check(DnsManager.ParseNameServer(null).Dhcp, "missing value = DHCP");
        Check(DnsManager.ParseNameServer("").Dhcp, "empty value = DHCP");
        Check(DnsManager.ParseNameServer("  ").Dhcp, "blank = DHCP");
        var two = DnsManager.ParseNameServer("8.8.8.8,1.1.1.1");
        Check(!two.Dhcp && two.Servers.SequenceEqual(new[] { "8.8.8.8", "1.1.1.1" }), "comma separated");
        var spaced = DnsManager.ParseNameServer("192.168.1.1 192.168.1.2");
        Eq(2, spaced.Servers.Count, "space separated");
        Check(DnsManager.ParseNameServer("not-an-ip").Dhcp, "garbage ignored");
    }

    private static void TokenRoundTrip()
    {
        using var e = new Env();
        UpdaterSettings.GitHubToken = "abc123";
        Eq("abc123", UpdaterSettings.GitHubToken, "read back");
        Check(!ConfigManager.Current.Updater.GitHubToken.Contains("abc123"), "stored protected");
        UpdaterSettings.GitHubToken = "  abc123 ";                // same token: no churn
        UpdaterSettings.GitHubToken = "";                          // clearing must work (it could not before)
        Eq("", UpdaterSettings.GitHubToken, "cleared");
        Eq("", ConfigManager.Current.Updater.GitHubToken, "cleared in config");
    }

    private static bool Throws(Action a) { try { a(); return false; } catch { return true; } }
}
