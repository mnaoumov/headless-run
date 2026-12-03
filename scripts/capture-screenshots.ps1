#requires -Version 7
<#
.SYNOPSIS
Retakes the README pictures in docs/images from the real launcher.

.DESCRIPTION
Pictures the output window, the tray menu and the --echo window. Each picture is of that one window only, never of the
desktop around it. The windows show for a few seconds, so run it on a desktop nobody is typing on, and run it with
`pwsh -File`, since it lets go of its console. DemoDirectory is the folder the pictured command lines name; it must not
exist, because the script creates and removes it.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Launcher,
    [string] $OutputDirectory = (Join-Path -Path ($PSScriptRoot | Split-Path -Parent) -ChildPath 'docs/images'),
    [string] $DemoDirectory = 'C:\Scripts'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
trap {
    # $Error[0] reports the real fault line; a different exception there means it is stale.
    if ($Error.Count -gt 0 -and $Error[0] -is [System.Management.Automation.ErrorRecord] -and [object]::ReferenceEquals($Error[0].Exception, $_.Exception)) {
        throw $Error[0]
    }
    throw $_
}

Add-Type -ReferencedAssemblies System.Drawing.Common, System.Drawing.Primitives, System.Private.Windows.GdiPlus, System.Private.Windows.Core, System.Runtime, System.Runtime.InteropServices -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;

public static class WindowCapture
{
    private const int DwmExtendedFrameBounds = 9;
    private const uint PrintFullContent = 2;

    [StructLayout(LayoutKind.Sequential)]
    public struct Rect
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    private delegate bool EnumProcedure(nint window, nint parameter);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumProcedure procedure, nint parameter);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(nint window, StringBuilder text, int capacity);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(nint window, out uint processId);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(nint window);

    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(nint window, out Rect rect);

    [DllImport("user32.dll")]
    private static extern bool PrintWindow(nint window, nint context, uint flags);

    [DllImport("dwmapi.dll")]
    private static extern int DwmGetWindowAttribute(nint window, int attribute, out Rect rect, int size);

    [DllImport("user32.dll")]
    public static extern bool MoveWindow(nint window, int x, int y, int width, int height, bool repaint);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(nint window, uint message, nint wParam, nint lParam);

    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();

    [DllImport("kernel32.dll")]
    public static extern bool FreeConsole();

    public static nint Find(uint processId, string className, bool visible)
    {
        nint found = 0;
        EnumWindows((window, parameter) =>
        {
            GetWindowThreadProcessId(window, out uint owner);
            StringBuilder name = new StringBuilder(256);
            GetClassName(window, name, name.Capacity);
            if (owner == processId && name.ToString() == className && (!visible || IsWindowVisible(window)))
            {
                found = window;
                return false;
            }

            return true;
        }, 0);
        return found;
    }

    public static void Save(nint window, string path)
    {
        GetWindowRect(window, out Rect outer);
        // The frame a person sees, without the invisible resize border around it.
        if (DwmGetWindowAttribute(window, DwmExtendedFrameBounds, out Rect frame, Marshal.SizeOf<Rect>()) != 0)
        {
            frame = outer;
        }

        using Bitmap whole = new Bitmap(outer.Right - outer.Left, outer.Bottom - outer.Top, PixelFormat.Format32bppArgb);
        using (Graphics graphics = Graphics.FromImage(whole))
        {
            nint context = graphics.GetHdc();
            bool printed = PrintWindow(window, context, PrintFullContent);
            graphics.ReleaseHdc(context);
            if (!printed)
            {
                throw new InvalidOperationException("PrintWindow failed for " + path);
            }
        }

        Rectangle area = new Rectangle(frame.Left - outer.Left, frame.Top - outer.Top, frame.Right - frame.Left, frame.Bottom - frame.Top);
        area.Intersect(new Rectangle(0, 0, whole.Width, whole.Height));
        using Bitmap cropped = whole.Clone(area, PixelFormat.Format24bppRgb);
        cropped.Save(path, ImageFormat.Png);
    }
}
'@

$WM_CLOSE = 0x0010
$WM_CANCELMODE = 0x001F
$WM_COMMAND = 0x0111
$WM_RBUTTONUP = 0x0205
# WM_APP + 1 and the menu ids, as Tray.cs defines them.
$TRAY_CALLBACK = 0x8001
$COMMAND_SHOW_OUTPUT = 1
$COMMAND_HIDE_OUTPUT = 2
$COMMAND_STOP = 6
$VIEWER_LEFT = 200
$VIEWER_TOP = 150
$VIEWER_WIDTH = 816
$VIEWER_HEIGHT = 300
$WAIT_MILLISECONDS = 15000
$POLL_MILLISECONDS = 100
$PAINT_MILLISECONDS = 1500
$STREAM_MILLISECONDS = 6000

