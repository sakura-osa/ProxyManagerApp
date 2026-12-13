using System.Reflection;


// using System.Windows.Forms;

namespace Shared.Utils;

public static class IconHelper
{
    private const string IconResourceBase = "ProxyPacStatusApp.Resources.icons";

    public static Icon LoadEmbeddedIcon(string iconName)
    {
        // var asm = Assembly.GetExecutingAssembly();
        // As this has been called from main app, use entry assembly to ensure correct context
        var asm = Assembly.GetEntryAssembly() ?? Assembly.GetExecutingAssembly();
        string resourceName = $"ProxyPacStatusApp.Resources.icons.{iconName}"; // 确保路径与 .csproj 中的一致
        using var stream = asm.GetManifestResourceStream(resourceName);
        if (stream != null)
            return new Icon(stream);

        throw new FileNotFoundException($"Embedded icon not found: {resourceName}");
    }
}
