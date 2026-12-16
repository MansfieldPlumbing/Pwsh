# PSC and Pwsh | Architecture record, 16 December 2026

## Restart here

**PowerShell is the entrance. PSC should acquire enough of its own semantics to produce an independently executable, reflective successor.** Keep ordinary PS1 useful throughout. The first product proof is opening a script in PowerPad, inspecting what it requires, running it in a tab or fullscreen, and exporting a supported application without editing the host.

**Next decision** — What does a consumer retain when a producer publishes a successor? Start with the two-file witness below. Specify what stays inspectable, what remains usable and when storage can be reclaimed. Check the same rules against a shared arena before choosing storage or API syntax. This is a design review only.

Read the [ten object model decisions](psc-object-model.md) and [session contract](session-contract.md) for the underlying invariants. This record adds the integration decisions and evidence. Treat “recipe” and “PSC kernel” as working terms. No new repository, binary format, global registry or parallel type system is implied.

## Decision rule

**But y tho?** Identify the observable result. Ask which premise can be removed or reversed, what already supplies the needed relationship, and what observation would distinguish the alternatives. Prefer an arrangement that makes the right operation naturally applicable. Preserve disagreements, failed experiments and the conditions of success.

**Amortize acquisition.** Retain knowledge from discovery, binding, compilation and qualification while its assumptions remain valid. Pay for acceleration where measured use warrants it. Account for the costs of validation, storage, invalidation and memory residence. An unchanged file can depend on a changed environment.

## From source to a running system

| Question | Design direction |
|---|---|
| What must exist first? | Discover the smallest dependency closure that can establish primitive storage, references, lifetime and ScriptType (STS). Verify what the host must supply. Avoid assuming that a full parser must come first. |
| What does an author preserve? | An inert recipe describes a composition. An instruction directs an operation. Pin revisions when reproduction matters. Functions, state and effects can compose without requiring a new base class. |
| What does enumeration tell us? | Expose applicable operations and eligible, blocked or unknown realizations with reasons. Inspection must not execute application code. Distinguish eligibility, emitted code and verified execution. |
| Where does work run? | Bind an operation to a compatible realization. Independently establish how it accesses operands. Retain the binding while valid. Permit interpreted and compiled execution to coexist with explicit boundaries. |
| How does the system grow? | Existing users may finish on a prior realization where permitted. New bindings can acquire its qualified successor. Revocation, safe physical reclamation and transfer of authority require separate decisions. |
| How does it become independent? | Progressively acquire parsing, binding and execution. Preserve .NET interoperability and use SMA as a compatibility path and comparison oracle. The long-term test is a reflective self-hosted successor without SMA, CoreCLR, ILC, NativeAOT or a C intermediary. |

The native image should carry enough STS information to reopen it in a fresh process, acquire new local references, discover a member contract, bind and invoke it without the original source or runtime. A compact discovery root and image-relative references are candidates. Persisting raw process handles would break this contract.

## Discovery, resolution and traversal

A **name** can discover several candidates. **Resolution** selects a particular referent in context. **Traversal** follows its established relationships. A collection may offer broad name searches and exact navigation simultaneously. Never silently substitute a same-named object for a lost reference.

Use the suit convention as human navigation over typed information. ♠ faculties, ♣ functions, ♦ data and ♥ lifetime. A runspace provides an execution context. Independent participants may retain direct relationships without routing every interaction through a central dispatcher. Consider existing HandleTable, HandleCollector and STS facilities before introducing any new table. Ordinary values need no compulsory handle.

### The smallest witness

| File | Declaration | Local call |
|---|---|---|
| A.ps1 | Get-Leaf returns 1 | Invoke-Left calls Get-Leaf |
| B.ps1 | Get-Leaf returns 2 | Invoke-Right calls Get-Leaf |

At PSC `b2ac11b0cef9f10df2df971b622e234488bc6634`, Linux and Windows reproduced four exact-navigation failures. Name search finds both leaves. Both local edges are bound. Path accepts scope-qualified identity strings, rejects ambiguous names and returns two labels for a correct pair and none for crossed pairs. Callers and Callees accept names. Passing the identities yields zero for both callers and both callees.

Preserve the broad search. Exact traversal must return the correct endpoint in all four cases and never cross files. Path labels alone cannot preserve identity for subsequent navigation. A string overload could fix the counts while leaving callers responsible for reconstructing references.

**Proposed next design test.** Retain A, edit only B, then replace A with a same-named declaration. Compare a reference pinned to a project snapshot with an explicitly re-resolved reference. Decide whether old evidence remains inspectable, when execution is allowed and how unsupported, ambiguous, stale and empty outcomes differ. Test release of one interest while another remains active. No handle width or index structure is settled.

## Local authority and shared commitments

Producer and consumer are roles in a relationship. Caller and callee still describe a call. A call graph alone cannot tell us who owns the result, how long it stays available or which consumers can publish derivatives.

