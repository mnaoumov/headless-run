# headless-run development

`headless-run` is a Windows-subsystem launcher built with C# and .NET 10. It forwards the raw child command line through documented Win32 APIs. Keep the child tail opaque: only launcher options before `--` may be parsed. The one read of the tail is the program token's extension, which picks the engine: a native executable gets the tail unchanged, and a script gets `"<interpreter>" <engine arguments> <tail>`, with the tail in one quote pair for `cmd` (`quoteCommand`). Never re-quote or split the tail for any engine; a host that reads options after the script (`dotnet run`, `dotnet fsi`) is left out of the built-in table for that reason.

## Engines and config

`Engines.cs` holds the built-in engine table as data, flattened into the same git-style keys a config file has (`engine.<name>.path|arguments|extensions|quoteCommand`, `extension.<ext>`), so built-in and user engines go through one path: layers built-in, `%ProgramData%`, `%APPDATA%`, `--config`, last key wins. `Config.cs` reads and validates a file with `JsonDocument` and edits it with `JsonNode` (key order kept, AOT-safe; no reflection serializer). `ConfigCommand.cs` is the `config` subcommand, recognised only as the first argument. Adding an engine is one row in `BuiltInEngines.Rows`, a default in `Defaults` when it should own an extension, a case in the integration test's engine table (skipped when the interpreter is missing), and a row in the engine table of the docs site's `programs-and-scripts.md` page. The tests point `APPDATA` and `ProgramData` at the temporary root for every launcher they start; never let a test read or write the machine's own config.

## L1. C# coding standards

Use Allman braces on separate lines and expand every control-flow body, including single-statement bodies. Do not keep multiple statements or compact type/method bodies on one line. Apply the same standards to integration fixtures. The root `.editorconfig` defines formatting and requires braces; builds enforce the brace diagnostic.

Declare one variable per declaration and put each declaration on its own line, including fields, constants and locals that share a type. `scripts/check-csharp-style.ps1` checks the C# syntax tree for combined declarations, compact/non-Allman blocks and declarations/statements sharing a line. It uses Roslyn bundled with PowerShell 7 and runs before every integration verification; comments and string literals are not scanned as code.

Replace unexplained numbers with descriptive constants, including Win32 flags, information classes, standard-handle identifiers, wait results, unit conversions and test timing limits. Keep trivially obvious zero/one values, array indices and explicit test data literal. Spell `Milliseconds` in full in identifiers. Use the `_IN_` form for unit-conversion constants.

Run `dotnet format style <project> --diagnostics IDE0011 --verify-no-changes` and `dotnet format whitespace <project> --verify-no-changes` for both C# projects. Keep `DOTNET_PROCESSOR_COUNT=2` while running formatting, builds and integration tests. Formatting checks do not replace the manual constant audit or integration verification.

## Build and verify

Run `pwsh -NoProfile -File scripts/test.ps1` on Windows. The dependency-free integration executable doubles as the real child-process fixture. Tests run serially; build parallelism is capped at two.

The blocks of the docs site's `docs/src/content/docs/guides/calling-from-a-shell.md` page are tests: each `<!-- example: KIND -->` block runs as written through `scripts/test-shell-examples.ps1`, which `scripts/test.ps1` calls, with `C:\Tools` and `C:\Scripts` replaced by a temporary folder, and the `<!-- example-argv -->` list is what the harness copy named `tool.exe` must receive. Change an example and the list together, and run the script with `-Wsl -TaskScheduler` locally when you touch those two, since CI skips them.

The docs site's quoting playground (`quoting-playground.mdx`, `docs/src/components/QuotingPlayground.astro`) runs the models in `docs/src/quoting-models/quoting.ts`: per caller, a forward model (a typed line to the argv a program receives) and a reverse model (an argv to the escaped line). The Windows split there must stay the same rule as `Options.ReadToken`. Every model is proven, not trusted: `node --test docs/src/quoting-models/quoting.test.ts` checks forward(reverse(x)) = x over the corpus, and `scripts/test-quoting-models.ps1` (fed by `scripts/quoting-cases.ts`) runs every generated line and every hand-typed line of `FORWARD_CORPUS` through the real caller to the `tool.exe` recorder; `scripts/test.ps1` runs both when no `-Launcher` is given. Changing a model means running that script, with `-Wsl` when you touch bash, and adding a corpus case for the behaviour you found.

