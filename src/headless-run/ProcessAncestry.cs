using System.Runtime.InteropServices;

namespace HeadlessRun;

// A process's ancestors, nearest first.
internal static unsafe class ProcessAncestry
{
    private const string Kernel32Library = "kernel32.dll";
    private const uint SnapshotProcesses = 0x00000002;
    private const uint ProcessQueryLimitedInformation = 0x1000;
    private const int ExecutableNameCharacters = 260;
    // A parent chain longer than this is a loop of reused pids, not a real ancestry.
    private const int MaximumAncestors = 64;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct ProcessEntry
    {
        public uint Size;
        public uint Usage;
        public uint ProcessId;
        public nuint DefaultHeapId;
        public uint ModuleId;
        public uint Threads;
        public uint ParentProcessId;
        public int PriorityClassBase;
        public uint Flags;
        public fixed char ExecutableFile[ExecutableNameCharacters];
    }

    // Each ancestor must be older than its child, so a reused pid ends the walk. One whose creation time cannot be
    // read ends it too, but is still returned when it is trusted: a process known to be running, whose pid cannot be reused.
    internal static List<uint> Of(uint processId, uint trusted = 0)
    {
        List<uint> ancestors = [];
        var parents = ParentProcessIds();
        var current = processId;
        var created = CreationTime(current) ?? long.MaxValue;
        while (ancestors.Count < MaximumAncestors && parents.TryGetValue(current, out var parent))
        {
            if (parent == 0 || parent == current)
            {
                break;
            }

            var parentCreated = CreationTime(parent);
            if (parentCreated > created || (parentCreated is null && parent != trusted))
            {
                break;
            }

            ancestors.Add(parent);
            if (parentCreated is null)
            {
                break;
            }

            current = parent;
            created = parentCreated.Value;
        }

        return ancestors;
    }

    private static Dictionary<uint, uint> ParentProcessIds()
    {
        Dictionary<uint, uint> parents = [];
        var snapshot = CreateToolhelp32Snapshot(SnapshotProcesses, 0);
        if (snapshot == -1)
        {
            return parents;
        }

        try
        {
            ProcessEntry entry = new()
            {
                Size = (uint) sizeof(ProcessEntry)
            };
            for (var more = Process32First(snapshot, ref entry); more; more = Process32Next(snapshot, ref entry))
            {
                parents[entry.ProcessId] = entry.ParentProcessId;
            }
        }
        finally
        {
            Native.CloseHandle(snapshot);
        }

        return parents;
    }

    private static long? CreationTime(uint processId)
    {
        var process = Native.OpenProcess(ProcessQueryLimitedInformation, false, processId);
        if (process == 0)
        {
            return null;
        }

        try
        {
            return GetProcessTimes(process, out var creation, out _, out _, out _) ? creation : null;
        }
        finally
        {
            Native.CloseHandle(process);
        }
    }

    [DllImport(Kernel32Library, SetLastError = true)]
    private static extern nint CreateToolhelp32Snapshot(uint flags, uint processId);
    [DllImport(Kernel32Library, EntryPoint = "Process32FirstW", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool Process32First(nint snapshot, ref ProcessEntry entry);
    [DllImport(Kernel32Library, EntryPoint = "Process32NextW", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool Process32Next(nint snapshot, ref ProcessEntry entry);
    [DllImport(Kernel32Library, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetProcessTimes(nint process, out long creation, out long exit, out long kernel, out long user);
}
