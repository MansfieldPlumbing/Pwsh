# PSC object model decisions for Pwsh

This record preserves the agreed design. It describes the target, not a claim of implementation. PSC's ScriptType (STS) remains the semantic authority. “Recipe” is a working name. The examples below define observable behavior without prescribing syntax, a handle layout or an ABI.

## Ten decisions

1. Definitions are first-class objects. Identity, revision, definition, instance, contract, representation, realization and operational reference remain distinct.
2. Compositions are first-class objects. The same rules apply recursively. A composition can acquire capabilities its constituents lack separately. Functions, state and relationships can compose without authoring a new class for every combination. Existing PowerShell classes remain valid source.
3. Relationships carry meaning, including authority, retention, ordering and succession. Objects may participate in several compositions independently. Structural compatibility does not establish behavior or permission.
4. A recipe is an inert description of a composition. An instruction directs an operation. Reading a recipe cannot run it. Reproduction requires fixed constituent revisions and declared external requirements. A recipe with floating constraints can resolve differently later.
5. STS governs contracts, compatibility, binding and reflection. Resolve names at discovery boundaries and preserve typed relationships afterward. Human names, strings as data and external formats remain legitimate.
6. HandleTable supplies operational references. HandleCollector accounts for interests and coordinates safe reclamation. Ordinary values may remain in registers or inline storage. The same primitives can serve memory arenas, executable code, devices and other resources with different release requirements.
7. Realizations preserve the applicable observable semantics. A composition may mix interpreted, managed and native operations where contract, state, error, ordering and ownership semantics survive the boundary.
8. Reflection survives compilation. A native artifact must provide access through handles to the STS descriptions of its definitions, contracts and realizations. Preserve sufficient metadata and bindings to reopen it independently of the original compiler process. An address or export name alone cannot supply that information.
9. Enumeration exposes applicability and lowering eligibility from actual binding and target constraints. Distinguish eligible, blocked and unknown, with evidence and unmet requirements. Inspection cannot implicitly run user code, acquire privileges or start a build. Eligibility and verified execution are separate results.
10. PSC is subject to these same rules. It should expose its own composition, dependencies and remaining self-hosting blockers. The long-term bootstrap target requires no ILC, NativeAOT or C intermediary.

## References, succession and memory

A packed value at an entry point is one representation of a reference. No fixed width, index/generation split (including 32/32), global table, counter lifetime or universal generation scheme follows from it. A provider must establish the scope and validity of a reference and reject stale references even across reuse, wrap or provider replacement. A caller cannot infer identity, authority or lineage by decoding the front door.

Distinguish three questions.

- **Reference validity.** Does this reference still resolve for this participant and operation?
- **Revision.** Which definition or state does the relationship select?
- **Succession.** Which interests, resources, state and obligations may continue under a successor, and on whose authority?

A successor may acquire a new interest in retained state, accept an explicit transfer or branch from a permitted snapshot. Preserve the intended distinction. A predecessor's stale reference never becomes valid merely because a successor exists. Existing users may hold an older realization while new bindings select its successor. Revocation must still be respected.

An arena can grow by acquiring a further extent through another handle. A memory view should answer who retains what, how much is physically allocated, how much is shared and what releasing one interest would actually free. Count shared storage once in physical totals. Do not assume contiguous growth or that a handle is the allocation.

Revocation denies further use through the revoked relationship. It cannot retract a raw address already in use or prove a wedged worker has stopped. Quarantine outstanding work where necessary. Physical reuse requires evidence that borrowers, native calls and device operations can no longer touch the storage. A collector needs explicit answers for cycles, outstanding borrows and abandoned work before claiming general managed-memory equivalence.

## Acceptance examples

1. Enumerate a recipe with one unresolved platform dependency. Report the blocked constituent and independent eligible ones. Observe no application initialization, execution or build.
2. Reopen a native artifact in a fresh process without source, the originating handles, SMA or the original managed assembly. Acquire fresh references, inspect the STS member contract, bind it and invoke it on compatible hardware. Compare behavior against the source. See [the native reflection milestone](console-host.md).
3. Replace a code realization during a call. A new caller reaches the successor. The old caller completes against the old revision if permitted. Reclaim only after the final active use is safe. Exercise reference reuse with a deliberately small test space and prove stale references never alias a new occupant.
4. Share an arena extent between two participants, acquire another extent, revoke one relationship and verify the independent interest remains valid. Simulate a stalled borrower and confirm the storage cannot be recycled prematurely.
5. Reattach a presenter after host recreation. Acquire a new attachment and reject obsolete input. The session generation in the [presenter contract](session-contract.md) is scoped to execution continuity and prescribes no HandleTable encoding.

## Inspect the graphics contracts

