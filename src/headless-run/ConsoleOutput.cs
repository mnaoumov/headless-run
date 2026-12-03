using System.Runtime.InteropServices;
using System.Text;

namespace HeadlessRun;

// A Windows-subsystem process has no console: this writes to the one of the terminal that started it.
internal static class ConsoleOutput
{
    private const string Kernel32Library = "kernel32.dll";
    private const uint ProcessQueryLimitedInformation = 0x1000;
    private const int MaximumPathCharacters = 32768;
    // WriteConsoleW takes a limited buffer; this is far below every Windows version's limit.
    private const int MaximumWriteCharacters = 8192;

    [StructLayout(LayoutKind.Sequential)]
    private struct ScreenBufferInfo
    {
        public short SizeX;
        public short SizeY;
        public short CursorX;
        public short CursorY;
        public ushort Attributes;
        public short WindowLeft;
        public short WindowTop;
        public short WindowRight;
        public short WindowBottom;
        public short MaximumX;
        public short MaximumY;
    }

    // Attaches to the parent's console. A package manager's shim (Scoop, Chocolatey) is a windowless program of the
    // launcher's own file name that starts it, so such a parent is skipped for its own parent. The launcher's own file
    // is not a shim: what it starts has no console on purpose.
    internal static bool Attach()
    {
        if (Native.AttachConsole(Native.AttachParentProcess))
        {
            return true;
        }

        if (Environment.ProcessPath is not { } self)
        {
            return false;
        }

        foreach (var ancestor in ProcessAncestry.Of((uint) Environment.ProcessId))
        {
            if (Native.AttachConsole(ancestor))
            {
                return true;
            }

            var path = ImagePath(ancestor);
            if (path is null
                || path.Equals(self, StringComparison.OrdinalIgnoreCase)
                || !Path.GetFileName(path).Equals(Path.GetFileName(self), StringComparison.OrdinalIgnoreCase))
            {
                return false;
            }
        }

        return false;
    }

    // The attached console's output handle, with the cursor at the start of a line: a shell does not wait for a
    // Windows-subsystem program, so its prompt may already be there. Zero when there is none.
    internal static nint Open(bool inherit)
    {
        Native.SecurityAttributes security = new()
        {
            Size = Marshal.SizeOf<Native.SecurityAttributes>(),
            Inherit = inherit ? 1 : 0
        };
        var console = Native.CreateFile("CONOUT$", Native.GenericRead | Native.GenericWrite, Native.FileShareRead | Native.FileShareWrite,
            ref security, Native.OpenExisting, 0, 0);
        if (console is 0 or -1)
        {
            return 0;
        }

        if (GetConsoleScreenBufferInfo(console, out var info) && info.CursorX != 0)
        {
            Write(console, "\n");
        }

        return console;
    }

    // Sends the named streams to the console of the terminal, for Console.Out and Console.Error and for a child.
    internal static bool AttachStreams(bool output, bool error)
    {
        if (!(output || error) || !Attach())
        {
            return false;
        }

        var console = Open(true);
        if (console == 0)
        {
            return false;
        }

        if (output)
        {
            Native.SetStdHandle(Native.StandardOutputHandle, console);
            Console.SetOut(new Writer(console));
        }

        if (error)
        {
            Native.SetStdHandle(Native.StandardErrorHandle, console);
            Console.SetError(new Writer(console));
        }

        return true;
    }

    // UTF-16, so the text does not depend on the console's code page.
    internal static bool Write(nint console, ReadOnlySpan<char> text)
    {
        while (text.Length != 0)
        {
            var length = Math.Min(text.Length, MaximumWriteCharacters);
            if (!WriteConsole(console, text[..length].ToArray(), (uint) length, out var written, 0) || written == 0)
            {
                return false;
            }

            text = text[(int) written..];
        }

        return true;
    }

    private static string? ImagePath(uint processId)
    {
        var process = Native.OpenProcess(ProcessQueryLimitedInformation, false, processId);
        if (process == 0)
        {
            return null;
        }

        try
        {
            var path = new char[MaximumPathCharacters];
            var length = (uint) path.Length;
            return QueryFullProcessImageName(process, 0, path, ref length) ? new string(path, 0, (int) length) : null;
        }
        finally
        {
            Native.CloseHandle(process);
        }
    }

    // Console.Out and Console.Error encode to the console's code page, which loses characters; this does not.
    internal sealed class Writer(nint console) : TextWriter
    {
        public override Encoding Encoding => Encoding.Unicode;

        public override void Write(char value)
        {
            ConsoleOutput.Write(console, [value]);
        }

        public override void Write(char[] buffer, int index, int count)
        {
            ConsoleOutput.Write(console, buffer.AsSpan(index, count));
        }

        public override void Write(string? value)
        {
            ConsoleOutput.Write(console, value);
        }
    }

    [DllImport(Kernel32Library, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetConsoleScreenBufferInfo(nint console, out ScreenBufferInfo info);
    [DllImport(Kernel32Library, EntryPoint = "WriteConsoleW", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool WriteConsole(nint console, char[] text, uint length, out uint written, nint reserved);
    [DllImport(Kernel32Library, EntryPoint = "QueryFullProcessImageNameW", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool QueryFullProcessImageName(nint process, uint flags, [Out] char[] path, ref uint length);
}
