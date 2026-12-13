using System.Text;

namespace Shared.Utils;

public static class TextHelper
{
    public static string EscapeRtf(string text)
    {
        var result = new StringBuilder(text.Length);
        foreach (char character in text)
        {
            switch (character)
            {
                case '\\':
                    result.Append(@"\\");
                    break;
                case '{':
                    result.Append(@"\{");
                    break;
                case '}':
                    result.Append(@"\}");
                    break;
                case '\r':
                    break;
                case '\n':
                    result.Append(@"\line ");
                    break;
                case '\t':
                    result.Append(@"\tab ");
                    break;
                default:
                    if (char.IsControl(character) || character > 127)
                        result.Append(@"\u").Append(unchecked((short)character)).Append('?');
                    else
                        result.Append(character);
                    break;
            }
        }

        return result.ToString();
    }
}