Run from the Pwsh checkout in PowerShell 7.7 with [PSC 10ac031](https://github.com/MansfieldPlumbing/PSC/commit/10ac031e80c6971f0864fc4000c0054b042874bc) or a compatible successor. Set the compiler path to your trusted checkout. Build the runtime once in a fresh directory for this source and host revision. Reuse that directory for inspection. Keep each project alive while navigating it.

```powershell
$compiler = (Resolve-Path ../psc/PSC.ps1).Path
$directory = Join-Path ([IO.Path]::GetTempPath()) ("psc-faculties-" + [guid]::NewGuid())
& $compiler -Mode BuildRuntime -RuntimeDirectory $directory
$api = & $compiler -Mode Api
$project = $api.OpenSemanticIndex((Resolve-Path ./scripts/graphics).Path).Refresh()
$runtime = $api.OpenRuntime($directory)
try {
    $types = $project.Units.Where({ $_.Kind -eq 'class' })
    $contracts = $runtime.Contracts($project, $types)
    $app = $contracts.Where({ $_.Name -ceq 'PixelApp' })[0]
    $app.Members.Where({ $_.Name -ceq 'Move' })[0].ResultReference.Definition.Name
} finally {
    $runtime.Close()
}
./tools/Test-PscContracts.ps1 -PscPath $compiler -RuntimeDirectory $directory
```

The result should be `RubiksTwist`. Select related types in one call so STS can resolve their relationships together. After a refresh, select units from the new snapshot or continue using the old project and its units together. Release returned objects when done so the collectible runtime can unload.

### Interactive projects

Run these commands from the Pwsh checkout with the compiler path set as above. The call runs the PSC console inside the current PowerShell runspace. It leaves the host prompt and working directory alone.

```powershell
$api = & $compiler -Mode Api
$api.EnterSession($false)
```

At the PSC prompt, enter the following lines one at a time.

```text
Project ./scripts/console/Start-Console.ps1
Find *Settings*
global:Get-SettingsHit
Read
..
Project ./scripts/graphics
Find *Twist*
Diagnostics
..
Modes
Exit
```

Quote paths containing spaces. A bare script path opens just that file. A directory selects its PowerShell source inventory. The prompt shows the file stem or directory name and the focused declaration. Use Tab for completion, `?` for the current context and `..` to leave a selection. Only the explicit `PS` escape passes input to the host for execution.

For STS inspection, use `Runtime "absolute path to a trusted matching build"` once per session. In the console project try `Compose SettingsInteraction global:Move-SettingsViewport global:Get-SettingsHit global:Invoke-SettingsAction`. In the graphics project try `Contract RubiksTwist`. The runtime is optional for navigation. `Modes` reports compiler interfaces and their parameters. It makes no per-operation lowering decisions.

Returning to the same path uses the retained snapshot, even after a disk edit. Use `Refresh` to acquire a new revision and `Diagnostics` to inspect findings. `Exit` or end of input releases the session's references and closes its runtime. From PowerShell, use `$api.EnterProject($path)`, `$api.ProjectUnits('*Settings*')` and `$api.Project()` for typed results. Use `$api.CloseSession()` when finished.

### Follow a call and return

Select a declaration by name. Use `Callees` for outgoing calls or `Callers` for incoming calls. Add a name to follow a bound endpoint, or press Tab after the space to see available names. Repeated calls to one declaration have one destination. Unresolved outgoing calls show the reason and cannot be followed.

For example, `Render\Evaluate\Bezier` follows two outgoing calls from Render. Entering `Bezier` alone starts a fresh route. The paths in this example use the fixture in `tools/Test-PscNavigation.ps1`. Use `..` to retrace a step, including a reverse step. A failed route leaves the selection intact. Switching projects or refreshing clears the trail.

For typed access, select an exact unit with `$api.Visit($unit)`. Use `$api.Follow($site, $false)` to follow a site from `$unit.Callees()`, or pass `$true` for a site from `$unit.Callers()`. Use `$api.Breadcrumbs()` for a copy of the route containing the original snapshot units.

### Compose functions without a class declaration

Inside the same runtime session, select the operations that belong together. For example, the console already supplies scrolling, hit testing and action dispatch.

```powershell
$console = $api.OpenSemanticIndex((Resolve-Path ./scripts/console).ProviderPath).Refresh()
$operations = $console.Find('^global:(Move-SettingsViewport|Get-SettingsHit|Invoke-SettingsAction)$')
$settings = $runtime.Compose($console, 'SettingsInteraction', $operations)
$settings.Members | Select-Object Name, ParameterNames
```

The name labels the composition. The selected units determine membership and order. A function can participate in several compositions, including ones that span files in the same snapshot. PSC uses the managed compiler's function projection and returns an STS `ScriptTypeContract` with static operations. The compiler models pipeline output as `object[]`. Parameter declarations carry the input types.

With the originating project retained, follow a member directly back into navigation.

```powershell
$member = $settings.Members[0]
$unit = $console.SourceOf($member)
$unit.Callees()
[Convert]::ToHexString($member.SourceSha256)
```

The link to the unit is weak. SourceFile, SourceSha256, SourceLine and SourceOffset remain on the in-memory STS member independently of that link. The member type's static SameSource comparison checks relative file, digest and offset within the same project lineage. It cannot authenticate a build or establish that two projects are the same. A new snapshot rejects the old member even when its source bytes match.

Select direct top-level functions with fixed declarations. Case-insensitive duplicate operation names, filters, dynamic parameters and stale units fail acquisition. Keep the source units for navigation. The projected members contain copies of the syntax.

Inspection leaves the application idle. The contract describes signatures only. Body lowering, script state, dependencies and native reflection without SMA still require separate verification.

## Evidence and limits

Subsystem revision 2c8dd80454a46db0174fe5d6cf5cec4e64e1d9fb provides relevant prior art under src/runspace/Vom. HandleAllocator.cs demonstrates one local slot encoding. Slot.cs separates switching code from draining existing callers. Ps.cs distinguishes cooperative cancellation, interruption and quarantine. These precedents do not certify PSC's implementation.

Cryptographic use remains a separate research question. Fragmentation, allocation timing and reference churn have no assumed entropy credit. Treating any such signal as an entropy source requires independent characterization and validation under an explicit threat model.
