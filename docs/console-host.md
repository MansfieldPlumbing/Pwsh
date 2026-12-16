# Console host, startup and Recovery

Status: design, 2026-10-02. Nothing here is proven until its receipt exists.
The console core it builds on is specified in
[console-reference.md](console-reference.md); the gates are in
[implementation-plan.md](implementation-plan.md) and
[work-managed-ui.md](work-managed-ui.md).

## December 15 compiled workspace

Use PowerShell 7.7 and supply `-Startup ConsoleHost -PscPath <path-to-PSC.ps1>`
to setup.ps1 with the usual signing and payload arguments. Without PscPath
the same workspace declarations run as PowerShell source. The PSC build
packages three CoreLib-only assemblies in the mapped store.

- Pwsh.Workspace opens tabs and preferences before the UI runspace. It owns
  tab state, focus, overflow, app discovery and content geometry in pixels.
- Pwsh.Terminal supplies the VT parser, typed actions, SGR, cell packing,
  Unicode width and palette. The viewport and editor remain in Console.psm1.
- PSC.AndroidInterop resolves the 229 JNI functions on the owning thread.
  AndroidCanvas retains the borrowed environment, delegates and callback roots.

CoreCLR runs the three assemblies. ARM64 builds also pass the compiled
ConsoleTabs.DistanceSquared and PinchSize methods through PSC's metadata-only
CIL analysis and LowerA64Float64. PSC's ElfEncoding faculty writes and
reads back libpwsh-geometry.so. The builder checks both signatures and all
12 instruction words. No ILC or NativeAOT step is involved.

The two native functions take and return doubles. They use registers only,
with no allocation, callbacks or managed references. The host compares ten
native results against managed calls at startup. Two-finger zoom uses these
exports on ARM64 with PSC and the same workspace methods elsewhere. The
caller still handles sqrt, the minimum distance of one pixel, bounds and
haptics. Trackpad pinch scale is a separate Android event.

The UI still
needs SMA for window and input callbacks, drawing and session dispatch.
The sections below describe the original target design where it goes beyond
this checkpoint.

The tested compiler is MansfieldPlumbing/PSC b2ac11b. The original tab
allocator uses postfix increment. Run `./tools/Test-PscUnary.ps1 -PscPath <path-to-PSC.ps1>`
to compare the compiler against PowerShell for locals, members, indexed
updates and nullable values, and verify deterministic emission.

Run `./tools/Test-PscWorkspace.ps1 -PscPath <path-to-PSC.ps1>` in a fresh
PowerShell 7.7 process. It exercises the packaged script boundaries, tab
and PTY suites, terminal checks and a synthetic JNI table. It also compares
two complete ELF builds and checks rejection of a wrong type, bad jump,
unsupported operation, undefined value and register exhaustion. For a direct
pixel check, place scripts/probes/graphics/Clipping.canvas.ps1 in the
private Apps directory. A tap moves the ring inside the translated surface.

### Device receipt, December 15

The debug codextest update on the OnePlus 11 retained the previous data.
This local test variant uses the existing test identity and signer, plus
the pinned Codex and pwsh-stdio executables. Do not use its digest as the
expected digest for a production or tools-free build.

- APK v2 verified, 142931632 bytes, SHA-256
  `43F35ECAC14005A1A376D3FF46B2CD74238CADAA2C876239BF852B1699354EAD`.
- Packaged arm64-v8a geometry library, 33272 bytes, SHA-256
  `8887937A44C6E8C0BDC50A6F39A50DAF122843085829A1958B1DF194F290EAC0`.
- Cold launch logged workspace open at 11:00:07.033, CreateDefault2 at
  11:00:07.101, workspace adoption at 11:00:08.623, ten matching native
  results at 11:00:08.634 and the first 49 by 51 grid at 11:00:09.807.
  This exercises both native calls. Physical two-finger input remains
  a separate manual check.

### Settings-first handoff, December 15

