--[[
    USE - Unified Spy Explorer
    Version: 1.0.0
    Runtime: Roblox LocalScript (getgenv is optional)
    
    Read-only Explorer + Remote inventory.
    No metatable hooks, no remote firing, no argument interception.
    For projects you own, TrackRemote() supports explicit manual metadata logging.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

if not LocalPlayer then
    warn("[USE] LocalPlayer is unavailable. Run this as a LocalScript.")
    return
end

local function getSharedEnvironment()
    local fallback = _G
    local ok, result = pcall(function()
        if type(getgenv) == "function" then
            return getgenv()
        end
        return nil
    end)

    if ok and type(result) == "table" then
        return result
    end

    return fallback
end

local Shared = getSharedEnvironment()
local STATE_KEY = "__USE_UNIFIED_EXPLORER_V1"

local previous = Shared[STATE_KEY]
if type(previous) == "table" and type(previous.Destroy) == "function" then
    pcall(previous.Destroy)
end

local State = {
    Version = "1.0.0",
    Connections = {},
    Logs = {},
    MaxLogs = 100,
    Destroyed = false,
    CurrentTab = "Explorer",
    SelectedService = "Workspace",
    SelectedInstance = nil,
    RemoteCache = {},
    SelectedRemote = nil,
    TrackRemote = nil,
    Destroy = nil,
}

Shared[STATE_KEY] = State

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
            warn("[USE] Property setup failed:", property, err)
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
    return safeGet(instance, "Name") or "Unknown"
end

local function formatValue(value)
    local kind = typeof(value)
    local result

    if kind == "Instance" then
        result = value:GetFullName()
    elseif kind == "Color3" then
        result = string.format("RGB(%d, %d, %d)",
            math.floor(value.R * 255 + 0.5),
            math.floor(value.G * 255 + 0.5),
            math.floor(value.B * 255 + 0.5))
    else
        result = tostring(value)
    end

    if #result > 180 then
        result = string.sub(result, 1, 177) .. "..."
    end
    return result
end

local function addConnection(connection)
    table.insert(State.Connections, connection)
    return connection
end

local playerGui = LocalPlayer:WaitForChild("PlayerGui", 10)
if not playerGui then
    warn("[USE] PlayerGui was not found.")
    return
end

local screenGui = create("ScreenGui", {
    Name = "UnifiedSpyExplorer",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 80,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

local root = create("Frame", {
    Name = "Main",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromScale(0.94, 0.80),
    BackgroundColor3 = COLORS.Background,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, screenGui)

create("UICorner", {CornerRadius = UDim.new(0, 10)}, root)
create("UIStroke", {Color = COLORS.Border, Thickness = 1}, root)
create("UISizeConstraint", {
    MinSize = Vector2.new(320, 300),
    MaxSize = Vector2.new(920, 700),
}, root)

local topBar = create("Frame", {
    Name = "TopBar",
    Size = UDim2.new(1, 0, 0, 38),
    BackgroundColor3 = COLORS.PanelAlt,
    BorderSizePixel = 0,
}, root)

local title = create("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(12, 0),
    Size = UDim2.new(1, -112, 1, 0),
    Font = Enum.Font.GothamBold,
    Text = "USE  /  Unified Spy Explorer",
    TextColor3 = COLORS.Text,
    TextSize = 13,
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
    AutoButtonColor = true,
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

local explorerTab = create("TextButton", {
    Size = UDim2.new(0.5, -3, 1, 0),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    Text = "EXPLORER",
    TextColor3 = COLORS.Text,
    TextSize = 11,
}, tabBar)
create("UICorner", {CornerRadius = UDim.new(0, 6)}, explorerTab)

local spyTab = create("TextButton", {
    Position = UDim2.new(0.5, 3, 0, 0),
    Size = UDim2.new(0.5, -3, 1, 0),
    BackgroundColor3 = COLORS.PanelAlt,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    Text = "REMOTE SPY",
    TextColor3 = COLORS.Muted,
    TextSize = 11,
}, tabBar)
create("UICorner", {CornerRadius = UDim.new(0, 6)}, spyTab)

local toolbar = create("Frame", {
    Name = "Toolbar",
    Position = UDim2.fromOffset(8, 78),
    Size = UDim2.new(1, -16, 0, 32),
    BackgroundTransparency = 1,
}, root)

local searchBox = create("TextBox", {
    Name = "Search",
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.new(1, -76, 1, 0),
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
    Position = UDim2.new(1, 0, 0, 0),
    Size = UDim2.fromOffset(70, 32),
    BackgroundColor3 = COLORS.AccentSoft,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    Text = "REFRESH",
    TextColor3 = COLORS.Text,
    TextSize = 10,
}, toolbar)
create("UICorner", {CornerRadius = UDim.new(0, 6)}, refreshButton)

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
    Name = "ObjectPane",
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
    Name = "ObjectList",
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
create("UIPadding", {
    PaddingBottom = UDim.new(0, 6),
}, objectList)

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
create("UIPadding", {
    PaddingBottom = UDim.new(0, 6),
}, detailsList)

local footer = create("TextLabel", {
    Name = "Status",
    AnchorPoint = Vector2.new(0, 1),
    Position = UDim2.new(0, 10, 1, -3),
    Size = UDim2.new(1, -20, 0, 18),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "Ready  |  Read-only inspection",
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
}

local REMOTE_ROOTS = {
    "ReplicatedStorage",
    "ReplicatedFirst",
    "Workspace",
    "Players",
}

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
            Size = UDim2.fromOffset(100, 25),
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

    if not instance or not instance.Parent then
        addDetail("Select an object to inspect.", COLORS.Muted, 42)
        return
    end

    addDetail(instance.Name .. "  [" .. instance.ClassName .. "]", COLORS.Accent, 42)
    addDetail("Path: " .. safePath(instance), COLORS.Muted, 48)

    if mode == "Remote" then
        addDetail("READ-ONLY REMOTE INVENTORY", COLORS.Accent, 28)
        addDetail("This view lists replicated Remote instances only. It does not intercept calls or inspect arguments.", COLORS.Muted, 62)
        addDetail("No remote is fired, invoked, modified, or hooked by USE.", COLORS.Muted, 46)

        local matches = 0
        for index = 1, #State.Logs do
            local entry = State.Logs[index]
            if entry.Path == safePath(instance) then
                if matches == 0 then
                    addDetail("MANUALLY INSTRUMENTED RECORDS", COLORS.Accent, 28)
                end
                addDetail(entry.Time .. "  |  " .. entry.Direction .. "  |  " .. entry.Class, COLORS.Text, 34)
                matches = matches + 1
                if matches >= 15 then
                    break
                end
            end
        end
        if matches == 0 then
            addDetail("No manual records for this remote. See README.md for the opt-in developer logger.", COLORS.Muted, 54)
        end
        return
    end

    addDetail("PROPERTIES", COLORS.Accent, 26)
    for _, property in ipairs(propertyNames(instance)) do
        local value = safeGet(instance, property)
        if value ~= nil then
            addDetail(property .. "  :  " .. formatValue(value), COLORS.Text, 32)
        end
    end
end

local function addListMessage(text)
    return create("TextLabel", {
        Size = UDim2.new(1, -4, 0, 52),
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

local function collectTree(rootInstance, maxNodes, maxDepth)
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

    for index = math.min(#children, maxNodes), 1, -1 do
        table.insert(stack, {Object = children[index], Depth = 0})
    end

    while #stack > 0 and #output < maxNodes do
        local item = table.remove(stack)
        table.insert(output, item)

        if item.Depth < maxDepth then
            local childOk, descendants = pcall(function()
                return item.Object:GetChildren()
            end)

            if childOk then
                table.sort(descendants, function(a, b)
                    return string.lower(a.Name) < string.lower(b.Name)
                end)

                local available = math.max(0, maxNodes - #output - #stack)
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

local function addObjectButton(instance, depth, mode)
    local prefix = string.rep("  ", math.min(depth or 0, 5))
    local className = instance.ClassName
    local label = prefix .. instance.Name .. "  [" .. className .. "]"

    local button = create("TextButton", {
        Size = UDim2.new(1, -3, 0, 29),
        BackgroundColor3 = (instance == State.SelectedInstance or instance == State.SelectedRemote)
            and COLORS.RowSelected or COLORS.Row,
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
        footer.Text = "Selected: " .. instance.Name .. "  |  " .. instance.ClassName
    end)
end

local function renderExplorer()
    clearRows(objectList)

    local rootInstance = serviceObjects[State.SelectedService]
    if not rootInstance then
        addDetail("Service is unavailable on this client.", COLORS.Muted, 44)
        return
    end

    local nodes = collectTree(rootInstance, 600, 9)
    local query = string.lower(searchBox.Text)
    local shown = 0

    for _, item in ipairs(nodes) do
        local instance = item.Object
        local searchable = string.lower(instance.Name .. " " .. instance.ClassName .. " " .. safePath(instance))
        if query == "" or string.find(searchable, query, 1, true) then
            addObjectButton(instance, item.Depth, "Explorer")
            shown = shown + 1
        end
    end

    if shown == 0 then
        addListMessage(query == "" and "This service has no visible children." or "No matching objects.")
    end

    footer.Text = "Explorer: " .. State.SelectedService .. "  |  Showing " .. shown .. " / " .. #nodes .. " nodes (cap 600)"
    if State.SelectedInstance then
        showInstanceDetails(State.SelectedInstance, "Explorer")
    else
        showInstanceDetails(rootInstance, "Explorer")
    end
end

local function scanRemotes()
    local found = {}
    local scanned = 0
    local maxScanned = 3000

    for _, serviceName in ipairs(REMOTE_ROOTS) do
        local ok, rootInstance = pcall(function()
            return game:GetService(serviceName)
        end)

        if ok and rootInstance then
            local stack = {rootInstance}
            while #stack > 0 and scanned < maxScanned do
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
                        if #stack >= maxScanned then
                            break
                        end
                        table.insert(stack, child)
                    end
                end
            end
        end

        if scanned >= maxScanned then
            break
        end
    end

    table.sort(found, function(a, b)
        return string.lower(safePath(a)) < string.lower(safePath(b))
    end)

    State.RemoteCache = found
    return scanned
end

local function renderRemotes()
    clearRows(objectList)

    local query = string.lower(searchBox.Text)
    local shown = 0

    for _, remote in ipairs(State.RemoteCache) do
        if remote and remote.Parent then
            local searchable = string.lower(remote.Name .. " " .. remote.ClassName .. " " .. safePath(remote))
            if query == "" or string.find(searchable, query, 1, true) then
                addObjectButton(remote, 0, "Remote")
                shown = shown + 1
            end
        end
    end

    if shown == 0 then
        addListMessage(query == "" and "No replicated remotes found in the scanned roots." or "No matching remotes.")
    end

    footer.Text = "Remote inventory: " .. shown .. "  |  Read-only  |  No call interception"
    if State.SelectedRemote and State.SelectedRemote.Parent then
        showInstanceDetails(State.SelectedRemote, "Remote")
    else
        clearRows(detailsList)
        addDetail("Select a RemoteEvent or RemoteFunction.", COLORS.Muted, 42)
        addDetail("Remote calls are not captured automatically.", COLORS.Muted, 42)
    end
end

local function setTab(tabName)
    State.CurrentTab = tabName
    local isExplorer = tabName == "Explorer"

    explorerTab.BackgroundColor3 = isExplorer and COLORS.AccentSoft or COLORS.PanelAlt
    explorerTab.TextColor3 = isExplorer and COLORS.Text or COLORS.Muted
    spyTab.BackgroundColor3 = isExplorer and COLORS.PanelAlt or COLORS.AccentSoft
    spyTab.TextColor3 = isExplorer and COLORS.Muted or COLORS.Text
    serviceBar.Visible = isExplorer
    body.Position = isExplorer and UDim2.fromOffset(8, 146) or UDim2.fromOffset(8, 114)
    body.Size = isExplorer and UDim2.new(1, -16, 1, -174) or UDim2.new(1, -16, 1, -142)
    leftHeading.Text = isExplorer and "OBJECT TREE" or "REMOTE INVENTORY"
    detailsHeading.Text = isExplorer and "PROPERTIES" or "REMOTE DETAILS"
    searchBox.PlaceholderText = isExplorer and "Search objects..." or "Search remotes..."
    searchBox.Text = ""

    if isExplorer then
        renderExplorer()
    else
        scanRemotes()
        renderRemotes()
    end
end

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

connect(explorerTab.Activated, function()
    setTab("Explorer")
end)

connect(spyTab.Activated, function()
    setTab("Remote Spy")
end)

connect(searchBox:GetPropertyChangedSignal("Text"), function()
    if State.CurrentTab == "Explorer" then
        renderExplorer()
    else
        renderRemotes()
    end
end)

connect(refreshButton.Activated, function()
    if State.CurrentTab == "Explorer" then
        renderExplorer()
    else
        local count = scanRemotes()
        renderRemotes()
        footer.Text = "Remote inventory refreshed  |  Scanned nodes: " .. count
    end
end)

State.TrackRemote = function(remote, direction)
    if typeof(remote) ~= "Instance" then
        return false
    end

    local className = remote.ClassName
    if className ~= "RemoteEvent"
        and className ~= "RemoteFunction"
        and className ~= "UnreliableRemoteEvent" then
        return false
    end

    local entry = {
        Time = os.date("%H:%M:%S"),
        Name = remote.Name,
        Class = className,
        Path = safePath(remote),
        Direction = tostring(direction or "Unspecified"),
    }

    table.insert(State.Logs, 1, entry)
    while #State.Logs > State.MaxLogs do
        table.remove(State.Logs)
    end

    if State.CurrentTab == "Remote Spy"
        and State.SelectedRemote == remote
        and not State.Destroyed then
        showInstanceDetails(remote, "Remote")
    end

    return true
end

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

    if Shared[STATE_KEY] == State then
        Shared[STATE_KEY] = nil
    end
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

-- Dragging uses standard UserInputService only.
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

-- Initial state.
State.SelectedInstance = serviceObjects[State.SelectedService]
setTab("Explorer")

print("[USE] Unified Spy Explorer v" .. State.Version .. " loaded.")
print("[USE] Manual developer logger: state.TrackRemote(remote, direction)")
