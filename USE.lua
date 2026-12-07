--[[
    SPY-DEX / USE - Universal Studio Explorer
    Version: 3.0.0
    Runtime: Roblox LocalScript in an experience you own or are authorized to test.

    Read-only developer inspection toolkit:
      - Explorer Pro  (tree, class icons, search, properties, attributes, children)
      - Remote Catalog Pro (inventory only, filters, local hide list)
      - Audit Log (explicit developer instrumentation, burst grouping, report)
      - Function Notes (developer-supplied metadata only)
      - Runtime Diagnostics (actual / unavailable / estimate)

    Plain Luau: runs as a LocalScript or through a script runner (loadstring).
    No executor-only API is required; an optional clipboard function is used if present.
    No injection, metatable hooks, call interception, argument capture,
    remote firing, replay, blocking or decompilation.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")
local LocalPlayer = Players.LocalPlayer

if not LocalPlayer then
    warn("[USE] LocalPlayer is unavailable. Run USE as a LocalScript.")
    return
end

local playerGui = LocalPlayer:WaitForChild("PlayerGui", 10)
if not playerGui then
    warn("[USE] PlayerGui was not found.")
    return
end

local VERSION = "3.0.0"
local GUI_NAME = "USE_UniversalInspector"

local previousGui = playerGui:FindFirstChild(GUI_NAME)
if previousGui then
    previousGui:Destroy()
end

---------------------------------------------------------------------
-- 1. CONFIGURATION
---------------------------------------------------------------------

local CONFIG = {
    MaxTreeNodes = 800,       -- visible tree rows per service (expanded branches only)
    MaxTreeDepth = 12,        -- deepest expandable level
    MaxChildrenPerNode = 300, -- children listed per expanded node
    MaxSearchNodes = 1500,    -- nodes indexed per service for search
    MaxRemoteNodes = 3000,    -- nodes visited per remote scan
    MaxAuditEntries = 100,
    MaxNotes = 100,
    MaxSheetChars = 12000,
    MaxValueChars = 4000,
    BurstWindow = 1.5,        -- seconds; repeated audit entries inside it are grouped
    SearchDebounce = 0.15,
    CompactWidth = 640,
    MaxPoolRows = 40,
}

-- Optional: map a ClassName (or "Service") to your own uploaded image,
-- for example ICON_ASSETS.RemoteEvent = "rbxassetid://123456789".
-- Left empty on purpose: no asset ids are invented. Built-in badge icons are used instead.
local ICON_ASSETS = {}

local COLORS = {
    Background = Color3.fromRGB(9, 13, 23),
    Panel = Color3.fromRGB(15, 21, 35),
    PanelAlt = Color3.fromRGB(23, 31, 50),
    Row = Color3.fromRGB(20, 28, 45),
    RowSelected = Color3.fromRGB(31, 55, 104),
    Accent = Color3.fromRGB(70, 140, 255),
    AccentSoft = Color3.fromRGB(35, 64, 120),
    Violet = Color3.fromRGB(138, 104, 255),
    VioletSoft = Color3.fromRGB(50, 41, 104),
    Cyan = Color3.fromRGB(56, 214, 230),
    Text = Color3.fromRGB(234, 240, 252),
    Muted = Color3.fromRGB(142, 156, 182),
    Border = Color3.fromRGB(44, 58, 86),
    Danger = Color3.fromRGB(232, 92, 104),
    Warn = Color3.fromRGB(240, 176, 64),
    Ok = Color3.fromRGB(72, 208, 160),
}

local SERVICE_NAMES = {
    "Workspace",
    "Players",
    "ReplicatedStorage",
    "ReplicatedFirst",
    "Lighting",
    "SoundService",
    "Teams",
    "StarterGui",
    "StarterPack",
    "StarterPlayer",
    "TextChatService",
    "CollectionService",
    "LocalizationService",
}

local REMOTE_ROOTS = {"ReplicatedStorage", "ReplicatedFirst", "Workspace", "Players"}
local REMOTE_CLASSES = {
    RemoteEvent = true,
    RemoteFunction = true,
    UnreliableRemoteEvent = true,
}
local REMOTE_CLASS_CYCLE = {"All", "RemoteEvent", "RemoteFunction", "UnreliableRemoteEvent"}
local REMOTE_CLASS_SHORT = {
    All = "ALL",
    RemoteEvent = "EVENT",
    RemoteFunction = "FUNCTION",
    UnreliableRemoteEvent = "UNRELIABLE",
}
local TIME_CYCLE = {0, 60, 300, 900}
local TIME_LABEL = {[0] = "ALL", [60] = "1 MIN", [300] = "5 MIN", [900] = "15 MIN"}

local TAB_ORDER = {"Explorer", "Remotes", "Audit", "Notes", "Diagnostics"}
local TAB_LABEL = {
    Explorer = "Explorer",
    Remotes = "Remotes",
    Audit = "Audit",
    Notes = "Notes",
    Diagnostics = "Diag",
}

local WEAK_KEYS = {__mode = "k"}

---------------------------------------------------------------------
-- 2. STATE
---------------------------------------------------------------------

local State = {
    Version = VERSION,
    Connections = {},
    ChipConnections = {},
    Destroyed = false,
    Tab = "Explorer",
    Compact = false,
    DetailOpen = false,
    Segment = "Info",
    Service = "Workspace",
    Sel = {},
    Expanded = setmetatable({}, WEAK_KEYS),
    ChildCache = setmetatable({}, WEAK_KEYS),
    SearchIndex = {},
    ExplorerMode = "tree",
    RemoteCache = {},
    RemoteScanState = "idle",
    RemoteVisited = 0,
    ScanToken = 0,
    RemoteClassFilter = "All",
    RemoteRootFilter = "All",
    Logs = {},
    AuditId = 0,
    AuditClassFilter = "All",
    AuditDirFilter = "All",
    AuditTimeFilter = 0,
    Notes = {},
    HiddenInstances = setmetatable({}, WEAK_KEYS),
    HiddenNames = {},
    SheetOpen = false,
    SearchRevision = 0,
    SuppressSearchEvent = false,
    LastDetailKey = nil,
    LastDetailTab = nil,
}

local UI = {}
local Tabs = {}

-- forward declarations (assigned later)
local layout
local refreshDetails
local renderCurrent
local buildChips
local setTab
local openSheet
local setStatus
local applyPaneVisibility

---------------------------------------------------------------------
-- 3. UTILITIES
---------------------------------------------------------------------

local function connect(signal, callback)
    local connection = signal:Connect(callback)
    table.insert(State.Connections, connection)
    return connection
end

local function create(className, properties, parent)
    local object = Instance.new(className)
    for property, value in pairs(properties or {}) do
        local ok = pcall(function()
            object[property] = value
        end)
        if not ok then
            warn("[USE] Could not set property: " .. className .. "." .. tostring(property))
        end
    end
    object.Parent = parent
    return object
end

local function safeGet(instance, property)
    local ok, value = pcall(function()
        return instance[property]
    end)
    if ok then
        return value
    end
    return nil
end

local function safePath(instance)
    local ok, path = pcall(function()
        return instance:GetFullName()
    end)
    if ok and type(path) == "string" then
        return path
    end
    return tostring(safeGet(instance, "Name") or "Unknown")
end

local function isAlive(instance)
    return typeof(instance) == "Instance" and safeGet(instance, "Parent") ~= nil
end

local function truncate(value, limit)
    local text = tostring(value)
    if #text > limit then
        return string.sub(text, 1, limit - 3) .. "..."
    end
    return text
end

local function trim(text)
    return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

local function formatValue(value)
    local kind = typeof(value)
    local result = "nil"

    if kind == "Instance" then
        result = safePath(value)
    elseif kind == "Color3" then
        result = string.format("RGB(%d, %d, %d)",
            math.floor(value.R * 255 + 0.5),
            math.floor(value.G * 255 + 0.5),
            math.floor(value.B * 255 + 0.5))
    elseif kind == "Vector2" then
        result = string.format("(%.2f, %.2f)", value.X, value.Y)
    elseif kind == "Vector3" then
        result = string.format("(%.2f, %.2f, %.2f)", value.X, value.Y, value.Z)
    elseif kind == "CFrame" then
        local position = value.Position
        result = string.format("CFrame(%.2f, %.2f, %.2f)", position.X, position.Y, position.Z)
    elseif kind == "UDim2" then
        result = string.format("{%.2f, %d}, {%.2f, %d}",
            value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset)
    elseif kind == "number" then
        if value == math.floor(value) then
            result = tostring(value)
        else
            result = string.format("%.3f", value)
        end
    elseif kind == "string" then
        result = value
    else
        local ok, text = pcall(tostring, value)
        if ok then
            result = text
        end
    end

    if #result > CONFIG.MaxValueChars then
        result = string.sub(result, 1, CONFIG.MaxValueChars - 3) .. "..."
    end
    return result
end

-- Ancestor chain from the service down to the instance.
local function pathSegments(instance)
    local segments = {}
    local current = instance
    local guard = 0
    while current and current ~= game and guard < 200 do
        table.insert(segments, 1, current)
        current = safeGet(current, "Parent")
        guard = guard + 1
    end
    return segments, current == game
end

-- Lookup-only template. It never fires, invokes or replays anything.
local function referenceTemplate(instance)
    local lines = {"-- SPY-DEX reference template (lookup only; no remote is fired or invoked)"}
    local segments, inDataModel = pathSegments(instance)

    if not inDataModel or #segments == 0 then
        table.insert(lines, "-- This instance is not currently inside the DataModel.")
        table.insert(lines, "-- Last known path: " .. safePath(instance))
        return table.concat(lines, "\n")
    end

    table.insert(lines, string.format("local target = game:GetService(%q)", segments[1].ClassName))
    for index = 2, #segments do
        table.insert(lines, string.format("target = target and target:FindFirstChild(%q)", segments[index].Name))
    end
    table.insert(lines, string.format("assert(target and target:IsA(%q), %q)",
        instance.ClassName, instance.ClassName .. " was not found at this path"))
    table.insert(lines, "-- Your own authorized code goes here.")
    return table.concat(lines, "\n")
end

local function isHidden(instance, name)
    if instance and State.HiddenInstances[instance] then
        return true
    end
    if name and State.HiddenNames[name] then
        return true
    end
    return false
end

local function hiddenCount()
    local count = 0
    for _ in pairs(State.HiddenInstances) do
        count = count + 1
    end
    for _ in pairs(State.HiddenNames) do
        count = count + 1
    end
    return count
end

local function cycleNext(list, current)
    for index, value in ipairs(list) do
        if value == current then
            return list[(index % #list) + 1]
        end
    end
    return list[1]
end

---------------------------------------------------------------------
-- 4. ICONS (original badge icons; no copied artwork)
---------------------------------------------------------------------

local IC = {
    Service = Color3.fromRGB(156, 124, 255),
    Folder = Color3.fromRGB(240, 184, 72),
    Model = Color3.fromRGB(84, 150, 255),
    Part = Color3.fromRGB(64, 208, 228),
    Mesh = Color3.fromRGB(52, 200, 170),
    Script = Color3.fromRGB(96, 214, 128),
    Module = Color3.fromRGB(150, 220, 96),
    Event = Color3.fromRGB(255, 146, 72),
    Func = Color3.fromRGB(244, 98, 168),
    Bindable = Color3.fromRGB(255, 206, 84),
    Gui = Color3.fromRGB(124, 132, 255),
    Text = Color3.fromRGB(150, 170, 255),
    Image = Color3.fromRGB(104, 190, 255),
    Light = Color3.fromRGB(255, 226, 96),
    Sound = Color3.fromRGB(204, 124, 255),
    Anim = Color3.fromRGB(255, 120, 140),
    Char = Color3.fromRGB(255, 150, 124),
    Value = Color3.fromRGB(170, 224, 120),
    Physics = Color3.fromRGB(150, 168, 196),
    Tool = Color3.fromRGB(214, 160, 110),
    Camera = Color3.fromRGB(170, 184, 206),
    Default = Color3.fromRGB(130, 144, 170),
}

local ICON_RULES = {
    {"UnreliableRemoteEvent", "UE", "Event"},
    {"RemoteEvent", "RE", "Event"},
    {"RemoteFunction", "RF", "Func"},
    {"BindableEvent", "BE", "Bindable"},
    {"BindableFunction", "BF", "Bindable"},
    {"LocalScript", "LS", "Script"},
    {"ModuleScript", "MS", "Module"},
    {"Script", "SC", "Script"},
    {"Humanoid", "HU", "Char"},
    {"Player", "PL", "Char"},
    {"Team", "TM", "Char"},
    {"Camera", "CM", "Camera"},
    {"Terrain", "TR", "Part"},
    {"Folder", "FD", "Folder"},
    {"Configuration", "CF", "Folder"},
    {"Tool", "TL", "Tool"},
    {"Accessory", "AC", "Tool"},
    {"Animator", "AM", "Anim"},
    {"Animation", "AN", "Anim"},
    {"Sound", "SD", "Sound"},
    {"Light", "LT", "Light"},
    {"ParticleEmitter", "PE", "Light"},
    {"Attachment", "AT", "Physics"},
    {"Constraint", "CN", "Physics"},
    {"LayerCollector", "UI", "Gui"},
    {"TextLabel", "TX", "Text"},
    {"TextButton", "TB", "Text"},
    {"TextBox", "TB", "Text"},
    {"ImageLabel", "IM", "Image"},
    {"ImageButton", "IB", "Image"},
    {"ViewportFrame", "VF", "Image"},
    {"ScrollingFrame", "SF", "Gui"},
    {"Frame", "FR", "Gui"},
    {"GuiObject", "GO", "Gui"},
    {"UIComponent", "UC", "Gui"},
    {"ValueBase", "VL", "Value"},
    {"MeshPart", "MP", "Mesh"},
    {"UnionOperation", "UN", "Mesh"},
    {"BasePart", "PT", "Part"},
    {"Model", "MD", "Model"},
    {"Decal", "DC", "Image"},
    {"Texture", "TE", "Image"},
}

local ICON_SERVICE = {Code = "SV", Color = IC.Service, Asset = ICON_ASSETS.Service}
local ICON_DEFAULT = {Code = "??", Color = IC.Default}
local ICON_NOTE = {Code = "FN", Color = COLORS.Cyan}
local ICON_DIAG = {Code = "DG", Color = COLORS.Ok}
local iconCache = {}

local function iconFor(instance)
    if typeof(instance) ~= "Instance" then
        return ICON_DEFAULT
    end
    if safeGet(instance, "Parent") == game then
        return ICON_SERVICE
    end

    local className = instance.ClassName
    local cached = iconCache[className]
    if cached then
        return cached
    end

    local style = nil
    for _, rule in ipairs(ICON_RULES) do
        local ok, matched = pcall(function()
            return instance:IsA(rule[1])
        end)
        if ok and matched then
            style = {Code = rule[2], Color = IC[rule[3]], Asset = ICON_ASSETS[className]}
            break
        end
    end
    if not style then
        style = {
            Code = string.upper(string.sub(className, 1, 2)),
            Color = IC.Default,
            Asset = ICON_ASSETS[className],
        }
    end
    iconCache[className] = style
    return style
end

---------------------------------------------------------------------
-- 5. SERVICES
---------------------------------------------------------------------

local serviceObjects = {}
local serviceOrder = {}
for _, serviceName in ipairs(SERVICE_NAMES) do
    local ok, service = pcall(function()
        return game:GetService(serviceName)
    end)
    if ok and service then
        serviceObjects[serviceName] = service
        table.insert(serviceOrder, serviceName)
    end
end

if not serviceObjects[State.Service] and serviceOrder[1] then
    State.Service = serviceOrder[1]
end
if serviceObjects[State.Service] then
    State.Expanded[serviceObjects[State.Service]] = true
    State.Sel.Explorer = serviceObjects[State.Service]
end

---------------------------------------------------------------------
-- 6. CHIPS (small buttons used for filters, segments and actions)
---------------------------------------------------------------------

local function clearChips(container)
    local connections = State.ChipConnections[container]
    if connections then
        for _, connection in ipairs(connections) do
            pcall(function()
                connection:Disconnect()
            end)
        end
    end
    State.ChipConnections[container] = {}
    for _, child in ipairs(container:GetChildren()) do
        if child:IsA("GuiObject") then
            child:Destroy()
        end
    end
end

local function addChip(container, text, active, onClick, tone)
    local baseTone = tone or COLORS.Accent
    local chip = create("TextButton", {
        AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.new(0, 0, 0, 28),
        BackgroundColor3 = active and baseTone:Lerp(COLORS.Panel, 0.6) or COLORS.PanelAlt,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = text,
        TextColor3 = active and COLORS.Text or (tone and tone:Lerp(COLORS.Text, 0.25) or COLORS.Muted),
        TextSize = 10,
    }, container)
    create("UICorner", {CornerRadius = UDim.new(0, 8)}, chip)
    create("UIPadding", {
        PaddingLeft = UDim.new(0, 11),
        PaddingRight = UDim.new(0, 11),
    }, chip)
    if active then
        create("UIStroke", {Color = baseTone, Thickness = 1, Transparency = 0.35}, chip)
    end

    local connection = chip.Activated:Connect(onClick)
    local list = State.ChipConnections[container]
    if not list then
        list = {}
        State.ChipConnections[container] = list
    end
    table.insert(list, connection)
    return chip
end

local function newChipBar(parent, name)
    local bar = create("ScrollingFrame", {
        Name = name,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.X,
        ScrollBarThickness = 0,
        ScrollingDirection = Enum.ScrollingDirection.X,
    }, parent)
    create("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, bar)
    return bar
end

---------------------------------------------------------------------
-- 7. VIRTUALIZED LIST (reuses a small pool of rows)
---------------------------------------------------------------------

local VList = {}
VList.__index = VList

function VList.new(parent, rowHeight, build, update)
    local self = setmetatable({}, VList)
    self.RowHeight = rowHeight
    self.Build = build
    self.Update = update
    self.Items = {}
    self.Pool = {}
    self.Rendering = false
    self.Frame = create("ScrollingFrame", {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(),
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = COLORS.Accent,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Size = UDim2.fromScale(1, 1),
    }, parent)

    connect(self.Frame:GetPropertyChangedSignal("CanvasPosition"), function()
        self:Render()
    end)
    connect(self.Frame:GetPropertyChangedSignal("AbsoluteSize"), function()
        self:Render()
    end)
    return self
end

function VList:EnsurePool(count)
    count = math.min(count, CONFIG.MaxPoolRows)
    while #self.Pool < count do
        local row = self.Build(self.Frame, self.RowHeight, self)
        row.Index = 0
        row.Item = nil
        table.insert(self.Pool, row)
    end
end

function VList:RenderInner()
    local rowHeight = self.RowHeight
    local frame = self.Frame
    local viewHeight = frame.AbsoluteSize.Y
    local first = math.max(1, math.floor(frame.CanvasPosition.Y / rowHeight) + 1)
    self:EnsurePool(math.ceil(viewHeight / rowHeight) + 3)

    for position, row in ipairs(self.Pool) do
        local index = first + position - 1
        local item = self.Items[index]
        if item then
            row.Root.Position = UDim2.fromOffset(2, (index - 1) * rowHeight)
            row.Root.Visible = true
            row.Index = index
            row.Item = item
            self.Update(row, item)
        else
            row.Root.Visible = false
            row.Item = nil
        end
    end
end

function VList:Render()
    if self.Rendering or State.Destroyed then
        return
    end
    self.Rendering = true
    local ok, err = pcall(self.RenderInner, self)
    self.Rendering = false
    if not ok then
        warn("[USE] List render failed: " .. tostring(err))
    end
end

function VList:SetItems(items, keepScroll)
    self.Items = items
    self.Frame.CanvasSize = UDim2.fromOffset(0, #items * self.RowHeight + 6)
    if not keepScroll then
        self.Frame.CanvasPosition = Vector2.new(0, 0)
    end
    self:Render()
end

function VList:ScrollToIndex(index)
    local viewHeight = self.Frame.AbsoluteSize.Y
    local target = (index - 1) * self.RowHeight - math.floor(viewHeight / 2) + math.floor(self.RowHeight / 2)
    local maxY = math.max(0, #self.Items * self.RowHeight + 6 - viewHeight)
    self.Frame.CanvasPosition = Vector2.new(0, math.clamp(target, 0, maxY))
    self:Render()
end

---------------------------------------------------------------------
-- 8. ROW TEMPLATES
---------------------------------------------------------------------

local TOUCH = UserInputService.TouchEnabled
local LIST_ROW_HEIGHT = TOUCH and 48 or 42
local KV_ROW_HEIGHT = TOUCH and 40 or 34

local function buildListRow(parent, rowHeight, list)
    local row = {Height = rowHeight}

    row.Root = create("TextButton", {
        Size = UDim2.new(1, -8, 0, rowHeight - 4),
        BackgroundColor3 = COLORS.Row,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
        Visible = false,
    }, parent)
    create("UICorner", {CornerRadius = UDim.new(0, 8)}, row.Root)

    row.Bar = create("Frame", {
        Position = UDim2.fromOffset(0, 7),
        Size = UDim2.new(0, 3, 1, -14),
        BackgroundColor3 = COLORS.Accent,
        BorderSizePixel = 0,
        Visible = false,
    }, row.Root)
    create("UICorner", {CornerRadius = UDim.new(0, 2)}, row.Bar)

    row.Arrow = create("TextButton", {
        Size = UDim2.new(0, 26, 1, 0),
        BackgroundTransparency = 1,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = ">",
        TextColor3 = COLORS.Muted,
        TextSize = 13,
        Visible = false,
    }, row.Root)

    row.Icon = create("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Size = UDim2.fromOffset(26, 26),
        BackgroundColor3 = COLORS.PanelAlt,
        BorderSizePixel = 0,
    }, row.Root)
    create("UICorner", {CornerRadius = UDim.new(0, 7)}, row.Icon)
    row.IconText = create("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "",
        TextColor3 = COLORS.Text,
        TextSize = 10,
    }, row.Icon)
    row.IconImage = create("ImageLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = "",
        Visible = false,
    }, row.Icon)

    row.Title = create("TextLabel", {
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        Text = "",
        TextColor3 = COLORS.Text,
        TextSize = 13,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row.Root)
    row.Sub = create("TextLabel", {
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = "",
        TextColor3 = COLORS.Muted,
        TextSize = 10,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row.Root)

    row.Badge = create("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        Size = UDim2.fromOffset(52, 20),
        BackgroundColor3 = COLORS.AccentSoft,
        Font = Enum.Font.GothamBold,
        Text = "",
        TextColor3 = COLORS.Text,
        TextSize = 9,
        Visible = false,
    }, row.Root)
    create("UICorner", {CornerRadius = UDim.new(0, 6)}, row.Badge)

    connect(row.Root.Activated, function()
        if row.Item and list.OnSelect then
            list.OnSelect(row.Item, row.Index)
        end
    end)
    connect(row.Arrow.Activated, function()
        if row.Item and list.OnArrow then
            list.OnArrow(row.Item, row.Index)
        end
    end)
    return row
end

local function updateListRow(row, item)
    local selected = item.Key ~= nil and State.Sel[State.Tab] == item.Key
    row.Root.BackgroundColor3 = selected and COLORS.RowSelected or COLORS.Row
    row.Bar.Visible = selected

    local x = 8
    if item.Tree then
        local indent = State.Compact and 10 or 14
        x = x + math.min(item.Depth or 0, 8) * indent
        row.Arrow.Visible = item.Expandable == true
        row.Arrow.Position = UDim2.fromOffset(x - 2, 0)
        row.Arrow.Rotation = item.Expanded and 90 or 0
        x = x + 24
    else
        row.Arrow.Visible = false
    end

    local icon = item.Icon
    if icon then
        row.Icon.Visible = true
        row.Icon.Position = UDim2.new(0, x, 0.5, 0)
        row.Icon.BackgroundColor3 = icon.Color:Lerp(COLORS.Panel, 0.78)
        row.IconText.Text = icon.Code
        row.IconText.TextColor3 = icon.Color
        if icon.Asset then
            row.IconImage.Image = icon.Asset
            row.IconImage.Visible = true
            row.IconText.Visible = false
        else
            row.IconImage.Visible = false
            row.IconText.Visible = true
        end
        x = x + 34
    else
        row.Icon.Visible = false
    end

    local rightPad = item.Badge and 66 or 10
    row.Title.Position = UDim2.fromOffset(x, 5)
    row.Title.Size = UDim2.new(1, -(x + rightPad), 0, 18)
    row.Title.Text = item.Title or ""
    row.Title.TextColor3 = item.TitleColor or COLORS.Text
    row.Sub.Position = UDim2.fromOffset(x, 24)
    row.Sub.Size = UDim2.new(1, -(x + rightPad), 0, 14)
    row.Sub.Text = item.Sub or ""

    if item.Badge then
        row.Badge.Visible = true
        row.Badge.Text = item.Badge
        row.Badge.BackgroundColor3 = (item.BadgeColor or COLORS.Accent):Lerp(COLORS.Panel, 0.7)
        row.Badge.TextColor3 = item.BadgeColor or COLORS.Accent
    else
        row.Badge.Visible = false
    end
end

local function buildKvRow(parent, rowHeight, list)
    local row = {Height = rowHeight}
    row.Root = create("TextButton", {
        Size = UDim2.new(1, -8, 0, rowHeight - 4),
        BackgroundColor3 = COLORS.Row,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
        Visible = false,
    }, parent)
    create("UICorner", {CornerRadius = UDim.new(0, 7)}, row.Root)

    row.Key = create("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(0.36, -10, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        Text = "",
        TextColor3 = COLORS.Muted,
        TextSize = 11,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row.Root)
    row.Value = create("TextLabel", {
        Position = UDim2.new(0.36, 0, 0, 0),
        Size = UDim2.new(0.64, -10, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = "",
        TextColor3 = COLORS.Text,
        TextSize = 11,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row.Root)

    connect(row.Root.Activated, function()
        if row.Item and list.OnSelect then
            list.OnSelect(row.Item, row.Index)
        end
    end)
    return row
end

local function updateKvRow(row, item)
    if item.Kind == "header" then
        row.Root.BackgroundColor3 = COLORS.PanelAlt
        row.Key.Size = UDim2.new(1, -20, 1, 0)
        row.Key.Text = item.Key or ""
        row.Key.Font = Enum.Font.GothamBold
        row.Key.TextColor3 = COLORS.Accent
        row.Value.Text = ""
    elseif item.Kind == "text" then
        row.Root.BackgroundColor3 = COLORS.Row
        row.Key.Size = UDim2.new(1, -20, 1, 0)
        row.Key.Text = item.Key or ""
        row.Key.Font = Enum.Font.Gotham
        row.Key.TextColor3 = COLORS.Muted
        row.Value.Text = ""
    else
        local tappable = item.Full ~= nil or item.Goto ~= nil
        row.Root.BackgroundColor3 = COLORS.Row
        row.Key.Size = UDim2.new(0.36, -10, 1, 0)
        row.Key.Text = item.Key or ""
        row.Key.Font = Enum.Font.GothamMedium
        row.Key.TextColor3 = COLORS.Muted
        row.Value.Text = item.Value or ""
        row.Value.TextColor3 = item.ValueColor or (tappable and COLORS.Cyan or COLORS.Text)
    end
end

---------------------------------------------------------------------
-- 9. USER INTERFACE
---------------------------------------------------------------------

UI.gui = create("ScreenGui", {
    Name = GUI_NAME,
    ResetOnSpawn = false,
    IgnoreGuiInset = false,
    DisplayOrder = 80,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)
pcall(function()
    UI.gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
end)

UI.root = create("Frame", {
    Name = "Main",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromScale(0.97, 0.93),
    BackgroundColor3 = COLORS.Background,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, UI.gui)
create("UICorner", {CornerRadius = UDim.new(0, 12)}, UI.root)
create("UIStroke", {Color = COLORS.Border, Thickness = 1}, UI.root)
create("UISizeConstraint", {
    MinSize = Vector2.new(300, 280),
    MaxSize = Vector2.new(1120, 780),
}, UI.root)

-- Top bar with SPY-DEX mark
UI.topBar = create("Frame", {
    Name = "TopBar",
    Size = UDim2.new(1, 0, 0, 44),
    BackgroundColor3 = Color3.fromRGB(19, 27, 52),
    BorderSizePixel = 0,
}, UI.root)
create("UIGradient", {
    Color = ColorSequence.new(Color3.fromRGB(17, 26, 54), Color3.fromRGB(45, 33, 96)),
    Rotation = 0,
}, UI.topBar)

UI.logo = create("Frame", {
    AnchorPoint = Vector2.new(0, 0.5),
    Position = UDim2.new(0, 10, 0.5, 0),
    Size = UDim2.fromOffset(30, 30),
    BackgroundColor3 = COLORS.Accent,
    BorderSizePixel = 0,
}, UI.topBar)
create("UICorner", {CornerRadius = UDim.new(0, 9)}, UI.logo)
create("UIGradient", {
    Color = ColorSequence.new(COLORS.Accent, COLORS.Violet),
    Rotation = 45,
}, UI.logo)
local logoRing = create("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(16, 16),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
}, UI.logo)
create("UICorner", {CornerRadius = UDim.new(1, 0)}, logoRing)
create("UIStroke", {Color = Color3.new(1, 1, 1), Thickness = 2}, logoRing)
local logoDot = create("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(6, 6),
    BackgroundColor3 = COLORS.Cyan,
    BorderSizePixel = 0,
}, UI.logo)
create("UICorner", {CornerRadius = UDim.new(1, 0)}, logoDot)

UI.title = create("TextLabel", {
    Position = UDim2.fromOffset(48, 5),
    Size = UDim2.new(1, -150, 0, 20),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "SPY-DEX",
    TextColor3 = COLORS.Text,
    TextSize = 16,
    TextXAlignment = Enum.TextXAlignment.Left,
}, UI.topBar)
UI.subtitle = create("TextLabel", {
    Position = UDim2.fromOffset(48, 24),
    Size = UDim2.new(1, -150, 0, 14),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "USE v" .. VERSION .. "  |  read-only studio explorer",
    TextColor3 = COLORS.Muted,
    TextSize = 10,
    TextXAlignment = Enum.TextXAlignment.Left,
}, UI.topBar)

UI.minimize = create("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -52, 0.5, 0),
    Size = UDim2.fromOffset(38, 30),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "_",
    TextColor3 = COLORS.Text,
    TextSize = 16,
}, UI.topBar)
create("UICorner", {CornerRadius = UDim.new(0, 8)}, UI.minimize)

UI.close = create("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -8, 0.5, 0),
    Size = UDim2.fromOffset(38, 30),
    BackgroundColor3 = COLORS.Danger,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "X",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 13,
}, UI.topBar)
create("UICorner", {CornerRadius = UDim.new(0, 8)}, UI.close)

UI.accentLine = create("Frame", {
    Size = UDim2.new(1, 0, 0, 2),
    Position = UDim2.fromOffset(0, 44),
    BackgroundColor3 = COLORS.Accent,
    BorderSizePixel = 0,
}, UI.root)
create("UIGradient", {
    Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, COLORS.Accent),
        ColorSequenceKeypoint.new(0.55, COLORS.Violet),
        ColorSequenceKeypoint.new(1, COLORS.Cyan),
    }),
}, UI.accentLine)

-- Navigation (bottom on phones, top on wide layouts)
UI.nav = create("Frame", {
    Name = "Nav",
    BackgroundColor3 = COLORS.Panel,
    BorderSizePixel = 0,
}, UI.root)
UI.navButtons = {}
UI.navBars = {}
for index, tabId in ipairs(TAB_ORDER) do
    local button = create("TextButton", {
        Name = tabId,
        Position = UDim2.new((index - 1) / #TAB_ORDER, 3, 0, 4),
        Size = UDim2.new(1 / #TAB_ORDER, -6, 1, -8),
        BackgroundColor3 = COLORS.Panel,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = string.upper(TAB_LABEL[tabId]),
        TextColor3 = COLORS.Muted,
        TextSize = 11,
    }, UI.nav)
    create("UICorner", {CornerRadius = UDim.new(0, 9)}, button)
    local bar = create("Frame", {
        AnchorPoint = Vector2.new(0.5, 1),
        Position = UDim2.new(0.5, 0, 1, -2),
        Size = UDim2.new(0.5, 0, 0, 3),
        BackgroundColor3 = COLORS.Accent,
        BorderSizePixel = 0,
        Visible = false,
    }, button)
    create("UICorner", {CornerRadius = UDim.new(0, 2)}, bar)
    UI.navButtons[tabId] = button
    UI.navBars[tabId] = bar
end

UI.footer = create("TextLabel", {
    Name = "Status",
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "Ready | read-only developer inspection",
    TextColor3 = COLORS.Muted,
    TextSize = 10,
    TextTruncate = Enum.TextTruncate.AtEnd,
    TextXAlignment = Enum.TextXAlignment.Left,
}, UI.root)

-- Content area
UI.content = create("Frame", {
    Name = "Content",
    BackgroundTransparency = 1,
}, UI.root)

UI.toolbar = create("Frame", {
    Name = "Toolbar",
    BackgroundTransparency = 1,
}, UI.content)

UI.search = create("TextBox", {
    Name = "Search",
    Size = UDim2.new(1, -88, 1, 0),
    BackgroundColor3 = COLORS.Panel,
    BorderSizePixel = 0,
    ClearTextOnFocus = false,
    Font = Enum.Font.Gotham,
    PlaceholderText = "Search name, class, or path...",
    PlaceholderColor3 = COLORS.Muted,
    Text = "",
    TextColor3 = COLORS.Text,
    TextSize = 12,
    TextXAlignment = Enum.TextXAlignment.Left,
}, UI.toolbar)
create("UICorner", {CornerRadius = UDim.new(0, 9)}, UI.search)
create("UIStroke", {Color = COLORS.Border, Thickness = 1}, UI.search)
create("UIPadding", {
    PaddingLeft = UDim.new(0, 12),
    PaddingRight = UDim.new(0, 58),
}, UI.search)

UI.searchClear = create("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -92, 0.5, 0),
    Size = UDim2.fromOffset(48, 24),
    BackgroundColor3 = COLORS.PanelAlt,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "CLEAR",
    TextColor3 = COLORS.Muted,
    TextSize = 9,
    Visible = false,
}, UI.toolbar)
create("UICorner", {CornerRadius = UDim.new(0, 7)}, UI.searchClear)

UI.refresh = create("TextButton", {
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, 0, 0, 0),
    Size = UDim2.new(0, 80, 1, 0),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "REFRESH",
    TextColor3 = COLORS.Text,
    TextSize = 10,
}, UI.toolbar)
create("UICorner", {CornerRadius = UDim.new(0, 9)}, UI.refresh)

UI.chipBar = newChipBar(UI.content, "Filters")

UI.body = create("Frame", {
    Name = "Body",
    BackgroundTransparency = 1,
}, UI.content)

-- List pane
UI.listPane = create("Frame", {
    Name = "ListPane",
    BackgroundColor3 = COLORS.Panel,
    BorderSizePixel = 0,
}, UI.body)
create("UICorner", {CornerRadius = UDim.new(0, 10)}, UI.listPane)
UI.listHeading = create("TextLabel", {
    Position = UDim2.fromOffset(12, 4),
    Size = UDim2.new(1, -24, 0, 22),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "OBJECT TREE",
    TextColor3 = COLORS.Muted,
    TextSize = 10,
    TextXAlignment = Enum.TextXAlignment.Left,
}, UI.listPane)
UI.listHolder = create("Frame", {
    Position = UDim2.fromOffset(4, 28),
    Size = UDim2.new(1, -8, 1, -32),
    BackgroundTransparency = 1,
    ClipsDescendants = true,
}, UI.listPane)
UI.list = VList.new(UI.listHolder, LIST_ROW_HEIGHT, buildListRow, updateListRow)
UI.listEmpty = create("TextLabel", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.45),
    Size = UDim2.new(0.86, 0, 0, 70),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "",
    TextColor3 = COLORS.Muted,
    TextSize = 12,
    TextWrapped = true,
    Visible = false,
}, UI.listPane)