Pwsh a946450 on codex/dec14-integration and PSC b2ac11b on
codex/pwsh-unary passed the cold start test on the OnePlus 11. Add
`-SettingsFirst` to the existing ARM64 `-Startup ConsoleHost -PscPath`
build. Ordinary ConsoleHost still enters PowerShell immediately.
Keep the debug codextest package and its own certificate separate from
production. The local test build includes both pinned executables.
APK v2 verified, 142935610 bytes, SHA-256
`2EB238E59C44EAEBB405D4E76FAF148952D7AFEF6B83598AB36B2CC5F343FA33`.

- The compiled AndroidSettings controller in modules/Workspace.psm1
  uses Android widgets, header-derived JNI calls and the owned DEX click
  listener. SettingsTab.Change is shared with the Canvas settings page.
  CoreCLR starts. SMA remains packaged. The native entry still has the
  historical name RunPowerShell, even when it only starts Settings.
- At 11:46:29 the device reported Settings changed with SMA absent.
  Close destroyed the controller with SMA absent. Cold restart took
  294 ms according to am start and restored 110% zoom. Reset restored
  the original preferences (2 100 1 1 1 0).
- At 11:46:55.700 Open PowerShell reported SMA absent. CreateRunspace
  followed at 11:46:55.925. The console adopted the same workspace,
  matched ten ARM64 geometry results, and drew 49 by 51 at 11:46:59.547.
  Connect-AndroidSurface hands the live input queue and window to the UI.
- Run tools/Test-PscWorkspace.ps1 with -PscPath in PowerShell 7.7.
  It includes Test-PscSettings.ps1 with synthetic JNI delegates. Source
  tabs, parsers, input, terminal and PTY tests also passed. scripts/adb.ps1
  installed the APK, operated Settings and captured logs and screenshots.
  It needs exclusive USB access. Coordinate with other device jobs.

### Presentation sources and reuse

- The shipped console grew from scripts/probes/console-screen/Profile.ps1.
  scripts/console/Start-Console.ps1 contains Show-WorkspaceSettings and
  Invoke-SettingsTouch. The original tab, command, Canvas, input, PTY and
  session implementations remain the paths used after handoff.
- SettingsTab in modules/Workspace.psm1 owns row captions, sections,
  preference changes, persistence, switch state and colors for both views.
  The PSC startup presenter adapts the console's rounded cards and switch
  proportions using JNI and Android controls. The activity still owns the
  input queue. The native dialog gives controls accessibility semantics.
- PowerPad.ps1 Paint-Settings and PowerPadSettingCard provide the visual
  reference for grouped rows, headings and a live type sample. See also
  reference/powerpad.design.ts in PowerPad. The Windows renderer itself
  stays in PowerPad. The startup view uses Android font metrics.
- The sample is static text. It never submits a PowerShell command.
  Text size and save warnings are rendered inside the scroll area because
  the phone's window style can hide the dialog title.
- The console still requires SMA for drawing and dispatch. The next step
  is a compiled app attaching to an independently sized pixel surface.
  Consult AndroidCanvas, the CellCanvas packed presenter and the existing
  PowerPad viewport contract before adding another rendering path.

### Shared Settings device receipt

The December 15 ARM64 debug codextest update (142937649 bytes) had SHA-256
`3406EA973547BD8D5AA7F52CE8CD6F51262B3219517B675CD7888726054033B0`.
scripts/adb.ps1 installed it and exercised both views on the OnePlus 11.
At 16:12:12.622 Settings reported SMA absent. Zoom and highlighting changed
at 16:12:24 with SMA still absent. Open PowerShell at 16:12:33.259 preceded
CreateRunspace at 16:12:33.498. Canvas Settings showed 110% and highlighting
off, matching the startup page. Reset in Canvas restored the original
preferences. The command 6*7 returned 42. After Home and resume the history
remained visible and 42+1 returned 43. The save-warning test uses a missing
directory in Test-PscSettings.ps1 rather than altering device permissions.

### Compiler handoff — ScriptType (STS)

PSC's existing ScriptType system is the semantic authority for compilation
and reflection (PSC AGENTS.md, “ScriptType (STS)”). Preserve nominal identity,
structural compatibility, behavioral contracts and authority separately.
The design draws on TypeScript, NT and BitTorrent. Consult PSC's own API
for the existing machinery before adding bindings or metadata. Treat
Subsystem's VOM as prior art. Do not introduce a parallel object model.

