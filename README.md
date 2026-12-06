# USE — Unified Spy Explorer

**Version:** 1.0.0  
**File:** `USE.lua`  
**Runtime:** Roblox `LocalScript`; `getgenv()` is optional.

USE combines a lightweight, read-only object Explorer with a Remote inventory in one movable UI.

## Features

### Explorer
- Browse selected client-visible services.
- Search by object name, class, or full path.
- Select an Instance and inspect a safe, read-only property list.
- Bounded traversal: at most 600 displayed nodes and depth 9 per refresh.
- Manual refresh; no continuous full-tree scanning.

### Remote Spy tab
- Lists client-visible `RemoteEvent`, `RemoteFunction`, and `UnreliableRemoteEvent` instances found under ReplicatedStorage, ReplicatedFirst, Workspace, and Players.
- Search remote names, classes, and paths.
- Displays the selected remote's path and class.
- Includes an opt-in manual metadata logger for code you own.

**Important:** The Remote Spy tab is a remote *inventory*, not an automatic call interceptor. It does not hook executor metamethods, inspect argument payloads, fire remotes, invoke remotes, or bypass game permissions. The manual logger records only the remote path, class, direction label, and time; it does not record arguments.

## Install in Roblox Studio

1. Open a Roblox experience that you own or are authorized to debug.
2. In Explorer, open **StarterPlayer → StarterPlayerScripts**.
3. Insert a **LocalScript**.
4. Copy the complete contents of [USE.lua](./USE.lua) into that LocalScript.
5. Press **Play**. The USE window should appear.

The script parents its UI to the local player's `PlayerGui`, which is the standard LocalScript route. It does not require an executor.

## Optional `getgenv()` support

Some third-party Luau environments provide `getgenv()`; Roblox Studio does not. USE checks for it safely and falls back to `_G` when it is unavailable. The shared table is used only to prevent duplicate UI instances and expose the manual logger.

The runtime state key is:

```lua
__USE_UNIFIED_EXPLORER_V1
```

To access the manual logger from another client script in the same environment:

```lua
local useState = _G.__USE_UNIFIED_EXPLORER_V1

if useState and useState.TrackRemote then
    useState.TrackRemote(MyRemoteEvent, "Client -> Server")
end

MyRemoteEvent:FireServer("example")
```

For a `RemoteFunction`, call `TrackRemote(remote, "Client -> Server")` immediately before your own `InvokeServer()` call. Add this instrumentation only to code in an experience you own or are authorized to test. The logger intentionally does not capture arguments.

When using an environment that provides `getgenv()`, retrieve the same state from that environment instead of `_G`:

```lua
local env = getgenv()
local useState = env.__USE_UNIFIED_EXPLORER_V1
```

## Controls

- **Explorer / Remote Spy:** switch tabs.
- **Search:** filter the current list.
- **Refresh:** rebuild the current list manually.
- **Service chips:** choose an Explorer root.
- **Minimize:** collapse the window to the USE button.
- **X:** disconnect UI events and remove the interface.
- **Drag the title bar:** move the window.

## Performance notes

- No Heartbeat/RenderStepped polling.
- No automatic repeated full-game scans.
- Explorer traversal is capped at 600 nodes per refresh and depth 9.
- Remote inventory scan is capped at 3,000 visited nodes per refresh.
- Manual metadata history is capped at 100 entries.
- The UI uses standard Roblox Instances and UserInputService.

## Known limitations

- The client can inspect only objects replicated and available to that client. With StreamingEnabled, distant Workspace objects may not currently exist on the client.
- Some services or properties may not be available in every runtime; property reads are protected with `pcall`.
- The remote inventory cannot show server-only objects.
- The manual logger is opt-in instrumentation. It is not a hook and does not automatically observe existing remote calls.
- This first version has not yet been tested in a live Roblox session. Verify it in Studio before using it in a published experience.

## Official Roblox references

- [LocalScript](https://create.roblox.com/docs/reference/engine/classes/LocalScript)
- [Instance](https://create.roblox.com/docs/reference/engine/classes/Instance)
- [RemoteEvent](https://create.roblox.com/docs/reference/engine/classes/RemoteEvent)
- [Remote events and callbacks](https://create.roblox.com/docs/scripting/events/remote)
