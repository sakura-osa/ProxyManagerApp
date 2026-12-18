using Shared.Lang;

namespace Shared.Update;

public static class UpdateMessageFormatter
{
    public static string AlreadyUpToDate(string currentVersion) =>
        $"{Strings.Msg_AlreadyUpToDate}{Environment.NewLine}{Strings.About_Version} {currentVersion}";
}