-- Detail pane
UI.detailPane = create("Frame", {
    Name = "DetailsPane",
    BackgroundColor3 = COLORS.Panel,
    BorderSizePixel = 0,
}, UI.body)
create("UICorner", {CornerRadius = UDim.new(0, 10)}, UI.detailPane)

UI.detailEmpty = create("TextLabel", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.45),
    Size = UDim2.new(0.86, 0, 0, 90),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "Select an item to inspect.",
    TextColor3 = COLORS.Muted,
    TextSize = 12,
    TextWrapped = true,
}, UI.detailPane)
UI.detailEmptyBack = create("TextButton", {
    Position = UDim2.fromOffset(8, 8),
    Size = UDim2.fromOffset(72, 34),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "< BACK",
    TextColor3 = COLORS.Text,
    TextSize = 10,
    Visible = false,
}, UI.detailPane)
create("UICorner", {CornerRadius = UDim.new(0, 8)}, UI.detailEmptyBack)

UI.detailContent = create("Frame", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Visible = false,
}, UI.detailPane)

UI.detailBack = create("TextButton", {
    Position = UDim2.fromOffset(8, 9),
    Size = UDim2.fromOffset(44, 38),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "<",
    TextColor3 = COLORS.Text,
    TextSize = 18,
    Visible = false,
}, UI.detailContent)
create("UICorner", {CornerRadius = UDim.new(0, 9)}, UI.detailBack)

