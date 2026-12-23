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
        string repo = string.IsNullOrWhiteSpace(repository)
            ? ReleaseAssets.DefaultRepository
            : repository.Trim().Trim('/');
        if (!System.Text.RegularExpressions.Regex.IsMatch(repo, @"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"))
            throw new ArgumentException(string.Format(Localization.Get("Update_Error_InvalidRepositoryFormat"), repo), nameof(repository));

        Debug($"Selecting update asset for architecture {RuntimeInformation.OSArchitecture}");
        string zipName = ReleaseAssets.WinZipName(RuntimeInformation.OSArchitecture)
            ?? throw new PlatformNotSupportedException(
                string.Format(Localization.Get("Update_Error_UnsupportedArchitectureFormat"), RuntimeInformation.OSArchitecture));
        Debug($"Selected update asset name: {zipName}");

        string api = $"https://api.github.com/repos/{repo}/releases/latest";

        using var http = new HttpClient();
        http.DefaultRequestHeaders.UserAgent.Add(
            new ProductInfoHeaderValue("ProxyManagerApp", VersionHelper.GetCurrentVersion()));
        http.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/vnd.github+json"));

        // Fine-grained PATs require Bearer; classic PATs accept Bearer as well.
        if (!string.IsNullOrWhiteSpace(token))
            http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token.Trim());

        HttpResponseMessage resp;
        try
        {
            resp = await http.GetAsync(api);
        }
        catch (Exception ex)
        {
            throw new Exception(Localization.Get("Update_Error_ApiUnreachable"), ex);
        }

        using (resp)
        {
            if (resp.StatusCode == HttpStatusCode.NotFound)
            {
                throw new Exception(
                    string.Format(Localization.Get("Update_Error_ReleaseNotFoundFormat"), repo));
            }

            if (resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
            {
                throw new Exception(
                    string.Format(Localization.Get("Update_Error_AuthenticationFormat"), (int)resp.StatusCode, repo));
            }

            if (!resp.IsSuccessStatusCode)
            {
                throw new Exception(
                    string.Format(Localization.Get("Update_Error_StatusFormat"), (int)resp.StatusCode));
            }

            string json = await resp.Content.ReadAsStringAsync();
            return ReleaseParser.Parse(json, repo, zipName, VersionHelper.GetCurrentVersion());
        }
    }
}