The owner's goal is full reflection on compiled native artifacts. Trace one
workspace method from its STS definition through managed and ARM64 emission.
Reopen the emitted artifact in a fresh process without source, SMA or the
original managed assembly. Use STS to discover its declaring type, identity,
signature and member contract, bind it and invoke it on compatible hardware.
Record which metadata travels with the artifact and any runtime dependencies.
Today's geometry receipt proves native execution and ELF exports only.
Independent STS reflection over that library remains unverified.

### Long-term target — an SMA-independent PowerShell runspace

The end goal is an interactive runspace that executes SMA-compatible .ps1
source through PSC's existing STS object model with SMA absent. VOM and the
owner's Revoke repositories informed STS. Consult those priors to understand
the design, keeping STS authoritative.

Prove this separately from deferred SMA startup and native compilation.
Run the same unmodified script in a fresh SMA reference process and in the
independent runspace. Compare output objects, binding, errors, and state
across successive submissions. Verify that a second runspace has isolated
session state and that neither independent session loads SMA. Record gaps
explicitly. Settings-first currently starts SMA when PowerShell is requested.

## PSC graphical applications on ARM64

Use PowerShell 7.7 with the usual signed ConsoleHost build and add
`-PscPath C:/dev/psc/PSC.ps1 -PixelAppPath ./scripts/graphics/Cube.ps1`.
The input is trusted build-time PowerShell source. The builder selects
declarations, compiles them deterministically, and places Pwsh.PixelApp.dll
in the assembly store. It does not execute a script to obtain a frame.
The application and the workspace each reference only CoreLib. The managed
activity host binds CLI methods once with typed delegates. Android runs
the resulting IL on CoreCLR. The host still includes the PowerShell provider.

A public PixelApp class supplies a parameterless constructor and these methods.

| Member | Meaning |
| --- | --- |
| `[string[]] Labels()` | Title followed by short action labels |
| `[void] Input([int] $Command)` | One-based action number on press, negative on release or cancellation |
| `[void] Pointer([int] $Phase,[int] $Id,[double] $X,[double] $Y,[long] $TimeMs)` | Android masked action, stable pointer ID, logical pixel position and device event time |
| `[bool] Key([int] $Code,[int] $Action,[int] $Meta)` | Receive a key and return whether it was consumed |
| `[bool] Frame([int[]] $Pixels,[int] $Width,[int] $Height,[double] $Seconds)` | Fill the borrowed row-major ARGB buffer and request another frame only if needed |

The application owns state across presentation changes. PixelSession owns
the buffer. The Android presenter holds a bitmap, one integer array and the
image view until it detaches. It uses the activity thread, one pending
postOnAnimation callback, and a short pin for pixel transfer. No worker,
runspace, network access or external assets are required by the sample.
Open in tab hands the existing PixelSession to the console and selects
its Canvas tab. Workspace → Open PowerShell makes the same handoff and
selects the shell. The console loads SMA. The application remains compiled.
Select the app title in the dropdown to reopen a closed view. One packaged
app instance owns its state for the process lifetime. Closing its tab
releases the Android bitmap and transfer array. The Canvas adapter centers
the square frame, maps a single pointer back into logical coordinates and
cancels capture on a second contact or loss of tab focus. The movable
controls currently belong to the initial presentation.

The native host sets DF_1_NODELETE and checks its process-local entry
delegate before initializing CoreCLR. A warm activity receives a fresh
presenter, JNI references and PixelSession around the retained app. The
previous pre-runspace presenter releases its references even when the new
activity arrives first. Run tools/Test-NativeRecreation.ps1 to check the
emitted branches on all three architectures. These changes do not restore
a killed process, a shell runspace or a PTY across activity destruction.

Animated Canvas tabs use a one-shot timer with the draw time deducted from
a 120 Hz target interval and a minimum 1 ms wait. The CANVAS log counts
host draws and their mean cost over two-second intervals. This measures
host throughput. Display presentation and vsync require separate checks.
The CanvasDemo script still builds packed cells and submits individual
text and rectangle runs. Its donor's packed GPU shader is separate.