UI.detailIcon = create("Frame", {
    Position = UDim2.fromOffset(10, 11),
    Size = UDim2.fromOffset(34, 34),
    BackgroundColor3 = COLORS.PanelAlt,
    BorderSizePixel = 0,
}, UI.detailContent)
create("UICorner", {CornerRadius = UDim.new(0, 9)}, UI.detailIcon)
UI.detailIconText = create("TextLabel", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "",
    TextColor3 = COLORS.Text,
    TextSize = 12,
}, UI.detailIcon)
UI.detailTitle = create("TextLabel", {
    Position = UDim2.fromOffset(54, 8),
    Size = UDim2.new(1, -64, 0, 22),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "",
    TextColor3 = COLORS.Text,
    TextSize = 15,
    TextTruncate = Enum.TextTruncate.AtEnd,
    TextXAlignment = Enum.TextXAlignment.Left,
}, UI.detailContent)
UI.detailSub = create("TextLabel", {
    Position = UDim2.fromOffset(54, 30),
    Size = UDim2.new(1, -64, 0, 16),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "",
    TextColor3 = COLORS.Muted,
    TextSize = 11,
    TextTruncate = Enum.TextTruncate.AtEnd,
    TextXAlignment = Enum.TextXAlignment.Left,
}, UI.detailContent)

UI.segBar = newChipBar(UI.detailContent, "Segments")
UI.actionBar = newChipBar(UI.detailContent, "Actions")
UI.kvHolder = create("Frame", {
    BackgroundTransparency = 1,
    ClipsDescendants = true,
}, UI.detailContent)
UI.kv = VList.new(UI.kvHolder, KV_ROW_HEIGHT, buildKvRow, updateKvRow)

