--!nocheck
--[[
    ============================================================
    IPUY GD - Grow & Defend  v2.2.0
    Target: Fedora + Clockworks (Wave 200)
    Single file, Supabase-ready, no external library.
    ============================================================
    Modul:
      1. AUTO FARM    - beli seed, tanam 8 bed, panen (jalan + prompt)
      2. AUTO SELL    - jual per nama crop, bahan upgrade tidak ikut terjual
      3. AUTO TURRET  - craft/ganti/upgrade turret, semua diarahkan Strongest
      4. AUTO WAVE    - layout path terbaik, AUTO NEXT game, klaim milestone
      5. AUTO UGC     - klaim Blue/Orange/Fedora begitu gate wave lolos
      6. STOCK WATCH  - pantau stok UGC tiap 5 menit
    ============================================================
    Fakta server yang dipakai script ini (hasil audit):
      - HighestWave milik server, tidak bisa ditulis client
      - Claim UGC divalidasi server: HighestWave >= RequiredWave
      - Harvest lewat ProximityPrompt, butuh karakter dekat (<12 stud)
      - DepositTurret / SellTurret / SelectPath ditolak selama wave Active
      - PlantSeed butuh koordinat relatif PlotOrigin, bukan world
      - Kunci map state.Turrets bukan id turret: remote butuh t.Id
      - Layout path mengubah HP monster: Horseshoe 0.95x, reward 1.3x
      - BoostTurret gratis 300 detik (Premium.BoostAvailable)
      - SetTurretTargeting(Id, "Strongest") biar bos tidak bocor ke base
    ============================================================
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local LP = Players.LocalPlayer
local RS = ReplicatedStorage
local Remotes = RS:WaitForChild("Remotes")
local Config = RS:WaitForChild("Config")
local Shared = RS:WaitForChild("Shared")

local CropsCfg = require(Config.Crops)
local TurretsCfg = require(Config.Turrets)
local MilestonesCfg = require(Config.Milestones)
local UgcCfg = require(Config.UgcReward)
local PathsCfg = require(Config.Paths)
local TurretMath = require(Shared.TurretMath)

local genv = (type(getgenv) == "function" and getgenv()) or _G
if type(genv.__GDStop) == "function" then
    pcall(genv.__GDStop)
end

-- ============================================================
-- CONFIG
-- ============================================================

local CFG = {
    Version = "2.2.0",

    Farm = true,
    Sell = true,
    Turret = true,
    Wave = true,
    Ugc = true,
    Stock = true,

    CropMode = "auto",          -- "auto" = pilih ROI terbaik, atau nama crop manual
    MaxSeedPrice = 300,         -- jangan beli seed di atas harga ini (naikkan kalau modal sudah besar)
    SeedBuyAmount = 8,          -- seed per pembelian
    KeepCoins = 500,            -- sisakan coins, jangan habis untuk seed
    ProtectRare = true,         -- proteksi crop rarity Rare+ dari SellAll

    FeedTarget = 400,           -- simpan sebanyak ini crop bahan upgrade; sisanya dijual jadi coins
    AutoNext = true,            -- pakai toggle AUTO NEXT bawaan game (SetSetting), bukan spam StartWave
    BuildWindow = 25,           -- detik maksimal wave ditahan untuk upgrade/ganti turret
    PreferredPath = 4,          -- layout awal sebelum auto-path memilih yang lebih panjang
    AutoPath = true,            -- beli/pilih layout dengan skor panjang/HP terbaik
    PathReserve = 25000,        -- coins yang tidak boleh dipakai beli layout
    TargetStrongest = true,     -- set semua turret ke targeting Strongest (bos tidak bocor)
    SwapFactor = 3.0,           -- turret pengganti harus >= 3x DPS turret terlemah
    MinTurretsBeforeWave = 1,   -- wave jalan setelah minimal sekian turret terpasang
    StopWaveAt = 200,           -- berhenti start wave setelah HighestWave ini
    PreferHigherTurrets = true, -- auto ganti turret rendah level ke turret lebih kuat

    UgcRetrySeconds = 6,
    StockPollSeconds = 300,

    HarvestWalkTimeout = 22,
    RemoteCooldown = 0.35,      -- jeda minimum antar remote (ms pengaman SpamRefusals)
    Debug = false,              -- true = log detail farm/tanam ke console
}

-- ============================================================
-- STATE CACHE
-- ============================================================

local S = {
    state = nil,
    lastFetch = 0,
    fetchCooldown = 0.5,
    plot = nil,
    wrap = nil,
    running = true,
    status = "idle",
    log = {},
    claimAttempt = {},
    claimCooldown = {},
    owned = {},
    stock = {},
    lastStockPoll = 0,
    failStreak = 0,
    pauseUntil = 0,
    spotBlacklist = {},
    bedFails = {},
    bedBlacklist = {},
    digCooldown = 0,
    swapCooldown = 0,
    autoNextCooldown = 0,
    buildUntil = nil,
    buildHold = false,
    pathCooldown = 0,
    boostCooldown = 0,
    targetCooldown = 0,
    lastRemote = 0,
    feedCrop = nil,   -- crop milik turret terbanyak: bahan upgrade, jangan dijual
    feedFull = false, -- true kalau semua turret sudah level maksimal
}

local function log(msg)
    local line = string.format("[%s] %s", os.date("%H:%M:%S"), msg)
    table.insert(S.log, 1, line)
    while #S.log > 9 do
        table.remove(S.log)
    end
    pcall(function()
        print("[IPUY GD] " .. msg)
    end)
end

local function alive()
    return S.running
end

-- ============================================================
-- REMOTE WRAPPER (throttle + backoff)
-- ============================================================

local function remote(name, ...)
    if not alive() then
        return nil
    end
    if os.clock() < S.pauseUntil then
        return nil
    end

    -- jaga jarak antar invoke, anti SpamRefusals
    local wait = CFG.RemoteCooldown - (os.clock() - S.lastRemote)
    if wait > 0 then
        task.wait(wait)
    end
    S.lastRemote = os.clock()

    local f = Remotes:FindFirstChild(name)
    if not f then
        return nil
    end

    local args = { ... }
    local ok, result = pcall(function()
        if f:IsA("RemoteFunction") then
            return f:InvokeServer(table.unpack(args))
        end
        return f:FireServer(table.unpack(args))
    end)

    if not ok then
        S.failStreak = S.failStreak + 1
        if S.failStreak >= 8 then
            S.pauseUntil = os.clock() + 20
            S.failStreak = 0
            log("remote error beruntun -> jeda 20s")
        end
        return nil
    end
    return result
end

local function fetchState(force)
    if not alive() then
        return S.state
    end
    local now = os.clock()
    if not force and S.state and (now - S.lastFetch) < S.fetchCooldown then
        return S.state
    end
    local st = remote("GetState")
    if type(st) == "table" then
        S.state = st
        S.lastFetch = now
    end
    return S.state
end

-- ============================================================
-- PLOT / BED / PLANT DISCOVERY
-- ============================================================

local function plotModel()
    local st = S.state
    if not st or not st.PlotName then
        return nil
    end
    local plots = workspace:FindFirstChild("World")
    plots = plots and plots:FindFirstChild("PlayerPlots")
    return plots and plots:FindFirstChild(st.PlotName) or nil
end

local function beds()
    local plot = plotModel()
    if not plot then
        return {}
    end
    local zone = plot:FindFirstChild("FarmingZone")
    local group = zone and zone:FindFirstChild("PlantingBeds")
    if not group then
        return {}
    end

    local list = {}
    local origin = plot:FindFirstChild("PlotOrigin")
    for _, bed in ipairs(group:GetChildren()) do
        local bedId = bed:GetAttribute("BedId")
        -- Soil adalah pusat bed; Border* bergeser sampai 23 stud dan bikin server tolak tanam
        local part = bed:FindFirstChild("Soil") or bed:FindFirstChildWhichIsA("BasePart")
        if bedId and part then
            -- PlantSeed butuh koordinat relatif PlotOrigin, bukan world.
            local rel = origin and origin.CFrame:PointToObjectSpace(part.Position) or part.Position
            table.insert(list, { id = bedId, pos = part.Position, relX = rel.X, relZ = rel.Z })
        end
    end
    table.sort(list, function(a, b)
        return a.id < b.id
    end)
    return list
end

local function plants()
    local plot = plotModel()
    if not plot then
        return {}
    end
    local folder = plot:FindFirstChild("Plants")
    if not folder then
        return {}
    end

    local list = {}
    for _, p in ipairs(folder:GetChildren()) do
        if p:GetAttribute("OwnerUserId") == LP.UserId and p:GetAttribute("PlantId") then
            -- Hitbox adalah Part yang memegang HarvestPrompt; tanpa itu plant tidak bisa dipanen
            local hitbox = p:FindFirstChild("Hitbox")
            local prompt = hitbox and hitbox:FindFirstChild("HarvestPrompt") or nil
            local removePrompt = hitbox and hitbox:FindFirstChild("RemovePrompt") or nil
            local pos = hitbox and hitbox.Position or nil
            if pos then
                table.insert(list, {
                    model = p,
                    crop = p:GetAttribute("CropName"),
                    ripe = p:GetAttribute("Ripe") or 0,
                    readyAt = p:GetAttribute("ReadyAt") or 0,
                    nextFruitAt = p:GetAttribute("NextFruitAt") or 0,
                    pos = pos,
                    prompt = prompt,
                    removePrompt = removePrompt,
                })
            end
        end
    end
    return list
end

local function plantCountByBed()
    -- Plant tidak menyimpan BedId di atribut, jadi bed dihitung dari yang terdekat.
    local bedList = beds()
    local map = {}
    for i in ipairs(bedList) do
        map[bedList[i].id] = 0
    end

    for _, p in ipairs(plants()) do
        local nearest, bestDist = nil, math.huge
        for _, b in ipairs(bedList) do
            local d = (Vector3.new(p.pos.X, 0, p.pos.Z) - Vector3.new(b.pos.X, 0, b.pos.Z)).Magnitude
            if d < bestDist then
                nearest, bestDist = b.id, d
            end
        end
        if nearest and bestDist <= 14 then
            map[nearest] = (map[nearest] or 0) + 1
        end
    end
    return map
end

-- ============================================================
-- CROP ECONOMY
-- ============================================================

local cropStats = nil

local function buildCropStats()
    if cropStats then
        return cropStats
    end
    cropStats = {}
    for name, c in pairs(CropsCfg.Items or {}) do
        local qty = c.HarvestQuantity or 1
        local grow = c.GrowSeconds or 1
        local value = c.CropValue or 0
        local seed = c.SeedPrice or 0
        if seed > 0 and grow > 0 and value > 0 then
            cropStats[name] = {
                name = name,
                seed = seed,
                value = value,
                grow = grow,
                qty = qty,
                req = c.RequiredWave or 0,
                rarity = c.Rarity or "Common",
                regrow = c.RegrowSeconds or 0,
                revenue = value * qty,
                perSecond = (value * qty) / grow,
                roi = (value * qty - seed) / seed,
            }
        end
    end
    return cropStats
end

local function bestCrop(state)
    local stats = buildCropStats()
    local best, bestScore = nil, -math.huge

    if CFG.CropMode ~= "auto" then
        local picked = stats[CFG.CropMode]
        if picked and (state.Seeds[CFG.CropMode] or 0) > 0 then
            return picked
        end
    end

    local budget = (state.Coins or 0) - CFG.KeepCoins
    local shopStock = (state.Shop and state.Shop.Items) or {}

    for name, s in pairs(stats) do
        local hasSeed = (state.Seeds[name] or 0) > 0
        local cheapEnough = s.seed <= (CFG.MaxSeedPrice or 300)
        -- seed di tas selalu boleh dipakai; beli baru hanya kalau harganya di bawah cap
        if s.req <= (state.HighestWave or 0) and (hasSeed or cheapEnough) then
            local inStock = (shopStock[name] or 0) > 0
            local affordable = budget >= s.seed and inStock
            if hasSeed or affordable then
                -- multi-harvest (regrow) bernilai lebih meski value per petik kecil
                local score = s.perSecond
                if s.regrow and s.regrow > 0 then
                    score = score * 1.4
                end
                -- crop yang dipakai turret yang sudah berdiri diprioritaskan: itu bahan upgrade
                if name == S.feedCrop then
                    score = score * 1.35
                end
                if score > bestScore then
                    best, bestScore = s, score
                end
            end
        end
    end

    return best
end

-- ============================================================
-- WALK + HARVEST
-- ============================================================

local function walkTo(pos, timeout)
    local char = LP.Character
    if not char then
        return false
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hum or not hrp then
        return false
    end

    local t0 = os.clock()
    local last = hrp.Position
    local stuckSince = os.clock()
    local limit = timeout or CFG.HarvestWalkTimeout
    local arrive = 10

    while os.clock() - t0 < limit do
        if not alive() then
            return false
        end
        char = LP.Character
        hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then
            return false
        end
        if (hrp.Position - pos).Magnitude <= arrive then
            return true
        end

        -- MoveTo harus dipanggil ulang: jalur Roblox berhenti kalau target bergeser
        hum:MoveTo(pos)

        if (hrp.Position - last).Magnitude > 0.6 then
            last = hrp.Position
            stuckSince = os.clock()
        elseif os.clock() - stuckSince > 8 then
            return false -- nyangkut; jangan teleport, anti-cheat jaga itu
        end
        task.wait(0.18)
    end

    char = LP.Character
    hrp = char and char:FindFirstChild("HumanoidRootPart")
    return hrp ~= nil and (hrp.Position - pos).Magnitude <= 14
end

local function harvestPlant(p)
    if not p.pos or not p.prompt then
        return false
    end
    local char = LP.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then
        return false
    end

    if (hrp.Position - p.pos).Magnitude > 10 then
        if not walkTo(p.pos) then
            return false
        end
    end

    if not p.prompt:IsA("ProximityPrompt") then
        return false
    end

    local ok = pcall(function()
        p.prompt:InputHoldBegin()
        task.wait(0.2)
        p.prompt:InputHoldEnd()
    end)
    return ok
end

local function digPlant(p)
    -- RemovePrompt: hold 1.5s, server cek jarak. Dipakai untuk mengganti isi bed
    -- ke crop yang dibutuhkan turret yang sudah berdiri.
    if not p.pos or not p.removePrompt then
        return false
    end
    local char = LP.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then
        return false
    end

    if (hrp.Position - p.pos).Magnitude > 9 then
        if not walkTo(p.pos) then
            return false
        end
        char = LP.Character
        hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp or (hrp.Position - p.pos).Magnitude > 10 then
            return false
        end
    end

    local ok = pcall(function()
        p.removePrompt:InputHoldBegin()
        task.wait(1.7)
        p.removePrompt:InputHoldEnd()
    end)
    return ok
end

-- ============================================================
-- MODULE 1: FARM
-- ============================================================

local function farmStep()
    local state = fetchState()
    if not state then
        return
    end

    -- bahan upgrade turret lebih berharga dari coins selama slot belum max level.
    -- feedCrop = crop milik mayoritas turret; tanpa itu DepositTurret tidak pernah jalan.
    local crop = nil
    local isFeed = false
    if S.feedCrop and CFG.Turret and not S.feedFull then
        local stats = buildCropStats()
        local feed = stats[S.feedCrop]
        local have = state.Crops[S.feedCrop] or 0
        local seedInBag = state.Seeds[S.feedCrop] or 0
        local stock = (state.Shop and state.Shop.Items and state.Shop.Items[S.feedCrop]) or 0
        if feed and have < CFG.FeedTarget and (seedInBag > 0 or stock > 0) then
            crop = feed
            isFeed = true
        end
    end

    crop = crop or bestCrop(state)
    if not crop then
        S.status = "farm: tidak ada crop layak"
        return
    end
    if CFG.Debug then
        log("debug: crop=" .. crop.name .. " seedInBag=" .. tostring(state.Seeds[crop.name]) .. " coins=" .. tostring(state.Coins))
    end

    local bedList = beds()
    local occupied = plantCountByBed()
    local empty = {}
    for _, b in ipairs(bedList) do
        local blocked = S.bedBlacklist[b.id] and os.clock() < S.bedBlacklist[b.id]
        if (occupied[b.id] or 0) == 0 and not blocked then
            table.insert(empty, b)
        end
    end
    if CFG.Debug then
        local occ = {}
        for k, v in pairs(occupied) do
            occ[#occ + 1] = k .. ":" .. v
        end
        log("debug: beds=" .. #bedList .. " kosong=" .. #empty .. " occ=" .. table.concat(occ, " "))
    end

    -- bed penuh tapi isinya bukan crop bahan upgrade: panen dulu, lalu bongkar satu.
    -- Tanpa ini turret Carrot tidak pernah bisa di-deposit saat bed isi Blueberry.
    if isFeed and #empty == 0 then
        local list = plants()
        local anyRipe = false
        for _, p in ipairs(list) do
            if (p.ripe or 0) > 0 then
                anyRipe = true
                break
            end
        end
        if not anyRipe and os.clock() >= (S.digCooldown or 0) then
            for _, p in ipairs(list) do
                if p.crop and p.crop ~= crop.name then
                    S.digCooldown = os.clock() + 20
                    if digPlant(p) then
                        log("bongkar " .. tostring(p.crop) .. " -> bed siap untuk " .. crop.name)
                    end
                    return
                end
            end
        end
    end

    -- beli seed kalau perlu
    local seedCount = state.Seeds[crop.name] or 0
    if #empty > seedCount then
        local need = #empty - seedCount
        local budget = (state.Coins or 0) - CFG.KeepCoins
        local canBuy = math.min(need, math.floor(budget / crop.seed))
        local stock = (state.Shop and state.Shop.Items and state.Shop.Items[crop.name]) or 0
        canBuy = math.min(canBuy, stock)
        if CFG.SeedBuyAmount > 0 then
            canBuy = math.min(canBuy, math.max(CFG.SeedBuyAmount, need))
        end
        if canBuy > 0 then
            local okBuy = remote("BuySeed", crop.name, math.floor(canBuy))
            if okBuy then
                log("beli " .. canBuy .. " seed " .. crop.name)
                state = fetchState(true) or state
                seedCount = state.Seeds[crop.name] or 0
            else
                log("beli seed " .. crop.name .. " ditolak (stok " .. stock .. ")")
            end
        end
    end

    -- tanam di bed kosong (harus dekat bed, server cek jarak)
    local planted = 0
    for _, b in ipairs(empty) do
        if not alive() then
            return
        end
        if (state.Seeds[crop.name] or 0) <= 0 then
            break
        end

        local char = LP.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then
            break
        end
        if (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(b.pos.X, 0, b.pos.Z)).Magnitude > 12 then
            walkTo(b.pos)
        end

        char = LP.Character
        hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then
            break
        end
        local dist = (hrp.Position - b.pos).Magnitude
        if dist > 10 then
            if CFG.Debug then
                log("bed " .. b.id .. " belum dekat (" .. string.format("%.1f", dist) .. ")")
            end
            continue
        end

        local ok = remote("PlantSeed", crop.name, b.id, b.relX, b.relZ)
        if ok then
            state.Seeds[crop.name] = (state.Seeds[crop.name] or 0) - 1
            planted = planted + 1
        else
            -- bed yang ditolak server bisa berarti masih dianggap terisi (plant hantu)
            S.bedFails[b.id] = (S.bedFails[b.id] or 0) + 1
            if S.bedFails[b.id] >= 3 then
                S.bedBlacklist[b.id] = os.clock() + 600
                log("bed " .. b.id .. " di-skip 10 menit (server tolak 3x)")
            elseif CFG.Debug then
                log("tanam bed " .. b.id .. " ditolak")
            end
        end
    end
    if planted > 0 then
        log("tanam " .. planted .. "x " .. crop.name)
    end

    -- panen yang ripe
    local now = os.time()
    local list = plants()
    table.sort(list, function(a, b)
        return (a.pos and a.pos.Z or 0) < (b.pos and b.pos.Z or 0)
    end)

    local harvested = 0
    for _, p in ipairs(list) do
        if not alive() then
            return
        end
        local ripe = (p.ripe or 0) > 0
        if not ripe and p.nextFruitAt and p.nextFruitAt > 0 then
            ripe = p.nextFruitAt <= now
        end
        if ripe then
            S.status = "panen " .. tostring(p.crop)
            if harvestPlant(p) then
                harvested = harvested + 1
                task.wait(0.12)
            end
            if harvested >= 8 then
                break
            end
        end
    end
    if harvested > 0 then
        log("panen " .. harvested .. " tanaman")
    end
end

-- ============================================================
-- MODULE 2: SELL
-- ============================================================

-- turretCount dipakai di sellStep dan didefinisikan di modul turret;
-- deklarasi maju supaya tidak resolve ke global nil.
local turretCount

local protectedOnce = false

local function protectRare()
    if not CFG.ProtectRare or protectedOnce then
        return
    end
    protectedOnce = true
    local stats = buildCropStats()
    local keep = {
        Rare = true, Epic = true, Legendary = true, Mythic = true,
        Exotic = true, Divine = true, Secret = true, Limited = true,
    }
    for name, s in pairs(stats) do
        if keep[s.rarity] then
            pcall(function()
                remote("SetProtected", name, true)
            end)
        end
    end
end

-- Jual per nama crop, bukan SellAll: SellAll ikut menjual bahan upgrade yang
-- baru saja dipanen, dan itu bikin DepositTurret tidak pernah punya bahan.
local function sellStep()
    local state = fetchState()
    if not state then
        return
    end

    protectRare()

    -- feedCrop dihitung juga di sini: kalau sellStep jalan sebelum turretStep,
    -- tanpa ini seluruh panen pertama ikut terjual dan upgrade turret mandek.
    if not S.feedCrop then
        local tally = {}
        for _, t in pairs(state.Turrets or {}) do
            local item = TurretsCfg.Items[t.TurretId]
            if item and item.Crop then
                tally[item.Crop] = (tally[item.Crop] or 0) + 1
            end
        end
        local bestCropName, bestCount = nil, 0
        for cropName, n in pairs(tally) do
            if n > bestCount then
                bestCropName, bestCount = cropName, n
            end
        end
        S.feedCrop = bestCropName
    end

    local keepCrop = S.feedCrop
    local keepAmount = CFG.FeedTarget or 0

    local soldNames, soldTotal = 0, 0
    for name, amount in pairs(state.Crops or {}) do
        if type(amount) == "number" and amount > 0 then
            local isProtected = state.Protected and state.Protected[name]
            if not isProtected then
                local sellAmount = amount
                if name == keepCrop then
                    sellAmount = amount - keepAmount
                end
                if sellAmount > 0 then
                    local ok = remote("SellCrop", name, math.floor(sellAmount))
                    if ok then
                        soldNames = soldNames + 1
                        soldTotal = soldTotal + sellAmount
                    end
                end
            end
        end
    end

    if soldTotal >= 10 then
        log("jual " .. soldTotal .. " crop (" .. soldNames .. " jenis)")
    end
end

-- ============================================================
-- MODULE 3: TURRET
-- ============================================================

local turretRank = nil

local function buildTurretRank()
    if turretRank then
        return turretRank
    end
    turretRank = {}
    for id, item in pairs(TurretsCfg.Items or {}) do
        local crop = item.Crop
        local cost = item.CraftCost
        if crop and cost and cost > 0 then
            local ok, stats = pcall(function()
                return TurretMath.Stats(id, 1)
            end)
            local dps = 0
            if ok and type(stats) == "table" and stats.Damage and stats.Cooldown and stats.Cooldown > 0 then
                dps = stats.Damage / stats.Cooldown
            end
            table.insert(turretRank, {
                id = id,
                crop = crop,
                cost = cost,
                dps = dps,
                dpsPerCrop = cost > 0 and dps / cost or 0,
                role = item.Role or "",
            })
        end
    end
    table.sort(turretRank, function(a, b)
        return a.dps > b.dps
    end)
    return turretRank
end

-- DPS turret pada level tertentu; dipakai untuk memutuskan ganti turret.
local dpsCache = {}
local function turretDps(id, level)
    local key = tostring(id) .. ":" .. tostring(level or 1)
    if dpsCache[key] then
        return dpsCache[key]
    end
    local ok, stats = pcall(function()
        return TurretMath.Stats(id, level or 1)
    end)
    local dps = 0
    if ok and type(stats) == "table" and stats.Damage and stats.Cooldown and stats.Cooldown > 0 then
        dps = stats.Damage / stats.Cooldown
    end
    dpsCache[key] = dps
    return dps
end

function pickTurretCrop(state)
    local rank = buildTurretRank()
    for _, t in ipairs(rank) do
        local have = (state.Crops[t.crop] or 0) + (state.Crafted[t.id] or 0) * t.cost
        if have > 0 then
            return t.crop
        end
    end
    return nil
end

function turretCount(state)
    local n = 0
    for _ in pairs(state.Turrets or {}) do
        n = n + 1
    end
    return n
end

local function dominantTurretCrop(state)
    local tally = {}
    for _, t in pairs(state.Turrets or {}) do
        local id = t.TurretId
        local item = TurretsCfg.Items[id]
        if item and item.Crop then
            tally[item.Crop] = (tally[item.Crop] or 0) + 1
        end
    end

    local best, bestN = nil, 0
    for crop, n in pairs(tally) do
        if n > bestN then
            best, bestN = crop, n
        end
    end
    return best
end

local function allTurretsMaxed(state)
    local maxLevel = TurretsCfg.MaxLevel or 5
    local any = false
    for _, t in pairs(state.Turrets or {}) do
        any = true
        if (t.Level or 1) < maxLevel then
            return false
        end
    end
    return any
end

local function weakestTurret(state)
    local worst = nil
    for uid, t in pairs(state.Turrets or {}) do
        local level = t.Level or 1
        local invested = t.Invested or 0
        local score = level * 1000 + invested
        if not worst or score < worst.score then
            worst = { uid = uid, score = score, level = level, turretId = t.TurretId }
        end
    end
    return worst
end

local function turretPositions()
    local plot = plotModel()
    local list = {}
    if not plot then
        return list
    end
    local folder = plot:FindFirstChild("Turrets")
    if not folder then
        return list
    end
    for _, m in ipairs(folder:GetChildren()) do
        if m:GetAttribute("TurretUid") then
            local p = m:GetPivot().Position
            table.insert(list, { pos = p, id = m:GetAttribute("TurretId"), level = m:GetAttribute("Level") })
        end
    end
    return list
end

local function findFreeSpot(state)
    local plot = plotModel()
    if not plot then
        return nil
    end
    local origin = plot:FindFirstChild("PlotOrigin")
    if not origin then
        return nil
    end

    local existing = turretPositions()
    local zone = TurretsCfg.Zone or { MinX = -92, MaxX = 92, MinZ = -100, MaxZ = 6 }
    local step = 8
    local occupiedRadius = 6

    local candidates = {}
    for rx = zone.MinX + step, zone.MaxX - step, step do
        for rz = zone.MinZ + step, zone.MaxZ - step, step do
            local world = origin.Position + Vector3.new(rx, 0, rz)
            local blocked = false
            for _, t in ipairs(existing) do
                local d = (Vector3.new(t.pos.X, 0, t.pos.Z) - Vector3.new(world.X, 0, world.Z)).Magnitude
                if d < occupiedRadius then
                    blocked = true
                    break
                end
            end
            if not blocked then
                local key = math.floor(world.X) .. ":" .. math.floor(world.Z)
                if not S.spotBlacklist[key] or os.clock() > S.spotBlacklist[key] then
                    table.insert(candidates, world)
                end
            end
        end
    end

    if #candidates == 0 then
        return nil
    end

    local pick = candidates[math.random(1, #candidates)]
    return pick
end

local function placeBest(state)
    if turretCount(state) >= (TurretsCfg.MaxPlaced or 40) then
        return false
    end

    local rank = buildTurretRank()
    for _, t in ipairs(rank) do
        local crafted = state.Crafted[t.id] or 0
        if crafted > 0 then
            local spot = findFreeSpot(state)
            if not spot then
                return false
            end
            local before = turretCount(state)
            local ok = remote("PlaceTurret", t.id, spot.X, spot.Z, 0)
            task.wait(0.25)
            local after = fetchState(true)
            if ok and after and turretCount(after) > before then
                log("pasang " .. t.id)
                return true
            end
            S.spotBlacklist[math.floor(spot.X) .. ":" .. math.floor(spot.Z)] = os.clock() + 45
            return false
        end
    end
    return false
end

-- Turret yang bisa dibuat sekarang, diurut dari DPS paling besar.
-- Urut DPS absolut, bukan rasio DPS/crop: turret terkuat menang walau bahannya mahal,
-- selama bahannya ada di tas.
local function craftableNow(state)
    local list = {}
    for _, t in ipairs(buildTurretRank()) do
        if (state.Crops[t.crop] or 0) >= t.cost then
            table.insert(list, t)
        end
    end
    return list
end

-- Hasil uji di game: CraftTurret("X") langsung menaruh turret di plot kalau masih
-- ada slot kosong. PlaceTurret cuma dipakai sebagai cadangan.
local function craftStep(state)
    local cap = TurretsCfg.MaxPlaced or 40
    local placed = turretCount(state)
    if placed >= cap then
        return false
    end

    local list = craftableNow(state)
    if #list == 0 then
        return false
    end

    local pick = list[1]
    local ok = remote("CraftTurret", pick.id)
    if ok then
        task.wait(0.3)
        local after = fetchState(true)
        if after and turretCount(after) > placed then
            log("craft " .. pick.id .. " (" .. pick.cost .. " " .. pick.crop .. ", " .. string.format("%.0f", pick.dps) .. " dps)")
            return true
        end
        local spot = findFreeSpot(after or state)
        if spot and remote("PlaceTurret", pick.id, spot.X, spot.Z, 0) then
            log("pasang " .. pick.id)
            return true
        end
    end
    return false
end

local function nextLevelCost(turretId, level)
    local item = TurretsCfg.Items[turretId]
    if not item then
        return nil
    end
    local costs = item.LevelCosts
    if not costs then
        return nil
    end
    return costs[level]
end

-- Upgrade dipilih dari kenaikan DPS per crop, bukan dari harga termurah:
-- Blueberry L1->L5 naik 70 dps untuk 2450 crop, Carrot L1->L2 cuma 5 dps.
-- Kunci map di state.Turrets adalah indeks lama, bukan id turret; remote hanya
-- menerima t.Id (diuji: DepositTurret dengan kunci map selalu ditolak).
local function upgradeStep(state)
    local maxLevel = TurretsCfg.MaxLevel or 5
    if maxLevel <= 1 then
        return false
    end

    local best = nil
    for _, t in pairs(state.Turrets or {}) do
        local level = t.Level or 1
        if level < maxLevel and t.Id then
            local cost = nextLevelCost(t.TurretId, level)
            local item = TurretsCfg.Items[t.TurretId]
            local crop = item and item.Crop
            if cost and crop and (state.Crops[crop] or 0) >= cost then
                local gain = turretDps(t.TurretId, level + 1) - turretDps(t.TurretId, level)
                local score = cost > 0 and gain / cost or 0
                if not best or score > best.score then
                    best = { id = t.Id, cost = cost, crop = crop, turretId = t.TurretId, level = level, score = score, gain = gain }
                end
            end
        end
    end

    if not best then
        return false
    end

    local amount = math.min(best.cost, TurretsCfg.MaxDeposit or 100000)
    local ok = remote("DepositTurret", best.id, amount)
    if ok then
        log("upgrade " .. best.turretId .. " #" .. best.id .. " L" .. best.level .. "->L" .. (best.level + 1)
            .. " (+" .. string.format("%.0f", best.gain) .. " dps)")
        return true
    end
    return false
end

-- Turret terlemah menurut DPS sebenarnya, bukan menurut level saja.
local function weakestByDps(state)
    local worst = nil
    for _, t in pairs(state.Turrets or {}) do
        local dps = turretDps(t.TurretId, t.Level or 1)
        if t.Id and (not worst or dps < worst.dps) then
            worst = { id = t.Id, dps = dps, turretId = t.TurretId, level = t.Level or 1 }
        end
    end
    return worst
end

-- Ada pekerjaan bangun yang bisa dibayar sekarang? Dipakai untuk memutuskan
-- perlu menahan AUTO NEXT sebentar atau tidak.
local function hasEconomyWork(state)
    local cap = TurretsCfg.MaxPlaced or 40
    local list = craftableNow(state)
    if turretCount(state) < cap then
        if #list > 0 then
            return true
        end
    else
        local worst = weakestByDps(state)
        if worst and #list > 0 and list[1].dps > worst.dps * 1.15 then
            return true
        end
    end

    local maxLevel = TurretsCfg.MaxLevel or 5
    for _, t in pairs(state.Turrets or {}) do
        local level = t.Level or 1
        if level < maxLevel then
            local cost = nextLevelCost(t.TurretId, level)
            local item = TurretsCfg.Items[t.TurretId]
            local crop = item and item.Crop
            if cost and crop and (state.Crops[crop] or 0) >= cost then
                return true
            end
        end
    end
    return false
end

-- Semua turret diarahkan ke Strongest: musuh tanky dibunuh duluan, jadi tidak
-- ada kebocoran base dari bos. Diuji: SetTurretTargeting(Id, "Strongest").
local function targetingStep(state)
    if not CFG.TargetStrongest then
        return
    end
    if os.clock() < (S.targetCooldown or 0) then
        return
    end
    S.targetCooldown = os.clock() + 30
    for _, t in pairs(state.Turrets or {}) do
        if t.Id and t.Targeting ~= "Strongest" then
            remote("SetTurretTargeting", t.Id, "Strongest")
        end
    end
end

local function turretStep()
    local state = fetchState()
    if not state then
        return
    end

    S.feedCrop = dominantTurretCrop(state)
    S.feedFull = allTurretsMaxed(state)

    local lvlSum, lvlN = 0, 0
    for _, t in pairs(state.Turrets or {}) do
        lvlSum = lvlSum + (t.Level or 1)
        lvlN = lvlN + 1
    end
    S.avgLevel = lvlN > 0 and string.format("%.1f", lvlSum / lvlN) or 1

    local dpsSum = 0
    for _, t in pairs(state.Turrets or {}) do
        dpsSum = dpsSum + turretDps(t.TurretId, t.Level or 1)
    end
    S.totalDps = math.floor(dpsSum)

    local cap = TurretsCfg.MaxPlaced or 40
    local placed = turretCount(state)

    targetingStep(state)

    -- Server menolak DepositTurret dan SellTurret selama wave berjalan (diuji
    -- langsung: res=false, crop tidak berkurang). Semua pekerjaan bangun
    -- ditahan sampai fase Idle, dan waveStep yang menahan AUTO NEXT sebentar.
    if (state.Wave and state.Wave.Phase) == "Active" then
        return
    end

    if placed < cap then
        if craftStep(state) then
            return
        end
        upgradeStep(state)
        return
    end

    -- Slot penuh: tukar turret terlemah dengan yang lebih kuat.
    if os.clock() < (S.swapCooldown or 0) then
        upgradeStep(state)
        return
    end

    local worst = weakestByDps(state)
    local list = craftableNow(state)
    -- Tukar hanya kalau penggantinya jauh lebih kuat. Menukar Carrot L1 dengan
    -- Blueberry L1 (19.4 vs 19.4 dps) cuma membuang crop: turret lama sudah
    -- dibayar, turret baru masih harus di-upgrade dari nol.
    if worst and #list > 0 and list[1].dps > worst.dps * CFG.SwapFactor then
        if remote("SellTurret", worst.id) then
            task.wait(0.4)
            if craftStep(fetchState(true) or state) then
                S.swapCooldown = os.clock() + 3
                return
            end
        end
    end

    upgradeStep(state)
end

-- ============================================================
-- MODULE 4: WAVE + MILESTONE
-- ============================================================

-- Layout path: tiap layout punya MonsterHealth, Length dan RewardMult sendiri.
-- Skor = panjang lane / HP monster * reward: makin lama monster di dalam
-- jangkauan turret, makin banyak yang mati sebelum sampai base.
-- Script membeli jalur termahal yang sudah terjangkau, jadi otomatis naik
-- dari Straight (170) ke Horseshoe, Double Bend, Spiral, lalu Serpentine (640).
local function pathScore(item)
    local len = item.Length or 0
    local hp = item.MonsterHealth or 1
    local rw = item.RewardMult or 1
    return len / hp * rw
end

local function bestPath(state)
    local best, bestScore = nil, 0
    for id, item in pairs(PathsCfg.Items or {}) do
        local unlocked = state.Layouts and state.Layouts[id]
        local affordable = (state.Coins or 0) >= (item.Price or 0) + CFG.PathReserve
        if unlocked or affordable then
            local score = pathScore(item)
            if score > bestScore then
                best, bestScore = id, score
            end
        end
    end
    return best
end

local function pathStep(state, idle)
    if not CFG.AutoPath or not idle then
        return false
    end
    local want = bestPath(state)
    if not want or state.SelectedLayout == want then
        return false
    end
    if os.clock() < (S.pathCooldown or 0) then
        return false
    end

    local item = PathsCfg.Items[want]
    local unlocked = state.Layouts and state.Layouts[want]

    S.pathCooldown = os.clock() + 20
    if not unlocked then
        if not remote("UnlockPath", want) then
            return false
        end
        task.wait(0.6)
        log("beli layout " .. want .. " (" .. tostring(item.DisplayName) .. ", " .. tostring(item.Price) .. " coins)")
    end
    if remote("SelectPath", want) then
        log("pindah layout " .. want .. " (" .. tostring(item and item.DisplayName) .. ")")
        return true
    end
    return false
end

-- BoostTurret itu hadiah gratis dari game (Premium.BoostAvailable), 300 detik
-- damage 2x untuk satu turret. Dipakai ke turret DPS tertinggi begitu tersedia.
local function boostStep(state)
    if not (state.Premium and state.Premium.BoostAvailable) then
        return false
    end
    if os.clock() < (S.boostCooldown or 0) then
        return false
    end
    S.boostCooldown = os.clock() + 30

    local best, bestDps = nil, -1
    for _, t in pairs(state.Turrets or {}) do
        local dps = turretDps(t.TurretId, t.Level or 1)
        if t.Id and dps > bestDps then
            best, bestDps = t, dps
        end
    end
    if best and remote("BoostTurret", best.Id) then
        log("boost turret #" .. best.Id .. " (" .. best.TurretId .. " L" .. tostring(best.Level) .. ")")
        return true
    end
    return false
end

local function milestoneStep(state)    local claimed = state.Milestones or {}
    for _, item in ipairs(MilestonesCfg.Items or {}) do
        if (state.HighestWave or 0) >= item.Wave and not claimed[item.Wave] then
            local ok = remote("ClaimMilestone", item.Wave)
            if ok then
                log("klaim milestone wave " .. item.Wave .. " (" .. item.Label .. ")")
            end
        end
    end
end

local function waveStep()
    local state = fetchState()
    if not state then
        return
    end

    milestoneStep(state)

    local best = state.HighestWave or 0
    if best >= CFG.StopWaveAt then
        S.status = "target wave tercapai (" .. best .. ")"
        return
    end

    local phase = state.Wave and state.Wave.Phase
    local idle = phase ~= "Active"
    local autoOn = state.Settings and state.Settings.AutoNextWave

    boostStep(state)

    if pathStep(state, idle) then
        return
    end

    -- AUTO NEXT bikin jeda antar-wave cuma sekejap, padahal server hanya mau
    -- menerima deposit/ganti turret saat idle. Jadi tiap jeda: matikan toggle,
    -- kerjakan turret, lalu nyalakan lagi begitu tidak ada yang bisa dibayar.
    -- Jendela dibatasi BuildWindow detik supaya panen yang terus masuk tidak
    -- menahan wave selamanya.
    local wantHold = CFG.AutoNext and idle and CFG.Turret and hasEconomyWork(state)
    if wantHold then
        S.buildUntil = S.buildUntil or (os.clock() + (CFG.BuildWindow or 25))
    else
        S.buildUntil = nil
    end

    if wantHold and os.clock() < (S.buildUntil or 0) then
        S.buildHold = true
        if autoOn and os.clock() >= (S.autoNextCooldown or 0) then
            S.autoNextCooldown = os.clock() + 3
            pcall(function()
                Remotes.SetSetting:FireServer("AutoNextWave", false)
            end)
        end
        S.status = "bangun turret (auto next ditahan)"
        return
    end

    S.buildHold = false
    S.buildUntil = nil
    if CFG.AutoNext and not autoOn and os.clock() >= (S.autoNextCooldown or 0) then
        S.autoNextCooldown = os.clock() + 3
        pcall(function()
            Remotes.SetSetting:FireServer("AutoNextWave", true)
        end)
    end

    if idle then
        if turretCount(state) >= CFG.MinTurretsBeforeWave then
            local ok = remote("StartWave")
            if ok then
                log("start wave " .. tostring(state.NextWave))
            end
        end
    else
        S.status = "wave " .. tostring(state.NextWave) .. " berjalan"
    end
end

-- ============================================================
-- MODULE 5: UGC
-- ============================================================

local function checkOwned(assetId)
    local ok, owns = pcall(function()
        return MarketplaceService:PlayerOwnsAsset(LP, assetId)
    end)
    return ok and owns
end

local function ugcStep()
    local state = fetchState()
    if not state then
        return
    end
    if not UgcCfg.Enabled then
        return
    end

    local best = state.HighestWave or 0
    for i, slot in ipairs(UgcCfg.Slots) do
        local cd = S.claimCooldown[i] or 0
        if best >= slot.RequiredWave and os.clock() >= cd then
            S.claimCooldown[i] = os.clock() + CFG.UgcRetrySeconds

            if S.owned[i] or checkOwned(slot.AssetId) then
                S.owned[i] = true
            else
                local ok = remote("PromptPurchase", "Ugc:" .. i)
                if ok then
                    log("klaim UGC " .. slot.Name .. " (wave " .. slot.RequiredWave .. ")")
                end
                task.wait(1.5)
                if checkOwned(slot.AssetId) then
                    S.owned[i] = true
                    log("UGC masuk: " .. slot.Name)
                end
            end
        end
    end
end

-- ============================================================
-- MODULE 6: STOCK WATCH
-- ============================================================

local function stockStep(force)
    if not CFG.Stock then
        return
    end
    if not force and (os.clock() - S.lastStockPoll) < CFG.StockPollSeconds then
        return
    end
    S.lastStockPoll = os.clock()

    for _, slot in ipairs(UgcCfg.Slots) do
        local ok, info = pcall(function()
            return MarketplaceService:GetProductInfo(slot.AssetId, Enum.InfoType.Asset)
        end)
        if ok and info then
            local prev = S.stock[slot.AssetId]
            local left = info.Remaining
            S.stock[slot.AssetId] = left
            if prev ~= nil and left ~= nil and left < prev then
                log("stok " .. slot.Name .. " turun " .. prev .. " -> " .. left)
            end
        end
    end
end

-- ============================================================
-- ANTI AFK
-- ============================================================

task.spawn(function()
    while alive() do
        task.wait(110)
        if alive() then
            pcall(function()
                -- VirtualUser reset idle Roblox; tidak menggerakkan karakter,
                -- jadi tidak memicu AntiCheat speed/teleport game.
                local vu = game:GetService("VirtualUser")
                vu:CaptureController()
                vu:ClickButton2(Vector2.new())
            end)
            pcall(function()
                local char = LP.Character
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if hum then
                    hum.Jump = true
                end
            end)
        end
    end
end)

-- ============================================================
-- GUI
-- ============================================================

local COL = {
    bg = Color3.fromRGB(16, 17, 22),
    panel = Color3.fromRGB(24, 26, 33),
    line = Color3.fromRGB(40, 43, 54),
    text = Color3.fromRGB(232, 236, 245),
    dim = Color3.fromRGB(140, 148, 165),
    on = Color3.fromRGB(58, 190, 110),
    off = Color3.fromRGB(120, 78, 78),
    accent = Color3.fromRGB(122, 92, 230),
}

local gui = Instance.new("ScreenGui")
gui.Name = "IPUY_GD"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999
gui.Parent = LP:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(292, 396)
frame.Position = UDim2.new(0, 16, 0, 130)
frame.BackgroundColor3 = COL.bg
frame.BorderSizePixel = 0
frame.Active = true
frame.Draggable = true
frame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = frame

local stroke = Instance.new("UIStroke")
stroke.Color = COL.line
stroke.Parent = frame

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 34)
header.BackgroundColor3 = COL.panel
header.BorderSizePixel = 0
header.Parent = frame

local headCorner = Instance.new("UICorner")
headCorner.CornerRadius = UDim.new(0, 8)
headCorner.Parent = header

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -40, 1, 0)
title.Position = UDim2.new(0, 12, 0, 0)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.TextColor3 = COL.text
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "IPUY GD  v" .. CFG.Version .. "  |  Grow & Defend"
title.Parent = header

local close = Instance.new("TextButton")
close.Size = UDim2.fromOffset(22, 22)
close.Position = UDim2.new(1, -30, 0, 6)
close.BackgroundColor3 = COL.line
close.BorderSizePixel = 0
close.AutoButtonColor = true
close.Font = Enum.Font.GothamBold
close.TextSize = 13
close.TextColor3 = COL.text
close.Text = "X"
close.Parent = header

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 5)
closeCorner.Parent = close

close.MouseButton1Click:Connect(function()
    frame.Visible = not frame.Visible
end)

local list = Instance.new("Frame")
list.Size = UDim2.new(1, -16, 0, 190)
list.Position = UDim2.new(0, 8, 0, 42)
list.BackgroundTransparency = 1
list.Parent = frame

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

local toggles = {}

local function makeToggle(order, key, label)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 26)
    btn.BackgroundColor3 = CFG[key] and COL.on or COL.off
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = false
    btn.Font = Enum.Font.GothamMedium
    btn.TextSize = 12
    btn.TextColor3 = COL.text
    btn.TextXAlignment = Enum.TextXAlignment.Left
    btn.Text = "  " .. label .. (CFG[key] and "   [ON]" or "   [OFF]")
    btn.LayoutOrder = order
    btn.Parent = list

    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 5)
    c.Parent = btn

    btn.MouseButton1Click:Connect(function()
        CFG[key] = not CFG[key]
        btn.BackgroundColor3 = CFG[key] and COL.on or COL.off
        btn.Text = "  " .. label .. (CFG[key] and "   [ON]" or "   [OFF]")
    end)

    toggles[key] = btn
    return btn
end

makeToggle(1, "Farm", "Auto Farm (tanam + panen)")
makeToggle(2, "Sell", "Auto Sell")
makeToggle(3, "Turret", "Auto Turret (craft + upgrade)")
makeToggle(4, "Wave", "Auto Wave")
makeToggle(5, "Ugc", "Auto Claim UGC")
makeToggle(6, "Stock", "Stock Watch UGC")

local statusBox = Instance.new("Frame")
statusBox.Size = UDim2.new(1, -16, 0, 86)
statusBox.Position = UDim2.new(0, 8, 0, 238)
statusBox.BackgroundColor3 = COL.panel
statusBox.BorderSizePixel = 0
statusBox.Parent = frame

local sbCorner = Instance.new("UICorner")
sbCorner.CornerRadius = UDim.new(0, 6)
sbCorner.Parent = statusBox

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -16, 1, -8)
statusLabel.Position = UDim2.new(0, 8, 0, 4)
statusLabel.BackgroundTransparency = 1
statusLabel.Font = Enum.Font.Code
statusLabel.TextSize = 11
statusLabel.TextColor3 = COL.dim
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextYAlignment = Enum.TextYAlignment.Top
statusLabel.TextWrapped = true
statusLabel.Text = "siap"
statusLabel.Parent = statusBox

