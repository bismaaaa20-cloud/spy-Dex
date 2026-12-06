--[[
    USE - Universal Studio Explorer
    Version: 2.0.0
    Runtime: Roblox LocalScript in an experience you own or are authorized to test.

    Mobile-first, read-only developer inspection:
      - Explorer
      - Remote Catalog (inventory only)
      - Manual Audit Log (explicit developer instrumentation only)
      - Runtime Diagnostics

    No executor APIs, injection, metatable hooks, call interception,
    argument capture, remote firing, or permission bypass.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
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

local GUI_NAME = "USE_UniversalInspector"
local previousGui = playerGui:FindFirstChild(GUI_NAME)
if previousGui then
    previousGui:Destroy()
end

local State = {
    Version = "2.0.0",
    Connections = {},
    Logs = {},
    MaxLogs = 100,
    Destroyed = false,
    CurrentTab = "Explorer",
    SelectedService = "Workspace",
    SelectedInstance = nil,
    SelectedRemote = nil,
    SelectedLog = nil,
    TreeCache = {},
    RemoteCache = {},
    RemoteScanComplete = false,
}

local COLORS = {
    Background = Color3.fromRGB(13, 17, 25),
    Panel = Color3.fromRGB(20, 26, 37),
    PanelAlt = Color3.fromRGB(27, 35, 49),
    Row = Color3.fromRGB(24, 31, 44),
    RowSelected = Color3.fromRGB(37, 61, 96),
    Accent = Color3.fromRGB(84, 143, 255),
    AccentSoft = Color3.fromRGB(48, 79, 126),
    Text = Color3.fromRGB(232, 238, 248),
    Muted = Color3.fromRGB(147, 160, 181),
    Border = Color3.fromRGB(49, 61, 80),
    Danger = Color3.fromRGB(224, 91, 99),
}

local function connect(signal, callback)
    local connection = signal:Connect(callback)
    table.insert(State.Connections, connection)
    return connection
end

local function create(className, properties, parent)
    local object = Instance.new(className)
    for property, value in pairs(properties or {}) do
        local ok, err = pcall(function()
            object[property] = value
        end)
        if not ok then
            warn("[USE] Could not set property:", property, err)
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
        result = string.format("(%.1f, %.1f)", value.X, value.Y)
    elseif kind == "Vector3" then
        result = string.format("(%.1f, %.1f, %.1f)", value.X, value.Y, value.Z)
    else
        local ok, text = pcall(tostring, value)
        if ok then
            result = text
        end
    end

    if #result > 180 then
        result = string.sub(result, 1, 177) .. "..."
    end
    return result
end

local screenGui = create("ScreenGui", {
    Name = GUI_NAME,
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 80,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

local root = create("Frame", {
    Name = "Main",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromScale(0.96, 0.88),
    BackgroundColor3 = COLORS.Background,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, screenGui)
create("UICorner", {CornerRadius = UDim.new(0, 10)}, root)
create("UIStroke", {Color = COLORS.Border, Thickness = 1}, root)
create("UISizeConstraint", {
    MinSize = Vector2.new(310, 300),
    MaxSize = Vector2.new(1100, 760),
}, root)

local topBar = create("Frame", {
    Name = "TopBar",
    Size = UDim2.new(1, 0, 0, 38),
    BackgroundColor3 = COLORS.PanelAlt,
    BorderSizePixel = 0,
}, root)

create("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(12, 0),
    Size = UDim2.new(1, -112, 1, 0),
    Font = Enum.Font.GothamBold,
    Text = "USE  /  UNIVERSAL STUDIO EXPLORER",
    TextColor3 = COLORS.Text,
    TextSize = 12,
    TextXAlignment = Enum.TextXAlignment.Left,
}, topBar)

local minimizeButton = create("TextButton", {
    Name = "Minimize",
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -42, 0.5, 0),
    Size = UDim2.fromOffset(30, 26),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    Text = "_",
    TextColor3 = COLORS.Text,
    TextSize = 15,
}, topBar)
create("UICorner", {CornerRadius = UDim.new(0, 6)}, minimizeButton)

local closeButton = create("TextButton", {
    Name = "Close",
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -8, 0.5, 0),
    Size = UDim2.fromOffset(26, 26),
    BackgroundColor3 = COLORS.Danger,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    Text = "X",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 12,
}, topBar)
create("UICorner", {CornerRadius = UDim.new(0, 6)}, closeButton)

local tabBar = create("Frame", {
    Name = "Tabs",
    Position = UDim2.fromOffset(8, 43),
    Size = UDim2.new(1, -16, 0, 30),
    BackgroundTransparency = 1,
}, root)

local tabButtons = {}
local TAB_NAMES = {"Explorer", "Remote Catalog", "Audit Log", "Diagnostics"}

for index, tabName in ipairs(TAB_NAMES) do
    local button = create("TextButton", {
        Name = tabName:gsub(" ", ""),
        Position = UDim2.new((index - 1) * 0.25, (index - 1) * 2, 0, 0),
        Size = UDim2.new(0.25, -6, 1, 0),
        BackgroundColor3 = index == 1 and COLORS.AccentSoft or COLORS.PanelAlt,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        Text = string.upper(tabName),
        TextColor3 = index == 1 and COLORS.Text or COLORS.Muted,
        TextSize = 9,
    }, tabBar)
    create("UICorner", {CornerRadius = UDim.new(0, 6)}, button)
    tabButtons[tabName] = button
end

local toolbar = create("Frame", {
    Name = "Toolbar",
    Position = UDim2.fromOffset(8, 78),
    Size = UDim2.new(1, -16, 0, 32),
    BackgroundTransparency = 1,
}, root)

local searchBox = create("TextBox", {
    Name = "Search",
    Size = UDim2.new(1, -148, 1, 0),
    BackgroundColor3 = COLORS.Panel,
    BorderSizePixel = 0,
    ClearTextOnFocus = false,
    Font = Enum.Font.Gotham,
    PlaceholderText = "Search objects...",
    PlaceholderColor3 = COLORS.Muted,
    Text = "",
    TextColor3 = COLORS.Text,
    TextSize = 11,
    TextXAlignment = Enum.TextXAlignment.Left,
}, toolbar)
create("UICorner", {CornerRadius = UDim.new(0, 6)}, searchBox)
create("UIPadding", {
    PaddingLeft = UDim.new(0, 9),
    PaddingRight = UDim.new(0, 6),
}, searchBox)

local refreshButton = create("TextButton", {
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, -76, 0, 0),
    Size = UDim2.fromOffset(70, 32),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    Text = "REFRESH",
    TextColor3 = COLORS.Text,
    TextSize = 10,
}, toolbar)
create("UICorner", {CornerRadius = UDim.new(0, 6)}, refreshButton)

local actionButton = create("TextButton", {
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, 0, 0, 0),
    Size = UDim2.fromOffset(70, 32),
    BackgroundColor3 = COLORS.PanelAlt,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    Text = "RESET",
    TextColor3 = COLORS.Text,
    TextSize = 10,
}, toolbar)
create("UICorner", {CornerRadius = UDim.new(0, 6)}, actionButton)