The [DirectPort D3D12 multiplexer](https://github.com/MansfieldPlumbing/DirectPort/blob/2323b878116c4f951a2a8395a5db1e7d51fbaedb/legacy/Examples/DirectPortMultiplexerD3D12.cpp) consumes published textures, retains private copies, composites them and publishes through the same producer contract. Downstream consumers need no special knowledge of the composition. A producer fence signals readiness. It alone cannot prove all consumers have finished reading.

An arena governs its own layout within its grants and quotas. It may reorganize private storage while honoring outstanding references, pins and active uses. Coordination belongs where commitments intersect.

| Relationship | Required guarantee |
|---|---|
| Discovery, capacity and utilization | Stale observations may inform planning. Revalidate at admission. |
| Independent retention or permitted copy | Releasing one interest leaves other valid interests intact. Record whether a consumer holds a borrow or an independent copy. |
| Exclusive transfer or successor selection | Commit the change atomically for the affected binding. Never silently retarget an old reference. |
| Revocation and physical reuse | Deny further access through the revoked relationship. Establish that active uses have ended before recycling storage. |

The “red phone” is a design question. Where cancellation, release or failure reporting must make progress under load, specify that guarantee and test it with a full data path. A dedicated reverse pipe for every relationship remains unjustified.

**Second witness.** A publishes an extent. B borrows it. C takes an authorized independent copy. A publishes a successor while B stalls. A stale capacity display cannot authorize another allocation. Verify that B cannot accidentally address the successor, C retains its copy and the original storage stays protected until safe release. A WinDirStat-style observer should count each physical allocation once, show the interests retaining it and distinguish committed bytes from bytes actually reclaimable.

## What the measurements changed

PowerShell 7.7.0, PSC revision above, Kokoroku `1ce6c463173a244ea56598cde9d8c7ff77d0ea45`, 39 scripts in `src/kernels`. These are separate experiments.

- Bulk queries found 71 declarations. The semantic project reported 211 units, 9,697 symbols, 4,869 edges and 18 diagnostics. These counters describe different things.
- Unchanged refresh reparsed 33 version-only requirement files and reused six. A Windows control reproduced the eligibility rule. Four paired Linux rounds with 39 reusable controls gave a median saving of 420 ms with a 5,581 ms range and two wins each way. Leave the conservative rule alone for now.
- One Linux acquisition took 33.43 seconds. Retained queries measured 2.5–86.6 ms warm medians at one revision. Keep the acquired project available for investigation. Cross-process startup and refresh costs remain separate questions.
- Six edges bound. The 4,863 unresolved sites included 4,096 member, 618 dynamic-command, 141 static, six command and two dot-source sites. An unresolved call and an absent caller are different findings. The kernel folder excludes job-level consumers.
- Loading with `&` allowed refresh but Guide lost a helper. Dot-sourcing allowed Guide but refresh reported incompatible same-named index types. Isolate this separately before prescribing a loading convention.

## Integration map

| Prior | Carry forward | Discriminating proof |
|---|---|---|
| PowerPad, Pwsh, Subsystem OBPs | Profile, session, projection and placement are distinct. Terminal, Tiles, Desktop and conversation are peers. | One live session survives moving between views. Closing one attachment preserves the others. History alone never implies a live process. |
| Start.ps1 and Start.tsx | Acquire compatible structural descriptions and compare behavior across languages. | Tile reflow agrees on discriminating layouts. Type declarations alone cannot execute a package. |
| Kokoroku and DPX | Preserve emission, hardware layouts, numerical contracts and qualification evidence. | Match a reference on an independently acquired workload. The five-tap emitter accepted the shape. Device execution and voice transfer remain unqualified here. |
| DirectPort and VirtuaCam | Share frames locally with explicit synchronization. | An independent desktop renders at client dimensions. Windows App compatibility separately requires an RDP implementation. |
| Columns and ProceduralLearning | Retain observations, alternative explanations, tests and corrections so later work can reuse the investigation. | Transfer a procedure to unfamiliar evidence. Autonomous discovery is no prerequisite for PSC. |

WADs suggest independently loadable collections. BSP suggests preparing useful partitions before traversal. WinDirStat suggests making ownership, physical cost and reclaimable memory visible together. These analogies guide questions. They do not mandate last-writer-wins binding, a literal tree or a global inventory. Permit stale discovery only where the relationship allows it. Keep authority and publication rules explicit.

## Working agreement

Astra and Scott own architecture, integration and acceptance. Delegate bounded investigations with pinned inputs, controls, replay, measured results and cleanup. Consult PSC's AGENTS.md and use its own API for PSC.ps1. The four evidence bundles are retained locally under Desktop/PSC-AI-Studio. Begin with identity-evidence. Read the verdict and result rows before spending context on replay.
