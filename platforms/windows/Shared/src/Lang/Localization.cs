using System.Globalization;

namespace Shared.Lang;

public static class Localization
{
    public static string Get(string key) =>
        Strings.ResourceManager.GetString(key, Strings.Culture ?? CultureInfo.CurrentUICulture) ?? key;
}