-- Copy / full-value sheet
UI.sheet = create("Frame", {
    Name = "Sheet",
    Size = UDim2.fromScale(1, 1),
    BackgroundColor3 = Color3.fromRGB(2, 4, 10),
    BackgroundTransparency = 0.2,
    BorderSizePixel = 0,
    Visible = false,
    ZIndex = 20,
    Active = true,
}, UI.root)
UI.sheetCard = create("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.new(1, -24, 1, -48),
    BackgroundColor3 = COLORS.Panel,
    BorderSizePixel = 0,
    ZIndex = 21,
}, UI.sheet)
create("UICorner", {CornerRadius = UDim.new(0, 12)}, UI.sheetCard)
create("UIStroke", {Color = COLORS.Accent, Thickness = 1, Transparency = 0.4}, UI.sheetCard)
UI.sheetTitle = create("TextLabel", {
    Position = UDim2.fromOffset(14, 8),
    Size = UDim2.new(1, -28, 0, 24),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "",
    TextColor3 = COLORS.Text,
    TextSize = 14,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 22,
}, UI.sheetCard)
UI.sheetHint = create("TextLabel", {
    Position = UDim2.fromOffset(14, 32),
    Size = UDim2.new(1, -28, 0, 28),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "Roblox has no clipboard API for normal LocalScripts. Press SELECT ALL, then long-press and Copy (phone) or Ctrl+C (PC).",
    TextColor3 = COLORS.Muted,
    TextSize = 10,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    ZIndex = 22,
}, UI.sheetCard)
UI.sheetScroll = create("ScrollingFrame", {
    Position = UDim2.fromOffset(10, 66),
    Size = UDim2.new(1, -20, 1, -126),
    BackgroundColor3 = COLORS.Background,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    ScrollBarThickness = 4,
    ZIndex = 22,
}, UI.sheetCard)
create("UICorner", {CornerRadius = UDim.new(0, 8)}, UI.sheetScroll)
UI.sheetBox = create("TextBox", {
    Size = UDim2.new(1, -10, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1,
    ClearTextOnFocus = false,
    MultiLine = true,
    TextEditable = false,
    Font = Enum.Font.Code,
    Text = "",
    TextColor3 = COLORS.Text,
    TextSize = 12,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    ZIndex = 23,
}, UI.sheetScroll)
create("UIPadding", {
    PaddingLeft = UDim.new(0, 8),
    PaddingTop = UDim.new(0, 6),
    PaddingBottom = UDim.new(0, 6),
}, UI.sheetBox)

UI.sheetSelect = create("TextButton", {
    AnchorPoint = Vector2.new(0, 1),
    Position = UDim2.new(0, 10, 1, -10),
    Size = UDim2.new(0.5, -15, 0, 40),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "SELECT ALL",
    TextColor3 = COLORS.Text,
    TextSize = 11,
    ZIndex = 22,
}, UI.sheetCard)
create("UICorner", {CornerRadius = UDim.new(0, 9)}, UI.sheetSelect)
UI.sheetClose = create("TextButton", {
    AnchorPoint = Vector2.new(1, 1),
    Position = UDim2.new(1, -10, 1, -10),
    Size = UDim2.new(0.5, -15, 0, 40),
    BackgroundColor3 = COLORS.PanelAlt,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "CLOSE",
    TextColor3 = COLORS.Text,
    TextSize = 11,
    ZIndex = 22,
}, UI.sheetCard)
create("UICorner", {CornerRadius = UDim.new(0, 9)}, UI.sheetClose)

-- Minimized button
UI.mini = create("TextButton", {
    Name = "Restore",
    AnchorPoint = Vector2.new(1, 1),
    Position = UDim2.new(1, -16, 1, -90),
    Size = UDim2.fromOffset(54, 48),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    Text = "SPY",
    TextColor3 = COLORS.Text,
    TextSize = 12,
    Visible = false,
}, UI.gui)
create("UICorner", {CornerRadius = UDim.new(0, 12)}, UI.mini)
create("UIStroke", {Color = COLORS.Accent, Thickness = 1}, UI.mini)

-- Explicit developer instrumentation endpoints
UI.auditEvent = create("BindableEvent", {Name = "USE_AuditRemote"}, UI.gui)
UI.noteEvent = create("BindableEvent", {Name = "USE_FunctionNote"}, UI.gui)

---------------------------------------------------------------------
-- 10. SHARED HELPERS (status, sheet, reports)
---------------------------------------------------------------------

setStatus = function(text)
    UI.footer.Text = tostring(text)
end

local function setEmpty(text)
    if text then
        UI.listEmpty.Text = text
        UI.listEmpty.Visible = true
    else
        UI.listEmpty.Visible = false
    end
end

local function setSearchText(text)
    if UI.search.Text == text then
        return
    end
    State.SuppressSearchEvent = true
    UI.search.Text = text
end

openSheet = function(title, text)
    text = tostring(text or "")
    if #text > CONFIG.MaxSheetChars then
        text = string.sub(text, 1, CONFIG.MaxSheetChars) .. "\n... [truncated by SPY-DEX]"
    end
    UI.sheetTitle.Text = title
    UI.sheetBox.Text = text
    UI.sheetScroll.CanvasPosition = Vector2.new(0, 0)
    UI.sheet.Visible = true
    State.SheetOpen = true
end

local function closeSheet()
    UI.sheet.Visible = false
    State.SheetOpen = false
end

local function reportHeader(title)
    return {
        "SPY-DEX " .. VERSION .. " | " .. title,
        "Generated: " .. os.date("%Y-%m-%d %H:%M:%S"),
        "PlaceId: " .. tostring(game.PlaceId),
        "Scope: client-visible metadata only. No payloads, arguments or return values.",
        "",
    }
end

local function rowsToLines(rows, lines)
    for _, row in ipairs(rows) do
        if row.Kind == "header" then
            table.insert(lines, "")
            table.insert(lines, "== " .. tostring(row.Key) .. " ==")
        elseif row.Kind == "text" then
            table.insert(lines, tostring(row.Key))
        else
            table.insert(lines, tostring(row.Key) .. ": " .. tostring(row.Full or row.Value))
        end
    end
end

---------------------------------------------------------------------
-- 11. EXPLORER
---------------------------------------------------------------------

local PROPERTY_GROUPS = {
    {{"BasePart"}, {"Position", "Size", "Anchored", "CanCollide", "CanTouch", "CanQuery",
        "Transparency", "Material", "Color", "Reflectance", "Massless", "CollisionGroup"}},
    {{"Model"}, {"PrimaryPart"}},
    {{"GuiObject"}, {"Visible", "Position", "Size", "AbsolutePosition", "AbsoluteSize",
        "Rotation", "ZIndex", "BackgroundTransparency"}},
    {{"LayerCollector"}, {"Enabled"}},
    {{"TextLabel", "TextButton", "TextBox"}, {"Text", "TextSize", "TextColor3"}},
    {{"ImageLabel", "ImageButton"}, {"Image"}},
    {{"ValueBase"}, {"Value"}},
    {{"Humanoid"}, {"Health", "MaxHealth", "WalkSpeed", "JumpPower", "JumpHeight",
        "HipHeight", "RigType", "DisplayName"}},
    {{"Tool"}, {"ToolTip", "Enabled", "CanBeDropped"}},
    {{"Sound"}, {"SoundId", "Playing", "Volume", "Looped", "TimePosition", "PlaybackSpeed"}},
    {{"Light"}, {"Brightness", "Color", "Enabled", "Range"}},
    {{"Camera"}, {"CameraType", "FieldOfView"}},
    {{"Player"}, {"UserId", "DisplayName", "AccountAge", "Team"}},
    {{"Team"}, {"TeamColor"}},
    {{"BaseScript"}, {"Disabled"}},
}

local function propertyList(instance)
    local names = {"Name", "ClassName", "Archivable"}
    for _, group in ipairs(PROPERTY_GROUPS) do
        local matched = false
        for _, className in ipairs(group[1]) do
            local ok, result = pcall(function()
                return instance:IsA(className)
            end)
            if ok and result then
                matched = true
                break
            end
        end
        if matched then
            for _, name in ipairs(group[2]) do
                table.insert(names, name)
            end
        end
    end
    return names
end

local function sortedChildren(instance)
    local cached = State.ChildCache[instance]
    if cached then
        return cached
    end

    local ok, children = pcall(function()
        return instance:GetChildren()
    end)
    if not ok or type(children) ~= "table" then
        children = {}
    end

    local decorated = {}
    for index, child in ipairs(children) do
        decorated[index] = {Key = string.lower(child.Name), Object = child}
    end
    table.sort(decorated, function(a, b)
        if a.Key == b.Key then
            return a.Object.ClassName < b.Object.ClassName
        end
        return a.Key < b.Key
    end)

    local result = {}
    for index, entry in ipairs(decorated) do
        result[index] = entry.Object
    end
    State.ChildCache[instance] = result
    return result
end

local function buildTreeItems(rootInstance)
    local items = {}
    local capped = false
    local visit

    visit = function(instance, depth)
        if #items >= CONFIG.MaxTreeNodes then
            capped = true
            return
        end

        local children = sortedChildren(instance)
        local count = #children
        local expanded = State.Expanded[instance] == true and count > 0
        local sub = instance.ClassName
        if count > 0 then
            sub = sub .. "  |  " .. count .. (count == 1 and " child" or " children")
        end

        table.insert(items, {
            Kind = "inst",
            Key = instance,
            Object = instance,
            Depth = depth,
            Tree = true,
            Expandable = count > 0,
            Expanded = expanded,
            Icon = iconFor(instance),
            Title = instance.Name,
            Sub = sub,
        })

        if not expanded then
            return
        end

        if depth >= CONFIG.MaxTreeDepth then
            table.insert(items, {
                Kind = "note",
                Depth = depth + 1,
                Tree = true,
                Title = "Depth limit reached",
                Sub = "Levels below " .. CONFIG.MaxTreeDepth .. " are not listed.",
                TitleColor = COLORS.Warn,
            })
            return
        end

        local shown = math.min(count, CONFIG.MaxChildrenPerNode)
        for index = 1, shown do
            visit(children[index], depth + 1)
            if capped then
                return
            end
        end
        if count > shown then
            table.insert(items, {
                Kind = "note",
                Depth = depth + 1,
                Tree = true,
                Title = "+" .. (count - shown) .. " more children not listed",
                Sub = "Use search to find them.",
                TitleColor = COLORS.Warn,
            })
        end
    end

    visit(rootInstance, 0)
    return items, capped
end

local function buildSearchIndex(rootInstance)
    local records = {}
    local capped = false
    local stack = {{rootInstance, 0}}

    while #stack > 0 do
        if #records >= CONFIG.MaxSearchNodes then
            capped = true
            break
        end

        local entry = table.remove(stack)
        local instance = entry[1]
        local depth = entry[2]
        local path = safePath(instance)
        table.insert(records, {
            Object = instance,
            Path = path,
            Lower = string.lower(instance.Name .. " " .. instance.ClassName .. " " .. path),
        })

        if depth < CONFIG.MaxTreeDepth then
            local children = sortedChildren(instance)
            for index = math.min(#children, CONFIG.MaxSearchNodes), 1, -1 do
                table.insert(stack, {children[index], depth + 1})
            end
        end
    end

    return {Items = records, Capped = capped}
end

local function newRowBuilder()
    local rows = {}
    local builder = {Rows = rows}

    function builder.Header(text)
        table.insert(rows, {Kind = "header", Key = text})
    end

    function builder.Text(text)
        table.insert(rows, {Kind = "text", Key = text})
    end

    function builder.Pair(key, value, forceFull)
        local text = tostring(value)
        local long = #text > 34 or string.find(text, "\n", 1, true) ~= nil
        table.insert(rows, {
            Kind = "kv",
            Key = key,
            Value = truncate(string.gsub(text, "\n", " "), 160),
            Full = (forceFull or long) and text or nil,
        })
    end

    return builder
end

local function explorerRows(instance, segment)
    local builder = newRowBuilder()

    if segment == "Info" then
        builder.Header("IDENTITY")
        builder.Pair("Name", instance.Name)
        builder.Pair("Class", instance.ClassName)
        builder.Pair("Path", safePath(instance), true)
        local parent = safeGet(instance, "Parent")
        builder.Pair("Parent", parent and safePath(parent) or "nil")
        builder.Pair("Children", #sortedChildren(instance))
        builder.Pair("Archivable", tostring(safeGet(instance, "Archivable")))
        local tagsOk, tags = pcall(function()
            return CollectionService:GetTags(instance)
        end)
        if tagsOk and type(tags) == "table" and #tags > 0 then
            builder.Pair("Tags", table.concat(tags, ", "))
        end
        if instance:IsA("PVInstance") then
            local pivotOk, pivot = pcall(function()
                return instance:GetPivot()
            end)
            if pivotOk then
                builder.Pair("Pivot", formatValue(pivot.Position))
            end
        end
    elseif segment == "Props" then
        builder.Header("PROPERTIES (safe allowlist)")
        local any = false
        for _, name in ipairs(propertyList(instance)) do
            local value = safeGet(instance, name)
            if value ~= nil then
                any = true
                builder.Pair(name, formatValue(value))
            end
        end
        if not any then
            builder.Text("No readable allowlisted properties.")
        end
    elseif segment == "Attrs" then
        builder.Header("ATTRIBUTES")
        local ok, attributes = pcall(function()
            return instance:GetAttributes()
        end)
        local names = {}
        if ok and type(attributes) == "table" then
            for name in pairs(attributes) do
                table.insert(names, name)
            end
        end
        table.sort(names)
        if #names == 0 then
            builder.Text("No attributes.")
        else
            for _, name in ipairs(names) do
                builder.Pair(name, formatValue(attributes[name]))
            end
        end
    else
        local children = sortedChildren(instance)
        builder.Header("CHILDREN (" .. #children .. ")")
        if #children == 0 then
            builder.Text("No children.")
        end
        for index = 1, math.min(#children, 100) do
            local child = children[index]
            table.insert(builder.Rows, {
                Kind = "kv",
                Key = child.ClassName,
                Value = child.Name,
                Goto = child,
            })
        end
        if #children > 100 then
            builder.Text("+" .. (#children - 100) .. " more children not shown.")
        end
    end

    return builder.Rows
end

local function buildInstanceReport(instance)
    local lines = reportHeader("Instance inspection")
    for _, segment in ipairs({"Info", "Props", "Attrs", "Kids"}) do
        rowsToLines(explorerRows(instance, segment), lines)
    end
    table.insert(lines, "")
    table.insert(lines, "-- Lookup template --")
    table.insert(lines, referenceTemplate(instance))
    return table.concat(lines, "\n")
end

local function revealInstance(instance, keepDetail)
    if not isAlive(instance) then
        setStatus("That instance is no longer available.")
        return
    end

    local segments, inDataModel = pathSegments(instance)
    if not inDataModel or #segments == 0 then
        setStatus("That instance is not inside the DataModel.")
        return
    end

    local serviceName = nil
    for name, object in pairs(serviceObjects) do
        if object == segments[1] then
            serviceName = name
            break
        end
    end
    if not serviceName then
        setStatus("Service is not listed in SPY-DEX: " .. segments[1].Name)
        return
    end

    State.Service = serviceName
    for index = 1, #segments - 1 do
        State.Expanded[segments[index]] = true
    end
    State.Sel.Explorer = instance
    if not keepDetail then
        State.DetailOpen = false
    end
    setSearchText("")
    if State.Tab ~= "Explorer" then
        setTab("Explorer")
        return
    end

    buildChips()
    Tabs.Explorer.Render(false)
    for index, item in ipairs(UI.list.Items) do
        if item.Key == instance then
            UI.list:ScrollToIndex(index)
            break
        end
    end
end

Tabs.Explorer = {
    Placeholder = "Search name, class, or path...",
}

Tabs.Explorer.Render = function(keepScroll)
    local rootInstance = serviceObjects[State.Service]
    if not rootInstance then
        UI.list:SetItems({}, false)
        setEmpty("This service is unavailable in the current client.")
        setStatus("Explorer: service unavailable")
        refreshDetails()
        return
    end

    local query = string.lower(trim(UI.search.Text))
    local items = {}
    local statusText

    if query == "" then
        State.ExplorerMode = "tree"
        local capped
        items, capped = buildTreeItems(rootInstance)
        statusText = string.format("Explorer: %s | %d rows", State.Service, #items)
        if capped then
            statusText = statusText .. " | row limit " .. CONFIG.MaxTreeNodes .. " reached, collapse branches"
        end
        UI.listHeading.Text = "OBJECT TREE  |  " .. string.upper(State.Service)
        setEmpty(nil)
    else
        State.ExplorerMode = "search"
        local index = State.SearchIndex[State.Service]
        if not index then
            index = buildSearchIndex(rootInstance)
            State.SearchIndex[State.Service] = index
        end
        for _, record in ipairs(index.Items) do
            if string.find(record.Lower, query, 1, true) and isAlive(record.Object) then
                table.insert(items, {
                    Kind = "inst",
                    Key = record.Object,
                    Object = record.Object,
                    Icon = iconFor(record.Object),
                    Title = record.Object.Name,
                    Sub = record.Path,
                })
            end
        end
        statusText = string.format("Search: %d matches in %d indexed", #items, #index.Items)
        if index.Capped then
            statusText = statusText .. " | index limit " .. CONFIG.MaxSearchNodes .. " reached"
        end
        UI.listHeading.Text = "SEARCH RESULTS  |  " .. string.upper(State.Service)
        setEmpty(#items == 0 and "No matching objects." or nil)
    end

    UI.list:SetItems(items, keepScroll)
    setStatus(statusText)
    refreshDetails()
end

Tabs.Explorer.Select = function(item)
    if item.Kind ~= "inst" or not item.Object then
        return
    end
    State.Sel.Explorer = item.Object
    State.DetailOpen = true
    UI.list:Render()
    refreshDetails()
    setStatus("Selected: " .. item.Object.Name .. " | " .. item.Object.ClassName)
end

Tabs.Explorer.Arrow = function(item)
    if item.Kind == "inst" and item.Expandable and item.Object then
        State.Expanded[item.Object] = (State.Expanded[item.Object] ~= true) and true or nil
        Tabs.Explorer.Render(true)
    end
end

Tabs.Explorer.Detail = function()
    local instance = State.Sel.Explorer
    if not instance then
        return nil, "Select an object in the tree."
    end
    if not isAlive(instance) then
        State.Sel.Explorer = nil
        return nil, "The selected instance is no longer available. Press REFRESH."
    end

    local actions = {
        {"COPY NAME", function()
            openSheet("Name", instance.Name)
        end},
        {"COPY PATH", function()
            openSheet("Path", safePath(instance))
        end},
        {"COPY REF", function()
            openSheet("Luau reference (lookup only)", referenceTemplate(instance))
        end},
        {"REPORT", function()
            openSheet("Inspection report", buildInstanceReport(instance))
        end},
        {"PARENT", function()
            local parent = safeGet(instance, "Parent")
            if parent and parent ~= game then
                revealInstance(parent, true)
            end
        end},
        {"REFRESH", function()
            State.ChildCache[instance] = nil
            State.SearchIndex[State.Service] = nil
            Tabs.Explorer.Render(true)
        end},
    }
    if State.ExplorerMode == "search" then
        table.insert(actions, 5, {"REVEAL", function()
            revealInstance(instance, false)
        end})
    end

    return {
        Key = instance,
        Title = instance.Name,
        Subtitle = instance.ClassName .. "  |  " .. truncate(safePath(instance), 70),
        Icon = iconFor(instance),
        Segments = {"Info", "Props", "Attrs", "Kids"},
        Rows = function(segment)
            return explorerRows(instance, segment)
        end,
        Actions = actions,
    }
end

Tabs.Explorer.Chips = function()
    addChip(UI.chipBar, "COLLAPSE ALL", false, function()
        State.Expanded = setmetatable({}, WEAK_KEYS)
        local rootInstance = serviceObjects[State.Service]
        if rootInstance then
            State.Expanded[rootInstance] = true
        end
        Tabs.Explorer.Render(false)
    end)
    for _, serviceName in ipairs(serviceOrder) do
        addChip(UI.chipBar, serviceName, serviceName == State.Service, function()
            State.Service = serviceName
            State.Sel.Explorer = serviceObjects[serviceName]
            State.Expanded[serviceObjects[serviceName]] = true
            State.DetailOpen = false
            buildChips()
            Tabs.Explorer.Render(false)
        end, COLORS.Violet)
    end
end

Tabs.Explorer.Refresh = function()
    State.ChildCache = setmetatable({}, WEAK_KEYS)
    State.SearchIndex = {}
    Tabs.Explorer.Render(true)
end

---------------------------------------------------------------------
-- 12. REMOTE CATALOG (inventory only)
---------------------------------------------------------------------

State.RemoteRootOf = setmetatable({}, WEAK_KEYS)

local function scanRemotes()
    State.ScanToken = State.ScanToken + 1
    local token = State.ScanToken
    State.RemoteScanState = "scanning"
    State.RemoteVisited = 0
    State.RemoteCache = {}

    task.spawn(function()
        local found = {}
        local rootOf = setmetatable({}, WEAK_KEYS)
        local scanned = 0
        local capped = false

        for _, serviceName in ipairs(REMOTE_ROOTS) do
            local ok, rootInstance = pcall(function()
                return game:GetService(serviceName)
            end)

            if ok and rootInstance then
                local stack = {rootInstance}
                while #stack > 0 do
                    if scanned >= CONFIG.MaxRemoteNodes then
                        capped = true
                        break
                    end

                    local current = table.remove(stack)
                    if current ~= UI.gui then
                        scanned = scanned + 1
                        if REMOTE_CLASSES[current.ClassName] then
                            local path = safePath(current)
                            table.insert(found, {
                                Object = current,
                                Root = serviceName,
                                Path = path,
                                SortKey = string.lower(path),
                                Lower = string.lower(current.Name .. " " .. current.ClassName .. " " .. path),
                            })
                            rootOf[current] = serviceName
                        end

                        local childOk, children = pcall(function()
                            return current:GetChildren()
                        end)
                        if childOk then
                            for _, child in ipairs(children) do
                                if #stack >= CONFIG.MaxRemoteNodes then
                                    break
                                end
                                table.insert(stack, child)
                            end
                        end

                        if scanned % 250 == 0 then
                            State.RemoteVisited = scanned
                            task.wait()
                            if State.Destroyed or token ~= State.ScanToken then
                                return
                            end
                        end
                    end
                end
            end

            if capped then
                break
            end
        end

        if State.Destroyed or token ~= State.ScanToken then
            return
        end

        table.sort(found, function(a, b)
            return a.SortKey < b.SortKey
        end)
        State.RemoteCache = found
        State.RemoteRootOf = rootOf
        State.RemoteVisited = scanned
        State.RemoteScanState = capped and "capped" or "complete"

        if State.Tab == "Remotes" then
            Tabs.Remotes.Render(true)
        end
    end)
end

local function remoteVisible(record, query)
    local instance = record.Object
    if not isAlive(instance) then
        return false
    end
    if isHidden(instance, instance.Name) then
        return false
    end
    if State.RemoteClassFilter ~= "All" and instance.ClassName ~= State.RemoteClassFilter then
        return false
    end
    if State.RemoteRootFilter ~= "All" and record.Root ~= State.RemoteRootFilter then
        return false
    end
    if query ~= "" and not string.find(record.Lower, query, 1, true) then
        return false
    end
    return true
end

local function remoteReport()
    local lines = reportHeader("Remote catalog (inventory only)")
    table.insert(lines, string.format("Filters: class=%s root=%s hidden=%d",
        State.RemoteClassFilter, State.RemoteRootFilter, hiddenCount()))
    table.insert(lines, string.format("Scan: %s | nodes visited %d", State.RemoteScanState, State.RemoteVisited))
    table.insert(lines, "")
    local query = string.lower(trim(UI.search.Text))
    local shown = 0
    for _, record in ipairs(State.RemoteCache) do
        if remoteVisible(record, query) then
            shown = shown + 1
            table.insert(lines, "[" .. record.Object.ClassName .. "] " .. record.Path)
        end
    end
    table.insert(lines, "")
    table.insert(lines, shown .. " remote(s) listed.")
    return table.concat(lines, "\n")
end

Tabs.Remotes = {
    Placeholder = "Search remote inventory...",
}

Tabs.Remotes.Render = function(keepScroll)
    local query = string.lower(trim(UI.search.Text))
    local items = {}
    for _, record in ipairs(State.RemoteCache) do
        if remoteVisible(record, query) then
            local instance = record.Object
            table.insert(items, {
                Kind = "inst",
                Key = instance,
                Object = instance,
                Icon = iconFor(instance),
                Title = instance.Name,
                Sub = record.Path,
            })
        end
    end

    UI.listHeading.Text = "REMOTE INVENTORY  |  READ ONLY"
    UI.list:SetItems(items, keepScroll)

    local scanState = State.RemoteScanState
    if #items == 0 then
        if scanState == "scanning" then
            setEmpty("Scanning replicated roots...")
        elseif scanState == "idle" then
            setEmpty("Press REFRESH to scan replicated roots.")
        elseif query ~= "" or State.RemoteClassFilter ~= "All" or State.RemoteRootFilter ~= "All" then
            setEmpty("No remotes match the current filters.")
        else
            setEmpty("No replicated remotes found in the scanned roots.")
        end
    else
        setEmpty(nil)
    end

    local statusText = string.format("Remotes: %d shown / %d found | %d nodes visited",
        #items, #State.RemoteCache, State.RemoteVisited)
    if scanState == "scanning" then
        statusText = "Scanning... " .. statusText
    elseif scanState == "capped" then
        statusText = statusText .. " | scan limit " .. CONFIG.MaxRemoteNodes .. " reached"
    end
    setStatus(statusText)
    refreshDetails()
end

Tabs.Remotes.Select = function(item)
    if item.Kind ~= "inst" or not item.Object then
        return
    end
    State.Sel.Remotes = item.Object
    State.DetailOpen = true
    UI.list:Render()
    refreshDetails()
    setStatus("Selected remote: " .. item.Object.Name .. " | " .. item.Object.ClassName)
end

Tabs.Remotes.Detail = function()
    local instance = State.Sel.Remotes
    if not instance then
        return nil, "Select a RemoteEvent or RemoteFunction.\nThis catalog does not capture calls or arguments."
    end
    if not isAlive(instance) then
        State.Sel.Remotes = nil
        return nil, "The selected remote is no longer available. Press REFRESH."
    end

    return {
        Key = instance,
        Title = instance.Name,
        Subtitle = instance.ClassName,
        Icon = iconFor(instance),
        Segments = {"Info"},
        Rows = function()
            local builder = newRowBuilder()
            builder.Header("REMOTE (inventory only)")
            builder.Pair("Name", instance.Name)
            builder.Pair("Class", instance.ClassName)
            builder.Pair("Path", safePath(instance), true)
            local parent = safeGet(instance, "Parent")
            builder.Pair("Parent", parent and safePath(parent) or "nil")
            builder.Pair("Scan root", State.RemoteRootOf[instance] or "unknown")
            builder.Header("NOTES")
            builder.Text("SPY-DEX does not observe live calls, arguments or returns.")
            builder.Text("Being visible here does not mean a remote is callable or allowed.")
            builder.Text("Hiding is local to this panel; it never affects the game's network.")
            return builder.Rows
        end,
        Actions = {
            {"COPY NAME", function()
                openSheet("Name", instance.Name)
            end},
            {"COPY PATH", function()
                openSheet("Path", safePath(instance))
            end},
            {"COPY REF", function()
                openSheet("Luau reference (lookup only)", referenceTemplate(instance))
            end},
            {"IN EXPLORER", function()
                revealInstance(instance, false)
            end},
            {"HIDE THIS", function()
                State.HiddenInstances[instance] = true
                State.Sel.Remotes = nil
                State.DetailOpen = false
                buildChips()
                Tabs.Remotes.Render(true)
            end},
            {"HIDE NAME", function()
                State.HiddenNames[instance.Name] = true
                State.Sel.Remotes = nil
                State.DetailOpen = false
                buildChips()
                Tabs.Remotes.Render(true)
            end},
        },
    }
end

Tabs.Remotes.Chips = function()
    addChip(UI.chipBar, "CLASS: " .. REMOTE_CLASS_SHORT[State.RemoteClassFilter], State.RemoteClassFilter ~= "All", function()
        State.RemoteClassFilter = cycleNext(REMOTE_CLASS_CYCLE, State.RemoteClassFilter)
        buildChips()
        Tabs.Remotes.Render(false)
    end)
    addChip(UI.chipBar, "ROOT: " .. string.upper(State.RemoteRootFilter), State.RemoteRootFilter ~= "All", function()
        local cycle = {"All"}
        for _, rootName in ipairs(REMOTE_ROOTS) do
            table.insert(cycle, rootName)
        end
        State.RemoteRootFilter = cycleNext(cycle, State.RemoteRootFilter)
        buildChips()
        Tabs.Remotes.Render(false)
    end)
    addChip(UI.chipBar, "RESTORE HIDDEN (" .. hiddenCount() .. ")", false, function()
        State.HiddenInstances = setmetatable({}, WEAK_KEYS)
        State.HiddenNames = {}
        buildChips()
        Tabs.Remotes.Render(true)
    end)
    addChip(UI.chipBar, "REPORT", false, function()
        openSheet("Remote catalog report", remoteReport())
    end, COLORS.Violet)
end

Tabs.Remotes.Refresh = function()
    scanRemotes()
    Tabs.Remotes.Render(false)
end

---------------------------------------------------------------------
-- 13. AUDIT LOG (explicit developer instrumentation only)
---------------------------------------------------------------------

local function recordManualAudit(remote, direction, note)
    if typeof(remote) ~= "Instance" then
        return false
    end
    local className = remote.ClassName
    if not REMOTE_CLASSES[className] then
        return false
    end

    direction = truncate(tostring(direction or "Unspecified"), 40)
    if note ~= nil then
        note = truncate(tostring(note), 200)
    end

    local clock = os.clock()
    local latest = State.Logs[1]
    if latest
        and latest.Ref == remote
        and latest.Direction == direction
        and latest.Note == note
        and (clock - latest.LastClock) <= CONFIG.BurstWindow then
        latest.Count = latest.Count + 1
        latest.LastClock = clock
        latest.LastTime = os.date("%H:%M:%S")
    else
        State.AuditId = State.AuditId + 1
        table.insert(State.Logs, 1, {
            Id = State.AuditId,
            Time = os.date("%H:%M:%S"),
            LastTime = os.date("%H:%M:%S"),
            Epoch = os.time(),
            LastClock = clock,
            Name = remote.Name,
            Class = className,
            Path = safePath(remote),
            Direction = direction,
            Note = note,
            Count = 1,
            Ref = remote,
        })
        while #State.Logs > CONFIG.MaxAuditEntries do
            table.remove(State.Logs)
        end
    end

    if State.Tab == "Audit" and not State.Destroyed then
        Tabs.Audit.Render(true)
    end
    return true
end

local function auditVisible(entry, query)
    if isHidden(entry.Ref, entry.Name) then
        return false
    end
    if State.AuditClassFilter ~= "All" and entry.Class ~= State.AuditClassFilter then
        return false
    end
    if State.AuditDirFilter ~= "All" and entry.Direction ~= State.AuditDirFilter then
        return false
    end
    if State.AuditTimeFilter > 0 and (os.time() - entry.Epoch) > State.AuditTimeFilter then
        return false
    end
    if query ~= "" then
        local haystack = string.lower(entry.Name .. " " .. entry.Class .. " " .. entry.Path
            .. " " .. entry.Direction .. " " .. (entry.Note or ""))
        if not string.find(haystack, query, 1, true) then
            return false
        end
    end
    return true
end

local function auditReport(onlyEntry)
    local lines = reportHeader("Manual audit log (metadata only)")
    local query = string.lower(trim(UI.search.Text))
    local shown = 0
    for _, entry in ipairs(State.Logs) do
        if onlyEntry == entry or (not onlyEntry and auditVisible(entry, query)) then
            shown = shown + 1
            local line = string.format("%s | %s | %s | %s | x%d | %s",
                entry.Time, entry.Direction, entry.Class, entry.Name, entry.Count, entry.Path)
            if entry.Note then
                line = line .. " | note: " .. entry.Note
            end
            table.insert(lines, line)
        end
    end
    table.insert(lines, "")
    table.insert(lines, shown .. " record(s). Arguments, payloads and return values are never stored.")
    return table.concat(lines, "\n")
end

Tabs.Audit = {
    Placeholder = "Search manual audit records...",
}

Tabs.Audit.Render = function(keepScroll)
    local query = string.lower(trim(UI.search.Text))
    local items = {}
    for _, entry in ipairs(State.Logs) do
        if auditVisible(entry, query) then
            local sub = entry.Time .. "  |  " .. entry.Direction .. "  |  " .. entry.Class
            if entry.Count > 1 then
                sub = entry.Time .. " to " .. entry.LastTime .. "  |  " .. entry.Direction
            end
            table.insert(items, {
                Kind = "audit",
                Key = entry,
                Entry = entry,
                Icon = iconFor(entry.Ref),
                Title = entry.Name,
                Sub = sub,
                Badge = entry.Count > 1 and ("x" .. entry.Count) or nil,
                BadgeColor = COLORS.Violet,
            })
        end
    end

    UI.listHeading.Text = "MANUAL AUDIT  |  METADATA ONLY"
    UI.list:SetItems(items, keepScroll)
    if #items == 0 then
        setEmpty("No manual audit entries.\nFire the USE_AuditRemote BindableEvent from code you own; see the README.")
    else
        setEmpty(nil)
    end
    setStatus(string.format("Audit: %d shown / %d stored (max %d) | burst window %.1fs",
        #items, #State.Logs, CONFIG.MaxAuditEntries, CONFIG.BurstWindow))
    refreshDetails()
end

Tabs.Audit.Select = function(item)
    if item.Kind ~= "audit" then
        return
    end
    State.Sel.Audit = item.Entry
    State.DetailOpen = true
    UI.list:Render()
    refreshDetails()
    setStatus("Audit record: " .. item.Entry.Name .. " | metadata only")
end

Tabs.Audit.Detail = function()
    local entry = State.Sel.Audit
    if not entry then
        return nil, "Select an audit record.\nNo arguments or payloads are stored."
    end
    if not table.find(State.Logs, entry) then
        State.Sel.Audit = nil
        return nil, "That audit record was removed."
    end

    return {
        Key = entry,
        Title = entry.Name,
        Subtitle = entry.Class .. "  |  " .. entry.Direction,
        Icon = iconFor(entry.Ref),
        Segments = {"Info"},
        Rows = function()
            local builder = newRowBuilder()
            builder.Header("AUDIT RECORD (metadata only)")
            builder.Pair("Name", entry.Name)
            builder.Pair("Class", entry.Class)
            builder.Pair("Path", entry.Path, true)
            builder.Pair("Direction label", entry.Direction)
            builder.Pair("Count (burst)", entry.Count)
            builder.Pair("First time", entry.Time)
            builder.Pair("Last time", entry.LastTime)
            if entry.Note then
                builder.Pair("Note", entry.Note, true)
            end
            builder.Header("NOTES")
            builder.Text("No arguments, payloads or return values are stored.")
            builder.Text("Entries exist only because your own code fired USE_AuditRemote.")
            return builder.Rows
        end,
        Actions = {
            {"COPY PATH", function()
                openSheet("Path", entry.Path)
            end},
            {"COPY REF", function()
                if isAlive(entry.Ref) then
                    openSheet("Luau reference (lookup only)", referenceTemplate(entry.Ref))
                else
                    openSheet("Luau reference", "-- The remote is no longer available.\n-- Last known path: " .. entry.Path)
                end
            end},
            {"REPORT", function()
                openSheet("Audit record report", auditReport(entry))
            end},
            {"HIDE NAME", function()
                State.HiddenNames[entry.Name] = true
                State.Sel.Audit = nil
                State.DetailOpen = false
                buildChips()
                Tabs.Audit.Render(true)
            end},
            {"DELETE", function()
                local index = table.find(State.Logs, entry)
                if index then
                    table.remove(State.Logs, index)
                end
                State.Sel.Audit = nil
                State.DetailOpen = false
                buildChips()
                Tabs.Audit.Render(true)
            end},
        },
    }
end

Tabs.Audit.Chips = function()
    addChip(UI.chipBar, "CLASS: " .. REMOTE_CLASS_SHORT[State.AuditClassFilter], State.AuditClassFilter ~= "All", function()
        State.AuditClassFilter = cycleNext(REMOTE_CLASS_CYCLE, State.AuditClassFilter)
        buildChips()
        Tabs.Audit.Render(false)
    end)
    addChip(UI.chipBar, "DIR: " .. string.upper(truncate(State.AuditDirFilter, 14)), State.AuditDirFilter ~= "All", function()
        local seen = {}
        local cycle = {"All"}
        for _, entry in ipairs(State.Logs) do
            if not seen[entry.Direction] then
                seen[entry.Direction] = true
                table.insert(cycle, entry.Direction)
            end
        end
        State.AuditDirFilter = cycleNext(cycle, State.AuditDirFilter)
        buildChips()
        Tabs.Audit.Render(false)
    end)
    addChip(UI.chipBar, "TIME: " .. TIME_LABEL[State.AuditTimeFilter], State.AuditTimeFilter > 0, function()
        State.AuditTimeFilter = cycleNext(TIME_CYCLE, State.AuditTimeFilter)
        buildChips()
        Tabs.Audit.Render(false)
    end)
    addChip(UI.chipBar, "RESTORE HIDDEN (" .. hiddenCount() .. ")", false, function()
        State.HiddenInstances = setmetatable({}, WEAK_KEYS)
        State.HiddenNames = {}
        buildChips()
        Tabs.Audit.Render(true)
    end)
    addChip(UI.chipBar, "CLEAR ALL", false, function()
        table.clear(State.Logs)
        State.Sel.Audit = nil
        State.DetailOpen = false
        Tabs.Audit.Render(false)
    end, COLORS.Danger)
    addChip(UI.chipBar, "REPORT", false, function()
        openSheet("Audit report", auditReport(nil))
    end, COLORS.Violet)
end

Tabs.Audit.Refresh = function()
    Tabs.Audit.Render(true)
end

---------------------------------------------------------------------
-- 14. FUNCTION NOTES (developer supplied; never read from other scripts)
---------------------------------------------------------------------

local function registerFunctionNote(info)
    if type(info) ~= "table" or type(info.Name) ~= "string" or info.Name == "" then
        return false
    end

    local scriptText = nil
    if typeof(info.Script) == "Instance" then
        scriptText = safePath(info.Script)
    elseif type(info.Script) == "string" then
        scriptText = truncate(info.Script, 200)
    end

    local record = {
        Name = truncate(info.Name, 80),
        Script = scriptText,
        Purpose = type(info.Purpose) == "string" and truncate(info.Purpose, 300) or nil,
        Notes = type(info.Notes) == "string" and truncate(info.Notes, 800) or nil,
        Source = type(info.Source) == "string" and truncate(info.Source, 8000) or nil,
        Time = os.date("%H:%M:%S"),
    }

    for _, existing in ipairs(State.Notes) do
        if existing.Name == record.Name and existing.Script == record.Script then
            existing.Purpose = record.Purpose
            existing.Notes = record.Notes
            existing.Source = record.Source
            existing.Time = record.Time
            if State.Tab == "Notes" and not State.Destroyed then
                Tabs.Notes.Render(true)
            end
            return true
        end
    end

    table.insert(State.Notes, 1, record)
    while #State.Notes > CONFIG.MaxNotes do
        table.remove(State.Notes)
    end
    if State.Tab == "Notes" and not State.Destroyed then
        Tabs.Notes.Render(true)
    end
    return true
end

local function notesReport()
    local lines = reportHeader("Function notes (developer supplied)")
    for _, note in ipairs(State.Notes) do
        table.insert(lines, note.Name .. "  [" .. (note.Script or "no script reference") .. "]")
        if note.Purpose then
            table.insert(lines, "  purpose: " .. note.Purpose)
        end
        if note.Notes then
            table.insert(lines, "  notes: " .. note.Notes)
        end
    end
    table.insert(lines, "")
    table.insert(lines, #State.Notes .. " note(s). Source text is not included in this report.")
    return table.concat(lines, "\n")
end

Tabs.Notes = {
    Placeholder = "Search function notes...",
}

Tabs.Notes.Render = function(keepScroll)
    local query = string.lower(trim(UI.search.Text))
    local items = {}
    for _, note in ipairs(State.Notes) do
        local haystack = string.lower(note.Name .. " " .. (note.Script or "") .. " "
            .. (note.Purpose or "") .. " " .. (note.Notes or ""))
        if query == "" or string.find(haystack, query, 1, true) then
            table.insert(items, {
                Kind = "note",
                Key = note,
                Note = note,
                Icon = ICON_NOTE,
                Title = note.Name,
                Sub = note.Script or "no script reference",
                Badge = note.Source and "SRC" or nil,
                BadgeColor = COLORS.Cyan,
            })
        end
    end

    UI.listHeading.Text = "FUNCTION NOTES  |  DEVELOPER SUPPLIED"
    UI.list:SetItems(items, keepScroll)
    if #items == 0 then
        setEmpty("No function notes.\nRegister notes from code you own by firing USE_FunctionNote; see the README.")
    else
        setEmpty(nil)
    end
    setStatus(string.format("Notes: %d shown / %d stored (max %d)", #items, #State.Notes, CONFIG.MaxNotes))
    refreshDetails()
end

Tabs.Notes.Select = function(item)
    if not item.Note then
        return
    end
    State.Sel.Notes = item.Note
    State.DetailOpen = true
    UI.list:Render()
    refreshDetails()
end

Tabs.Notes.Detail = function()
    local note = State.Sel.Notes
    if not note then
        return nil, "Select a function note.\nNotes only contain what you registered."
    end
    if not table.find(State.Notes, note) then
        State.Sel.Notes = nil
        return nil, "That note was removed."
    end

    return {
        Key = note,
        Title = note.Name,
        Subtitle = note.Script or "no script reference",
        Icon = ICON_NOTE,
        Segments = {"Info"},
        Rows = function()
            local builder = newRowBuilder()
            builder.Header("FUNCTION NOTE")
            builder.Pair("Name", note.Name)
            builder.Pair("Script", note.Script or "not provided", note.Script ~= nil)
            builder.Pair("Purpose", note.Purpose or "not provided", note.Purpose ~= nil)
            builder.Pair("Notes", note.Notes or "not provided", note.Notes ~= nil)
            builder.Pair("Registered", note.Time)
            if note.Source then
                table.insert(builder.Rows, {
                    Kind = "kv",
                    Key = "Source",
                    Value = "supplied by developer (tap to view)",
                    Full = note.Source,
                })
            else
                builder.Pair("Source", "not provided")
            end
            builder.Header("NOTES")
            builder.Text("SPY-DEX never reads hidden environments, constants, upvalues or decompiled code.")
            return builder.Rows
        end,
        Actions = {
            {"REPORT", function()
                openSheet("Function notes report", notesReport())
            end},
            {"DELETE", function()
                local index = table.find(State.Notes, note)
                if index then
                    table.remove(State.Notes, index)
                end
                State.Sel.Notes = nil
                State.DetailOpen = false
                Tabs.Notes.Render(true)
            end},
        },
    }
end

Tabs.Notes.Chips = function()
    addChip(UI.chipBar, "CLEAR ALL", false, function()
        table.clear(State.Notes)
        State.Sel.Notes = nil
        State.DetailOpen = false
        Tabs.Notes.Render(false)
    end, COLORS.Danger)
    addChip(UI.chipBar, "REPORT", false, function()
        openSheet("Function notes report", notesReport())
    end, COLORS.Violet)
end

Tabs.Notes.Refresh = function()
    Tabs.Notes.Render(true)
end

---------------------------------------------------------------------
-- 15. DIAGNOSTICS (actual / unavailable / estimate)
---------------------------------------------------------------------

local STATUS_COLOR = {
    ACTUAL = COLORS.Ok,
    ["N/A"] = COLORS.Danger,
    EST = COLORS.Warn,
}
local STATUS_NAME = {
    ACTUAL = "Actual value read from the current client",
    ["N/A"] = "Unavailable: no standard API provides this",
    EST = "Estimate: engine-reported or approximate",
}

local function countKeys(tableValue)
    local count = 0
    for _ in pairs(tableValue) do
        count = count + 1
    end
    return count
end

local function collectDiagnostics()
    local items = {}
    local function add(label, value, status, note)
        table.insert(items, {Label = label, Value = tostring(value), Status = status, Note = note})
    end

    local camera = Workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(0, 0)
    local touch = UserInputService.TouchEnabled
    local keyboard = UserInputService.KeyboardEnabled
    local mouse = UserInputService.MouseEnabled
    local gamepad = UserInputService.GamepadEnabled

    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local rootPart = character and character:FindFirstChild("HumanoidRootPart")

    add("Runtime", "Standard Roblox LocalScript", "ACTUAL")
    add("Executor-specific APIs", "Optional clipboard only", "ACTUAL", "Only setclipboard or toclipboard is used, and only if the runtime provides it.")
    add("Layout mode", State.Compact and "Compact (phone)" or "Wide (PC / tablet)", "ACTUAL")
    add("Viewport", string.format("%d x %d", viewport.X, viewport.Y), "ACTUAL")
    add("Touch enabled", tostring(touch), "ACTUAL")
    add("Keyboard enabled", tostring(keyboard), "ACTUAL")
    add("Mouse enabled", tostring(mouse), "ACTUAL")
    add("Gamepad enabled", tostring(gamepad), "ACTUAL")
    add("Character", character and "Loaded" or "Not loaded", "ACTUAL")
    add("Humanoid", humanoid and "Available" or "Not available", "ACTUAL")
    add("Root part", rootPart and "Available" or "Not available", "ACTUAL")
    add("StreamingEnabled", tostring(safeGet(Workspace, "StreamingEnabled")), "ACTUAL",
        "With streaming, distant Workspace objects may not exist on the client.")
    add("Players visible", #Players:GetPlayers(), "ACTUAL")

    local pingOk, ping = pcall(function()
        return LocalPlayer:GetNetworkPing()
    end)
    if pingOk and type(ping) == "number" then
        add("Network ping", string.format("%d ms", math.floor(ping * 1000 + 0.5)), "ACTUAL",
            "Read once from Player:GetNetworkPing() when this view was refreshed.")
    else
        add("Network ping", "Unavailable", "N/A")
    end

    local memoryOk, memory = pcall(function()
        return game:GetService("Stats"):GetTotalMemoryUsageMb()
    end)
    if memoryOk and type(memory) == "number" then
        add("Roblox memory", string.format("%d MB", math.floor(memory + 0.5)), "EST",
            "Engine-reported Roblox memory. This is not total device RAM.")
    else
        add("Roblox memory", "Unavailable", "N/A")
    end
    add("Device RAM", "Unavailable", "N/A", "Standard LocalScripts cannot read free device RAM.")
    add("FPS", "Not sampled", "N/A", "SPY-DEX has no background polling, so it does not measure FPS.")

    add("Remote scan", State.RemoteScanState, "ACTUAL")
    add("Remote nodes visited", State.RemoteVisited, "ACTUAL", "Limit per scan: " .. CONFIG.MaxRemoteNodes)
    add("Remote entries cached", #State.RemoteCache, "ACTUAL")
    add("Explorer search indexes", countKeys(State.SearchIndex), "ACTUAL", "Indexes are rebuilt on REFRESH.")
    add("Expanded tree nodes", countKeys(State.Expanded), "ACTUAL")
    add("Hidden entries (local)", hiddenCount(), "ACTUAL", "Hide lists only change this panel's display.")
    add("Audit records", #State.Logs .. " / " .. CONFIG.MaxAuditEntries, "ACTUAL")
    add("Function notes", #State.Notes .. " / " .. CONFIG.MaxNotes, "ACTUAL")
    add("Tree row limit", CONFIG.MaxTreeNodes, "ACTUAL")
    add("Tree depth limit", CONFIG.MaxTreeDepth, "ACTUAL")
    add("Children per node limit", CONFIG.MaxChildrenPerNode, "ACTUAL")
    add("Search index limit", CONFIG.MaxSearchNodes, "ACTUAL")
    add("Pooled list rows", #UI.list.Pool + #UI.kv.Pool, "ACTUAL", "Rows are reused while scrolling.")
    return items
end

local function diagnosticsReport()
    local lines = reportHeader("Runtime diagnostics")
    for _, item in ipairs(collectDiagnostics()) do
        table.insert(lines, string.format("[%s] %s: %s", item.Status, item.Label, item.Value))
    end
    return table.concat(lines, "\n")
end

Tabs.Diagnostics = {
    Placeholder = "Search diagnostics...",
}

Tabs.Diagnostics.Render = function(keepScroll)
    local query = string.lower(trim(UI.search.Text))
    local data = collectDiagnostics()
    State.DiagItems = data
    local items = {}
    for _, record in ipairs(data) do
        local haystack = string.lower(record.Label .. " " .. record.Value .. " " .. record.Status)
        if query == "" or string.find(haystack, query, 1, true) then
            table.insert(items, {
                Kind = "diag",
                Key = record.Label,
                Record = record,
                Icon = ICON_DIAG,
                Title = record.Label,
                Sub = truncate(record.Value, 80),
                Badge = record.Status,
                BadgeColor = STATUS_COLOR[record.Status],
            })
        end
    end

    UI.listHeading.Text = "RUNTIME CHECKS"
    UI.list:SetItems(items, keepScroll)
    setEmpty(#items == 0 and "No diagnostics match." or nil)
    setStatus(string.format("Diagnostics: %d checks | actual, unavailable and estimate are labelled", #items))
    refreshDetails()
end

Tabs.Diagnostics.Select = function(item)
    if not item.Record then
        return
    end
    State.Sel.Diagnostics = item.Key
    State.DetailOpen = true
    UI.list:Render()
    refreshDetails()
end

Tabs.Diagnostics.Detail = function()
    local label = State.Sel.Diagnostics
    local record = nil
    for _, candidate in ipairs(State.DiagItems or {}) do
        if candidate.Label == label then
            record = candidate
            break
        end
    end
    if not record then
        return nil, "Select a check.\nValues come from the current client only."
    end

    return {
        Key = label,
        Title = record.Label,
        Subtitle = STATUS_NAME[record.Status],
        Icon = ICON_DIAG,
        Segments = {"Info"},
        Rows = function()
            local builder = newRowBuilder()
            builder.Header("CHECK")
            builder.Pair("Name", record.Label)
            builder.Pair("Value", record.Value, true)
            builder.Pair("Data type", STATUS_NAME[record.Status])
            if record.Note then
                builder.Pair("Note", record.Note, true)
            end
            return builder.Rows
        end,
        Actions = {
            {"REPORT", function()
                openSheet("Diagnostics report", diagnosticsReport())
            end},
        },
    }
end

Tabs.Diagnostics.Chips = function()
    addChip(UI.chipBar, "REPORT", false, function()
        openSheet("Diagnostics report", diagnosticsReport())
    end, COLORS.Violet)
end

Tabs.Diagnostics.Refresh = function()
    Tabs.Diagnostics.Render(true)
end

---------------------------------------------------------------------
-- 16. DETAILS PANE, CHIPS, NAVIGATION
---------------------------------------------------------------------

buildChips = function()
    clearChips(UI.chipBar)
    local tab = Tabs[State.Tab]
    if tab and tab.Chips then
        tab.Chips()
    end
end

renderCurrent = function(keepScroll)
    local tab = Tabs[State.Tab]
    if tab and tab.Render then
        tab.Render(keepScroll)
    end
end

applyPaneVisibility = function()
    if State.Compact then
        UI.detailPane.Visible = State.DetailOpen
        UI.listPane.Visible = not State.DetailOpen
    else
        UI.detailPane.Visible = true
        UI.listPane.Visible = true
    end
    UI.detailBack.Visible = State.Compact
    UI.detailEmptyBack.Visible = State.Compact
end

local function layoutDetailHeader()
    local headerX = State.Compact and 58 or 10
    UI.detailBack.Visible = State.Compact
    UI.detailIcon.Position = UDim2.fromOffset(headerX, 11)
    UI.detailTitle.Position = UDim2.fromOffset(headerX + 44, 8)
    UI.detailTitle.Size = UDim2.new(1, -(headerX + 54), 0, 22)
    UI.detailSub.Position = UDim2.fromOffset(headerX + 44, 30)
    UI.detailSub.Size = UDim2.new(1, -(headerX + 54), 0, 16)
end

refreshDetails = function()
    if State.Destroyed then
        return
    end

    local tab = Tabs[State.Tab]
    local detail = nil
    local emptyText = nil
    if tab and tab.Detail then
        detail, emptyText = tab.Detail()
    end

    if not detail then
        UI.detailContent.Visible = false
        UI.detailEmpty.Visible = true
        UI.detailEmpty.Text = emptyText or "Select an item to inspect."
        State.DetailOpen = false
        State.LastDetailKey = nil
        applyPaneVisibility()
        return
    end

    UI.detailEmpty.Visible = false
    UI.detailContent.Visible = true
    layoutDetailHeader()

    local icon = detail.Icon or ICON_DEFAULT
    UI.detailIcon.BackgroundColor3 = icon.Color:Lerp(COLORS.Panel, 0.78)
    UI.detailIconText.Text = icon.Code
    UI.detailIconText.TextColor3 = icon.Color
    UI.detailTitle.Text = detail.Title
    UI.detailSub.Text = detail.Subtitle or ""

    local segments = detail.Segments or {"Info"}
    local segment = State.Segment
    if not table.find(segments, segment) then
        segment = segments[1]
    end
    State.Segment = segment

    clearChips(UI.segBar)
    local segmentHeight = 0
    if #segments > 1 then
        segmentHeight = 34
        for _, name in ipairs(segments) do
            addChip(UI.segBar, string.upper(name), name == segment, function()
                State.Segment = name
                refreshDetails()
            end)
        end
    end
    UI.segBar.Visible = segmentHeight > 0
    UI.segBar.Position = UDim2.fromOffset(8, 54)
    UI.segBar.Size = UDim2.new(1, -16, 0, 34)

    clearChips(UI.actionBar)
    for _, action in ipairs(detail.Actions or {}) do
        addChip(UI.actionBar, action[1], false, action[2])
    end
    local actionY = 54 + segmentHeight
    UI.actionBar.Position = UDim2.fromOffset(8, actionY)
    UI.actionBar.Size = UDim2.new(1, -16, 0, 34)

    local listY = actionY + 38
    UI.kvHolder.Position = UDim2.fromOffset(4, listY)
    UI.kvHolder.Size = UDim2.new(1, -8, 1, -(listY + 4))

    local sameTarget = State.LastDetailKey == detail.Key
        and State.LastDetailTab == State.Tab
        and State.LastSegment == segment
    State.LastDetailKey = detail.Key
    State.LastDetailTab = State.Tab
    State.LastSegment = segment

    local ok, rows = pcall(detail.Rows, segment)
    if not ok then
        rows = {{Kind = "text", Key = "Could not read this object: " .. tostring(rows)}}
    end
    UI.kv:SetItems(rows, sameTarget)
    applyPaneVisibility()
end

local function updateNav()
    for _, tabId in ipairs(TAB_ORDER) do
        local active = tabId == State.Tab
        UI.navButtons[tabId].BackgroundColor3 = active and COLORS.AccentSoft or COLORS.Panel
        UI.navButtons[tabId].TextColor3 = active and COLORS.Text or COLORS.Muted
        UI.navBars[tabId].Visible = active
    end
end

setTab = function(tabId)
    if not Tabs[tabId] or State.Destroyed then
        return
    end

    State.Tab = tabId
    State.DetailOpen = false
    State.Segment = "Info"
    State.LastDetailKey = nil
    UI.search.PlaceholderText = Tabs[tabId].Placeholder or "Search..."
    setSearchText("")
    updateNav()
    buildChips()

    if tabId == "Remotes" and State.RemoteScanState == "idle" then
        scanRemotes()
    end
    Tabs[tabId].Render(false)
end

---------------------------------------------------------------------
-- 17. RESPONSIVE LAYOUT
---------------------------------------------------------------------

layout = function()
    if State.Destroyed then
        return
    end

    local size = UI.root.AbsoluteSize
    local width = size.X
    local height = size.Y
    if width < 50 or height < 50 then
        return
    end

    local compact = width < CONFIG.CompactWidth
    local short = height < 430
    State.Compact = compact

    local topHeight = short and 38 or 44
    local navHeight = short and 32 or (compact and 54 or 38)
    local navAtBottom = compact and not short
    local footerHeight = 22
    local pad = 8
    local toolbarHeight = short and 34 or 40
    local chipHeight = 34

    UI.topBar.Size = UDim2.new(1, 0, 0, topHeight)
    UI.accentLine.Position = UDim2.fromOffset(0, topHeight)

    local contentTop
    local contentBottom
    if navAtBottom then
        UI.nav.Position = UDim2.new(0, 0, 1, -navHeight)
        UI.nav.Size = UDim2.new(1, 0, 0, navHeight)
        UI.footer.Position = UDim2.new(0, 10, 1, -(navHeight + footerHeight))
        contentTop = topHeight + 2
        contentBottom = height - navHeight - footerHeight
    else
        UI.nav.Position = UDim2.fromOffset(0, topHeight + 2)
        UI.nav.Size = UDim2.new(1, 0, 0, navHeight)
        UI.footer.Position = UDim2.new(0, 10, 1, -footerHeight)
        contentTop = topHeight + 2 + navHeight
        contentBottom = height - footerHeight
    end
    UI.footer.Size = UDim2.new(1, -20, 0, footerHeight)

    local contentHeight = math.max(0, contentBottom - contentTop)
    UI.content.Position = UDim2.fromOffset(0, contentTop)
    UI.content.Size = UDim2.new(1, 0, 0, contentHeight)

    UI.toolbar.Position = UDim2.fromOffset(pad, pad)
    UI.toolbar.Size = UDim2.new(1, -2 * pad, 0, toolbarHeight)
    UI.chipBar.Position = UDim2.fromOffset(pad, pad + toolbarHeight + 4)
    UI.chipBar.Size = UDim2.new(1, -2 * pad, 0, chipHeight)

    local bodyY = pad + toolbarHeight + 4 + chipHeight + 4
    UI.body.Position = UDim2.fromOffset(pad, bodyY)
    UI.body.Size = UDim2.new(1, -2 * pad, 0, math.max(0, contentHeight - bodyY - pad))

    if compact then
        UI.listPane.Position = UDim2.fromOffset(0, 0)
        UI.listPane.Size = UDim2.fromScale(1, 1)
        UI.detailPane.Position = UDim2.fromOffset(0, 0)
        UI.detailPane.Size = UDim2.fromScale(1, 1)
    else
        local listWidth = math.floor((width - 2 * pad) * 0.44)
        UI.listPane.Position = UDim2.fromOffset(0, 0)
        UI.listPane.Size = UDim2.new(0, listWidth, 1, 0)
        UI.detailPane.Position = UDim2.new(0, listWidth + 8, 0, 0)
        UI.detailPane.Size = UDim2.new(1, -(listWidth + 8), 1, 0)
    end

    layoutDetailHeader()
    applyPaneVisibility()
end

---------------------------------------------------------------------
-- 18. EVENTS
---------------------------------------------------------------------

UI.list.OnSelect = function(item)
    local tab = Tabs[State.Tab]
    if tab and tab.Select then
        tab.Select(item)
    end
end

UI.list.OnArrow = function(item)
    local tab = Tabs[State.Tab]
    if tab and tab.Arrow then
        tab.Arrow(item)
    end
end

UI.kv.OnSelect = function(item)
    if item.Goto then
        revealInstance(item.Goto, true)
    elseif item.Full then
        openSheet(item.Key or "Value", item.Full)
    end
end

for _, tabId in ipairs(TAB_ORDER) do
    connect(UI.navButtons[tabId].Activated, function()
        setTab(tabId)
    end)
end

local searchHandler = function()
    UI.searchClear.Visible = UI.search.Text ~= ""
    if State.SuppressSearchEvent then
        State.SuppressSearchEvent = false
        return
    end

    State.SearchRevision = State.SearchRevision + 1
    local revision = State.SearchRevision
    task.delay(CONFIG.SearchDebounce, function()
        if State.Destroyed or revision ~= State.SearchRevision then
            return
        end
        renderCurrent(false)
    end)
end
connect(UI.search:GetPropertyChangedSignal("Text"), searchHandler)

connect(UI.searchClear.Activated, function()
    UI.search.Text = ""
end)

connect(UI.refresh.Activated, function()
    local tab = Tabs[State.Tab]
    if tab and tab.Refresh then
        tab.Refresh()
    end
end)

connect(UI.detailBack.Activated, function()
    State.DetailOpen = false
    applyPaneVisibility()
end)
connect(UI.detailEmptyBack.Activated, function()
    State.DetailOpen = false
    applyPaneVisibility()
end)

connect(UI.sheetClose.Activated, closeSheet)
connect(UI.sheetSelect.Activated, function()
    pcall(function()
        UI.sheetBox:CaptureFocus()
        UI.sheetBox.CursorPosition = #UI.sheetBox.Text + 1
        UI.sheetBox.SelectionStart = 1
    end)
end)

-- Optional convenience for script runners: if the runtime exposes a clipboard
-- function, a COPY button appears. A normal LocalScript has none, so SELECT ALL
-- remains the copy path there.
local clipboardFunction = nil
do
    local ok, candidate = pcall(function()
        return setclipboard or toclipboard
    end)
    if ok and type(candidate) == "function" then
        clipboardFunction = candidate
    end
end

if clipboardFunction then
    UI.sheetHint.Text = "Press COPY to send this text to your clipboard. SELECT ALL also works."
    UI.sheetCopy = create("TextButton", {
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 10, 1, -10),
        Size = UDim2.new(1 / 3, -13, 0, 40),
        BackgroundColor3 = COLORS.Accent,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = "COPY",
        TextColor3 = Color3.new(1, 1, 1),
        TextSize = 11,
        ZIndex = 22,
    }, UI.sheetCard)
    create("UICorner", {CornerRadius = UDim.new(0, 9)}, UI.sheetCopy)

    UI.sheetSelect.AnchorPoint = Vector2.new(0.5, 1)
    UI.sheetSelect.Position = UDim2.new(0.5, 0, 1, -10)
    UI.sheetSelect.Size = UDim2.new(1 / 3, -13, 0, 40)
    UI.sheetClose.Size = UDim2.new(1 / 3, -13, 0, 40)

    connect(UI.sheetCopy.Activated, function()
        local text = UI.sheetBox.Text
        local ok, err = pcall(clipboardFunction, text)
        if ok then
            UI.sheetCopy.Text = "COPIED"
            setStatus("Copied " .. #text .. " characters to the clipboard.")
        else
            UI.sheetCopy.Text = "FAILED"
            setStatus("Clipboard copy failed: " .. tostring(err))
        end
        task.delay(1.2, function()
            if not State.Destroyed then
                UI.sheetCopy.Text = "COPY"
            end
        end)
    end)
end

connect(UI.auditEvent.Event, function(remote, direction, note)
    local ok, err = pcall(recordManualAudit, remote, direction, note)
    if not ok then
        warn("[USE] Audit entry failed: " .. tostring(err))
    end
end)

connect(UI.noteEvent.Event, function(info)
    local ok, err = pcall(registerFunctionNote, info)
    if not ok then
        warn("[USE] Function note failed: " .. tostring(err))
    end
end)

connect(UI.root:GetPropertyChangedSignal("AbsoluteSize"), layout)

connect(UI.minimize.Activated, function()
    UI.root.Visible = false
    UI.mini.Visible = true
end)

connect(UI.mini.Activated, function()
    UI.root.Visible = true
    UI.mini.Visible = false
end)

State.Destroy = function()
    if State.Destroyed then
        return
    end

    State.Destroyed = true
    State.ScanToken = State.ScanToken + 1

    for _, connection in ipairs(State.Connections) do
        pcall(function()
            connection:Disconnect()
        end)
    end
    table.clear(State.Connections)

    for _, list in pairs(State.ChipConnections) do
        for _, connection in ipairs(list) do
            pcall(function()
                connection:Disconnect()
            end)
        end
    end
    State.ChipConnections = {}
    State.ChildCache = setmetatable({}, WEAK_KEYS)
    State.SearchIndex = {}

    pcall(function()
        UI.gui:Destroy()
    end)
end

connect(UI.close.Activated, function()
    State.Destroy()
end)

-- A newer copy of USE destroys this ScreenGui; this makes the old copy clean up too.
connect(UI.gui.Destroying, function()
    State.Destroy()
end)

-- Drag from the title bar only (mouse or touch), kept on-screen.
local drag = {Active = false, Input = nil, Start = nil, StartPosition = nil}

connect(UI.topBar.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        drag.Active = true
        drag.Input = nil
        drag.Start = input.Position
        drag.StartPosition = UI.root.Position
    end
end)

connect(UI.topBar.InputChanged, function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch then
        drag.Input = input
    end
end)

connect(UserInputService.InputChanged, function(input)
    if not (drag.Active and input == drag.Input and drag.Start and drag.StartPosition) then
        return
    end

    local delta = input.Position - drag.Start
    local parentSize = UI.gui.AbsoluteSize
    local rootSize = UI.root.AbsoluteSize
    local limitX = parentSize.X / 2 + rootSize.X / 2 - 80
    local minY = rootSize.Y / 2 - parentSize.Y / 2
    local maxY = parentSize.Y / 2 + rootSize.Y / 2 - 44

    local offsetX = math.clamp(drag.StartPosition.X.Offset + delta.X, -limitX, limitX)
    local offsetY = math.clamp(drag.StartPosition.Y.Offset + delta.Y, minY, maxY)
    UI.root.Position = UDim2.new(
        drag.StartPosition.X.Scale, offsetX,
        drag.StartPosition.Y.Scale, offsetY
    )
end)

connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        drag.Active = false
        drag.Input = nil
    end
end)

---------------------------------------------------------------------
-- 19. START
---------------------------------------------------------------------

layout()
setTab("Explorer")

print("[USE] SPY-DEX / Universal Studio Explorer v" .. VERSION .. " loaded.")
print("[USE] Authorized instrumentation: PlayerGui." .. GUI_NAME
    .. ".USE_AuditRemote (remote, direction, note) and .USE_FunctionNote (table)")
