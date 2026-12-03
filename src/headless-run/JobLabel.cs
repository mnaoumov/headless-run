using System.Text;

namespace HeadlessRun;

// The short name --tray shows for a job: the file name of what it runs, then the arguments. The folder is dropped, and so is an
// interpreter in front of a script, since a tooltip holds 127 characters and the script's name is what tells two jobs apart.
internal static class JobLabel
{
    private static readonly char[] Separators = ['\\', '/'];
    private static readonly char[] QuotedCharacters = [' ', '\t'];

    internal static string For(string commandLine)
    {
        var arguments = Echo.Split(commandLine);
        if (arguments.Count == 0)
        {
            return commandLine;
        }

        var first = ScriptIndex(arguments);
        StringBuilder label = new(FileName(arguments[first]));
        for (var index = first + 1; index < arguments.Count; index++)
        {
            var argument = arguments[index];
            var quote = argument.Length == 0 || argument.IndexOfAny(QuotedCharacters) >= 0;
            label.Append(' ').Append(quote ? '"' + argument + '"' : argument);
        }

        return label.ToString();
    }

    // The text cut to a length, with an ellipsis in place of what is missing.
    internal static string Shorten(string text, int characters)
    {
        return text.Length <= characters ? text : string.Concat(text.AsSpan(0, characters - 1), "…");
    }

    // The script an interpreter runs, which is the first argument with one of that interpreter's extensions; 0, the program itself, otherwise.
    private static int ScriptIndex(List<string> arguments)
    {
        var extensions = BuiltInEngines.ExtensionsOf(FileName(arguments[0]));
        if (extensions is null)
        {
            return 0;
        }

        for (var index = 1; index < arguments.Count; index++)
        {
            if (extensions.Contains(Path.GetExtension(arguments[index]), StringComparer.OrdinalIgnoreCase))
            {
                return index;
            }
        }

        return 0;
    }

    private static string FileName(string path)
    {
        var name = path[(path.LastIndexOfAny(Separators) + 1)..];
        return name.Length == 0 ? path : name;
    }
}