local serviceBar = create("ScrollingFrame", {
    Name = "ServiceBar",
    Position = UDim2.fromOffset(8, 114),
    Size = UDim2.new(1, -16, 0, 27),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(),
    ScrollBarThickness = 2,
    ScrollingDirection = Enum.ScrollingDirection.X,
}, root)
local serviceLayout = create("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal,
    Padding = UDim.new(0, 5),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, serviceBar)

local body = create("Frame", {
    Name = "Body",
    Position = UDim2.fromOffset(8, 146),
    Size = UDim2.new(1, -16, 1, -174),
    BackgroundTransparency = 1,
}, root)

local leftPane = create("Frame", {
    Name = "ListPane",
    Size = UDim2.new(0.46, -4, 1, 0),
    BackgroundColor3 = COLORS.Panel,
    BorderSizePixel = 0,
}, body)
create("UICorner", {CornerRadius = UDim.new(0, 7)}, leftPane)

local rightPane = create("Frame", {
    Name = "DetailsPane",
    Position = UDim2.new(0.46, 4, 0, 0),
    Size = UDim2.new(0.54, -4, 1, 0),
    BackgroundColor3 = COLORS.Panel,
    BorderSizePixel = 0,
}, body)
create("UICorner", {CornerRadius = UDim.new(0, 7)}, rightPane)

local leftHeading = create("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(9, 4),
    Size = UDim2.new(1, -18, 0, 22),
    Font = Enum.Font.GothamBold,
    Text = "OBJECT TREE",
    TextColor3 = COLORS.Muted,
    TextSize = 10,
    TextXAlignment = Enum.TextXAlignment.Left,
}, leftPane)

