--!nocheck
--[[
    ============================================================
    IPUY GD - Grow & Defend  v1.0.0
    Target: Fedora + Clockworks (Reach Wave 200)
    ============================================================
    Fitur:
      - Auto tanam seed di 8 bed, auto panen, auto jual
      - Auto craft & pasang turret di jalur monster
      - Auto start wave terus-menerus
      - Auto klaim UGC Fedora saat HighestWave >= 200
      - Anti AFK, tanpa teleport (aman dari anti-cheat)
    ============================================================
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local LP = Players.LocalPlayer
local RS = game:GetService("ReplicatedStorage")
local Remotes = RS:WaitForChild("Remotes")

local VERSION = "1.0.1"
local CONFIG = {
    ToggleKey = Enum.KeyCode.RightShift,
    PollSeconds = 3,
    SeedName = "Carrot",
    SeedCost = 10,
    TurretId = "Carrot",
    TurretCost = 2,
    MaxTurrets = 12,
    UGC_SLOT = 3,
    UGC_WAVE = 200,
    SettingsFile = "IPUY/IPUY_GD_settings.json",
}

local genv = (type(getgenv) == "function" and getgenv()) or _G
if genv.__GDStop then
    pcall(genv.__GDStop)
end

local C = {
    bg = Color3.fromRGB(16, 17, 22),
    panel = Color3.fromRGB(27, 29, 37),
    panel2 = Color3.fromRGB(23, 25, 32),
    track = Color3.fromRGB(42, 45, 56),
    accent = Color3.fromRGB(86, 132, 255),
    accent2 = Color3.fromRGB(150, 92, 255),
    text = Color3.fromRGB(240, 242, 250),
    muted = Color3.fromRGB(148, 154, 172),
    ok = Color3.fromRGB(74, 214, 132),
    danger = Color3.fromRGB(255, 110, 110),
}

local S = { autoFarm = false, autoClaim = true }
local ui = {}
local conns = {}
local state = nil
local farmRunning = false
local claimedUgc = false
local tutorialFixed = false
local toastToken = 0

local function track(c)
    table.insert(conns, c)
    return c
end

local function new(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props or {}) do
        inst[k] = v
    end
    if parent then
        inst.Parent = parent
    end
    return inst
end

local function corner(o, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = o
end

local function notify(msg)
    if not ui.toast then
        return
    end
    toastToken += 1
    local token = toastToken
    ui.toast.Text = tostring(msg)
    ui.toast.Visible = true
    task.delay(3, function()
        if token == toastToken and ui.toast then
            ui.toast.Visible = false
        end
    end)
end

local function saveSettings()
    pcall(function()
        if type(writefile) ~= "function" then
            return
        end
        pcall(function()
            makefolder("IPUY")
        end)
        writefile(CONFIG.SettingsFile, game:GetService("HttpService"):JSONEncode(S))
    end)
end

local function loadSettings()
    pcall(function()
        if type(isfile) == "function" and isfile(CONFIG.SettingsFile) then
            local data = game:GetService("HttpService"):JSONDecode(readfile(CONFIG.SettingsFile))
            if type(data) == "table" then
                if type(data.autoClaim) == "boolean" then
                    S.autoClaim = data.autoClaim
                end
            end
        end
    end)
    S.autoFarm = false
end

loadSettings()

-- ============================================================
-- Remotes
-- ============================================================
local function invoke(name, ...)
    local f = Remotes:FindFirstChild(name)
    if not f then
        return false, "remote tidak ada"
    end
    return pcall(function(...)
        return f:InvokeServer(...)
    end, ...)
end

local function getState()
    local ok, st = invoke("GetState")
    if ok and type(st) == "table" then
        return st
    end
    return nil
end

local function getPlot()
    local name = state and state.PlotName
    local world = workspace:FindFirstChild("World")
    local plots = world and world:FindFirstChild("PlayerPlots")
    return name and plots and plots:FindFirstChild(name) or nil
end

local function getHRP()
    local char = LP.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function walkTo(pos, timeout)
    local hrp = getHRP()
    local char = hrp and hrp.Parent
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hrp or not hum then
        return false
    end
    hum:MoveTo(pos)
    local t0 = os.clock()
    while os.clock() - t0 < (timeout or 12) do
        if (hrp.Position - pos).Magnitude < 4 then
            break
        end
        task.wait(0.2)
    end
    hum:MoveTo(hrp.Position)
    task.wait(0.15)
    return (hrp.Position - pos).Magnitude < 6
end

local function setStatus(msg, color)
    if ui.status then
        ui.status.Text = tostring(msg)
        ui.status.TextColor3 = color or C.muted
    end
end

-- ============================================================
-- Grow & Defend logic
-- ============================================================
local function getBeds()
    local plot = getPlot()
    local f = plot and plot:FindFirstChild("FarmingZone")
    local beds = f and f:FindFirstChild("PlantingBeds")
    return beds and beds:GetChildren() or {}
end

local function getPlants()
    local plot = getPlot()
    local f = plot and plot:FindFirstChild("Plants")
    return f and f:GetChildren() or {}
end

local function bedOccupied(bed)
    local p = bed:GetPivot().Position
    for _, plant in ipairs(getPlants()) do
        if (plant:GetPivot().Position - p).Magnitude < 8 then
            return true
        end
    end
    return false
end

local function plantSeed(bed)
    local plot = getPlot()
    local origin = plot and plot:FindFirstChild("PlotOrigin")
    if not origin then
        return false
    end
    local p = bed:GetPivot().Position
    local o = origin.Position
    local x = p.X - o.X
    local z = o.Z - p.Z
    local bedId = tonumber(bed:GetAttribute("BedId")) or 1
    walkTo(p + Vector3.new(5, 0, 0), 10)
    local ok, res = invoke("PlantSeed", CONFIG.SeedName, bedId, x, z)
    if ok and res then
        return true
    end
    -- coba seed lain dari shop
    if state and state.Shop and type(state.Shop.Items) == "table" then
        for seed, stock in pairs(state.Shop.Items) do
            if tonumber(stock) and tonumber(stock) > 0 and seed ~= CONFIG.SeedName then
                local ok2, res2 = invoke("PlantSeed", seed, bedId, x, z)
                if ok2 and res2 then
                    return true
                end
            end
        end
    end
    return false
end

local function harvestPlants()
    local now = workspace:GetServerTimeNow()
    local done = 0
    for _, plant in ipairs(getPlants()) do
        local readyAt = tonumber(plant:GetAttribute("ReadyAt")) or 0
        if readyAt <= now then
            local p = plant:GetPivot().Position
            walkTo(p + Vector3.new(4, 0, 0), 10)
            local prompt = plant:FindFirstChild("HarvestPrompt", true)
            if prompt then
                pcall(function()
                    fireproximityprompt(prompt)
                end)
                done += 1
                task.wait(0.2)
            end
        end
    end
    return done
end

local function sellAll()
    local ok, res = invoke("SellAll")
    return ok and res
end

local function turretSpots()
    local plot = getPlot()
    local path = plot and plot:FindFirstChild("ActivePath")
    local layout = path and path:GetChildren()[1]
    local spots = {}
    if layout then
        for _, d in ipairs(layout:GetDescendants()) do
            if d:IsA("BasePart") and #spots < 40 then
                table.insert(spots, d.Position)
            end
        end
    end
    return spots
end

local function placeTurrets()
    local plot = getPlot()
    local turrets = plot and plot:FindFirstChild("Turrets")
    if not turrets then
        return 0
    end
    local count = #turrets:GetChildren()
    if count >= CONFIG.MaxTurrets then
        return 0
    end
    if not state or (tonumber(state.Coins) or 0) < CONFIG.TurretCost then
        return 0
    end
    local spots = turretSpots()
    if #spots == 0 then
        return 0
    end
    local placed = 0
    for i = 1, math.min(3, #spots) do
        local pos = spots[((count + i - 1) % #spots) + 1]
        local offset = (i % 2 == 0) and Vector3.new(8, 0, 0) or Vector3.new(-8, 0, 0)
        local ok, res = invoke("CraftTurret", CONFIG.TurretId)
        if ok and res then
            local ok2, res2 = invoke("PlaceTurret", CONFIG.TurretId, pos.X + offset.X, pos.Z + offset.Z, 0)
            if ok2 and res2 then
                placed += 1
                break
            end
        else
            break
        end
        task.wait(0.3)
    end
    return placed
end

local function startWave()
    if state and state.Wave and state.Wave.Phase == "Idle" then
        invoke("StartWave")
        return true
    end
    return false
end

local function claimUgc()
    if claimedUgc then
        return
    end
    local highest = tonumber(state and state.HighestWave) or 0
    if highest < CONFIG.UGC_WAVE then
        return
    end
    claimedUgc = true
    pcall(function()
        Remotes.PromptPurchase:FireServer("Ugc:" .. tostring(CONFIG.UGC_SLOT))
    end)
    notify("Fedora + Clockworks: prompt klaim dibuka (klik Get)")
end

local function refreshUI()
    if not ui.panel or not state then
        return
    end
    local highest = tonumber(state.HighestWave) or 0
    local wave = state.Wave and tonumber(state.Wave.Number) or 0
    local phase = state.Wave and tostring(state.Wave.Phase) or "-"
    ui.wave.Text = string.format("Wave: %d  (tertinggi %d/200)", wave, highest)
    ui.wave.TextColor3 = highest >= CONFIG.UGC_WAVE and C.ok or C.text
    ui.coins.Text = "Coins: " .. tostring(state.Coins or 0)
    ui.plants.Text = "Tanaman: " .. tostring(#getPlants()) .. "  •  Phase: " .. phase
    if highest >= CONFIG.UGC_WAVE then
        ui.ugc.Text = "Fedora: SIAP DIKLAIM"
        ui.ugc.TextColor3 = C.ok
    else
        ui.ugc.Text = string.format("Fedora: Wave %d/200", highest)
        ui.ugc.TextColor3 = C.muted
    end
end

local function farmTick()
    state = getState() or state
    if not state then
        setStatus("GetState gagal", C.danger)
        return
    end
    refreshUI()

    if state.Crops and #state.Crops > 0 then
        sellAll()
        task.wait(0.3)
        state = getState() or state
    end

    local harvested = harvestPlants()
    if harvested > 0 then
        setStatus("Panen " .. harvested .. " tanaman")
        sellAll()
        task.wait(0.4)
        state = getState() or state
    end

    local beds = getBeds()
    local planted = 0
    for _, bed in ipairs(beds) do
        if not bedOccupied(bed) then
            if (tonumber(state.Coins) or 0) >= CONFIG.SeedCost then
                local ok = invoke("BuySeed", CONFIG.SeedName, 1)
                if ok then
                    task.wait(0.3)
                    if plantSeed(bed) then
                        planted += 1
                    end
                    task.wait(0.3)
                end
            end
        end
    end
    if planted > 0 then
        setStatus("Tanam " .. planted .. " bed", C.ok)
        state = getState() or state
    end

    local placed = placeTurrets()
    if placed > 0 then
        setStatus("Pasang turret", C.ok)
    end

    claimUgc()

    if state.Wave and state.Wave.Phase == "Idle" then
        startWave()
        setStatus("Start wave...", C.ok)
    end
end

local function startFarm()
    if farmRunning then
        return
    end
    farmRunning = true
    task.spawn(function()
        while farmRunning and S.autoFarm do
            local ok, err = pcall(farmTick)
            if not ok then
                setStatus("Error: " .. tostring(err), C.danger)
                task.wait(1)
            end
            task.wait(CONFIG.PollSeconds)
        end
        farmRunning = false
        if not S.autoFarm then
            setStatus("Auto farm nonaktif")
        end
    end)
end

local function stopFarm()
    farmRunning = false
end

-- ============================================================
-- GUI
-- ============================================================
local function buildSwitch(parent, value, onChange)
    local sw = new("Frame", {
        Size = UDim2.fromOffset(46, 24),
        Position = UDim2.new(1, -46, 0.5, -12),
        BackgroundColor3 = value and C.accent or C.track,
        BorderSizePixel = 0,
        ZIndex = 23,
    }, parent)
    corner(sw, 12)
    local knob = new("Frame", {
        Size = UDim2.fromOffset(18, 18),
        AnchorPoint = Vector2.new(0, 0.5),
        Position = value and UDim2.new(1, -21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 24,
    }, sw)
    corner(knob, 9)
    local stateVal = value
    local function apply(on, animate)
        stateVal = on
        if animate then
            TweenService:Create(knob, TweenInfo.new(0.16), {
                Position = on and UDim2.new(1, -21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
            }):Play()
            TweenService:Create(sw, TweenInfo.new(0.16), {
                BackgroundColor3 = on and C.accent or C.track,
            }):Play()
        end
    end
    local hit = new("TextButton", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 25,
    }, parent)
    track(hit.MouseButton1Click:Connect(function()
        stateVal = not stateVal
        apply(stateVal, true)
        if onChange then
            onChange(stateVal)
        end
    end))
    return apply
end

local function buildGUI()
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local gui = Instance.new("ScreenGui")
    gui.Name = "IPUYGD"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 997
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    pcall(function()
        if type(protect_gui) == "function" then
            protect_gui(gui)
        end
    end)
    local parentGui
    do
        local ok, hui = pcall(function()
            if type(gethui) == "function" then
                return gethui()
            end
            return game:GetService("CoreGui")
        end)
        parentGui = (ok and hui) or LP:WaitForChild("PlayerGui")
    end
    gui.Parent = parentGui

    local fab = new("TextButton", {
        Size = UDim2.fromOffset(44, 44),
        Position = UDim2.new(1, -164, 0, 12),
        BackgroundColor3 = C.accent,
        Text = "G",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 18,
        AutoButtonColor = false,
        ZIndex = 50,
    }, gui)
    corner(fab, 22)

    local panel = new("Frame", {
        Name = "Panel",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.fromOffset(310, 350),
        BackgroundColor3 = C.bg,
        BorderSizePixel = 0,
        Active = true,
        ClipsDescendants = true,
        ZIndex = 20,
    }, gui)
    corner(panel, 12)
    local uiScale = Instance.new("UIScale")
    uiScale.Parent = panel
    local function applyScale()
        local cam = workspace.CurrentCamera
        local size = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local s = math.min(size.X / 440, size.Y / 640, 1)
        uiScale.Scale = math.clamp(s, 0.85, 1)
    end
    applyScale()
    track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(applyScale))
    if workspace.CurrentCamera then
        track(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale))
    end

    local header = new("Frame", {
        Size = UDim2.new(1, 0, 0, 44),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 21,
    }, panel)

    new("TextLabel", {
        Size = UDim2.new(1, -60, 0, 18),
        Position = UDim2.fromOffset(12, 6),
        BackgroundTransparency = 1,
        Text = "IPUY GD  v" .. VERSION,
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)
    new("TextLabel", {
        Size = UDim2.new(1, -60, 0, 14),
        Position = UDim2.fromOffset(12, 24),
        BackgroundTransparency = 1,
        Text = "grow & defend • fedora + clockworks",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)

    local close = new("TextButton", {
        Size = UDim2.fromOffset(26, 26),
        Position = UDim2.new(1, -38, 0, 9),
        BackgroundColor3 = C.panel,
        Text = "X",
        TextColor3 = C.muted,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        AutoButtonColor = false,
        ZIndex = 22,
    }, header)
    corner(close, 8)
    close.MouseButton1Click:Connect(function()
        panel.Visible = false
    end)

    local card = new("Frame", {
        Size = UDim2.new(1, -24, 0, 88),
        Position = UDim2.fromOffset(12, 50),
        BackgroundColor3 = C.panel,
        BorderSizePixel = 0,
        ZIndex = 21,
    }, panel)
    corner(card, 9)
    ui.wave = new("TextLabel", {
        Size = UDim2.new(1, -16, 0, 18),
        Position = UDim2.fromOffset(8, 8),
        BackgroundTransparency = 1,
        Text = "Wave: -",
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, card)
    ui.coins = new("TextLabel", {
        Size = UDim2.new(1, -16, 0, 16),
        Position = UDim2.fromOffset(8, 28),
        BackgroundTransparency = 1,
        Text = "Coins: -",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, card)
    ui.plants = new("TextLabel", {
        Size = UDim2.new(1, -16, 0, 16),
        Position = UDim2.fromOffset(8, 46),
        BackgroundTransparency = 1,
        Text = "Tanaman: -",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, card)
    ui.ugc = new("TextLabel", {
        Size = UDim2.new(1, -16, 0, 16),
        Position = UDim2.fromOffset(8, 64),
        BackgroundTransparency = 1,
        Text = "Fedora: -",
        TextColor3 = C.muted,
        Font = Enum.Font.GothamBold,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, card)

    local farmCard = new("Frame", {
        Size = UDim2.new(1, -24, 0, 44),
        Position = UDim2.fromOffset(12, 146),
        BackgroundColor3 = C.panel,
        BorderSizePixel = 0,
        ZIndex = 21,
    }, panel)
    corner(farmCard, 9)
    new("TextLabel", {
        Size = UDim2.new(1, -60, 0, 16),
        Position = UDim2.fromOffset(8, 6),
        BackgroundTransparency = 1,
        Text = "Auto farm (tanam/panen/jual/wave)",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, farmCard)
    ui.status = new("TextLabel", {
        Size = UDim2.new(1, -60, 0, 14),
        Position = UDim2.fromOffset(8, 24),
        BackgroundTransparency = 1,
        Text = "Idle",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 23,
    }, farmCard)
    ui.farmSwitch = buildSwitch(farmCard, S.autoFarm, function(on)
        S.autoFarm = on
        saveSettings()
        if on then
            startFarm()
        else
            stopFarm()
        end
    end)
    ui.farmSwitch(S.autoFarm)

    local claimBtn = new("TextButton", {
        Size = UDim2.new(1, -24, 0, 34),
        Position = UDim2.fromOffset(12, 198),
        BackgroundColor3 = C.ok,
        Text = "Klaim Fedora + Clockworks",
        TextColor3 = Color3.fromRGB(10, 30, 20),
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        AutoButtonColor = false,
        ZIndex = 22,
    }, panel)
    corner(claimBtn, 8)
    claimBtn.MouseButton1Click:Connect(function()
        state = getState() or state
        local highest = tonumber(state and state.HighestWave) or 0
        if highest < CONFIG.UGC_WAVE then
            notify(string.format("Belum bisa: wave %d/200", highest))
            return
        end
        claimedUgc = false
        claimUgc()
    end)

    local refreshBtn = new("TextButton", {
        Size = UDim2.new(1, -24, 0, 28),
        Position = UDim2.fromOffset(12, 240),
        BackgroundColor3 = C.panel,
        Text = "Refresh",
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        AutoButtonColor = false,
        ZIndex = 22,
    }, panel)
    corner(refreshBtn, 7)
    refreshBtn.MouseButton1Click:Connect(function()
        state = getState() or state
        refreshUI()
        notify("Data diperbarui")
    end)

    local tutBtn = new("TextButton", {
        Size = UDim2.new(1, -24, 0, 28),
        Position = UDim2.fromOffset(12, 274),
        BackgroundColor3 = C.accent2,
        Text = "Selesaikan Tutorial",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        AutoButtonColor = false,
        ZIndex = 22,
    }, panel)
    corner(tutBtn, 7)
    tutBtn.MouseButton1Click:Connect(function()
        pcall(function()
            Remotes.SetTutorialStep:FireServer(15)
        end)
        tutorialFixed = true
        notify("Tutorial diselesaikan")
    end)

    ui.toast = new("TextLabel", {
        Size = UDim2.new(1, -24, 0, 26),
        Position = UDim2.new(0, 12, 1, -34),
        BackgroundColor3 = C.panel2,
        Text = "",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        Visible = false,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 30,
    }, panel)
    corner(ui.toast, 7)

    fab.MouseButton1Click:Connect(function()
        panel.Visible = not panel.Visible
    end)

    -- drag
    local dragging, dragStart, startPos
    header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = panel.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    track(UserInputService.InputChanged:Connect(function(input)
        if not dragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local d = input.Position - dragStart
            local size = panel.AbsoluteSize
            local limitX = math.max(vp.X / 2 - size.X / 2, 0)
            local limitY = math.max(vp.Y / 2 - size.Y / 2, 0)
            panel.Position = UDim2.new(
                0.5,
                math.clamp(startPos.X.Offset + d.X, -limitX, limitX),
                0.5,
                math.clamp(startPos.Y.Offset + d.Y, -limitY, limitY)
            )
        end
    end))

    ui.panel = panel
    ui.fab = fab
    return gui
end

-- ============================================================
-- Start
-- ============================================================
local oldParent
do
    local ok, hui = pcall(function()
        if type(gethui) == "function" then
            return gethui()
        end
        return game:GetService("CoreGui")
    end)
    oldParent = (ok and hui) or LP:FindFirstChild("PlayerGui")
end
if oldParent then
    for _, name in ipairs({ "IPUYGD" }) do
        local old = oldParent:FindFirstChild(name)
        if old then
            pcall(function()
                old:Destroy()
            end)
        end
    end
end

ui.gui = buildGUI()

track(UserInputService.InputBegan:Connect(function(input, gp)
    if gp then
        return
    end
    if input.KeyCode == CONFIG.ToggleKey then
        if ui.panel then
            ui.panel.Visible = not ui.panel.Visible
        end
    end
end))

-- anti afk
local function antiAfkPulse()
    pcall(function()
        local VIM = game:GetService("VirtualInputManager")
        local key = (os.time() % 2 == 0) and Enum.KeyCode.Z or Enum.KeyCode.X
        VIM:SendKeyEvent(true, key, false, game)
        task.wait(0.05)
        VIM:SendKeyEvent(false, key, false, game)
    end)
end

track(LP.Idled:Connect(function()
    antiAfkPulse()
end))

task.spawn(function()
    while genv.__GDRun do
        task.wait(12)
        antiAfkPulse()
    end
end)

-- state poll
task.spawn(function()
    while genv.__GDRun do
        state = getState() or state
        if state and not tutorialFixed and (tonumber(state.TutorialStep) or 0) < 15 then
            tutorialFixed = true
            pcall(function()
                Remotes.SetTutorialStep:FireServer(15)
            end)
            notify("Tutorial diselesaikan")
        end
        if ui.panel then
            pcall(refreshUI)
        end
        task.wait(CONFIG.PollSeconds)
    end
end)

genv.__GDRun = true

genv.__GDStop = function()
    genv.__GDRun = false
    farmRunning = false
    for _, c in ipairs(conns) do
        pcall(function()
            c:Disconnect()
        end)
    end
    conns = {}
    if ui.gui then
        pcall(function()
            ui.gui:Destroy()
        end)
        ui.gui = nil
    end
end

genv.__GD = {
    state = function()
        return state
    end,
    version = VERSION,
    startFarm = startFarm,
    stopFarm = stopFarm,
    setAutoFarm = function(on)
        S.autoFarm = on and true or false
        saveSettings()
        if S.autoFarm then
            startFarm()
        else
            stopFarm()
        end
        if ui.farmSwitch then
            ui.farmSwitch(S.autoFarm)
        end
    end,
    claim = claimUgc,
    settings = S,
}

notify("v" .. VERSION .. " aktif - target Fedora Wave " .. CONFIG.UGC_WAVE)
