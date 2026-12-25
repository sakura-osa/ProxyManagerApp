using System.Net;
using System.Net.Http.Headers;
using System.Runtime.InteropServices;
using Shared.Lang;
using Shared.Utils;
using static Shared.Logging.Logger;

namespace Shared.Update;

public static class GitHubUpdateChecker
{
    public static async Task<UpdateCheckResult> CheckAsync(string? token = null, string? repository = null)
    {
        string current = VersionHelper.GetCurrentVersion();
        string repo = string.IsNullOrWhiteSpace(repository)
            ? ReleaseAssets.DefaultRepository
            : repository.Trim().Trim('/');
        if (!System.Text.RegularExpressions.Regex.IsMatch(repo, @"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"))
            throw new ArgumentException(string.Format(Localization.Get("Update_Error_InvalidRepositoryFormat"), repo), nameof(repository));

        Info($"Update check started (current version {current}, repository {repo}).");
        Debug($"Selecting update asset for architecture {RuntimeInformation.OSArchitecture}");
        string zipName = ReleaseAssets.WinZipName(RuntimeInformation.OSArchitecture)
            ?? throw new PlatformNotSupportedException(
                string.Format(Localization.Get("Update_Error_UnsupportedArchitectureFormat"), RuntimeInformation.OSArchitecture));
        Info($"Selected update asset name: {zipName}");

        string api = $"https://api.github.com/repos/{repo}/releases/latest";
        bool hasToken = !string.IsNullOrWhiteSpace(token);
        Info($"Fetching latest release from {api} (auth token {(hasToken ? "present" : "absent")}).");

        using var http = new HttpClient();
        http.DefaultRequestHeaders.UserAgent.Add(
            new ProductInfoHeaderValue("ProxyManagerApp", current));
        http.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/vnd.github+json"));

        // Fine-grained PATs require Bearer; classic PATs accept Bearer as well.
        if (hasToken)
            http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token!.Trim());

        HttpResponseMessage resp;
        try
        {
            resp = await http.GetAsync(api);
        }
        catch (Exception ex)
        {
            Error($"Update check failed: GitHub API unreachable for {repo}: {ex.Message}");
            throw new Exception(Localization.Get("Update_Error_ApiUnreachable"), ex);
        }

        using (resp)
        {
            if (resp.StatusCode == HttpStatusCode.NotFound)
            {
                Warn($"Update check failed: release or repository not found (404) for {repo}.");
                throw new Exception(
                    string.Format(Localization.Get("Update_Error_ReleaseNotFoundFormat"), repo));
            }

            if (resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
            {
                Warn($"Update check failed: authentication {(int)resp.StatusCode} for {repo}; check token for private repos.");
                throw new Exception(
                    string.Format(Localization.Get("Update_Error_AuthenticationFormat"), (int)resp.StatusCode, repo));
            }

            if (!resp.IsSuccessStatusCode)
            {
                Warn($"Update check failed: HTTP {(int)resp.StatusCode} for {repo}.");
                throw new Exception(
                    string.Format(Localization.Get("Update_Error_StatusFormat"), (int)resp.StatusCode));
            }

            string json = await resp.Content.ReadAsStringAsync();
            var result = ReleaseParser.Parse(json, repo, zipName, current);
            if (result.HasUpdate)
                Info($"Update available: {result.CurrentVersion} → {result.LatestVersion}.");
            else
                Info($"Already up to date ({result.CurrentVersion}; remote {result.LatestVersion}).");
            return result;
        }
    }
}
