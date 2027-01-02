# headless-run

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-ffdd00?logo=buy-me-a-coffee&logoColor=black)](https://www.buymeacoffee.com/mnaoumov) [![GitHub release](https://img.shields.io/github/v/release/mnaoumov/headless-run)](https://github.com/mnaoumov/headless-run/releases) [![GitHub downloads](https://img.shields.io/github/downloads/mnaoumov/headless-run/total)](https://github.com/mnaoumov/headless-run/releases) [![CI](https://img.shields.io/github/actions/workflow/status/mnaoumov/headless-run/ci.yml?branch=main&label=CI)](https://github.com/mnaoumov/headless-run/actions/workflows/ci.yml) [![License](https://img.shields.io/github/license/mnaoumov/headless-run)](https://github.com/mnaoumov/headless-run/blob/main/LICENSE)

Run a Windows console program without a console window, keep its exact command line, and return its exit code. Designed for Task Scheduler and background automation.

The launcher is a Windows-subsystem executable. It starts console programs with `CREATE_NO_WINDOW`, using documented Win32 APIs, contains the child's process tree in a kill-on-close job, and returns the child's exit code. It requires Windows 10 / Windows Server 2016 or later. Release executables are native, self-contained, and need no .NET runtime installed.

<!-- markdownlint-disable MD033 -->

<a href="https://github.com/mnaoumov/headless-run/blob/HEAD/docs/images/output-window.png"><img src="docs/images/output-window.png" alt="A job runs with no console window, and its output is one click away" width="600"></a>

<details>
<summary>More screenshots</summary>

<div>
<a href="https://github.com/mnaoumov/headless-run/blob/HEAD/docs/images/tray-menu.png"><img src="docs/images/tray-menu.png" alt="The tray icon's menu shows the command and the output, and stops the job" width="298"></a>
<a href="https://github.com/mnaoumov/headless-run/blob/HEAD/docs/images/echo-window.png"><img src="docs/images/echo-window.png" alt="--echo shows the arguments exactly as the launcher receives them" width="600"></a>
</div>

</details>

<!-- markdownlint-enable MD033 -->

## Documentation

The full documentation is at [mnaoumov.dev/headless-run](https://mnaoumov.dev/headless-run/): [calling it from each shell](https://mnaoumov.dev/headless-run/guides/calling-from-a-shell/), a [quoting playground](https://mnaoumov.dev/headless-run/guides/quoting-playground/), [programs and scripts](https://mnaoumov.dev/headless-run/guides/programs-and-scripts/), [configuration](https://mnaoumov.dev/headless-run/guides/configuration/), [options](https://mnaoumov.dev/headless-run/guides/options/), [exit codes](https://mnaoumov.dev/headless-run/guides/exit-codes-and-lifetime/), [elevation](https://mnaoumov.dev/headless-run/guides/elevation/), the [tray icon](https://mnaoumov.dev/headless-run/guides/tray-icon/), the [event log](https://mnaoumov.dev/headless-run/guides/event-log/) and [building and testing](https://mnaoumov.dev/headless-run/guides/building-and-testing/).

## Usage

```text
headless-run.exe [options] -- <program> [arguments...]
```

For a scheduled task, set **Program/script** to the full path of `headless-run.exe`, and **Add arguments** to:

```text
--stderr "C:\Logs\nightly-stderr.txt" --stdout "C:\Logs\nightly-stdout.txt" --append --timeout 30m -- "C:\Scripts\nightly.ps1"
```

Everything after `--` reaches the child unchanged: the launcher never splits or re-quotes it. A calling shell still processes its own syntax first, so [Calling it from a shell](https://mnaoumov.dev/headless-run/guides/calling-from-a-shell/) shows the same call typed from each one, and the [quoting playground](https://mnaoumov.dev/headless-run/guides/quoting-playground/) escapes any argument list for each.

## Install

With [Scoop](https://scoop.sh), from the author's bucket:

```powershell
scoop bucket add mnaoumov https://github.com/mnaoumov/scoop-bucket
scoop install mnaoumov/headless-run
```

For a scheduled task, `~\scoop\apps\headless-run\current\headless-run.exe` is the full path to use, and it stays the same across `scoop update`.

With [Chocolatey](https://community.chocolatey.org/packages/headless-run), from an elevated terminal:

```powershell
choco install headless-run
```

For a scheduled task, the full path to use is `C:\ProgramData\chocolatey\lib\headless-run\tools\headless-run.exe`, and it stays the same across `choco upgrade`. The package adds that folder to `PATH`, so open a new terminal before you call `headless-run` by name.

Or download `headless-run-win-x64.exe`, `headless-run-win-x86.exe` or `headless-run-win-arm64.exe` from [Releases](https://github.com/mnaoumov/headless-run/releases), verify it against the adjacent `.sha256` file, and rename it to `headless-run.exe` in a directory on `PATH`.

The binaries are unsigned; Windows may ask you to confirm a downloaded executable.

## See also

| Tool | Features | How `headless-run` differs |
| --- | --- | --- |
| [`Hidden Start`](https://www.ntwind.com/software/hstart.html) | Runs console programs and batch files with no window; tray, minimised and maximised modes; start delay; idle priority; starting directory; elevation without a UAC prompt; commercial | Same goal as `Hidden Start`; omits: minimised and maximised window modes, delay, elevation without a UAC prompt; adds: built-in output files, timeout, process-tree cleanup, an output window in its tray menu; open source |
| [`HiddenRun`](https://github.com/unt-cas/hiddenrun) | VBScript run through Windows Script Host; runs a command hidden; logs start and exit code to the Application event log | Same goal as `HiddenRun`; a native executable rather than a script; returns the child's exit code to the caller, and logs the outcome to the event log only with `--event-log` |
| [`hide-win32-console-window`](https://github.com/AlexKordic/hide-win32-console-window) | Starts a console program with `CREATE_NO_WINDOW`; pipes its output to a log file named after the program and the start time, in the working directory | Same goal as `hide-win32-console-window`; adds: stdout and stderr files at chosen paths, timeout, process-tree cleanup |
| [`PSInvoker`](https://github.com/MSEndpointMgr/PSInvoker) | Runs a Windows PowerShell 5.1 script with no flashing window; execution policy option; optional wait; log file in `%TEMP%`; needs .NET Framework 4.7.2 | Broader than `PSInvoker`: any console program or script, PowerShell 7 included; adds: output files, timeout, process-tree cleanup; no runtime needed |
| [`quietrun`](https://github.com/dltkdrms1717-create/quietrun) | Runs Task Scheduler Python jobs under `pythonw.exe` with `CREATE_NO_WINDOW`; appends output to a log; returns the job's exit code; sweeps orphaned Selenium drivers | Same goal as `quietrun`, for any console program rather than Python jobs; omits: driver sweep; adds: separate output files, timeout, environment, priority, job-based process-tree cleanup |
| [`RunHidden`](https://github.com/LesFerch/RunHidden) | Runs scripts and console programs with the console suppressed; separate `RunHiddenWait.exe` waits and returns the exit code | Same goal as `RunHidden`; one executable that always waits unless detached; adds: output files, timeout, process-tree cleanup |
| [`RunHiddenConsole`](https://github.com/SeidChr/RunHiddenConsole) | Forwards calls to a target program started without a window; file redirection listed as future work | Same goal as `RunHiddenConsole`; adds: output files, timeout, process-tree cleanup |
| [`SilentCMD`](https://github.com/stbrenner/SilentCMD) | Runs a batch file without a command prompt window; log file with overwrite, append and size options; start delay | Broader than `SilentCMD`: any console program, not only batch files; omits: log size limit, delay; adds: separate stdout and stderr files, timeout, process-tree cleanup |
| [`SpawnProcess`](https://github.com/asheroto/SpawnProcess) | Starts a program through shell execute without waiting for it; hidden, normal, minimised or maximised window; working directory | Different default from `SpawnProcess`: waits for the child and returns its exit code unless `--detach` is given; omits: minimised and maximised window styles; adds: output files, timeout, process-tree cleanup |

Last searched for similar tools on 2026-11-21.

## Changelog

All notable changes to this project will be documented in the [CHANGELOG](./CHANGELOG.md).

## Support

<!-- markdownlint-disable MD033 -->

<a href="https://www.buymeacoffee.com/mnaoumov" target="_blank"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="60" width="217"></a>

<!-- markdownlint-enable MD033 -->

### Filing an issue (for AI agents and humans)

Open issues through the [issue forms](https://github.com/mnaoumov/headless-run/issues/new/choose), not as blank issues.

Filing from the CLI or the API (`gh issue create --body`, or an AI agent filing for you) skips the form, and `gh issue create --template` cannot load an issue form. In that case, open the matching form in [`.github/ISSUE_TEMPLATE/`](https://github.com/mnaoumov/headless-run/tree/HEAD/.github/ISSUE_TEMPLATE), copy every field as a `### <label>` heading in the form's order, and fill in each one. Always state the version you used and your operating system.

## License

[MIT](LICENSE), copyright (c) 2026 Michael Naumov (aka Mykhailo Naumov).