Cube adapts Rubiks.ps1 from the owner's porting specimens. It retains
the vector and matrix types, cubies, face geometry and lighting. Drag a
face to preview a turn. Sliding 30% of the shorter view dimension gives a
quarter turn. Reverse before lifting to pull the slice back. Release snaps
to the nearest quarter turn and cancellation returns it to the start.
Drag outside to orbit or use T, R, F, Space and Backspace. Shuffle remains
outside this sample. The original script controls the whole Android
activity through AndroidSMA and needs adaptation for a tab.

Show controls opens the optional button layout. Choose Edit controls, drag
a button to move it or tap to cycle its size, then choose Done. Positions
are relative to available travel. The workspace stores the layout under
the app assembly's module ID, so replacing the app can reset the layout.

The scanner interpolates reciprocal depth per pixel. The winning face also
owns hit testing. Test-CubeVisibility independently computes triangle depth
at sampled pixel centers. Test-PscPixels exercises this during rear turns,
including a deliberately damaged frame.

Run a trusted app directly from source on the development host with
PowerShell 7.7 and PSC. The runspace interprets the driver and PSC lowers
the source type declarations in memory. This executes selected classes,
skipping top-level script statements. The driver reports frame digests.
An optional -Inspect script block receives app, pixels, time and action.

```powershell
./tools/Invoke-PixelGesture.ps1 -PscPath C:/dev/psc/PSC.ps1 -Events @(
    @(0,'down',260,90), @(80,'move',335,90), @(1080,'hold'),
    @(1200,'move',271,90), @(1220,'up',271,90), @(1600,'hold')
)
```

Points use a 512 by 512 surface. The optional fifth entry is the pointer
ID. Times are absolute milliseconds. This is a headless replay on the
host. The device package still uses ahead-of-launch compilation.

### Preview the same source through PowerPad on Windows

Use a trusted PSC checkout and an existing x64 PowerPad build. Run in
PowerShell 7.7 on Windows. The preview opens a separate PowerPad window.
Drag with the mouse, use T, R, F, Space or Backspace, and exit with Escape.
Supply -Seconds 10 for a timed check. No APK rebuild is needed.

```powershell
$paths = @{
    PscPath = 'C:/dev/psc/PSC.ps1'
    PowerPadPath = 'C:/dev/codepad/build/qualification/psc-deadline/PowerPad.dll'
}
./tools/Test-GraphicsBindings.ps1 @paths
./tools/Show-PowerPadPreview.ps1 @paths -Source ./scripts/graphics/Cube.ps1
```

Get-PscGraphicsType uses PSC OpenDocument and LowerDeclarations. Both
DrawingSurface and PixelApp lower independently. Get-GraphicsBindings
returns the executable mapping. New-DrawingSurface attaches its operations
to the typed fields. The PowerShell driver and callbacks need a runspace.
This is a CLI delegate realization. STS binding selection remains future work.

| Operation | PowerPadGraphics | AndroidCanvas |
| --- | --- | --- |
| Paint | Fill with DIP position, size, RGB or invariant RGBA and radius | Add-CanvasRect or Add-CanvasRoundRect with scaled pixel edges, ARGB and radius |
| Push | Clip with position and size | Save-CanvasState followed by Set-CanvasClip |
| Pop | Unclip | Restore-CanvasState with the saved count |
| BlitOpaque | Optional Upload via CreateBitmap and DrawBitmap | Horizontal runs through Paint for reference comparison |

Borrow the target on its owner thread inside a draw pass. PowerPad owns
its brush cache and corner policy. Upload follows PowerPad's FourCorner
bitmap layout and releases each temporary bitmap after drawing. Frames
must be opaque. Direct2D uses little-endian BGRA storage. The Android
reference test records arguments at JNI dispatch and reconstructs the
frame. The packaged Android activity keeps its existing Bitmap.setPixels
fast path. The Windows test exercises Direct2D and checks target health
and brushes without reading back the rendered window. Neither test
establishes hardware 3D or compositor equivalence.