Run `dotnet publish src/headless-run -c Release -r win-x64 -p:PublishAot=true -o artifacts/win-x64 -m:2` to build a native executable. NativeAOT requires the Visual Studio C++ toolchain. When it is unavailable locally, test the JIT build and use GitHub Actions for the native build. Always run the integration harness against the published executable too.

## Process lifetime and handles

`PROC_THREAD_ATTRIBUTE_JOB_LIST` attaches a child atomically to a kill-on-close job. The launcher alone owns the job handle. Only duplicated standard handles and explicit output files enter `PROC_THREAD_ATTRIBUTE_HANDLE_LIST`. Detached mode omits the owned job and cannot use a timeout. The launcher waits for the direct child; its exit closes the job and terminates remaining descendants.

## Elevation

`--elevate` is in `Elevation.cs`. When the caller is unelevated, it starts a copy of the launcher with `ShellExecuteEx`'s `runas` verb, passing the original arguments behind the internal `--elevated-relay <caller pid>:<pipe base>` option. The copy reads the caller's environment and working directory from the `-env` pipe, adopts the `-in`/`-out`/`-err` pipes as its standard handles, and then runs `Launch` unchanged. It also waits on the caller's process, so a killed caller ends the job. The pipes are ACL'd to the caller's account and Administrators, and each side checks the peer's pid. `HEADLESS_RUN_TEST_RELAY_WITHOUT_UAC=1` is the test seam: it swaps `runas` for `open`, so the integration tests drive the whole relay with no prompt. Keep every relay test on that seam; only a person can answer a real prompt.

## Tray icon

`--tray` is in `Tray.cs` (window, menu, icon, output viewer, on its own STA thread with its own message loop), `OutputCapture.cs` (the viewer's bounded text, file tails) and `Tee.cs` (a pipe between the child and a stream's original handle). It is plain Win32 through `TrayNative.cs`, with an `[UnmanagedCallersOnly]` window procedure, so NativeAOT keeps working; do not bring in WinForms or WPF. One icon per launcher; under `--elevate` only the unelevated caller hosts it, and its Stop ends the caller, whose exit makes the elevated copy terminate the tree. The hidden tray window's title carries the job's state (`headless-run: running`, `headless-run: exited <code>`), and its `WM_COMMAND` ids are the menu's: the integration tests find that window by class and owner pid and drive it, so keep the ids in `Tray.cs` and the test constants in step.

`--tray=auto` is the default, decided in `TrayAuto.cs` by the launcher that would host the icon (never the elevated copy): off with `--detach`, in session 0, without a visible window station, or when the `Schedule` service's process is an ancestor (parent chain from a Toolhelp snapshot, each link older than its child so a reused pid ends the walk). An auto tray is `Quiet`: no missing-icon diagnostic, a failed start runs the job without it, and no linger. The integration harness sets `HEADLESS_RUN_TEST_SCHEDULER_PID` to its own pid for every launcher, so the suite never shows an auto icon; a test that wants the desktop branch sets it to `0`. `HEADLESS_RUN_TEST_TRAY_REPORT=1` prints the decision on stderr.

## Echo window

`--echo` with no console to write to shows `EchoDialog.cs`: a plain Win32 window (class `HeadlessRunEcho`, caption `headless-run --echo`) through `TrayNative.cs`, with the report, an editable copy of the received launcher line, and that line's arguments, split again by `Echo.Split` on every `EN_CHANGE`. The integration test finds it by class and caption and drives it by control id (report 101, line 102, arguments 103) and `IDCANCEL`; keep those ids and the test constants in step.

## Screenshots

The README pictures in `docs/images` come from `pwsh -NoProfile -File scripts/capture-screenshots.ps1 -Launcher <headless-run.exe>`, which drives the real tray and `--echo` windows by the class names and ids in `Tray.cs` and pictures only those windows. Retake them when those windows or the menu change. Run it on an idle desktop: the windows show for a few seconds. `docs/images` is outside `docs/src` and `docs/public`, so the site does not carry it.

