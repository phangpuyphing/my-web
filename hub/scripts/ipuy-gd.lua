--!nocheck
--[[
    ============================================================
    IPUY GD - Grow & Defend  v1.1.0
    Target: Fedora + Clockworks (Reach Wave 200)
    ============================================================
    Fitur:
      - Auto tanam seed di 8 bed (koordinat plot yang benar)
      - Auto panen (cek Ripe) + auto jual / simpan sesuai kebutuhan
      - Auto craft turret + pasang di sisi jalur monster (pakai ID turret)
      - Auto start wave setelah ada turret terpasang
      - Auto klaim milestone wave + UGC Fedora saat HighestWave >= 200
      - Auto selesaikan tutorial (bertahap, tanpa skip reward)
      - Anti AFK, tanpa teleport (aman dari anti-cheat)
    ============================================================
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")

local LP = Players.LocalPlayer
local RS = game:GetService("ReplicatedStorage")
local Remotes = RS:WaitForChild("Remotes")

local VERSION = "1.1.2"
local CONFIG = {
    ToggleKey = Enum.KeyCode.RightShift,
    PollSeconds = 2,
    SeedName = "Carrot",
    TurretId = "Carrot",
    MaxBeds = 8,
    MaxPlaced = 20,
    UGC_SLOT = 3,
    UGC_WAVE = 200,
    UGC_ASSET = 103750774123836,
    UGC_LINK = "https://www.roblox.com/catalog/103750774123836",
    UGC_THUMB = "https://tr.rbxcdn.com/180DAY-07f854137c05b201cc60a7c29326976c/420/420/HairAccessory/Png/noFilter",
    SettingsFile = "IPUY/IPUY_GD_settings.json",
    SeedPrice = 10,
    SeedBuyBatch = 5,
    CheapTurrets = 3,
    CheapCost = 2,
    FullCost = 25,
    PathX = 212,
}

-- Titik pasang turret (world). Jalur monster di x ~= 212, jadi pakai sisi kiri/kanan.
CONFIG.TurretSpots = {}
for _, x in ipairs({ 190, 198, 226, 234 }) do
    for _, z in ipairs({ -48, -36, -24, -12, 0, 12, 24, 36, 48 }) do
        table.insert(CONFIG.TurretSpots, Vector3.new(x, 0.45, z))
    end
end

local genv = (type(getgenv) == "function" and getgenv()) or _G
if type(genv.__GDStop) == "function" then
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
    warn = Color3.fromRGB(255, 196, 87),
}

local S = {
    autoFarm = false,
    autoClaim = true,
    autoTutorial = true,
}

local ui = {}
local conns = {}
local state = nil
local plot = nil
local plotName = nil
local humanoid = nil
local hrp = nil
local farmRunning = false
local farmToken = 0
local toastToken = 0
local claimedUgc = false
local ugcStock = nil
local ugcStockAt = 0
local ugcOwned = false
local ugcOwnedAt = 0
local claimedWave = 0
local lastWaveStart = 0
local lastPhase = "Idle"
local lastHighest = 0
local failStreak = 0
local lastFailPlaced = 0
local soldAny = false
local turretCfg = nil
local badSpots = {}
local spotFails = {}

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

local function snap2(v)
    return math.floor(v / 2 + 0.5) * 2
end

local function notify(msg)
    if not ui.toast then
        return
    end
    toastToken += 1
    local token = toastToken
    ui.toast.Text = tostring(msg)
    ui.toast.Visible = true
    task.delay(3.2, function()
        if token == toastToken and ui.toast then
            ui.toast.Visible = false
        end
    end)
end

local function copyToClipboard(text, label)
    local ok = pcall(function()
        if type(setclipboard) == "function" then
            setclipboard(text)
        elseif type(toclipboard) == "function" then
            toclipboard(text)
        else
            error("clipboard tidak tersedia")
        end
    end)
    if ok then
        notify((label or "Teks") .. " disalin: " .. tostring(text))
    else
        notify("Clipboard tidak tersedia: " .. tostring(text))
    end
end

local function saveSettings()
    pcall(function()
        if type(writefile) ~= "function" then
            return
        end
        pcall(function()
            makefolder("IPUY")
        end)
        writefile(CONFIG.SettingsFile, HttpService:JSONEncode({ autoClaim = S.autoClaim, autoTutorial = S.autoTutorial }))
    end)
end

local function loadSettings()
    pcall(function()
        if type(isfile) == "function" and isfile(CONFIG.SettingsFile) then
            local data = HttpService:JSONDecode(readfile(CONFIG.SettingsFile))
            if type(data) == "table" then
                if type(data.autoClaim) == "boolean" then
                    S.autoClaim = data.autoClaim
                end
                if type(data.autoTutorial) == "boolean" then
                    S.autoTutorial = data.autoTutorial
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
    local args = table.pack(...)
    return pcall(function()
        return f:InvokeServer(table.unpack(args, 1, args.n))
    end)
end

local function fire(name, ...)
    local f = Remotes:FindFirstChild(name)
    if not f then
        return false
    end
    local args = table.pack(...)
    return pcall(function()
        f:FireServer(table.unpack(args, 1, args.n))
    end)
end

local function getState()
    local ok, st = invoke("GetState")
    if ok and type(st) == "table" then
        return st
    end
    return nil
end

local function refreshPlot()
    local name = state and state.PlotName
    if not name then
        plot = nil
        plotName = nil
        return nil
    end
    if plot and plotName == name and plot.Parent then
        return plot
    end
    local world = workspace:FindFirstChild("World")
    local plots = world and world:FindFirstChild("PlayerPlots")
    plot = plots and plots:FindFirstChild(name) or nil
    plotName = plot and name or nil
    return plot
end

local function bindCharacter()
    local char = LP.Character
    if not char then
        humanoid = nil
        hrp = nil
        return
    end
    humanoid = char:FindFirstChildOfClass("Humanoid")
    hrp = char:FindFirstChild("HumanoidRootPart")
end

bindCharacter()
track(LP.CharacterAdded:Connect(function()
    task.wait(0.5)
    bindCharacter()
end))

local function walkTo(pos, timeout)
    if not humanoid or not hrp or not humanoid.Parent then
        bindCharacter()
    end
    if not humanoid or not hrp then
        return false
    end
    local t0 = os.clock()
    local limit = timeout or 15
    while os.clock() - t0 < limit do
        if not hrp.Parent or not humanoid.Parent then
            return false
        end
        if (hrp.Position - pos).Magnitude < 4 then
            break
        end
        pcall(function()
            humanoid:MoveTo(pos)
        end)
        task.wait(0.45)
    end
    pcall(function()
        humanoid:MoveTo(hrp.Position)
    end)
    task.wait(0.15)
    return (hrp.Position - pos).Magnitude < 7
end

local function setStatus(msg, color)
    if ui.status then
        ui.status.Text = tostring(msg)
        ui.status.TextColor3 = color or C.muted
    end
end

-- ============================================================
-- Data helpers
-- ============================================================
local function getTurretsConfig()
    if turretCfg then
        return turretCfg
    end
    local ok, cfg = pcall(function()
        return require(RS.Config.Turrets)
    end)
    if ok and type(cfg) == "table" then
        turretCfg = cfg
    end
    return turretCfg
end

local cropsCfg = nil
local function getCropsConfig()
    if cropsCfg then
        return cropsCfg
    end
    local ok, cfg = pcall(function()
        return require(RS.Config.Crops)
    end)
    if ok and type(cfg) == "table" then
        cropsCfg = cfg
    end
    return cropsCfg
end

local function seedStock(name)
    local shop = state and state.Shop and state.Shop.Items
    local n = shop and tonumber(shop[name])
    return n or 0
end

local function ownedSeeds()
    local list = {}
    for name, count in pairs((state and state.Seeds) or {}) do
        local n = tonumber(count) or 0
        if n > 0 then
            list[#list + 1] = { name = name, count = n }
        end
    end
    table.sort(list, function(a, b)
        if a.name == CONFIG.SeedName then
            return true
        end
        if b.name == CONFIG.SeedName then
            return false
        end
        return a.count > b.count
    end)
    return list
end

local function chooseSeed()
    local coins = tonumber(state and state.Coins) or 0
    local shop = state and state.Shop and state.Shop.Items
    if not shop then
        return nil, 0
    end
    local best, bestPrice = nil, math.huge
    for name, stock in pairs(shop) do
        local n = tonumber(stock) or 0
        if n > 0 then
            local item = getCropsConfig() and getCropsConfig().Items and getCropsConfig().Items[name]
            local price = (item and tonumber(item.SeedPrice)) or 10
            if price <= coins and price < bestPrice then
                best, bestPrice = name, price
            end
        end
    end
    return best, bestPrice
end

local function getBeds()
    local p = refreshPlot()
    local f = p and p:FindFirstChild("FarmingZone")
    local beds = f and f:FindFirstChild("PlantingBeds")
    return beds and beds:GetChildren() or {}
end

local function getPlants()
    local p = refreshPlot()
    local f = p and p:FindFirstChild("Plants")
    return f and f:GetChildren() or {}
end

local function countPlaced()
    local p = refreshPlot()
    local f = p and p:FindFirstChild("Turrets")
    return f and #f:GetChildren() or 0
end

local function countUnplaced()
    local n = 0
    for _, t in ipairs((state and state.Turrets) or {}) do
        if t.TurretId == CONFIG.TurretId and t.X == nil then
            n += 1
        end
    end
    return n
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

local function isRipe(plant)
    if tonumber(plant:GetAttribute("Ripe")) == 1 then
        return true
    end
    local readyAt = tonumber(plant:GetAttribute("ReadyAt")) or 0
    return readyAt > 0 and readyAt <= workspace:GetServerTimeNow()
end

local function craftCost()
    local cfg = getTurretsConfig()
    local crafted = (state and state.Crafted and tonumber(state.Crafted[CONFIG.TurretId])) or 0
    local starter = cfg and cfg.Starter
    if starter and starter.TurretId == CONFIG.TurretId and crafted < (tonumber(starter.Count) or 0) then
        return tonumber(starter.Cost) or CONFIG.CheapCost
    end
    local item = cfg and cfg.Items and cfg.Items[CONFIG.TurretId]
    return (item and tonumber(item.CraftCost)) or CONFIG.FullCost
end

local function reserveTarget()
    local crafted = (state and state.Crafted and tonumber(state.Crafted[CONFIG.TurretId])) or 0
    if crafted < CONFIG.CheapTurrets then
        return CONFIG.CheapCost
    end
    local coins = tonumber(state and state.Coins) or 0
    local seeds = tonumber(state and state.Seeds and state.Seeds[CONFIG.SeedName]) or 0
    if coins < CONFIG.SeedPrice and seeds == 0 then
        return 0
    end
    if countPlaced() < CONFIG.MaxPlaced then
        return CONFIG.FullCost
    end
    return 0
end

-- ============================================================
-- Actions
-- ============================================================
local function plantBed(bed, seedName)
    local p = refreshPlot()
    local origin = p and p:FindFirstChild("PlotOrigin")
    if not origin then
        return false
    end
    local soil = bed:FindFirstChild("Soil") or bed
    local pos = soil.Position
    if not walkTo(pos + Vector3.new(6, 0, 0), 15) then
        return false
    end
    local lp = origin.CFrame:PointToObjectSpace(pos)
    local bedId = tonumber(bed:GetAttribute("BedId")) or 1
    local ok, res = invoke("PlantSeed", seedName or CONFIG.SeedName, bedId, snap2(lp.X), snap2(lp.Z))
    return ok and res == true
end

local function harvestAll()
    local count = 0
    for _, plant in ipairs(getPlants()) do
        if isRipe(plant) then
            local pos = plant:GetPivot().Position
            if walkTo(pos + Vector3.new(4, 0, 0), 12) then
                local prompt = plant:FindFirstChild("HarvestPrompt", true)
                if prompt and prompt.Enabled then
                    pcall(function()
                        fireproximityprompt(prompt)
                    end)
                    count += 1
                    task.wait(0.35)
                end
            end
        end
    end
    return count
end

local function sellCrop(name, qty)
    qty = math.floor(tonumber(qty) or 0)
    if qty <= 0 then
        return false
    end
    local ok, res = invoke("SellCrop", name, qty)
    if ok and res then
        soldAny = true
    end
    return ok and res == true
end

local function craftTurret()
    local ok, res = invoke("CraftTurret", CONFIG.TurretId)
    return ok and res == true
end

local function placeOne(turret)
    if state and state.Wave and tostring(state.Wave.Phase) ~= "Idle" then
        return false
    end
    local p = refreshPlot()
    local origin = p and p:FindFirstChild("PlotOrigin")
    if not origin then
        return false
    end
    local used = {}
    local folder = p and p:FindFirstChild("Turrets")
    if folder then
        for _, part in ipairs(folder:GetChildren()) do
            used[#used + 1] = part:GetPivot().Position
        end
    end
    local attempts = 0
    for index, spot in ipairs(CONFIG.TurretSpots) do
        if attempts >= 4 then
            break
        end
        if not badSpots[index] then
            local free = true
            for _, u in ipairs(used) do
                if (u - spot).Magnitude < 6 then
                    free = false
                    break
                end
            end
            if free then
                attempts += 1
                if walkTo(spot + Vector3.new(0, 0, 5), 20) then
                    local lp = origin.CFrame:PointToObjectSpace(spot)
                    local ok, res = invoke("PlaceTurret", turret.Id, snap2(lp.X), snap2(lp.Z), 0)
                    if ok and res == true then
                        return true
                    end
                    spotFails[index] = (spotFails[index] or 0) + 1
                    if spotFails[index] >= 2 then
                        badSpots[index] = true
                    end
                end
            end
        end
    end
    return false
end

local function feedTurrets(amount)
    local lowest = nil
    for _, t in ipairs((state and state.Turrets) or {}) do
        if t.X ~= nil and (tonumber(t.Level) or 1) < 5 then
            if not lowest or (tonumber(t.Level) or 1) < (tonumber(lowest.Level) or 1) then
                lowest = t
            end
        end
    end
    if lowest then
        invoke("DepositTurret", lowest.Id, math.max(1, math.floor(amount or 1)))
    end
end

local function claimMilestones()
    if not state or not S.autoClaim then
        return
    end
    local highest = tonumber(state.HighestWave) or 0
    if highest > claimedWave then
        local ok, res = invoke("ClaimMilestone", highest)
        if ok then
            claimedWave = highest
        end
    end
end

local function refreshUgcStock()
    if os.clock() - ugcStockAt < 30 then
        return ugcStock
    end
    ugcStockAt = os.clock()
    local ok, info = pcall(function()
        return MarketplaceService:GetProductInfo(CONFIG.UGC_ASSET, Enum.InfoType.Asset)
    end)
    if ok and type(info) == "table" then
        local remaining = tonumber(info.Remaining)
        local details = info.CollectiblesItemDetails
        local total = (details and tonumber(details.TotalQuantity)) or remaining
        if remaining then
            ugcStock = { remaining = remaining, total = total or remaining }
        end
    end
    return ugcStock
end

local function refreshUgcOwned()
    if os.clock() - ugcOwnedAt < 60 then
        return ugcOwned
    end
    ugcOwnedAt = os.clock()
    local ok, owned = pcall(function()
        return MarketplaceService:PlayerOwnsAsset(LP, CONFIG.UGC_ASSET)
    end)
    if ok then
        ugcOwned = owned == true
    end
    return ugcOwned
end

local function claimUgc(force)
    if claimedUgc then
        return
    end
    if not force and not S.autoClaim then
        return
    end
    if refreshUgcOwned() then
        notify("Fedora sudah kamu miliki")
        return
    end
    local highest = tonumber(state and state.HighestWave) or 0
    if highest < CONFIG.UGC_WAVE then
        return
    end
    claimedUgc = true
    fire("PromptPurchase", "Ugc:" .. tostring(CONFIG.UGC_SLOT))
    notify("Fedora + Clockworks: prompt klaim dibuka (klik Get)")
end

local function startWave()
    if not state then
        return
    end
    local phase = state.Wave and tostring(state.Wave.Phase) or "Idle"
    if phase ~= "Idle" then
        return
    end
    if countPlaced() < 1 then
        return
    end
    if failStreak >= 2 and countPlaced() <= lastFailPlaced then
        return
    end
    if os.clock() - lastWaveStart < 5 then
        return
    end
    lastWaveStart = os.clock()
    invoke("StartWave")
end

-- ============================================================
-- Tutorial bertahap (tidak lompat ke 15)
-- ============================================================
local function tutorialTick()
    if not state or not S.autoTutorial then
        return
    end
    local step = tonumber(state.TutorialStep) or 15
    if step >= 15 then
        return
    end
    local crops = tonumber(state.Crops and state.Crops[CONFIG.SeedName]) or 0
    local seeds = tonumber(state.Seeds and state.Seeds[CONFIG.SeedName]) or 0
    local phase = state.Wave and tostring(state.Wave.Phase) or "Idle"
    local target = step
    if step < 3 and seeds > 0 then
        target = 3
    elseif step < 6 and #getPlants() > 0 then
        target = 6
    elseif step < 7 and crops >= 1 then
        target = 7
    elseif step < 9 and #(state.Turrets or {}) >= 1 then
        target = 9
    elseif step < 10 and countPlaced() >= 1 then
        target = 10
    elseif step < 11 and (phase ~= "Idle" or (tonumber(state.HighestWave) or 0) >= 1) then
        target = 11
    elseif step < 12 and (tonumber(state.HighestWave) or 0) >= 1 then
        target = 12
    elseif step < 13 and soldAny then
        target = 13
    elseif step < 14 and soldAny then
        target = 14
    end
    if target > step then
        fire("SetTutorialStep", step + 1)
        task.wait(0.35)
        state = getState() or state
    end
end

-- ============================================================
-- Farm loop
-- ============================================================
local function refreshUI()
    if not ui.panel or not state then
        return
    end
    local highest = tonumber(state.HighestWave) or 0
    local wave = state.Wave and tonumber(state.Wave.Wave or state.Wave.Number) or 0
    local phase = state.Wave and tostring(state.Wave.Phase) or "-"
    local crops = tonumber(state.Crops and state.Crops[CONFIG.SeedName]) or 0
    local seeds = tonumber(state.Seeds and state.Seeds[CONFIG.SeedName]) or 0
    ui.wave.Text = string.format("Wave %d  •  phase %s", wave, phase)
    ui.highest.Text = string.format("Tertinggi: %d / %d", highest, CONFIG.UGC_WAVE)
    ui.highest.TextColor3 = highest >= CONFIG.UGC_WAVE and C.ok or C.text
    ui.coins.Text = "Coins: " .. tostring(state.Coins or 0)
    ui.crops.Text = string.format("Carrot: %d  •  Seed: %d", crops, seeds)
    ui.turrets.Text = string.format("Turret: %d dipasang  •  %d siap", countPlaced(), countUnplaced())
    local step = tonumber(state.TutorialStep) or 15
    ui.tutorial.Text = step >= 15 and "Tutorial: selesai" or ("Tutorial: step " .. step)
    local stock = refreshUgcStock()
    local owned = refreshUgcOwned()
    if owned then
        ui.ugc.Text = "Fedora: sudah dimiliki"
        ui.ugc.TextColor3 = C.ok
    elseif stock and stock.remaining <= 0 then
        ui.ugc.Text = "Fedora: STOCK HABIS"
        ui.ugc.TextColor3 = C.danger
    else
        local stockText = stock and string.format("%d/%d", stock.remaining, stock.total) or "?"
        ui.ugc.Text = string.format("Fedora: wave %d/%d  •  stock %s", highest, CONFIG.UGC_WAVE, stockText)
        ui.ugc.TextColor3 = highest >= CONFIG.UGC_WAVE and C.ok or C.muted
    end
end

local function farmTick()
    state = getState() or state
    if not state then
        setStatus("GetState gagal", C.danger)
        return
    end
    refreshPlot()
    refreshUI()

    local phaseNow = state.Wave and tostring(state.Wave.Phase) or "Idle"
    if lastPhase ~= "Idle" and phaseNow == "Idle" then
        local high = tonumber(state.HighestWave) or 0
        if high > lastHighest then
            failStreak = 0
        else
            failStreak += 1
            lastFailPlaced = countPlaced()
        end
        lastHighest = high
    end
    lastPhase = phaseNow
    if lastHighest == 0 then
        lastHighest = tonumber(state.HighestWave) or 0
    end

    tutorialTick()
    state = getState() or state

    local carrots = tonumber(state.Crops and state.Crops[CONFIG.SeedName]) or 0
    local cost = craftCost()
    local placed = countPlaced()
    local unplaced = countUnplaced()

    if unplaced == 0 and placed < CONFIG.MaxPlaced and carrots >= cost then
        if craftTurret() then
            setStatus("Craft turret (-" .. cost .. " carrot)", C.ok)
            task.wait(0.4)
            state = getState() or state
            carrots = tonumber(state.Crops and state.Crops[CONFIG.SeedName]) or 0
            unplaced = countUnplaced()
        end
    end

    -- pasang turret dulu (hanya saat idle), lalu mulai wave secepatnya
    if not state.Wave or tostring(state.Wave.Phase) == "Idle" then
        for _, t in ipairs((state and state.Turrets) or {}) do
            if t.TurretId == CONFIG.TurretId and t.X == nil then
                if placeOne(t) then
                    setStatus("Pasang turret", C.ok)
                    task.wait(0.4)
                    state = getState() or state
                else
                    break
                end
            end
        end
        claimMilestones()
        state = getState() or state
        startWave()
    end

    local harvested = harvestAll()
    if harvested > 0 then
        setStatus("Panen " .. harvested .. " tanaman", C.ok)
        state = getState() or state
    end

    -- sisa pekerjaan farm (boleh saat wave aktif)
    local reserve = reserveTarget()
    if placed > 0 and carrots > reserve + 5 then
        feedTurrets(2)
        task.wait(0.3)
        state = getState() or state
        carrots = tonumber(state.Crops and state.Crops[CONFIG.SeedName]) or 0
    end

    -- jual crop selain Carrot (hasil fallback seed)
    for name, qty in pairs(state.Crops or {}) do
        local n = tonumber(qty) or 0
        if name ~= CONFIG.SeedName and n > 0 then
            if sellCrop(name, n) then
                setStatus("Jual " .. tostring(name), C.ok)
                task.wait(0.25)
                state = getState() or state
            end
        end
    end

    carrots = tonumber(state.Crops and state.Crops[CONFIG.SeedName]) or 0
    if carrots > reserve then
        if sellCrop(CONFIG.SeedName, carrots - reserve) then
            setStatus("Jual " .. (carrots - reserve) .. " carrot", C.ok)
            task.wait(0.3)
            state = getState() or state
        end
    end

    -- tanam bed kosong
    local empty = {}
    for _, bed in ipairs(getBeds()) do
        if not bedOccupied(bed) then
            empty[#empty + 1] = bed
        end
    end
    if #empty > 0 then
        local coins = tonumber(state.Coins) or 0
        local owned = ownedSeeds()
        local carrotSeeds = tonumber(state.Seeds and state.Seeds[CONFIG.SeedName]) or 0
        if carrotSeeds <= 0 and seedStock(CONFIG.SeedName) > 0 and coins >= CONFIG.SeedPrice then
            local stock = seedStock(CONFIG.SeedName)
            local buy = math.min(#empty, math.floor(coins / CONFIG.SeedPrice), CONFIG.SeedBuyBatch, stock)
            if buy > 0 then
                invoke("BuySeed", CONFIG.SeedName, buy)
                task.wait(0.35)
                state = getState() or state
                owned = ownedSeeds()
            end
        end
        if #owned == 0 then
            local name, price = chooseSeed()
            if name and price > 0 then
                local stock = seedStock(name)
                local buy = math.min(#empty, math.floor((tonumber(state.Coins) or 0) / price), CONFIG.SeedBuyBatch, stock)
                if buy > 0 then
                    invoke("BuySeed", name, buy)
                    task.wait(0.35)
                    state = getState() or state
                    owned = ownedSeeds()
                end
            end
        end
        local planted = 0
        for _, bed in ipairs(empty) do
            local pick = nil
            for _, e in ipairs(owned) do
                if e.count > 0 then
                    pick = e
                    break
                end
            end
            if not pick then
                break
            end
            if plantBed(bed, pick.name) then
                pick.count -= 1
                planted += 1
                task.wait(0.4)
            end
        end
        if planted > 0 then
            setStatus("Tanam " .. planted .. " bed", C.ok)
            state = getState() or state
        end
    end

    claimUgc()
end

local function startFarm()
    if farmRunning then
        return
    end
    farmRunning = true
    farmToken += 1
    local token = farmToken
    task.spawn(function()
        while farmRunning and S.autoFarm and token == farmToken do
            local ok, err = pcall(farmTick)
            if not ok then
                setStatus("Error: " .. tostring(err), C.danger)
                task.wait(1)
            end
            task.wait(CONFIG.PollSeconds)
        end
        if token == farmToken then
            farmRunning = false
            if not S.autoFarm then
                setStatus("Auto farm nonaktif")
            end
        end
    end)
end

local function stopFarm()
    farmRunning = false
    farmToken += 1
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
        else
            knob.Position = on and UDim2.new(1, -21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
            sw.BackgroundColor3 = on and C.accent or C.track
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
        Size = UDim2.fromOffset(320, 500),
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
        local s = math.min(size.X / 440, size.Y / 700, 1)
        uiScale.Scale = math.clamp(s, 0.85, 1)
    end
    applyScale()
    track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(applyScale))
    if workspace.CurrentCamera then
        track(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale))
    end

    local header = new("Frame", {
        Size = UDim2.new(1, 0, 0, 46),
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
        Position = UDim2.fromOffset(12, 25),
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
        Position = UDim2.new(1, -38, 0, 10),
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
        Size = UDim2.new(1, -24, 0, 112),
        Position = UDim2.fromOffset(12, 52),
        BackgroundColor3 = C.panel,
        BorderSizePixel = 0,
        ZIndex = 21,
    }, panel)
    corner(card, 9)
    local function cardLabel(text, y, color, bold, h)
        return new("TextLabel", {
            Size = UDim2.new(1, -16, 0, h or 16),
            Position = UDim2.fromOffset(8, y),
            BackgroundTransparency = 1,
            Text = text,
            TextColor3 = color or C.text,
            Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 23,
        }, card)
    end
    ui.wave = cardLabel("Wave -", 8, C.text, true, 18)
    ui.highest = cardLabel("Tertinggi: -", 28, C.text, true, 18)
    ui.coins = cardLabel("Coins: -", 48, C.text, false, 16)
    ui.crops = cardLabel("Carrot: -", 64, C.muted, false, 16)
    ui.turrets = cardLabel("Turret: -", 80, C.muted, false, 16)
    ui.ugc = cardLabel("Fedora: -", 96, C.muted, true, 14)
    ui.ugc.Name = "UgcLabel"

    local farmCard = new("Frame", {
        Size = UDim2.new(1, -24, 0, 58),
        Position = UDim2.fromOffset(12, 170),
        BackgroundColor3 = C.panel,
        BorderSizePixel = 0,
        ZIndex = 21,
    }, panel)
    corner(farmCard, 9)
    new("TextLabel", {
        Size = UDim2.new(1, -60, 0, 16),
        Position = UDim2.fromOffset(8, 6),
        BackgroundTransparency = 1,
        Text = "Auto farm (tanam/panen/jual/turret/wave)",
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
    ui.tutorial = new("TextLabel", {
        Size = UDim2.new(1, -60, 0, 12),
        Position = UDim2.fromOffset(8, 40),
        BackgroundTransparency = 1,
        Text = "Tutorial: -",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, farmCard)
    ui.farmSwitch = buildSwitch(farmCard, S.autoFarm, function(on)
        S.autoFarm = on
        if on then
            startFarm()
            setStatus("Auto farm aktif", C.ok)
        else
            stopFarm()
        end
    end)
    ui.farmSwitch(S.autoFarm, false)

    local claimRow = new("Frame", {
        Size = UDim2.new(1, -24, 0, 40),
        Position = UDim2.fromOffset(12, 234),
        BackgroundColor3 = C.panel,
        BorderSizePixel = 0,
        ZIndex = 21,
    }, panel)
    corner(claimRow, 9)
    new("TextLabel", {
        Size = UDim2.new(1, -60, 0, 16),
        Position = UDim2.fromOffset(8, 5),
        BackgroundTransparency = 1,
        Text = "Auto klaim milestone + Fedora",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, claimRow)
    ui.claimSwitch = buildSwitch(claimRow, S.autoClaim, function(on)
        S.autoClaim = on
        saveSettings()
    end)
    ui.claimSwitch(S.autoClaim, false)

    local tutBtn = new("TextButton", {
        Size = UDim2.new(1, -24, 0, 30),
        Position = UDim2.fromOffset(12, 280),
        BackgroundColor3 = C.accent2,
        Text = "Selesaikan Tutorial (bertahap)",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        AutoButtonColor = false,
        ZIndex = 22,
    }, panel)
    corner(tutBtn, 8)
    tutBtn.MouseButton1Click:Connect(function()
        task.spawn(function()
            for i = 1, 15 do
                fire("SetTutorialStep", i)
                task.wait(0.25)
            end
            state = getState() or state
            refreshUI()
            notify("Tutorial diselesaikan bertahap")
        end)
    end)

    local claimBtn = new("TextButton", {
        Size = UDim2.new(1, -24, 0, 30),
        Position = UDim2.fromOffset(12, 316),
        BackgroundColor3 = C.ok,
        Text = "Klaim Fedora + Clockworks",
        TextColor3 = Color3.fromRGB(10, 30, 20),
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        AutoButtonColor = false,
        ZIndex = 22,
    }, panel)
    corner(claimBtn, 8)
    claimBtn.MouseButton1Click:Connect(function()
        state = getState() or state
        if refreshUgcOwned() then
            notify("Fedora sudah kamu miliki")
            return
        end
        local highest = tonumber(state and state.HighestWave) or 0
        if highest < CONFIG.UGC_WAVE then
            notify(string.format("Belum bisa: wave %d/%d", highest, CONFIG.UGC_WAVE))
            return
        end
        claimedUgc = false
        claimUgc(true)
    end)

    local refreshBtn = new("TextButton", {
        Size = UDim2.new(1, -24, 0, 28),
        Position = UDim2.fromOffset(12, 352),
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
        refreshPlot()
        refreshUI()
        notify("Data diperbarui")
    end)

    local ugcCard = new("Frame", {
        Name = "UgcCard",
        Size = UDim2.new(1, -24, 0, 68),
        Position = UDim2.fromOffset(12, 386),
        BackgroundColor3 = C.panel,
        BorderSizePixel = 0,
        ZIndex = 21,
    }, panel)
    corner(ugcCard, 9)

    local ugcThumb = new("ImageLabel", {
        Name = "UgcThumb",
        Size = UDim2.fromOffset(52, 52),
        Position = UDim2.fromOffset(8, 8),
        BackgroundColor3 = C.panel2,
        Image = "rbxthumb://type=Asset&id=" .. tostring(CONFIG.UGC_ASSET) .. "&w=150&h=150",
        ZIndex = 23,
    }, ugcCard)
    corner(ugcThumb, 8)
    task.delay(4, function()
        if ugcThumb and ugcThumb.Parent and not ugcThumb.IsLoaded then
            ugcThumb.Image = CONFIG.UGC_THUMB
        end
    end)

    new("TextLabel", {
        Size = UDim2.new(1, -76, 0, 16),
        Position = UDim2.fromOffset(68, 5),
        BackgroundTransparency = 1,
        Text = "Fedora + clockworks",
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 23,
    }, ugcCard)

    new("TextLabel", {
        Size = UDim2.new(1, -76, 0, 12),
        Position = UDim2.fromOffset(68, 21),
        BackgroundTransparency = 1,
        Text = "ID: " .. tostring(CONFIG.UGC_ASSET),
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, ugcCard)

    local copyIdBtn = new("TextButton", {
        Name = "CopyIdBtn",
        Size = UDim2.fromOffset(94, 22),
        Position = UDim2.fromOffset(68, 38),
        BackgroundColor3 = C.panel2,
        Text = "Copy ID",
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 9,
        AutoButtonColor = false,
        ZIndex = 24,
    }, ugcCard)
    corner(copyIdBtn, 6)

    local copyLinkBtn = new("TextButton", {
        Name = "CopyLinkBtn",
        Size = UDim2.fromOffset(110, 22),
        Position = UDim2.fromOffset(168, 38),
        BackgroundColor3 = C.accent,
        Text = "Copy Link",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 9,
        AutoButtonColor = false,
        ZIndex = 24,
    }, ugcCard)
    corner(copyLinkBtn, 6)

    copyIdBtn.MouseButton1Click:Connect(function()
        copyToClipboard(tostring(CONFIG.UGC_ASSET), "ID UGC")
    end)
    copyLinkBtn.MouseButton1Click:Connect(function()
        copyToClipboard(CONFIG.UGC_LINK, "Link UGC")
    end)

    ui.toast = new("TextLabel", {
        Size = UDim2.new(1, -24, 0, 26),
        Position = UDim2.new(0, 12, 1, -40),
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

    -- drag (mouse + touch)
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
            local vpNow = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or vp
            local limitX = math.max(vpNow.X / 2 - size.X / 2, 0)
            local limitY = math.max(vpNow.Y / 2 - size.Y / 2, 0)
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
do
    local ok, hui = pcall(function()
        if type(gethui) == "function" then
            return gethui()
        end
        return game:GetService("CoreGui")
    end)
    local parent = (ok and hui) or LP:FindFirstChild("PlayerGui")
    if parent then
        local old = parent:FindFirstChild("IPUYGD")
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

genv.__GDRun = true
local runToken = {}
genv.__GDRunToken = runToken

task.spawn(function()
    while genv.__GDRun and genv.__GDRunToken == runToken do
        task.wait(12)
        antiAfkPulse()
    end
end)

-- poll state untuk UI
task.spawn(function()
    while genv.__GDRun and genv.__GDRunToken == runToken do
        state = getState() or state
        refreshPlot()
        if ui.panel then
            pcall(refreshUI)
        end
        task.wait(CONFIG.PollSeconds)
    end
end)

genv.__GDStop = function()
    genv.__GDRun = false
    if genv.__GDRunToken == runToken then
        genv.__GDRunToken = nil
    end
    farmRunning = false
    farmToken += 1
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
    version = VERSION,
    state = function()
        return state
    end,
    startFarm = function()
        S.autoFarm = true
        startFarm()
        if ui.farmSwitch then
            ui.farmSwitch(true)
        end
    end,
    stopFarm = function()
        S.autoFarm = false
        stopFarm()
        if ui.farmSwitch then
            ui.farmSwitch(false)
        end
    end,
    claim = function()
        claimedUgc = false
        claimUgc(true)
    end,
    ugc = function()
        return { stock = ugcStock, owned = ugcOwned, asset = CONFIG.UGC_ASSET }
    end,
    settings = S,
    config = CONFIG,
}

state = getState() or state
refreshPlot()
refreshUI()
notify("v" .. VERSION .. " aktif - target Fedora Wave " .. CONFIG.UGC_WAVE)
