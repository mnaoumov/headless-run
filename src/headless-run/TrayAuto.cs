using System.Globalization;
using System.Runtime.InteropServices;

namespace HeadlessRun;

// --tray, --tray=true, --tray=false and --tray=auto, the default.
internal enum TrayMode
{
    Auto,
    On,
    Off
}

// --tray=auto: the icon is shown when a person started the run on their desktop, and not under
// Task Scheduler, a service, session 0 or --detach, so scheduled callers need no flag to stay quiet.
internal static unsafe class TrayAuto
{
    // Test seam: the pid taken for the Task Scheduler service's process; 0 means none is running.
    internal const string SchedulerProcessVariable = "HEADLESS_RUN_TEST_SCHEDULER_PID";
    // Test seam: report the tray decision and its reason on stderr.
    internal const string ReportVariable = "HEADLESS_RUN_TEST_TRAY_REPORT";
    private const string SchedulerServiceName = "Schedule";
    private const string Kernel32Library = "kernel32.dll";
    private const string Advapi32Library = "advapi32.dll";
    private const uint ServiceManagerConnect = 0x0001;
    private const uint ServiceQueryStatus = 0x0004;
    private const int StatusProcessInformation = 0;

    [StructLayout(LayoutKind.Sequential)]
    private struct ServiceStatusProcess
    {
        public uint ServiceType;
        public uint CurrentState;
        public uint ControlsAccepted;
        public uint Win32ExitCode;
        public uint ServiceSpecificExitCode;
        public uint CheckPoint;
        public uint WaitHint;
        public uint ProcessId;
        public uint ServiceFlags;
    }

    // Whether this launcher shows the icon. Called once, by the launcher that would host it.
    internal static bool Resolve(Options options)
    {
        var (show, reason) = options.TrayMode switch
        {
            TrayMode.On => (true, "--tray"),
            TrayMode.Off => (false, "--tray=false"),
            _ => Decide(options)
        };
        if (Environment.GetEnvironmentVariable(ReportVariable) == "1")
        {
            Program.Report(options, $"tray {(show ? "on" : "off")}: {reason}");
        }

        return show;
    }

    private static (bool Show, string Reason) Decide(Options options)
    {
        if (options.Detach)
        {
            return (false, "auto, --detach");
        }

        if (!ProcessIdToSessionId((uint) Environment.ProcessId, out var session) || session == 0)
        {
            return (false, "auto, session 0");
        }

        if (!Elevation.InteractiveWindowStation())
        {
            return (false, "auto, no interactive desktop");
        }

        if (UnderScheduler())
        {
            return (false, "auto, started by Task Scheduler");
        }

        return (true, "auto, interactive desktop");
    }

    // True when the Task Scheduler service's process is an ancestor, directly or through the
    // script its task runs.
    private static bool UnderScheduler()
    {
        var scheduler = SchedulerProcessId();
        if (scheduler == 0)
        {
            return false;
        }

        // The service's process may refuse even a limited query; its pid cannot be reused while it runs.
        return ProcessAncestry.Of((uint) Environment.ProcessId, scheduler).Contains(scheduler);
    }

    private static uint SchedulerProcessId()
    {
        var seam = Environment.GetEnvironmentVariable(SchedulerProcessVariable);
        if (seam is not null)
        {
            return uint.TryParse(seam, NumberStyles.None, CultureInfo.InvariantCulture, out var pid) ? pid : 0;
        }

        var manager = OpenSCManager(null, null, ServiceManagerConnect);
        if (manager == 0)
        {
            return 0;
        }

        try
        {
            var service = OpenService(manager, SchedulerServiceName, ServiceQueryStatus);
            if (service == 0)
            {
                return 0;
            }

            try
            {
                return QueryServiceStatusEx(service, StatusProcessInformation, out var status, (uint) sizeof(ServiceStatusProcess), out _)
                    ? status.ProcessId
                    : 0;
            }
            finally
            {
                CloseServiceHandle(service);
            }
        }
        finally
        {
            CloseServiceHandle(manager);
        }
    }

    [DllImport(Kernel32Library, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool ProcessIdToSessionId(uint processId, out uint sessionId);
    [DllImport(Advapi32Library, EntryPoint = "OpenSCManagerW", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern nint OpenSCManager(string? machine, string? database, uint access);
    [DllImport(Advapi32Library, EntryPoint = "OpenServiceW", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern nint OpenService(nint manager, string name, uint access);
    [DllImport(Advapi32Library, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool QueryServiceStatusEx(nint service, int level, out ServiceStatusProcess status, uint size, out uint needed);
    [DllImport(Advapi32Library, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CloseServiceHandle(nint handle);
}