function Wait-Window {
    param(
        [uint32] $ProcessId,
        [string] $ClassName,
        [switch] $Visible
    )

    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    while ($clock.ElapsedMilliseconds -lt $WAIT_MILLISECONDS) {
        $window = [WindowCapture]::Find($ProcessId, $ClassName, $Visible)
        if ($window -ne 0) {
            return $window
        }

        Start-Sleep -Milliseconds $POLL_MILLISECONDS
    }

    throw "No window of class $ClassName appeared."
}

if (Test-Path -LiteralPath $DemoDirectory) {
    throw "$DemoDirectory already exists; pass another -DemoDirectory."
}

[void] [WindowCapture]::SetProcessDPIAware()
$Launcher = (Resolve-Path -LiteralPath $Launcher).Path
$null = New-Item -ItemType Directory -Force -Path $OutputDirectory
$null = New-Item -ItemType Directory -Path $DemoDirectory
$started = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()

try {
    # The --echo window shows the launcher's own path, so a copy keeps the user's profile folder out of the picture.
    $demoLauncher = Join-Path $DemoDirectory 'headless-run.exe'
    Copy-Item -LiteralPath $Launcher -Destination $demoLauncher
    $Launcher = $demoLauncher
    $script =Join-Path $DemoDirectory 'nightly.ps1'
    Set-Content -LiteralPath $script -Value @'
$steps = 'Checking the source folders', 'Copying documents', 'Copying photos', 'Verifying checksums', 'Removing old snapshots'
foreach ($step in $steps) {
    "{0:HH:mm:ss}  {1}..." -f (Get-Date), $step
    Start-Sleep -Milliseconds 400
    "{0:HH:mm:ss}  {1}: done" -f (Get-Date), $step
}
"{0:HH:mm:ss}  Uploading the snapshot..." -f (Get-Date)
Start-Sleep -Seconds 120
'@
    $log = Join-Path $DemoDirectory 'nightly.log'
    $job = Start-Process -FilePath $Launcher -ArgumentList "--tray --stdout `"$log`" --timeout 30m -- `"$script`" -Target backup" -PassThru
    $started.Add($job)
    $tray = Wait-Window -ProcessId $job.Id -ClassName 'HeadlessRunTray'
    Start-Sleep -Milliseconds $STREAM_MILLISECONDS

    [void] [WindowCapture]::PostMessage($tray, $WM_COMMAND, $COMMAND_SHOW_OUTPUT, 0)
    $viewer = Wait-Window -ProcessId $job.Id -ClassName 'HeadlessRunOutput' -Visible
    [void] [WindowCapture]::MoveWindow($viewer, $VIEWER_LEFT, $VIEWER_TOP, $VIEWER_WIDTH, $VIEWER_HEIGHT,$true)
    Start-Sleep -Milliseconds $PAINT_MILLISECONDS
    [WindowCapture]::Save($viewer, (Join-Path $OutputDirectory 'output-window.png'))

    [void] [WindowCapture]::PostMessage($tray, $WM_COMMAND, $COMMAND_HIDE_OUTPUT, 0)
    [void] [WindowCapture]::PostMessage($tray, $TRAY_CALLBACK, 0, $WM_RBUTTONUP)
    $menu = Wait-Window -ProcessId $job.Id -ClassName '#32768' -Visible
    Start-Sleep -Milliseconds $PAINT_MILLISECONDS
    [WindowCapture]::Save($menu, (Join-Path $OutputDirectory 'tray-menu.png'))
    [void] [WindowCapture]::PostMessage($tray, $WM_CANCELMODE, 0, 0)
    [void] [WindowCapture]::PostMessage($tray, $WM_COMMAND, $COMMAND_STOP, 0)
    [void] $job.WaitForExit($WAIT_MILLISECONDS)

    # The --echo window appears only without a console to write to, as from a shortcut, so let go of this one first.
    # ShellExecute hands on no standard handles either.
    [void] [WindowCapture]::FreeConsole()
    $echoInfo = [System.Diagnostics.ProcessStartInfo]::new($Launcher, "--echo -- `"$script`" -Target `"D:\My backups`" -Quiet")
    $echoInfo.UseShellExecute = $true
    $echo = [System.Diagnostics.Process]::Start($echoInfo)
    $started.Add($echo)
    $dialog = Wait-Window -ProcessId $echo.Id -ClassName 'HeadlessRunEcho' -Visible
    Start-Sleep -Milliseconds $PAINT_MILLISECONDS
    [WindowCapture]::Save($dialog, (Join-Path $OutputDirectory 'echo-window.png'))
    [void] [WindowCapture]::PostMessage($dialog, $WM_CLOSE, 0, 0)
    [void] $echo.WaitForExit($WAIT_MILLISECONDS)
} finally {
    foreach ($process in $started) {
        if (-not $process.HasExited) {
            $process.Kill()
            $process.WaitForExit()
        }
    }

    Remove-Item -LiteralPath $DemoDirectory -Recurse -Force
}
