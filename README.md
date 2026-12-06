# SPY-DEX — Universal Studio Explorer (USE)

**Version:** 2.0.0  
**File:** \`USE.lua\`  
**Runtime:** Standard Roblox \`LocalScript\`  
**Target:** Mobile-first, with responsive PC/laptop layout

USE is a game-agnostic, read-only developer inspection panel for Roblox experiences that you own or are authorized to test. It is designed to run through Roblox's normal LocalScript execution model. "Universal" means it can inspect different experiences within the limits of objects replicated to the local client; it does **not** mean universal executor or exploit compatibility.

**SPY-DEX is the project identity; USE v2.0.0 is the current LocalScript implementation.** The SimpleSpy-inspired feature parity plan is documented separately and is not yet implemented in the runtime script.

## SPY-DEX UI concept

![SPY-DEX original desktop and mobile UI concept](./assets/spy-dex-ui-concept.svg)

This original artwork is a design reference only, not a screenshot of a running build. See [SIMPLESPY_FEATURE_AUDIT.md](./SIMPLESPY_FEATURE_AUDIT.md) for the feature comparison and [PROMPT.md](./PROMPT.md) for the implementation prompt.

## Features

### 1. Explorer
- Browse a curated set of client-visible Roblox services.
- Search instances by name, class, or full path.
- Select an instance and inspect a safe property allowlist.
- View instance attributes when available.
- Cache each service tree between searches; a manual refresh rebuilds the cache.
- Bound traversal to 800 nodes and depth 10.
- Limit visible rows to 180 to avoid excessive UI creation.

### 2. Remote Catalog
- Inventory visible \`RemoteEvent\`, \`RemoteFunction\`, and \`UnreliableRemoteEvent\` objects.
- Search by name, class, and path.
- Scan only selected replicated roots: ReplicatedStorage, ReplicatedFirst, Workspace, and Players.
- Bound each scan to 3,000 visited instances.
- Display metadata only; this is not a live call monitor.

### 3. Manual Audit Log
- Stores up to 100 explicit developer-created metadata records.
- Records time, remote name, class, path, and a direction label.
- Does not record arguments, payloads, or return values.
- Does not observe unrelated scripts automatically.

To add an audit entry from another LocalScript in an experience you own, fire the provided BindableEvent immediately before your own remote operation:

\`\`\`lua
local Players = game:GetService("Players")
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local useGui = playerGui:WaitForChild("USE_UniversalInspector")
local auditEvent = useGui:WaitForChild("USE_AuditRemote")

-- Add metadata for an operation your own code is about to perform.
auditEvent:Fire(MyRemoteEvent, "Client -> Server")

-- Your own authorized game code continues here.
MyRemoteEvent:FireServer("example")
\`\`\`

For a RemoteFunction, instrument your own call in the same way immediately before your own \`InvokeServer()\`. The audit logger intentionally does not capture arguments.

### 4. Runtime Diagnostics
- Touch, keyboard, mouse, and gamepad capability flags.
- Viewport dimensions and detected input layout.
- Character, Humanoid, and root-part availability.
- StreamingEnabled state and visible player count.
- Current scan limits and cached inventory counts.
- Explicitly reports that executor-specific APIs are not used.

The diagnostics panel does not claim to measure available device RAM. Standard client scripts do not provide a dependable cross-device free-RAM figure.

### 5. Mobile and desktop UI
- Touch-friendly controls and draggable title bar.
- Automatically switches to stacked panes on narrow screens.
- Uses a side-by-side layout on wider screens.
- Minimize, restore, close, search, manual refresh, and clear audit history.
- Search uses a short debounce to avoid rebuilding the interface on every keystroke.

## Install in Roblox Studio

1. Open an experience that you own or are authorized to debug.
2. In Explorer, open **StarterPlayer → StarterPlayerScripts**.
3. Insert a **LocalScript**.
4. Copy the complete contents of [USE.lua](./USE.lua) into that LocalScript.
5. Press **Play** and open the USE window.

The script creates its interface under the local player's \`PlayerGui\`. It does not need third-party executor APIs.

## Controls

- **Explorer:** inspect client-visible instances.
- **Remote Catalog:** browse the visible remote inventory.
- **Audit Log:** view or clear explicit manual records.
- **Diagnostics:** inspect current client capabilities and scan limits.
- **Search:** filter the current view.
- **Refresh:** rebuild the current inventory or refresh diagnostics.
- **Reset:** clear the current search.
- **Clear Log:** remove manual audit records.
- **Minimize / USE:** collapse or restore the panel.
- **X:** disconnect tracked UI events and remove the interface.
- **Drag title bar:** move the panel.

## Performance limits

| Area | Limit / behavior |
|---|---|
| Explorer traversal | 800 instances per service, maximum depth 10 |
| Remote inventory | 3,000 visited instances per scan |
| Rendered list | 180 rows |
| Manual audit history | 100 records |
| Search | 150 ms debounce |
| Tree scans | Cached until manual refresh or service change |
| Background polling | None |

## Compatibility and safety boundaries

- Uses standard Roblox client APIs and a LocalScript.
- Works only with instances replicated and available to the local client.
- Does not promise executor compatibility, including Delta.
- Does not use \`getgenv\`, executor injection, metatable hooks, \`hookfunction\`, \`getnamecallmethod\`, or raw metatable access.
- Does not intercept remote calls, inspect remote arguments, call remotes, change game state, or bypass permissions.
- It is intended for development and debugging in experiences you own or are authorized to test.

## Known limitations / test status

- StreamingEnabled can make distant Workspace objects unavailable on the client.
- Server-only instances cannot be inspected from a LocalScript.
- Some service contents differ by experience and replication context.
- This version has been written to the repository but has **not** been executed in Roblox Studio or validated in a live session. Test it in a private Studio test place before relying on it.

## Official Roblox references

- [LocalScript](https://create.roblox.com/docs/reference/engine/classes/LocalScript)
- [PlayerGui](https://create.roblox.com/docs/reference/engine/classes/PlayerGui)
- [Instance](https://create.roblox.com/docs/reference/engine/classes/Instance)
- [BindableEvent](https://create.roblox.com/docs/reference/engine/classes/BindableEvent)
- [RemoteEvent](https://create.roblox.com/docs/reference/engine/classes/RemoteEvent)
- [Remote events and callbacks](https://create.roblox.com/docs/scripting/events/remote)