### Notepad as a private Canvas tab

Build a standalone script from a trusted PowerPad source checkout in PowerShell 7.7.

```powershell
$out = Join-Path $env:TEMP Notepad.canvas.ps1
./tools/New-NotepadApp.ps1 -PowerPadPath C:/dev/codepad/PowerPad.ps1 -PscPath C:/dev/psc/PSC.ps1 -OutputPath $out
./tools/Test-NotepadApp.ps1 -AppPath $out
```

Place that file under `$env:PWSH_USER_SCRIPTS/Apps` in the test app.
The dropdown discovers it on next open. It ships separately from the APK.
The generator compiles PowerPadDocument and its declaration dependencies
with PSC, checks editing and undo, then embeds the assembly and PowerPad
license. The Android Canvas adapter is interpreted. The editor uses
PowerPad's piece table, line index, edit groups and PowerShell lexer.
The menu and status bar follow the owner's Notepad.ps1 specimen.

File operates in the app's private Notes folder alongside Apps. Tap to
place the caret, drag to pan, pinch to zoom. Use Shift with arrows for
selection. Save as accepts .txt and .ps1 names. Opening is limited to
1 MiB UTF-8 files. Saves use LF. Edits also write plain text recovery
drafts to Notes, including when leaving via New or Open. This prototype
rewrites the draft on each edit and assumes monospace text. It does
not execute the document or provide the desktop file picker.

### Planned workspace actions

Opening a script keeps its source tab available. Run in tab should open
a sibling presentation with its own input, lifecycle and state. Offer
interpreted, hybrid or compiled execution only where supported. A script
that takes over the activity needs a compatible presenter first.

Export APK should build from the same source snapshot and selected runtime.
The project owns its application ID, version and signing identity. Keep the
Pwsh signing pin isolated. After verifying the exported package, offer
Install as a separate action through Android's installer. Declining or
cancelling installation leaves the exported file available. These actions
are design targets. The current builder runs on the development host.

### Device checks

The first OnePlus test APK (SHA-256
`0593E9507171E5BB6A0B3CFC5F5B73BD6BAF7F2DEA8B0C302BC60F8EE7F676EE`)
reported SMA absent before and after a swipe and an R key press. The
last frame before Workspace was 84. The same state was visible at frame
85 after reopening. The activity also resumed during Spin. On the host
Test-PscWorkspace runs Test-PscPixels against the packaged assemblies.

## Names

A program that implements `PSHost` and runs an interactive console is a
**console host**; Microsoft's is `ConsoleHost` in
`Microsoft.PowerShell.ConsoleHost.dll`. Ours is
`Dev.MansfieldPlumbing.Pwsh.ConsoleHost` once lowered. Until then the console
host is the PowerShell console module running in the app. The setup option
keeps its name; only what stands behind it changes.

## The console is not SMA

The console core (rendering, input, buffer) and its command launcher are a
lowered assembly that references only CoreLib, built from
`scripts/ConsoleHost.ps1` (see [implementation-plan.md](implementation-plan.md)).
SMA is one session the console launches, not the console itself, so a failing
SMA never takes the console down. The launcher starts:

- PowerShell sessions: SMA in worker runspaces, with the `PSHost` implementation;
- Recovery: its fixed verbs, with no SMA (below);
- programs over a pseudo-terminal: bionic binaries, a separately callable
  `pwsh.so` (ROADMAP "Run `pwsh.so`"), and command-line tools such as coding
  agents, with the native shim and the broker of
  [native-extensions.md](native-extensions.md) supplying what Android lacks.

## Startup modes

`setup.ps1 -Startup Profile | ConsoleHost` (also in the setup UI).

| Mode | What starts | Use |
| --- | --- | --- |
| `Profile` | The host runs `Profile.ps1` found in the app's files directory, as proven at gate 2d; a `-Debuggable` build lets `run-as` place it | Development and probes |
| `ConsoleHost` | The console starts by itself from scripts shipped in the APK; no `run-as`, no debuggable flag. A user `Profile.ps1`, if present, runs inside the console session like any PowerShell profile | The product |