local refresh = Instance.new("TextButton")
refresh.Size = UDim2.new(1, -16, 0, 26)
refresh.Position = UDim2.new(0, 8, 1, -34)
refresh.BackgroundColor3 = COL.accent
refresh.BorderSizePixel = 0
refresh.Font = Enum.Font.GothamBold
refresh.TextSize = 12
refresh.TextColor3 = COL.text
refresh.Text = "REFRESH STATUS"
refresh.Parent = frame

local rCorner = Instance.new("UICorner")
rCorner.CornerRadius = UDim.new(0, 5)
rCorner.Parent = refresh

local lastStatus = ""
local function renderStatus()
    local state = S.state
    if not state then
        statusLabel.Text = "menunggu state..."
        return
    end
    local best = state.HighestWave or 0
    local owned, total = 0, #UgcCfg.Slots
    local stockParts = {}
    for i, slot in ipairs(UgcCfg.Slots) do
        if S.owned[i] then
            owned = owned + 1
        end
        local left = S.stock[slot.AssetId]
        if left ~= nil then
            stockParts[#stockParts + 1] = slot.RequiredWave..":"..tostring(left)
        end
    end

    local lines = {
        "wave   best " .. tostring(best) .. " / next " .. tostring(state.NextWave),
        "coins  " .. tostring(state.Coins),
        "turret " .. turretCount(state) .. " / " .. tostring(TurretsCfg.MaxPlaced) .. "  lv" .. tostring(S.avgLevel or 1) .. "  dps " .. tostring(S.totalDps or 0),
        "ugc    " .. owned .. "/" .. total .. " dimiliki" .. (#stockParts > 0 and ("  stok " .. table.concat(stockParts, " ")) or ""),
        "status " .. S.status,
    }
    if S.log[1] then
        lines[#lines + 1] = ""
        for i = 1, math.min(3, #S.log) do
            lines[#lines + 1] = S.log[i]
        end
    end
    local text = table.concat(lines, "\n")
    if text ~= lastStatus then
        lastStatus = text
        statusLabel.Text = text
    end
end

refresh.MouseButton1Click:Connect(function()
    fetchState(true)
    stockStep(true)
    renderStatus()
end)

-- ============================================================
-- MAIN LOOP
-- ============================================================

genv.__GDStop = function()
    S.running = false
    if gui and gui.Parent then
        gui.Parent = nil
    end
    genv.__GDStop = nil
    print("[IPUY GD] stopped")
end

log("v" .. CFG.Version .. " aktif")

local function runStep(label, fn)
    local ok, err = pcall(fn)
    if not ok then
        S.status = label .. " gagal: " .. tostring(err):sub(1, 70)
        log(label .. " gagal: " .. tostring(err):sub(1, 70))
    end
    return ok
end

local function loop(interval, fn)
    task.spawn(function()
        while alive() do
            runStep("loop", fn)
            task.wait(interval)
        end
    end)
end

-- farm jalan sendiri: panen butuh berjalan kaki, jangan tahan modul lain
loop(1.5, function()
    if CFG.Farm then
        farmStep()
    end
end)

loop(2, function()
    if CFG.Sell then
        sellStep()
    end
    if CFG.Turret then
        turretStep()
    end
end)

loop(2, function()
    if CFG.Wave then
        waveStep()
    end
    if CFG.Ugc then
        ugcStep()
    end
    stockStep(false)
    renderStatus()
end)
