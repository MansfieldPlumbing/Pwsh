# ARM64 Codex on Android

The combined branch is `codex/dec14-console-native`. The physical test used
source commit `a551965a58ef44f71199cbb22ac560d5681a6b7a`. It was built
with a local test signer, a separate application ID and debugging enabled
for app-private probes. The original application and its signing identity
were left in place. The test APK contains the pinned standalone Codex
`rust-v0.177.4` ARM64 musl binary. Its SHA-256 is
`e8251f6f6ef9ec16d99885fc3515dbbfa0f5c270bd4dbca9a783c0a4411dcf77`.
The build verified the v2 signature and all 26 entries.

## Verified on the phone

- PowerShell rejected a temporary HOME with an inherited setgid bit
  before opening the runspace. The host now establishes private
  persistent directories for HOME, XDG config and data, and Codex. It
  uses app cache paths for temporary files and XDG cache.
- The console opened and the existing syslog shim wrote the literal text
  `PWSH_DEVICE_SYSLOG_CHECK %s is literal` to logcat. The shim was
  kept as-is.
- PowerShell's managed environment differed from libc's environment.
  The launcher now supplies an explicit environment vector to
  `posix_spawn`.
- On the phone, a nonblocking read failed while a later libc errno lookup
  returned zero. The launcher now captures errno when leaving bionic.
  `codex exec --help` returned 135 stdout lines and exit status 0.
- `codex exec` with redirected stdin and JSON output reached the login
  check and returned the unauthenticated message on stderr. A separate
  loopback-provider attempt emitted JSON Lines through `turn.failed`
  because the HTTP request did not reach the test listener.

## Open blocker

Device-code login exited 1 before displaying a code. The native child
reported an error sending the request to the OpenAI authentication
endpoint. A managed HTTPS probe from the same test app also failed with
a disposed network stream. These observations do not establish whether
the problem is DNS, TLS, socket behavior or another network layer.
Authentication and a live inference response remain unverified.

The phone was operated through the project's PowerShell ADB script.
No APK or credentials were uploaded to GitHub. Keep using the separate
test package for device work and keep `main` pending qualification.