## Console output

`config` and `--echo` reach the calling terminal through `ConsoleOutput.cs`. A shim (Scoop's) is a windowless program with the launcher's own file name, so `Attach` skips such a parent, unless it is the launcher's own file, whose children have no console on purpose. Text goes through `WriteConsoleW`, never `Console.Out`'s code page. A console program as `config --edit`'s editor gets its own window, since no shell waits for a GUI program. The integration tests run the launcher from a hidden console and read its screen; the editor test shows a window, so it runs only with `CI` set.

## Event log

`--event-log` is in `JobEventLog.cs`: one Application-log event per run, written as `Main` returns, through P/Invoke `RegisterEventSourceW`/`ReportEventW` (no `System.Diagnostics.EventLog` package, so NativeAOT needs nothing extra). A code path that knows its outcome better than the exit code does (timeout, tray stop, detach, caller gone) calls `JobEventLog.Record`; otherwise the code decides. Under `--elevate` the copy writes the event and the caller sets `JobEventLog.Relayed`, so a relayed run is never logged twice. The source is never registered by the launcher, and a failed write is swallowed. The event ids are documented on the docs site's `event-log.md` page; keep them, the `Outcome` enum and the integration test constants in step.

## Documentation site

The user documentation is an Astro + Starlight site at `https://mnaoumov.dev/headless-run/`, built from `docs/` with the same shared setup as obsidian-lib: `astro.config.ts` is one `defineDocsSiteConfig` call from `@mnaoumov/typescript-dev-toolkit`, and `scripts/docs-site-config.ts` describes the site once for it and the `docs:*` scripts. The pages are `docs/src/content/docs/guides/*.md`, ordered by `sidebar.order`; `index.mdx` is the splash page. `README.md` stays short: what the tool is, the usage, install, a link to each page, See also, Changelog, Support and License. Put new user documentation on a page, not in the README, and link pages by their site URL, never by their source path.

`npm run docs:build` (`scripts/docs-build.ts`) is the toolkit's `buildDocsSite` without its API reference step, since there is no TypeScript API: Open Graph cards, `astro build`, a check of every link in the output, then the GitHub homepage check. It refuses a `package.json` version that differs from the csproj `<Version>`, so bump both together. CI runs it on every push; `.github/workflows/build-pages.yml` deploys it, only through `workflow_dispatch` on `main`: the release workflow's last step dispatches it once the release is published (a release made with `GITHUB_TOKEN` fires no `release` event for another workflow), and `gh workflow run build-pages.yml --ref main` redeploys by hand. `npm run docs:dev` serves it locally. The root `package.json` and `node_modules` exist only for the site.

## Delivery

The default branch is `main`. CI tests both JIT and native x64 builds. Update the project version, the `package.json` version, `--help`/`--version` text and version assertion together. In the same release commit, before tagging, add the version's dated entry at the top of `CHANGELOG.md`; the release workflow does not write it. It publishes that section as the GitHub release notes, with the generated compare link below it. `scripts/release-notes.ps1` extracts the section and refuses one that is missing, empty, a compare link alone, or a raw commit list (at least half its bullets Conventional Commits subjects, trailing commit hashes or GitHub's generated `by @user in .../pull/<n>`; a bold `**scope:**` prefix is fine), so write the entry for a reader. The build job runs it before building, the release job before publishing, and `scripts/test-release-notes.ps1`, which `scripts/test.ps1` calls, runs it against sample sections. Push a matching `vX.Y.Z` tag to publish a release. The release workflow tests native x64, x86 and ARM64 executables before publishing them with SHA-256 files. Download the released executables and verify their checksums and integration suite before calling the release delivered. Then update `bucket/headless-run.json` in the `mnaoumov/scoop-bucket` repo: version, and the URL and hash for each of `64bit`, `32bit` and `arm64`.

When the tests run inside a job object with a priority-class limit, as some automation hosts impose, every `--priority` value yields that class. The integration test detects the limit and expects the imposed class; CI has no limit and checks every class.
