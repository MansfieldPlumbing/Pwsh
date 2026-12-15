# Android workspace integration

## Recovery

Published main at 994eced includes ee29c1d and the whole native branch.
The native, GA and session worktrees were clean. The older workstation main at
5bb015a has independent edits. Its Console parser informed this integration.
Keep its retained RenderNode and bitmap experiments and their vector changes
available for separate comparison. Its AndroidCanvas predates the named timers,
process bindings and served-view changes. Preserve its checkout intact.

## Execution and presentation

- A blank PowerShell tab creates its worker on first submission or completion.
  A startup profile still runs immediately. Each worker owns its runspace.
  A terminal or Canvas tab never acquires a worker.
- The native entry point in setup.ps1 calls Admit, then RunPowerShell. The
  latter opens the UI runspace that interprets Start-Console.ps1, imports
  ConsoleSession, registers JNI callbacks and drives the workspace. This is
  the remaining hard SMA dependency. Moving the worker later does not remove
  it. A compiled workspace must retain the activity, main looper, callbacks
  and graphics independently before it can skip RunPowerShell.
- Only an APK built with a native executable offers a Terminal entry. It opens
  the installer-owned executable by name on a controlling slave, with the
  existing process bindings. The activity owns the nonblocking master. Each
  timer turn services each running tab, including background tabs. Resize
  updates the addressed grid and slave dimensions. Tap for keyboard, hold for
  paste, and use the stop square for group cancellation. Ctrl+C is terminal
  input. The viewport has no scrollback, mouse reporting or text selection.
- Settings offers IME composition as an opt-in. Legacy preference files retain
  their original choices. A focused Android EditText supplies InputConnection
  and the workspace reads its Editable on the looper. Pending text is held
  until commit, with preedit styling in the PowerShell model. Physical dead
  keys use KeyCharacterMap. Multi-region editing and IME candidate placement
  still need physical coverage. The normal key-event path remains the default.
- Only open trusted private apps. A *.canvas.ps1 file is explicitly executed
  on the activity thread. Its hashtable supplies State, Draw and Input. Drawing
  is translated and clipped to the tab. Keep callbacks short. Use
  tools/Test-GraphicsCanvas.ps1 -OutputPath <path>/CanvasDemo.canvas.ps1 to
  extract the pinned CellCanvas producer for the private Apps directory.
  Its six modes use the workspace Canvas. This does not qualify the original
  hardware SurfaceView or shader.

## Codex device test

The older APK SHA-256 begins E8251F6F. The actual 0.177.4 ARM64 executable
SHA-256 begins 8258EB0E and matches tools/Get-CodexArm64Musl.ps1 and the
installed libpwsh-tool-codex.so. Keep APK and ELF digests distinct.

In the foreground on the OnePlus, the managed HTTPS probe returned 200 and
native connection logging showed a completed TCP connection. The static client
reached device authorization when supplied a PEM bundle from Android's
Conscrypt system roots. No proxy, TLS interception or certificate bypass is
needed. ConsoleNative passes CODEX_CA_CERTIFICATE only in the Codex child
environment if neither that override nor SSL_CERT_FILE is already set. The
temporary bundle is removed at normal rundown. Android background network
policy independently blocked this test UID when inactive.

Use the existing separate debuggable codextest package and local test signer.
Place scripts/probes/CodexDevice.ps1 in its private scripts/Apps directory.
Open that app explicitly, keeping Pwsh foregrounded. Approve the displayed
code on a second device. Do not log or export the code or credentials.
The probe checks login status, requests approval if needed, sends a read-only
ephemeral arithmetic prompt on stdin and requires exit zero and exactly 2413.
A pending device code is insufficient evidence of inference.

## Host checks

Run each in a fresh pwsh process with -NoProfile -File under tools. The suites
are Test-ConsoleNative, Test-ConsolePty, Test-ConsoleTerminal, Test-ConsoleTabs,
Test-ConsoleSession, Test-WorkspaceInput and Test-GraphicsCanvas. Run
Test-PendingChanges before publishing. The external TypeScript reference
vectors were unavailable on this workstation. The terminal and input tests
use host-side fixtures and cannot establish Android IME or bionic behavior.

## Qualification checkpoint

Both ARM64 builds passed independent APK readback and v2 signature verification
with the existing local test identity. No release signing inputs changed.

| Test package | Bytes | APK SHA-256 |
| --- | ---: | --- |
| Base, PSC archive at local 8f251ba | 15,542,119 | B218A52D9D5A565524AE34DCD6EA45842A14461E4528F15FB6567BE072085B1A |
| Debuggable with Codex | 142,113,097 | 2E49EB1A176FA94A3F9A2DD37AE6F523FD45558A59D76ACC6D19658E5E0690FF |

The second build is installed on the OnePlus. The release and preview
packages were left intact. The previous codextest profile is preserved as
files/Profile.before-integration so its network diagnostic will not start
an additional login on each launch. Both private probes survived updates.

Physical observations in this integration series include CanvasDemo opening
in a separate tab and switching from Touch to Colors, the Codex sign-in TUI
selecting its second option with Down, keyboard presentation, and child exit
after the stop control. The final build ran 123 from rapid soft keyboard
taps with composition enabled, deleted staged text, then ran 456 with the
standard keyboard after changing the setting. The grid went from 49 by 51
to 49 by 29 and back. The second device-code attempt succeeded.
The installed ARM64 client returned exit 0 from login status and confirmed
ChatGPT sign-in. The read-only stdin task reached the service and returned
a usage-limit error with exit 1. No arithmetic answer was produced. The
client also warned about missing system bubblewrap (bundled fallback) and
an unavailable Code Mode host. Tool execution remains unqualified.

After quota resets, reopen CodexDevice from Apps. It checks login status
before requesting any new authorization. The probe summarizes usage limits,
preserves the native exit status and accepts -Diagnostics for verbose output.
Require the explicit 2413 pass before reporting successful inference.
