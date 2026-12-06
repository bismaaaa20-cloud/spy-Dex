# SimpleSpy V3 → SPY-DEX: Feature Audit

**Review date:** 2026-12-06  
**Reference:** [78n/SimpleSpy](https://github.com/78n/SimpleSpy)  
**Local project:** [bismaaaa20-cloud/spy-Dex](https://github.com/bismaaaa20-cloud/spy-Dex)

## 1. Source status

The original SimpleSpy V3 repository is archived and read-only. Its README describes it as a client-to-server remote-call interception / penetration-testing tool and lists remote-call viewing, function information, a compact UI, Remote-to-Script argument serialization, stability, and performance as its headline features.

This audit reviewed the original README and the public `SimpleSpyBeta.lua` source at a feature-inventory level. It does not copy its source code or reproduce executor-only behavior.

## 2. Feature inventory

### Main UI and navigation
- Window title and top bar.
- Close, minimize, restore, maximize/expand code panel.
- Draggable window and resize handling.
- Hover tooltips and selected-item side/detail behavior.
- Remote log list and action-button grid.
- Code display area with copy actions.
- UI cleanup / shutdown path.

### Remote log and selection
- Event and function remote entries.
- Selection of an individual log entry.
- Name/type display and generated text associated with a selection.
- Clear all logs.
- Exclude a selected remote instance from subsequent log display.
- Exclude all remotes sharing a selected name.
- Clear the exclusion list.
- Block a selected remote instance.
- Block all remotes sharing a selected name.
- Clear the block list.
- Automatic grouping/omission intended to reduce excessive log spam.

### Information and code actions
- Copy generated code.
- Copy selected remote path/reference.
- Run generated code / invoke a selected remote.
- Get the calling script reference.
- Function Info, including function/environment metadata.
- Decompile calling source where an executor function is available.
- Optional/disabled return-value viewing code path in the source.
- Toggle Function Info to reduce overhead.
- Toggle advanced information.
- Toggle logging behavior for calls initiated by the local caller.
- Generate Remote-to-Script text from observed arguments.

### Settings and extension points
- Settings table for feature toggles.
- Optional local configuration persistence when executor filesystem APIs exist.
- Optional extension/add-on button API.
- Multiple remote interception method choices.
- Discord/community action and legacy loader buttons behind a developer-only toggle.
- Executor/runtime detection and shutdown/reinitialization logic.

## 3. Safe parity plan for SPY-DEX

| SimpleSpy capability | SPY-DEX treatment | Implementation target |
|---|---|---|
| Remote log list | Safe equivalent | Read-only Remote Catalog plus explicit manual Audit Log |
| Select a logged item | Keep | Shared selected-item detail panel |
| Function Info | Replace | Developer-authored Function Notes and available object metadata |
| Copy Code | Replace | Copy/export an inspection report |
| Copy Remote | Keep safely | Copy name, class, path, and reference |
| Get Script | Replace | Show developer-supplied source reference only |
| Remote-to-Script | Replace | Non-executing object-reference template with placeholders |
| Clear Logs | Keep | Clear all or remove selected audit entries |
| Exclude selected instance/name | Keep safely | Local hide filter; affects display only |
| Clear Blacklist | Replace | Restore hidden items |
| Block selected/name | Do not implement | No client-side remote interception or blocking |
| Clear Blocklist | Do not implement | No blocklist exists in the safe design |
| Run Code | Do not implement | No arbitrary code evaluator or remote invocation |
| Decompile | Do not implement | No decompilation or source extraction |
| Autoblock | Replace | Burst grouping / UI-noise reduction only |
| Advanced Info | Keep safely | Property allowlist, attributes, parent/path, child counts |
| Disable Info | Replace | Lazy-load / toggle expensive detail rendering |
| Caller logging toggle | Replace | Explicit developer instrumentation direction labels |
| Return-value logging | Do not implement | Audit entries remain metadata-only |
| Drag/minimize/resize/tooltips | Keep and redesign | Touch-first responsive window and panels |
| Settings persistence | Limit | Session preferences only unless a legitimate persistence mechanism is designed |

## 4. Existing USE baseline to preserve

The repository's current USE v2 already provides:
- Explorer over client-visible services and instances.
- Search by name, class, and path.
- A safe property allowlist and attributes.
- Remote Catalog for visible RemoteEvent, RemoteFunction, and UnreliableRemoteEvent instances.
- Manual Audit Log using explicit developer instrumentation.
- Runtime Diagnostics for available input/viewport/character/streaming information.
- Mobile-first and wide-screen layouts, minimize/restore/close, refresh, debounce, bounded scans, and bounded history.

Existing documented limits:
- Explorer: 800 nodes per service, depth 10.
- Remote scan: 3,000 visited instances.
- Rendered list: 180 rows.
- Manual audit history: 100 entries.
- Search debounce: 150 ms.
- No background polling.

The existing README states that USE v2 has not yet been executed in Roblox Studio or validated in a live session. Keep that limitation visible until real tests are performed.

## 5. UI direction

Use the original SPY-DEX concept artwork at `assets/spy-dex-ui-concept.webp` as visual direction:
- Original SPY-DEX identity; do not copy SimpleSpy artwork or branding.
- Dark navy foundation, electric blue primary accent, violet secondary accent, cyan status details.
- Clear Explorer, Remote Catalog, Audit Log, and Diagnostics navigation.
- Desktop: Explorer/tree and details panes with audit/diagnostics panels.
- Mobile: one primary panel at a time, large touch targets, compact navigation, readable details.
- Keep contrast and legibility ahead of decorative effects.

## 6. Security and scope

SPY-DEX is a developer inspection toolkit for experiences the developer owns or is authorized to test. It must use ordinary Roblox LocalScript APIs and visible client-replicated data only.

Do not add executor injection, metatable hooks, remote interception, argument/payload capture, remote firing, remote replay, blocking, decompilation, arbitrary code execution, permission bypasses, or game cheats. A local hide filter is not a network block. A manual audit entry is not evidence that another script's remote call was intercepted.

## 7. Source links

- [Original SimpleSpy V3 repository](https://github.com/78n/SimpleSpy)
- [Original SimpleSpy V3 README](https://github.com/78n/SimpleSpy/blob/main/README.md)
- [Original source file](https://github.com/78n/SimpleSpy/blob/main/SimpleSpyBeta.lua)
- [SPY-DEX project repository](https://github.com/bismaaaa20-cloud/spy-Dex)