local objectList = create("ScrollingFrame", {
    Name = "List",
    Position = UDim2.fromOffset(5, 28),
    Size = UDim2.new(1, -10, 1, -33),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(),
    ScrollBarThickness = 3,
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, leftPane)
create("UIListLayout", {
    Padding = UDim.new(0, 3),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, objectList)
create("UIPadding", {PaddingBottom = UDim.new(0, 6)}, objectList)

local detailsHeading = create("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(9, 4),
    Size = UDim2.new(1, -18, 0, 22),
    Font = Enum.Font.GothamBold,
    Text = "PROPERTIES",
    TextColor3 = COLORS.Muted,
    TextSize = 10,
    TextXAlignment = Enum.TextXAlignment.Left,
}, rightPane)

local detailsList = create("ScrollingFrame", {
    Name = "Details",
    Position = UDim2.fromOffset(5, 28),
    Size = UDim2.new(1, -10, 1, -33),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(),
    ScrollBarThickness = 3,
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, rightPane)
create("UIListLayout", {
    Padding = UDim.new(0, 4),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, detailsList)
create("UIPadding", {PaddingBottom = UDim.new(0, 6)}, detailsList)

local footer = create("TextLabel", {
    Name = "Status",
    AnchorPoint = Vector2.new(0, 1),
    Position = UDim2.new(0, 10, 1, -3),
    Size = UDim2.new(1, -20, 0, 18),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "Ready | Read-only developer inspection",
    TextColor3 = COLORS.Muted,
    TextSize = 9,
    TextXAlignment = Enum.TextXAlignment.Left,
}, root)

local miniButton = create("TextButton", {
    Name = "Restore",
    AnchorPoint = Vector2.new(1, 1),
    Position = UDim2.new(1, -16, 1, -80),
    Size = UDim2.fromOffset(48, 44),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    Text = "USE",
    TextColor3 = COLORS.Text,
    TextSize = 12,
    Visible = false,
}, screenGui)
create("UICorner", {CornerRadius = UDim.new(0, 10)}, miniButton)
create("UIStroke", {Color = COLORS.Border, Thickness = 1}, miniButton)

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
local MAX_TREE_NODES = 800
local MAX_TREE_DEPTH = 10
local MAX_REMOTE_NODES = 3000
local MAX_RENDERED_ROWS = 180

local serviceButtons = {}
local serviceObjects = {}

for index, serviceName in ipairs(SERVICE_NAMES) do
    local ok, service = pcall(function()
        return game:GetService(serviceName)
    end)

    if ok and service then
        serviceObjects[serviceName] = service
        local button = create("TextButton", {
            Name = serviceName,
            Size = UDim2.fromOffset(112, 25),
            BackgroundColor3 = serviceName == State.SelectedService and COLORS.AccentSoft or COLORS.PanelAlt,
            BorderSizePixel = 0,
            Font = Enum.Font.Gotham,
            Text = serviceName,
            TextColor3 = COLORS.Text,
            TextSize = 9,
            LayoutOrder = index,
        }, serviceBar)
        create("UICorner", {CornerRadius = UDim.new(0, 5)}, button)
        serviceButtons[serviceName] = button
    end
end

local function updateServiceCanvas()
    serviceBar.CanvasSize = UDim2.fromOffset(serviceLayout.AbsoluteContentSize.X + 8, 0)
end
connect(serviceLayout:GetPropertyChangedSignal("AbsoluteContentSize"), updateServiceCanvas)
updateServiceCanvas()

local function clearRows(container)
    for _, child in ipairs(container:GetChildren()) do
        if child:IsA("GuiObject") and not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
            child:Destroy()
        end
    end
end

local function addDetail(text, color, height)
    return create("TextLabel", {
        Size = UDim2.new(1, -4, 0, height or 34),
        BackgroundColor3 = COLORS.Row,
        BorderSizePixel = 0,
        Font = Enum.Font.Gotham,
        Text = text,
        TextColor3 = color or COLORS.Text,
        TextSize = 10,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
    }, detailsList)
end

local function addListMessage(text)
    return create("TextLabel", {
        Size = UDim2.new(1, -4, 0, 54),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = text,
        TextColor3 = COLORS.Muted,
        TextSize = 9,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
    }, objectList)
end

local function propertyNames(instance)
    local properties = {"Name", "ClassName", "Archivable"}

    if instance:IsA("BasePart") then
        for _, name in ipairs({"Position", "Size", "Anchored", "CanCollide", "Transparency", "Material", "Color"}) do
            table.insert(properties, name)
        end
    end

    if instance:IsA("GuiObject") then
        for _, name in ipairs({"Visible", "Position", "Size", "AbsoluteSize", "Rotation"}) do
            table.insert(properties, name)
        end
    end

    if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
        table.insert(properties, "Text")
    end

    if instance:IsA("ValueBase") then
        table.insert(properties, "Value")
    end

    if instance:IsA("Humanoid") then
        for _, name in ipairs({"Health", "MaxHealth", "WalkSpeed", "JumpPower"}) do
            table.insert(properties, name)
        end
    end

    if instance:IsA("Tool") then
        table.insert(properties, "ToolTip")
        table.insert(properties, "Enabled")
    end

    return properties
end

local function showInstanceDetails(instance, mode)
    clearRows(detailsList)

    if not instance then
        addDetail("Select an item to inspect.", COLORS.Muted, 42)
        return
    end

    local exists = safeGet(instance, "Parent") ~= nil
    if not exists then
        addDetail("This instance is no longer available. Refresh the view.", COLORS.Muted, 52)
        return
    end

    addDetail(tostring(instance.Name) .. "  [" .. tostring(instance.ClassName) .. "]", COLORS.Accent, 42)
    addDetail("Path: " .. safePath(instance), COLORS.Muted, 52)

    if mode == "Remote" then
        addDetail("REMOTE CATALOG — READ ONLY", COLORS.Accent, 28)
        addDetail("This entry is an inventory record. USE does not observe live calls or inspect payloads.", COLORS.Muted, 62)
        addDetail("No remote is fired, invoked, changed, or hooked by this tool.", COLORS.Muted, 46)
        return
    end

    addDetail("SAFE PROPERTIES", COLORS.Accent, 26)
    for _, property in ipairs(propertyNames(instance)) do
        local value = safeGet(instance, property)
        if value ~= nil then
            addDetail(property .. "  :  " .. formatValue(value), COLORS.Text, 32)
        end
    end

    local attributesOk, attributes = pcall(function()
        return instance:GetAttributes()
    end)
    if attributesOk and next(attributes) ~= nil then
        addDetail("ATTRIBUTES", COLORS.Accent, 26)
        local names = {}
        for name in pairs(attributes) do
            table.insert(names, name)
        end
        table.sort(names)
        for _, name in ipairs(names) do
            addDetail(name .. "  :  " .. formatValue(attributes[name]), COLORS.Text, 32)
        end
    end

    if instance:IsA("PVInstance") then
        local pivotOk, pivot = pcall(function()
            return instance:GetPivot()
        end)
        if pivotOk then
            addDetail("Pivot: " .. formatValue(pivot.Position), COLORS.Muted, 32)
        end
    end
end

local function collectTree(rootInstance)
    local output = {}
    local stack = {}

    local ok, children = pcall(function()
        return rootInstance:GetChildren()
    end)
    if not ok then
        return output
    end

    table.sort(children, function(a, b)
        return string.lower(a.Name) < string.lower(b.Name)
    end)

    for index = math.min(#children, MAX_TREE_NODES), 1, -1 do
        table.insert(stack, {Object = children[index], Depth = 0})
    end

    while #stack > 0 and #output < MAX_TREE_NODES do
        local item = table.remove(stack)
        table.insert(output, item)

        if item.Depth < MAX_TREE_DEPTH then
            local childOk, descendants = pcall(function()
                return item.Object:GetChildren()
            end)

            if childOk then
                table.sort(descendants, function(a, b)
                    return string.lower(a.Name) < string.lower(b.Name)
                end)

                local available = math.max(0, MAX_TREE_NODES - #output - #stack)
                for index = math.min(#descendants, available), 1, -1 do
                    table.insert(stack, {
                        Object = descendants[index],
                        Depth = item.Depth + 1,
                    })
                end
            end
        end
    end

    return output
end

local function addInstanceRow(instance, depth, mode)
    local prefix = string.rep("  ", math.min(depth or 0, 5))
    local label = prefix .. instance.Name .. "  [" .. instance.ClassName .. "]"
    local selected = mode == "Remote" and State.SelectedRemote == instance
        or mode == "Explorer" and State.SelectedInstance == instance

    local button = create("TextButton", {
        Size = UDim2.new(1, -3, 0, 29),
        BackgroundColor3 = selected and COLORS.RowSelected or COLORS.Row,
        BorderSizePixel = 0,
        Font = Enum.Font.Gotham,
        Text = label,
        TextColor3 = COLORS.Text,
        TextSize = 9,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, objectList)
    create("UICorner", {CornerRadius = UDim.new(0, 4)}, button)

    connect(button.Activated, function()
        if mode == "Remote" then
            State.SelectedRemote = instance
            showInstanceDetails(instance, "Remote")
        else
            State.SelectedInstance = instance
            showInstanceDetails(instance, "Explorer")
        end
        footer.Text = "Selected: " .. instance.Name .. " | " .. instance.ClassName
    end)
end

local function renderExplorer()
    clearRows(objectList)

    local rootInstance = serviceObjects[State.SelectedService]
    if not rootInstance then
        addListMessage("This service is unavailable in the current client.")
        return
    end

    local nodes = State.TreeCache[State.SelectedService]
    if not nodes then
        nodes = collectTree(rootInstance)
        State.TreeCache[State.SelectedService] = nodes
    end

    local query = string.lower(searchBox.Text)
    local matched = 0
    local rendered = 0

    for _, item in ipairs(nodes) do
        local instance = item.Object
        local searchable = string.lower(instance.Name .. " " .. instance.ClassName .. " " .. safePath(instance))
        if query == "" or string.find(searchable, query, 1, true) then
            matched = matched + 1
            if rendered < MAX_RENDERED_ROWS then
                addInstanceRow(instance, item.Depth, "Explorer")
                rendered = rendered + 1
            end
        end
    end

    if rendered == 0 then
        addListMessage(query == "" and "This service has no visible children." or "No matching objects.")
    end

    footer.Text = "Explorer: " .. State.SelectedService .. " | " .. rendered .. " shown / " .. matched .. " matches | scan cap " .. MAX_TREE_NODES

    local selected = State.SelectedInstance
    if selected and safeGet(selected, "Parent") ~= nil then
        showInstanceDetails(selected, "Explorer")
    else
        State.SelectedInstance = rootInstance
        showInstanceDetails(rootInstance, "Explorer")
    end
end

local function scanRemotes()
    local found = {}
    local scanned = 0

    for _, serviceName in ipairs(REMOTE_ROOTS) do
        local ok, rootInstance = pcall(function()
            return game:GetService(serviceName)
        end)

        if ok and rootInstance then
            local stack = {rootInstance}
            while #stack > 0 and scanned < MAX_REMOTE_NODES do
                local current = table.remove(stack)
                scanned = scanned + 1

                local className = current.ClassName
                if className == "RemoteEvent"
                    or className == "RemoteFunction"
                    or className == "UnreliableRemoteEvent" then
                    table.insert(found, current)
                end

                local childOk, children = pcall(function()
                    return current:GetChildren()
                end)
                if childOk then
                    for _, child in ipairs(children) do
                        if #stack >= MAX_REMOTE_NODES then
                            break
                        end
                        table.insert(stack, child)
                    end
                end
            end
        end

        if scanned >= MAX_REMOTE_NODES then
            break
        end
    end

    table.sort(found, function(a, b)
        return string.lower(safePath(a)) < string.lower(safePath(b))
    end)

    State.RemoteCache = found
    State.RemoteScanComplete = true
    return scanned
end

local function renderRemoteCatalog()
    clearRows(objectList)

    local query = string.lower(searchBox.Text)
    local matched = 0
    local rendered = 0

    for _, remote in ipairs(State.RemoteCache) do
        if remote and safeGet(remote, "Parent") ~= nil then
            local searchable = string.lower(remote.Name .. " " .. remote.ClassName .. " " .. safePath(remote))
            if query == "" or string.find(searchable, query, 1, true) then
                matched = matched + 1
                if rendered < MAX_RENDERED_ROWS then
                    addInstanceRow(remote, 0, "Remote")
                    rendered = rendered + 1
                end
            end
        end
    end

    if rendered == 0 then
        addListMessage(query == "" and "No replicated remotes found in the scanned roots." or "No matching remotes.")
    end

    footer.Text = "Remote catalog: " .. rendered .. " shown / " .. matched .. " matches | read-only"
    if State.SelectedRemote and safeGet(State.SelectedRemote, "Parent") ~= nil then
        showInstanceDetails(State.SelectedRemote, "Remote")
    else
        State.SelectedRemote = nil
        clearRows(detailsList)
        addDetail("Select a RemoteEvent or RemoteFunction.", COLORS.Muted, 42)
        addDetail("This catalog does not capture remote calls or arguments.", COLORS.Muted, 48)
    end
end

local renderAuditLog

local function recordManualAudit(remote, direction)
    if typeof(remote) ~= "Instance" then
        return false
    end

    local className = remote.ClassName
    if className ~= "RemoteEvent"
        and className ~= "RemoteFunction"
        and className ~= "UnreliableRemoteEvent" then
        return false
    end

    table.insert(State.Logs, 1, {
        Time = os.date("%H:%M:%S"),
        Name = remote.Name,
        Class = className,
        Path = safePath(remote),
        Direction = tostring(direction or "Unspecified"),
    })

    while #State.Logs > State.MaxLogs do
        table.remove(State.Logs)
    end

    if State.CurrentTab == "Audit Log" and renderAuditLog then
        State.SelectedLog = State.Logs[1]
        renderAuditLog()
    end
    return true
end

local function addAuditRow(entry, index)
    local button = create("TextButton", {
        Size = UDim2.new(1, -3, 0, 36),
        BackgroundColor3 = State.SelectedLog == entry and COLORS.RowSelected or COLORS.Row,
        BorderSizePixel = 0,
        Font = Enum.Font.Gotham,
        Text = string.format("%s  |  %s  |  %s", entry.Time, entry.Direction, entry.Name),
        TextColor3 = COLORS.Text,
        TextSize = 9,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, objectList)
    create("UICorner", {CornerRadius = UDim.new(0, 4)}, button)

    connect(button.Activated, function()
        State.SelectedLog = entry
        clearRows(detailsList)
        addDetail("MANUAL AUDIT RECORD", COLORS.Accent, 28)
        addDetail("Time: " .. entry.Time, COLORS.Text, 30)
        addDetail("Direction label: " .. entry.Direction, COLORS.Text, 34)
        addDetail("Name: " .. entry.Name, COLORS.Text, 30)
        addDetail("Class: " .. entry.Class, COLORS.Text, 30)
        addDetail("Path: " .. entry.Path, COLORS.Muted, 54)
        addDetail("No arguments or payloads are stored.", COLORS.Muted, 40)
        footer.Text = "Audit record " .. index .. " | metadata only"
    end)
end

renderAuditLog = function()
    clearRows(objectList)
    local query = string.lower(searchBox.Text)
    local shown = 0

    for index, entry in ipairs(State.Logs) do
        local searchable = string.lower(entry.Name .. " " .. entry.Class .. " " .. entry.Path .. " " .. entry.Direction)
        if query == "" or string.find(searchable, query, 1, true) then
            addAuditRow(entry, index)
            shown = shown + 1
        end
    end

    if shown == 0 then
        addListMessage("No manual audit entries. Add explicit instrumentation in code you own; see README.")
        clearRows(detailsList)
        addDetail("MANUAL AUDIT LOG", COLORS.Accent, 28)
        addDetail("Records are created only when your own LocalScript fires the USE_AuditRemote BindableEvent.", COLORS.Muted, 62)
        addDetail("This is not a hook and does not monitor unrelated scripts.", COLORS.Muted, 54)
    end

    footer.Text = "Manual audit log: " .. shown .. " / " .. State.MaxLogs .. " records | metadata only"
end

local function getDiagnostics()
    local camera = Workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(0, 0)
    local touch = UserInputService.TouchEnabled
    local keyboard = UserInputService.KeyboardEnabled
    local mouse = UserInputService.MouseEnabled
    local gamepad = UserInputService.GamepadEnabled

    local deviceMode = "Mixed input"
    if touch and not keyboard then
        deviceMode = "Touch-first device"
    elseif keyboard and mouse then
        deviceMode = "Keyboard / mouse"
    elseif touch then
        deviceMode = "Touch enabled"
    end

    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local rootPart = character and character:FindFirstChild("HumanoidRootPart")

    return {
        {"Runtime", "Standard Roblox LocalScript"},
        {"Device input", deviceMode},
        {"Touch enabled", tostring(touch)},
        {"Keyboard enabled", tostring(keyboard)},
        {"Mouse enabled", tostring(mouse)},
        {"Gamepad enabled", tostring(gamepad)},
        {"Viewport", string.format("%d x %d", viewport.X, viewport.Y)},
        {"Character", character and "Loaded" or "Not loaded"},
        {"Humanoid", humanoid and "Available" or "Not available"},
        {"Root part", rootPart and "Available" or "Not available"},
        {"StreamingEnabled", tostring(safeGet(Workspace, "StreamingEnabled"))},
        {"Players visible", tostring(#Players:GetPlayers())},
        {"Cached Explorer services", tostring((function()
            local count = 0
            for _ in pairs(State.TreeCache) do count = count + 1 end
            return count
        end)())},
        {"Remote entries cached", tostring(#State.RemoteCache)},
        {"Explorer node cap", tostring(MAX_TREE_NODES)},
        {"Remote scan cap", tostring(MAX_REMOTE_NODES)},
        {"UI row cap", tostring(MAX_RENDERED_ROWS)},
        {"Executor-specific APIs", "Not used"},
    }
end

local function renderDiagnostics()
    clearRows(objectList)
    clearRows(detailsList)

    local diagnostics = getDiagnostics()
    for index, item in ipairs(diagnostics) do
        local button = create("TextButton", {
            Size = UDim2.new(1, -3, 0, 31),
            BackgroundColor3 = COLORS.Row,
            BorderSizePixel = 0,
            Font = Enum.Font.Gotham,
            Text = item[1] .. "  :  " .. item[2],
            TextColor3 = COLORS.Text,
            TextSize = 9,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, objectList)
        create("UICorner", {CornerRadius = UDim.new(0, 4)}, button)
        connect(button.Activated, function()
            clearRows(detailsList)
            addDetail(item[1], COLORS.Accent, 30)
            addDetail(item[2], COLORS.Text, 46)
            footer.Text = "Diagnostic item " .. index .. " | read-only"
        end)
    end

    addDetail("RUNTIME DIAGNOSTICS", COLORS.Accent, 28)
    addDetail("Values are read from the current client. They are not a measurement of available device RAM.", COLORS.Muted, 58)
    addDetail("Mobile layout is selected from the current viewport. The tool limits scans and rendered rows to reduce UI work.", COLORS.Muted, 66)
    addDetail("Compatibility target: standard Roblox LocalScript in an experience you own or are authorized to test.", COLORS.Muted, 62)
    footer.Text = "Diagnostics refreshed | " .. #diagnostics .. " read-only checks"
end

local function setTab(tabName)
    State.CurrentTab = tabName
    local isExplorer = tabName == "Explorer"

    for name, button in pairs(tabButtons) do
        local active = name == tabName
        button.BackgroundColor3 = active and COLORS.AccentSoft or COLORS.PanelAlt
        button.TextColor3 = active and COLORS.Text or COLORS.Muted
    end

    serviceBar.Visible = isExplorer
    body.Position = isExplorer and UDim2.fromOffset(8, 146) or UDim2.fromOffset(8, 114)
    body.Size = isExplorer and UDim2.new(1, -16, 1, -174) or UDim2.new(1, -16, 1, -142)

    leftHeading.Text = ({
        ["Explorer"] = "OBJECT TREE",
        ["Remote Catalog"] = "REMOTE INVENTORY",
        ["Audit Log"] = "MANUAL AUDIT",
        ["Diagnostics"] = "RUNTIME CHECKS",
    })[tabName] or "INSPECTOR"

    detailsHeading.Text = ({
        ["Explorer"] = "PROPERTIES",
        ["Remote Catalog"] = "REMOTE DETAILS",
        ["Audit Log"] = "RECORD DETAILS",
        ["Diagnostics"] = "INFORMATION",
    })[tabName] or "DETAILS"

    searchBox.Text = ""
    searchBox.PlaceholderText = ({
        ["Explorer"] = "Search name, class, or path...",
        ["Remote Catalog"] = "Search remote inventory...",
        ["Audit Log"] = "Search manual audit records...",
        ["Diagnostics"] = "Search diagnostics...",
    })[tabName] or "Search..."

    actionButton.Text = tabName == "Audit Log" and "CLEAR LOG" or "RESET"

    if tabName == "Explorer" then
        renderExplorer()
    elseif tabName == "Remote Catalog" then
        if not State.RemoteScanComplete then
            local scanned = scanRemotes()
            footer.Text = "Remote inventory scanned " .. scanned .. " nodes"
        end
        renderRemoteCatalog()
    elseif tabName == "Audit Log" then
        renderAuditLog()
    else
        renderDiagnostics()
    end
end

local auditEvent = create("BindableEvent", {
    Name = "USE_AuditRemote",
}, screenGui)

connect(auditEvent.Event, function(remote, direction)
    recordManualAudit(remote, direction)
end)

for serviceName, button in pairs(serviceButtons) do
    connect(button.Activated, function()
        State.SelectedService = serviceName
        State.SelectedInstance = serviceObjects[serviceName]

        for name, serviceButton in pairs(serviceButtons) do
            serviceButton.BackgroundColor3 = name == serviceName and COLORS.AccentSoft or COLORS.PanelAlt
        end

        renderExplorer()
    end)
end

for tabName, button in pairs(tabButtons) do
    connect(button.Activated, function()
        setTab(tabName)
    end)
end

local searchRevision = 0
connect(searchBox:GetPropertyChangedSignal("Text"), function()
    searchRevision = searchRevision + 1
    local thisRevision = searchRevision

    task.delay(0.15, function()
        if State.Destroyed or thisRevision ~= searchRevision then
            return
        end

        if State.CurrentTab == "Explorer" then
            renderExplorer()
        elseif State.CurrentTab == "Remote Catalog" then
            renderRemoteCatalog()
        elseif State.CurrentTab == "Audit Log" then
            renderAuditLog()
        elseif State.CurrentTab == "Diagnostics" then
            local query = string.lower(searchBox.Text)
            for _, child in ipairs(objectList:GetChildren()) do
                if child:IsA("TextButton") then
                    child.Visible = string.find(string.lower(child.Text), query, 1, true) ~= nil
                end
            end
        end
    end)
end)

connect(refreshButton.Activated, function()
    if State.CurrentTab == "Explorer" then
        State.TreeCache[State.SelectedService] = nil
        renderExplorer()
    elseif State.CurrentTab == "Remote Catalog" then
        local scanned = scanRemotes()
        renderRemoteCatalog()
        footer.Text = "Remote inventory refreshed | visited nodes: " .. scanned
    elseif State.CurrentTab == "Audit Log" then
        renderAuditLog()
    else
        renderDiagnostics()
    end
end)

connect(actionButton.Activated, function()
    if State.CurrentTab == "Audit Log" then
        table.clear(State.Logs)
        State.SelectedLog = nil
        renderAuditLog()
        clearRows(detailsList)
        addDetail("Audit log cleared.", COLORS.Muted, 36)
    else
        searchBox.Text = ""
    end
end)

local function updateResponsiveLayout()
    local camera = Workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(800, 600)

    if viewport.X < 620 then
        leftPane.Position = UDim2.fromOffset(0, 0)
        leftPane.Size = UDim2.new(1, 0, 0.55, -3)
        rightPane.Position = UDim2.new(0, 0, 0.57, 0)
        rightPane.Size = UDim2.new(1, 0, 0.43, -3)
    else
        leftPane.Position = UDim2.fromOffset(0, 0)
        leftPane.Size = UDim2.new(0.46, -4, 1, 0)
        rightPane.Position = UDim2.new(0.46, 4, 0, 0)
        rightPane.Size = UDim2.new(0.54, -4, 1, 0)
    end
end

local function watchCamera()
    local camera = Workspace.CurrentCamera
    if camera then
        connect(camera:GetPropertyChangedSignal("ViewportSize"), updateResponsiveLayout)
    end
    updateResponsiveLayout()
end

connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), watchCamera)
watchCamera()

State.Destroy = function()
    if State.Destroyed then
        return
    end

    State.Destroyed = true
    for _, connection in ipairs(State.Connections) do
        pcall(function()
            connection:Disconnect()
        end)
    end
    table.clear(State.Connections)

    pcall(function()
        screenGui:Destroy()
    end)
end

connect(minimizeButton.Activated, function()
    root.Visible = false
    miniButton.Visible = true
end)

connect(miniButton.Activated, function()
    root.Visible = true
    miniButton.Visible = false
end)

connect(closeButton.Activated, function()
    State.Destroy()
end)

-- Standard mouse/touch drag support.
local dragging = false
local dragInput = nil
local dragStart = nil
local startPosition = nil

connect(topBar.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPosition = root.Position
    end
end)

connect(topBar.InputChanged, function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch then
        dragInput = input
    end
end)

connect(UserInputService.InputChanged, function(input)
    if dragging and input == dragInput and dragStart and startPosition then
        local delta = input.Position - dragStart
        root.Position = UDim2.new(
            startPosition.X.Scale,
            startPosition.X.Offset + delta.X,
            startPosition.Y.Scale,
            startPosition.Y.Offset + delta.Y
        )
    end
end)

connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
        dragInput = nil
    end
end)

State.SelectedInstance = serviceObjects[State.SelectedService]
setTab("Explorer")

print("[USE] Universal Studio Explorer v" .. State.Version .. " loaded.")
print("[USE] Authorized manual audit event: PlayerGui." .. GUI_NAME .. ".USE_AuditRemote")