The script-based ConsoleHost uses one worker runspace for the profile and
successive submissions. Enter submits the editor contents. PowerShell formats
pipeline output at the current console width while Android continues to
process input. During a command, the editor can hold the next submission.
Tap **Cancel** or press Ctrl+C or Escape to stop the current command.
The looper drains progress records into the model and clears unfinished
activities when a command ends. Activity destruction requests cancellation
and disposes the worker when its outstanding invocation settles.

The December 14 independent check used combined tree
`dec0fa4833e10eae92625adef96748a65f4d991c`. Astra signed the 15,527,063-byte
APK with the pinned identity, verified all 24 entries and matched the eight
startup assets to source. All six session checks passed. The 63 reference
vectors and four frame-ring checks passed 65 of 67. The `tab` and
`sgr-malformed` vectors failed identically on the preceding baseline.

Shipped scripts reach the device as described in
[work-optional-scripts.md](work-optional-scripts.md): copied from the signed
APK into `PWSH_APP_SCRIPTS` when the installed version changes, with
`PWSH_USER_SCRIPTS` ahead of it on `PATH` so a user script of the same name
wins.

This is the whole discovery model: a private app environment that the user
environment pre-empts ([AGENTS.md](../AGENTS.md#purpose)). Each script or
lowered DLL found there is an API called by name; adding a tool means putting a
file where the environment points.

## Failure paths

The rule: user content may live anywhere the user chooses, including private
app storage, but **the way back into it never depends on user content**.

| Failure | What happens |
| --- | --- |
| No `Profile.ps1` | The console starts. A missing profile is not an error. |
| `Profile.ps1` throws | The console shows PowerShell's own error record (file, line, column, message) and stays usable. Fix it with ordinary commands: rename, replace from `PWSH_USER_SCRIPTS`, or `Set-Content`; later with the editor. |
| `Profile.ps1` crashes the process or hangs before the console draws | **Crash-loop breaker:** the host writes a marker before running the profile and clears it after. A marker left by the previous launch means that launch did not finish, so this one starts without the profile and says why. An exception escaping a window callback aborts the process (seen on the x86-64 emulator), which is why this cannot be left to the console. |
| The user asks for it | **Safe start**: the shipped console with no profile and no user scripts on `PATH`, reached from a launch option (for example an app-icon shortcut "Start without profile"; the shortcut needs reading the launch intent through JNI, to be checked against the no-DEX constraint). |
| SMA cannot load or the runspace will not open | **Recovery** (below). |
| CoreCLR cannot start or the store will not load | Not user-caused: the store is signed APK content, so this is a build defect that receipts catch before release. The native host logs it; reinstalling is the fix. |

## Recovery

Recovery is a command processor with no PowerShell in it, for the one case the
console cannot cover: SMA itself failing to start. Its prompt is
`Recovery >`.

- It runs on the lowered console core (rendering, input, buffer), which does
  not depend on SMA.
- It lives in its own assembly that references only CoreLib and the console
  core. If any of its types named an SMA type, loading it could pull SMA in and
  fail with the thing it recovers from, so the build checks its references and
  fails if SMA appears.
- A fixed set of verbs, no scripting, no variables, no arbitrary execution,
  paths confined to the app's own storage: `help`, `ls`, `cat`, `mv`, `cp`,
  `rm` (with confirmation), `log` (the last startup error), `noprofile`
  (restart PowerShell without the profile), `reset` (drop the active overlay
  and refresh `PWSH_APP_SCRIPTS` from the APK, see
  [native-extensions.md](native-extensions.md#layered-loading)), `export`,
  `restart`.
- Managed, not native: every failure a user can cause happens after CoreCLR
  and the managed host are running, so a native recovery would only guard a
  layer that receipts already protect, at the cost of emitted machine code
  gated on three instruction sets.

Until the console core is lowered, a spartan fallback screen stands in for
Recovery: the error, plus three actions (start without profile, reset app
scripts, show the log). It replaces the earlier project's green recovery
screen, whose remaining jobs (show a profile error, import a new profile) the
console now does itself.

## Private storage

Private app storage is the right home for a user's collection: other apps
cannot read it and Android protects it. Keeping it reachable does not require
moving it:

1. Safe start and the crash-loop breaker always reach a PowerShell prompt over
   private storage unless SMA itself is broken.
2. Recovery operates on private storage without SMA.
3. Getting files out: Android's own backup (Auto Backup, device-to-device
   transfer) covers private storage when the manifest enables it, which is a
   deliberate opt-in because it copies scripts to the user's cloud account;
   Recovery and the console can also export a copy to a location the user
   picks.

## Spike acceptance

The first `ConsoleHost` spike is accepted on the x86-64 emulator, x86-64
Windows Subsystem for Android and an arm64 physical device when, on a fresh
install:

- the prompt appears on a cold start with no `run-as` step;
- typing `1+2` with the on-screen keyboard prints `3` (key events through
  `ANativeActivity_showSoftInput`; so far only adb-injected key events have
  been checked, so this is the spike's main risk, and failing it moves the
  text-input bridge ahead of everything else);
- a shipped parser such as `ConvertFrom-KeyValue` resolves from `PATH`;
- no frames are presented while idle;
- the process is alive afterwards with no crash for it.

## Touch tabs in the Android preview

Build with `-Startup ConsoleHost -SideBySide` to install **Pwsh Preview**
with separate app storage. Tap **+** or press Ctrl+Shift+T to open the default
profile. Ctrl+Shift+1 through Ctrl+Shift+9 select a launcher by its position
in the flyout. Each PowerShell tab gets its own runspace and runs its
profile once if present. Files and process state are shared.

### Profiles and defaults

In Settings, **Default profile** chooses the initial console session and the
plus button. **Edit profile** chooses whose appearance you are changing.
Choose Defaults to edit inherited preferences. Select a named profile and
choose Inherit to remove an override. The ANSI colors come from
PowerPadColorScheme.TerminalDefaults. PowerShell tokens use the independent
PowerPad syntax palette, with truecolor SGR in the transcript. Previously
submitted truecolor text keeps its colors. These settings affect the console,
not the separate Notepad app. Changes persist in Profiles/appearance.txt.

Create a private directory such as `$env:PWSH_USER_SCRIPTS/Profiles/Dev`
and add a trusted Profile.ps1 there. Restart the console to discover it.
Names allow letters, digits, spaces, underscores and hyphens up to 40
characters. Defaults is reserved. The built-in PowerShell entry uses
the old app files directory until a Profiles/PowerShell folder exists.
Packaged PTY tools are separate launchers and never execute Profile.ps1.
Use tools/Test-WorkspaceProfiles.ps1 to check startup and inheritance.

Tap a tab to focus it, or tap its active title to toggle the keyboard.
Use the chevrons when the strip overflows. The square stops a running
command. The cross closes an idle tab and focuses its previous neighbor.
One tab stays open. Hardware keys include Ctrl+Shift+T, Ctrl+Shift+W,
Ctrl+Tab and Ctrl+Shift+Tab. Ctrl+Page Up/Down cycles tabs. Add Shift
to move a tab one position without wrapping. Drag a title to an insertion
marker and release in the strip to move it. Dragging outside the strip,
a second contact or Android cancellation abandons the drop. Close and stop
require a release on the same action with unchanged busy state. Tabs last
for the current activity.

PowerPadModel.MoveTab and Get-TabDropIndex supply the semantics. The
drop position is a gap in the original order. It changes at title
midpoints. Move the existing object by ID, then select it. Run
tools/Test-PowerPadTabs.ps1 with the same -PscPath and -PowerPadPath
as the graphics test to compare the compiled models. PTY programs that
enable DEC private mode 1004 receive focus-out and focus-in sequences
when the selected tab changes. This covers tab focus within the workspace.

The strip uses Canvas coordinates and system text independent of terminal
zoom. Open the flyout beside **+** or press Ctrl+Shift+P. **New tab** lists
PowerShell, Settings, Workspace, the packaged tools and private apps.
**Open tabs** switches directly to a live session. Its rows carry object
references so tabs with matching names remain distinct. Left/Right or Tab
switches groups. Up/Down moves focus and Enter activates. Escape dismisses
the flyout. The touch target must match on press and release.

Choose Settings or press Ctrl+comma. This graphical tab needs no terminal
worker. Running commands continue in their own tabs.
The last console stays open even with Settings visible. The Canvas page
borrows PowerPad's category rail and accent marker. Narrow layouts keep the rail and show icons only. The tab scrolls vertically through all
sections with the category navigation pinned. Drag to pan, flick to coast,
or use the mouse wheel. The scroll limit follows the measured card extent.
Hit regions clip to the viewport. Dragging cancels pending activation.
Left/Right jumps to a section, Tab or
Up/Down focuses controls and Enter or Space activates them. Back, Escape
or the header arrow closes Settings and restores its originating tab by
ID, even after a reorder. The separate pre-runspace presenter retains
its original layout and shares the persisted preferences.

Appearance previews the prompt, text scale and syntax colors. Pick an
accent for the strip and controls. Input groups composition, vibration
and sound. Tabs controls compact sizing, insertion next to the active
tab and completion dots. All settings on the startup screen opens this
full Canvas page and loads PowerShell.

An accent dot marks an inactive tab when its command ends, including
cancellation or failure. For hidden tabs the corresponding overflow
arrow shows the dot. Focusing the tab clears it. This signal lasts
within the activity and requests no Android permissions.

Text size adjusts the shared console scale. Tap the percentage to restore
100%. Pinch zoom remains temporary. Syntax highlighting affects the prompt
and newly submitted commands. Scroll boundary audio and touch vibration
are independent. Changes are saved in the app's private workspace.prefs
file. A warning appears if persistence fails.

### Extending the workspace UI

Use PowerPadSettingCard, Paint-Settings, PowerPadMenuRow and Paint-MenuRows
in PowerPad.ps1 as the upstream references. The PSC-lowered SettingCard
records in modules/Workspace.psm1 carry page, command, control type, title
and subtitle. Keep preference IDs stable. Wire a toggle into Enabled and
Change, its consuming behavior and the versioned preference reader/writer.
The current 10-byte v3 file extends the v2 fields with accent index,
compact layout, adjacent insertion and activity indicators. Invalid records
are rejected before applying any field. Exercise older versions in
tools/Test-ConsoleTabs.ps1.

Show-WorkspaceSettings creates hit regions from the same coordinates it
paints. Add a new control kind there only when existing ones cannot express
the interaction. Open-AppMenu binds each row to its action and data.
Show-AppMenu and Invoke-AppMenuInput share the active group and paging state.
Test-ConsoleInput.ps1 runs the actual Android handler with host substitutes.
Test-PscWorkspace.ps1 runs it again against the packaged assemblies.

### Script apps

Choose **Workspace.ps1** from the dropdown to open a separate PowerShell
tab with a runtime report. It creates the private Apps folder and leaves
its path in `$Apps`. Save a trusted script there, for example

```powershell
Set-Content -LiteralPath "$Apps/Clock.ps1" -Value 'Get-Date'
```

Reopen the dropdown and choose **Apps / Clock.ps1**. Each launch gets
its own console and worker. The script's definitions remain available
at its prompt. Opening the menu lists files without running them.
Only direct, non-hidden .ps1 files are listed. This shares the app's
permissions and files. Separate runspaces provide no security sandbox.

Tap near the prompt to show the keyboard. Hold to paste, tap then hold
to submit, or hold two fingers to toggle the keyboard. Dragging and
pinching take precedence over tap actions.

### ARM64 preview verification

On the SM8550, the native activity's keyboard request failed at
`PHASE_CLIENT_VIEW_SERVED`. Targeting the served decor view through
`InputMethodManager` brought up the keyboard. Taps on 4, 2 and Enter
produced 42. On redraw, the grid accounted for the 943-pixel keyboard
inset and changed from 51 to 29 rows. Full composing text, selection
and deletion through an InputConnection remain unverified.

A Clock.ps1 created from the Workspace prompt survived a signed
in-place update of the preview package. Selecting it from the dropdown
ran Get-Date in its own tab. This build still starts through SMA.
