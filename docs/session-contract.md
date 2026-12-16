# Session and presenter contract v0.1

Proposed integration boundary for Pwsh, PowerPad and Android. The [PSC object model decisions](psc-object-model.md) govern reference validity and succession. This registry is local to the workspace. This is a design target. Existing ConsoleTab.Close and TerminalTab.Close in modules/ConsoleSession.psm1 still dispose the underlying execution resources directly. Move those responsibilities to the registry before attaching multiple presenters.

## Evidence and decisions

Subsystem commit 2c8dd80454a46db0174fe5d6cf5cec4e64e1d9fb supplies the starting points.

- src/runspace/Pwsh/Sessions.cs serializes work per named runspace and explicitly opts into detached lifetime.
- src/runspace/RuntimeBroker/AgentSessionTable.cs stores bounded turns under a named object. A transcript can survive loss of its execution process.
- src/shell/shell/presenter.js contributes verbs to the shell on focus. src/shell/presenters/agent.obp has a composer, action chips, streamed replies, cards, transcript replay and prefill without submission. Carry the interactions across rendering systems.
- src/runspace/Services/SubsystemService.cs provides user-visible status and stop behavior. Its sticky dataSync service is unsuitable as a general shell lifetime guarantee.

## Ownership

A profile is a launch recipe. Create(profileId) yields a fresh sessionId. A profile can have multiple sessions. Attach(sessionId, generation, presenterId, afterSeq) returns an attachmentId, supported capabilities and a consistent snapshot through sequence N followed by events > N. A client with a valid cursor may receive only the missing events. If history has expired, explicitly return a gap and a snapshot. Never replay input during recovery.

The registry owns execution state, the PTY or runspace, the canonical terminal model and bounded events. A projection owns selection, scroll position, collapsed cards and draft. Placement owns bounds and focus. No UI handles enter persisted records. Changing bounds, rotating, entering fullscreen or changing presenters cannot implicitly create a runtime or submit a command. Replace attachments atomically during reparenting. Android Back from graphical fullscreen restores the original tab.

Detach(attachmentId) is idempotent. Explicitly closing the last view of an idle ephemeral session releases it. For busy work offer Cancel close, Stop or Keep running when supported. Closing one of several views releases only that view. Activity destruction alone is never a user close. Keep running is opt-in and revocable. Stop(sessionId, generation) interrupts work, releases resources once and emits one terminal event. Never silently restore a stopped session.

## Commands and events

Use a single versioned vocabulary across local calls and future transports. Use STS type identities and descriptors where available. Keep view data independent of SMA, WebView and Android. Do not build a second reflection system.

- Describe returns verbs with stable ID, label, enabled, checked and input schema. Shell presents them as menus, touch chips or tiles. Availability is checked by the host on every invocation. A visible action or known sessionId conveys no authority.
- Invoke carries version, sessionId, generation, attachmentId, requestId, verb and typed arguments. Serialize structured commands per session. Deduplicate requestId within a generation, rejecting conflicting payloads. After an uncertain disconnect query status instead of resubmitting.
- Event carries version, sessionId, generation, seq, requestId when applicable, kind and payload. Sequence increases within a generation. Preserve output, error, warning, progress, prompt, completion, cancellation and exit as distinct events. A command error need not terminate its session.
- Multiple readers may attach. One focus lease owns raw input, IME and PTY resize. Reject stale leases. Structured submissions require an authorized active sender. Do not interleave them with an interactive prompt.
- Terminal consumes VT. Conversation groups structured results by requestId. Render bounded object previews with expandable details. Use a terminal handoff for raw interactive programs. Never infer commands from screen text. StartTiles may invoke a declared action or prefill a draft. External launch parameters never auto-execute arbitrary text.
- Persist history only by policy. Exclude secrets and sensitive prompt input. A lost runtime becomes Disconnected. Restored history is read-only until explicit reconnection or a fresh execution generation. No automatic replay of side effects.

## Android policy

Use one application-scoped registry. Bind views while visible. A started and bound foreground service may host multiple explicitly retained jobs only when the work qualifies, with a visible notification, Stop and return actions. Start from an eligible user action. If unavailable, surface the limitation before detaching. Never claim indefinite execution. Do not label general runspaces dataSync or mediaProjection. Assess specialUse separately against the actual distribution and use case. No keepalive loop.

## Required cross-presenter tests

1. Open A and B from one profile. Set a variable in A via Terminal, read it via Conversation on A, verify B is unmodified. One logical submission yields one command even after duplicate transport delivery.
2. Attach two readers during output. Resume at a known sequence, force a gap and verify no duplicate results. Verify focus transfer rejects old IME and resize requests.
3. Switch a running view tab -> fullscreen -> tab, then rotate twice. Preserve session ID, generation, state and one active producer.
4. Close one reader, cancel close on the last busy reader, then explicitly retain. Reattach and stop twice. Expect one disposal. Repeat with retention denied and verify the view remains available.
5. Kill the host process. Recover only permitted history, reject stale input and verify no command or profile script silently reruns on transcript open.
6. Verify draft prefill, rich structured results, hidden sensitive input, unsupported VT handoff and disabled verb enforcement. The same named action must have identical effects from a menu or tile.
