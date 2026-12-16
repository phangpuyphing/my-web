--!nocheck
--[[
    ============================================================
    IPUY GD - Grow & Defend  v3.2.0
    Target: Fedora + Clockworks (Wave 200)
    Single file, Supabase-ready, no external library.
    ============================================================
    GUI: dashboard tab, semua fitur default OFF, layout aman di mobile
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
local WavesCfg = require(Config.Waves)
local EnemiesCfg = require(Config.Enemies)
local TurretMath = require(Shared.TurretMath)

local genv = (type(getgenv) == "function" and getgenv()) or _G
if type(genv.__GDStop) == "function" then
    pcall(genv.__GDStop)
end

-- ============================================================
-- CONFIG
-- ============================================================

local CFG = {
    Version = "3.3.1",

    -- Logo IPUY HUB. Dua cara, dipakai berurutan:
    -- 1. LogoFile  = file PNG di folder Workspace executor (tanpa upload).
    --    Kalau belum ada, diunduh sekali dari hub lalu disimpan.
    -- 2. LogoAsset = id Decal Roblox, kalau PNG-nya sudah di-upload.
    -- Kalau dua-duanya kosong/gagal, panel pakai wordmark teks.
    LogoFile = "IPUY/ipuy-hub-mark.png",         -- mark persegi, untuk brand bar sidebar
    LogoFileWide = "IPUY/ipuy-hub-banner.png",   -- banner 3:1 (cadangan)
    HeroWide = "IPUY/ipuy-hero-wide-v3.png",        -- latar kartu hero desktop
    HeroPhone = "IPUY/ipuy-hero-phone-v3.png",      -- latar kartu hero layar sempit
    LogoAsset = 0,

    -- Semua modul default OFF. User yang menyalakan sendiri dari panel.
    Farm = false,
    Sell = false,
    Turret = false,
    Wave = false,
    Ugc = false,
    Stock = false,
    AntiAfk = false,            -- reset idle Roblox (VirtualUser), aman di mobile & PC
    AutoBoost = false,          -- pakai BoostTurret gratis 300 detik

    CropMode = "auto",          -- "auto" = pilih ROI terbaik, atau nama crop manual
    MaxSeedPrice = 300,         -- jangan beli seed di atas harga ini (naikkan kalau modal sudah besar)
    SeedBuyAmount = 8,          -- seed per pembelian
    KeepCoins = 500,            -- sisakan coins, jangan habis untuk seed
    ProtectRare = false,        -- proteksi crop rarity Rare+ dari SellAll

    FeedTarget = 400,           -- simpan sebanyak ini crop bahan upgrade; sisanya dijual jadi coins
    AutoNext = false,           -- pakai toggle AUTO NEXT bawaan game (SetSetting), bukan spam StartWave
    BuildWindow = 25,           -- detik maksimal wave ditahan untuk upgrade/ganti turret
    PreferredPath = 4,          -- layout awal sebelum auto-path memilih yang lebih panjang
    AutoPath = false,           -- beli/pilih layout dengan skor panjang/HP terbaik
    PathReserve = 25000,        -- coins yang tidak boleh dipakai beli layout
    TargetStrongest = false,    -- set semua turret ke targeting Strongest (bos tidak bocor)
    SwapFactor = 3.0,           -- turret pengganti harus >= 3x DPS turret terlemah
    MinTurretsBeforeWave = 1,   -- wave jalan setelah minimal sekian turret terpasang
    StopWaveAt = 200,           -- berhenti start wave setelah HighestWave ini
    -- Base hancur TIDAK menaikkan HighestWave, jadi wave yang sama bisa diulang
    -- selamanya oleh AUTO NEXT game. Setelah segini kali gagal, wave ditahan
    -- sampai DPS turret cukup. 0 = jangan pernah menahan.
    MaxWaveFails = 2,
    PreferHigherTurrets = true, -- auto ganti turret rendah level ke turret lebih kuat

    UgcRetrySeconds = 6,
    StockPollSeconds = 300,

    HarvestWalkTimeout = 22,
    RemoteCooldown = 0.35,      -- jeda minimum antar remote (ms pengaman SpamRefusals)
    Debug = false,              -- true = log detail farm/tanam ke console

    -- Hotkey buka/tutup panel di PC dan mobile-keyboard. Dipilih dari tab
    -- Settings; sengaja bukan RightShift karena sering ketabrak overlay lain.
    ToggleKey = "Insert",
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
    tpCooldown = 0,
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

-- Remote game sendiri: tombol GARDEN di TopBar memanggil ini juga, jadi ini
-- jalur resmi, bukan teleport paksa. Dipakai kalau karakter tertinggal di plaza
-- atau nyangkut di emperan toko — MoveTo tidak bisa menembus bangunan.
local function goGarden(timeout)
    local char = LP.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then
        return false
    end
    local before = hrp.Position
    pcall(function()
        Remotes.Teleport:FireServer("Garden")
    end)
    local t0 = os.clock()
    while os.clock() - t0 < (timeout or 4) do
        task.wait(0.2)
        char = LP.Character
        hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then
            return false
        end
        if (hrp.Position - before).Magnitude > 60 then
            return true
        end
    end
    return false
end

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

    -- Bed bisa 200+ studs dari plaza. Kalau jauh, lompat lewat tombol GARDEN
    -- dulu; jalan kaki sejauh itu hampir selalu berakhir nyangkut.
    if (hrp.Position - pos).Magnitude > 90 and os.clock() >= (S.tpCooldown or 0) then
        S.tpCooldown = os.clock() + 10
        if goGarden() then
            char = LP.Character
            hum = char and char:FindFirstChildOfClass("Humanoid")
            hrp = char and char:FindFirstChild("HumanoidRootPart")
            if not hum or not hrp then
                return false
            end
        end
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
        elseif os.clock() - stuckSince > 2.5 then
            -- nyangkut di undakan/emperan: lompat dulu sebelum menyerah
            pcall(function()
                hum.Jump = true
            end)
            if os.clock() - stuckSince > 8 then
                return false -- jangan teleport paksa, anti-cheat jaga posisi
            end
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

-- Berat satu wave: total HP semua monster x pengali layout, lalu dibagi waktu
-- monster berjalan menyusuri lane. Hasilnya perkiraan DPS yang harus ada di
-- lane supaya wave itu tidak bocor. Dipakai untuk menahan wave yang mustahil.
local function waveLoad(state, waveIndex)
    local ok, plan = pcall(function()
        return WavesCfg.Build(waveIndex)
    end)
    if not ok or type(plan) ~= "table" or type(plan.Spawns) ~= "table" then
        return nil
    end

    local scale = plan.HealthScale or 1
    local total = 0
    for _, spawn in ipairs(plan.Spawns) do
        local id = spawn.Type or spawn.Enemy or spawn.Id or spawn.Name
        local enemy = EnemiesCfg.Items and EnemiesCfg.Items[id]
        local hp = enemy and (enemy.Health or enemy.HP) or 0
        total = total + hp * scale * (spawn.Count or 1)
    end
    if total <= 0 then
        return nil
    end

    -- layout aktif mengubah HP monster; lane-nya menentukan lama monster di jalur
    local layoutId = state.SelectedLayout
    local healthMult, length = 1, 170
    for _, p in pairs(PathsCfg.Items or {}) do
        if p.Id == layoutId or p.DisplayName == layoutId then
            healthMult = p.MonsterHealth or 1
            length = p.Length or length
            break
        end
    end

    total = total * healthMult
    -- kecepatan monster 4..14, rata-rata ~6; lane 604 butuh ~100 detik
    local travel = math.max(length / 6, 12)
    return {
        hp = total,
        travel = travel,
        need = total * 1.6 / travel,
    }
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
    if not CFG.AutoBoost then
        return false
    end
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

    -- ============================================================
    -- DETEKSI WAVE GAGAL
    -- Base hancur tidak menaikkan HighestWave, jadi AUTO NEXT game akan
    -- mengulang wave yang sama terus-menerus tanpa kemajuan. Hitung berapa kali
    -- wave ini dicoba, dan tahan kalau DPS yang terpasang masih jauh di bawah
    -- kebutuhan wave itu.
    -- ============================================================
    local target = state.NextWave or 0
    S.waveTries = S.waveTries or {}
    local tries = S.waveTries[target] or { starts = 0, fails = 0 }

    if phase == "Active" then
        if not tries.wasActive then
            tries.wasActive = true
            tries.starts = tries.starts + 1
        end
    elseif tries.wasActive then
        tries.wasActive = false
        if (best or 0) < target then
            tries.fails = tries.fails + 1
            log(string.format("wave %d gagal (%d/%d)", target, tries.fails, CFG.MaxWaveFails or 0))
        end
    end
    S.waveTries[target] = tries

    local load = waveLoad(state, target)
    S.waveLoad = load

    local dpsSum = 0
    for _, t in pairs(state.Turrets or {}) do
        dpsSum = dpsSum + turretDps(t.TurretId, t.Level or 1)
    end

    local tooWeak = load ~= nil and dpsSum < load.need
    local tooManyFails = (CFG.MaxWaveFails or 0) > 0 and tries.fails >= (CFG.MaxWaveFails or 0)
    -- MaxWaveFails = 0 mematikan penahan sepenuhnya: wave jalan seperti versi
    -- lama. Ini tombol pelepas kalau penahan terasa salah.
    local blocked = false
    if (CFG.MaxWaveFails or 0) > 0 then
        if load then
            -- DPS sudah cukup: riwayat gagal tidak relevan lagi, wave boleh jalan.
            blocked = tooWeak
        else
            blocked = tooManyFails
        end
    end

    S.waveBlock = blocked
    if not blocked and load then
        tries.fails = 0
    end
    if blocked then
        S.status = string.format("wave %d ditahan: dps %d / butuh %d", target, math.floor(dpsSum),
            math.floor(load and load.need or 0))
        -- matikan AUTO NEXT game, kalau tidak wave yang sama langsung diulang
        if autoOn and os.clock() >= (S.autoNextCooldown or 0) then
            S.autoNextCooldown = os.clock() + 3
            pcall(function()
                Remotes.SetSetting:FireServer("AutoNextWave", false)
            end)
        end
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
-- ANTI AFK (default OFF, dinyalakan dari tab Player)
-- ============================================================

task.spawn(function()
    while alive() do
        task.wait(110)
        if alive() and CFG.AntiAfk then
            pcall(function()
                -- CaptureController reset idle Roblox tanpa menggerakkan karakter,
                -- jadi tidak memicu AntiCheat speed/teleport game.
                local vu = game:GetService("VirtualUser")
                vu:CaptureController()
                vu:ClickButton2(Vector2.new())
            end)
        end
    end
end)

-- ============================================================
-- GUI  (gaya dashboard: sidebar tab, kartu, switch pill)
-- Semua fitur default OFF. Hanya jalan setelah user menyalakan sendiri.
-- Aman di mobile: layout sempit otomatis, tab jadi strip di atas,
-- target sentuh 54 px, drag pakai touch, tanpa keyboard.
-- ============================================================

local TweenService = game:GetService("TweenService")
local StatsNet = game:GetService("Stats")

-- Palet diambil dari logo IPUY HUB: magenta, kuning, dan outline maroon tua.
local COL = {
    bg = Color3.fromRGB(23, 3, 16),
    side = Color3.fromRGB(30, 4, 21),
    card = Color3.fromRGB(39, 7, 27),
    card2 = Color3.fromRGB(52, 11, 35),
    line = Color3.fromRGB(78, 18, 52),
    text = Color3.fromRGB(255, 246, 250),
    dim = Color3.fromRGB(192, 140, 168),
    sub = Color3.fromRGB(214, 168, 192),
    tabOff = Color3.fromRGB(226, 186, 208),
    gold = Color3.fromRGB(255, 210, 63),
    gold2 = Color3.fromRGB(255, 228, 128),
    pink = Color3.fromRGB(255, 61, 154),
    pink2 = Color3.fromRGB(255, 125, 186),
    maroon = Color3.fromRGB(128, 13, 70),
    off = Color3.fromRGB(85, 19, 47),
    ok = Color3.fromRGB(74, 222, 128),
    bad = Color3.fromRGB(255, 90, 122),
}

local FONT = Enum.Font.Gotham
local FONTB = Enum.Font.GothamBold
local FONTM = Enum.Font.GothamMedium

local viewportSize = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
-- Override buat uji layout: getgenv().IPUY_GD_FORCE_NARROW = true lalu reload,
-- panel dipaksa pakai layout HP walaupun dibuka di PC. Hapus lagi setelah selesai.
local forceNarrow = typeof(getgenv) == "function" and getgenv().IPUY_GD_FORCE_NARROW == true
-- HP landscape punya viewport lebar (780 px) tapi tinggi cuma ~360 px, jadi
-- cek lebar saja tidak cukup: sentuh tanpa keyboard juga dihitung sempit.
local narrow = forceNarrow or viewportSize.X < 720 or isMobile

-- Di HP landscape tinggi layar bisa cuma ~360 px. Batas bawah lama 440 bikin
-- panel lebih tinggi dari layar, jadi footer dan tombol bawah terpotong.
local WIN_W = math.clamp(viewportSize.X - 20, 300, 640)
local WIN_H = narrow
    and math.clamp(viewportSize.Y - 48, 300, 580)
    or math.clamp(viewportSize.Y - 120, 300, 430)
local SIDE_W = narrow and 0 or 148
local ROW_H = narrow and 54 or 48

local function new(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do
        o[k] = v
    end
    if parent then
        o.Parent = parent
    end
    return o
end

local function corner(o, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = o
    return c
end

local function stroke(o, color, th)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = th or 1
    s.Parent = o
    return s
end

local function label(parent, text, size, color, font, xAlign)
    return new("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = text,
        TextSize = size,
        TextColor3 = color,
        Font = font or FONT,
        TextXAlignment = xAlign or Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
    }, parent)
end

-- Wordmark gaya stiker logo IPUY HUB: bayangan maroon, rim magenta, isi kuning/pink.
-- Tiga label bertumpuk, karena TextLabel cuma bisa satu UIStroke.
local function wordmark(parent, x, y, w, h, fontSize, richText, align)
    local rim = math.max(2, math.floor(fontSize / 5))

    local function layer(dx, dy, color, thickness, strokeColor)
        local l = new("TextLabel", {
            Size = UDim2.new(0, w, 0, h),
            Position = UDim2.fromOffset(x + dx, y + dy),
            BackgroundTransparency = 1,
            Text = richText,
            RichText = true,
            TextSize = fontSize,
            Font = Enum.Font.GothamBlack,
            TextColor3 = color,
            TextXAlignment = align or Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
        }, parent)
        local st = stroke(l, strokeColor or color, thickness)
        st.LineJoinMode = Enum.LineJoinMode.Round
        return l
    end

    layer(0, math.max(1, math.floor(fontSize / 12)), COL.maroon, rim + 1, COL.maroon)
    layer(0, 0, COL.pink, rim + 2, COL.pink)
    return layer(0, 0, COL.text, math.max(1, math.floor(rim / 2)), COL.maroon)
end

-- lebar teks asli, dipakai untuk menaruh bintang di sebelah wordmark
local TextService = game:GetService("TextService")
local function wordmarkWidth(fontSize)
    local size = TextService:GetTextSize("IPUY HUB", fontSize, Enum.Font.GothamBlack, Vector2.new(2000, 400))
    return size.X
end

-- bintang empat sudut: dua sayap tipis menyilang
local function sparkle(parent, cx, cy, size, color)
    local wrap = new("Frame", {
        Size = UDim2.fromOffset(size, size),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromOffset(cx, cy),
        BackgroundTransparency = 1,
    }, parent)
    -- inti belah ketupat + dua lengan pendek: di ukuran 8-20 px terbaca
    -- sebagai kilau bintang, bukan tanda plus
    for _, horizontal in ipairs({ true, false }) do
        local arm = new("Frame", {
            Size = horizontal and UDim2.fromScale(1, 0.16) or UDim2.fromScale(0.16, 1),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            BackgroundColor3 = color,
            BorderSizePixel = 0,
        }, wrap)
        corner(arm, math.max(1, math.floor(size * 0.06)))
    end
    local core = new("Frame", {
        Size = UDim2.fromScale(0.56, 0.56),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        BackgroundColor3 = color,
        BorderSizePixel = 0,
        Rotation = 45,
    }, wrap)
    corner(core, math.max(1, math.floor(size * 0.08)))
    return wrap
end

-- Logo diambil dari file lokal. Kalau belum ada, diunduh sekali dari hub
-- lalu disimpan, jadi user lain ikut dapat gambar yang sama tanpa upload Decal.
local LOGO_BASE = "https://raw.githubusercontent.com/phangpuyphing/my-web/main/hub/assets/"

local function ensureLogoFile(path, url)
    if typeof(isfile) == "function" and isfile(path) then
        return true
    end
    if typeof(writefile) ~= "function" or typeof(isfile) ~= "function" then
        return false
    end
    local ok, body = pcall(function()
        return game:HttpGet(url, true)
    end)
    if not ok or type(body) ~= "string" or #body < 512 then
        return false
    end
    local wrote = pcall(function()
        writefile(path, body)
    end)
    return wrote and isfile(path)
end

-- Sumber gambar logo: file lokal dulu (tanpa upload), lalu Decal Roblox.
local function logoSource(file)
    if file and file ~= "" and typeof(getcustomasset) == "function" then
        ensureLogoFile(file, LOGO_BASE .. file:match("[^/]+$"))
        local ok, id = pcall(function()
            return getcustomasset(file)
        end)
        if ok and type(id) == "string" and id ~= "" then
            return id
        end
    end
    if CFG.LogoAsset and CFG.LogoAsset > 0 then
        return "rbxassetid://" .. tostring(CFG.LogoAsset)
    end
    return nil
end

-- Bingkai gambar logo. Gambarnya sudah punya latar sendiri, jadi full-bleed
-- dengan sudut membulat — bukan kartu putih dengan padding.
local function logoCard(parent, x, y, w, h, src, scale)
    local card = new("Frame", {
        Size = UDim2.fromOffset(w, h),
        Position = UDim2.fromOffset(x, y),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, parent)
    corner(card, math.max(4, math.floor(math.min(w, h) * 0.18)))
    local img = new("ImageLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = src,
        ScaleType = scale or Enum.ScaleType.Fit,
    }, card)
    img.Name = "LogoImage"
    return card
end

local WORDMARK = '<font color="#FFD23F">IPUY</font> <font color="#FF7DBA">HUB</font>'

local oldGui = LP:FindFirstChild("PlayerGui") and LP.PlayerGui:FindFirstChild("IPUY_GD")
if oldGui then
    oldGui:Destroy()
end

local gui = new("ScreenGui", {
    Name = "IPUY_GD",
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    IgnoreGuiInset = true,
    -- di atas GUI game: panel tidak boleh ketutup popup menang/kalah
    DisplayOrder = 1000000,
}, LP:WaitForChild("PlayerGui"))

local frame = new("Frame", {
    Name = "Window",
    Size = UDim2.fromOffset(WIN_W, WIN_H),
    Position = narrow and UDim2.fromOffset(10, 74) or UDim2.fromOffset(24, 90),
    BackgroundColor3 = COL.bg,
    BorderSizePixel = 0,
    Active = true,
}, gui)
corner(frame, 12)
stroke(frame, COL.line, 1)

-- ============================================================
-- FLOATING BUBBLE (muncul cuma saat panel disembunyikan)
-- Bisa digeser dengan jari/mouse, sekali tap = buka panel.
-- Di PC tetap bisa pakai hotkey (default Insert, bisa diganti ke RightShift).
-- ============================================================

local FAB_SIZE = 46

-- TextButton, bukan Frame: engine ini menelan InputBegan kalau objek paling atas
-- cuma TextLabel pasif. TextButton di sini jadi satu-satunya permukaan sentuh.
local fab = new("TextButton", {
    Name = "Bubble",
    Size = UDim2.fromOffset(FAB_SIZE, FAB_SIZE),
    Position = UDim2.fromOffset(10, 120),
    BackgroundColor3 = COL.card2,
    BackgroundTransparency = 0.08,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Active = true,
    Text = "IP",
    Font = FONTB,
    TextSize = 12,
    TextColor3 = COL.gold,
    ZIndex = 50,
    Visible = false,
}, gui)
corner(fab, FAB_SIZE / 2)
local fabStroke = stroke(fab, COL.pink, 2)
fabStroke.Transparency = 0.25

-- drag state
local fabDragging = false
local fabMoved = false
local fabTapOk = false
local fabStartInput = nil
local fabStartPos = nil

local function clampFab(x, y)
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local maxX = math.max(0, vp.X - FAB_SIZE)
    local maxY = math.max(0, vp.Y - FAB_SIZE)
    return math.clamp(x, 0, maxX), math.clamp(y, 0, maxY)
end

fab.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        fabDragging = true
        fabMoved = false
        fabTapOk = false
        fabStartInput = Vector2.new(input.Position.X, input.Position.Y)
        fabStartPos = Vector2.new(fab.Position.X.Offset, fab.Position.Y.Offset)
    end
end)

UserInputService.InputChanged:Connect(function(input)
    if not fabDragging then
        return
    end
    if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
        return
    end
    local dx = input.Position.X - fabStartInput.X
    local dy = input.Position.Y - fabStartInput.Y
    if math.abs(dx) + math.abs(dy) > 8 then
        fabMoved = true
    end
    local x, y = clampFab(fabStartPos.X + dx, fabStartPos.Y + dy)
    fab.Position = UDim2.fromOffset(x, y)
end)

UserInputService.InputEnded:Connect(function(input)
    if not fabDragging then
        return
    end
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        fabDragging = false
        -- jarak press->release, bukan flag lengket: kalau jari cuma goyang 1 px
        -- tetap dihitung tap, kalau benar-benar diseret panel tidak ikut kebuka
        local dist = 0
        if fabStartInput then
            dist = (Vector2.new(input.Position.X, input.Position.Y) - fabStartInput).Magnitude
        end
        fabTapOk = dist <= 8
        if fabTapOk then
            frame.Visible = true
        end
    end
end)

-- tap: MouseButton1Click paling andal, InputEnded dipakai untuk sentuhan
fab.MouseButton1Click:Connect(function()
    if not fabTapOk then
        return
    end
    frame.Visible = true
end)

-- satu sumber kebenaran: siapa pun yang mengubah frame.Visible, bubble ikut
frame:GetPropertyChangedSignal("Visible"):Connect(function()
    fab.Visible = not frame.Visible
end)
fab.Visible = not frame.Visible

-- ============================================================
-- SIDEBAR / TAB STRIP
-- ============================================================

local side = new("Frame", {
    Size = narrow and UDim2.new(1, 0, 0, 88) or UDim2.new(0, SIDE_W, 1, 0),
    BackgroundColor3 = COL.side,
    BorderSizePixel = 0,
}, frame)
if narrow then
    corner(side, 12)
else
    local c = corner(side, 12)
    local maskTop = new("Frame", {
        Size = UDim2.new(0, 12, 1, 0),
        Position = UDim2.new(1, -6, 0, 0),
        BackgroundColor3 = COL.side,
        BorderSizePixel = 0,
    }, frame)
    maskTop.ZIndex = 2
    c.Parent = side
end

local brandRow = new("Frame", {
    Size = narrow and UDim2.new(1, 0, 0, 40) or UDim2.new(1, 0, 0, 52),
    BackgroundTransparency = 1,
}, side)

local BRAND_SIZE = narrow and 13 or 14
-- Sidebar sempit: mark kecil + nama hub sebagai teks biasa, tanpa efek garis.
local LOGO = logoSource(CFG.LogoFile)
local brandName = new("TextLabel", {
    Size = UDim2.new(1, 0, 0, narrow and 24 or 30),
    BackgroundTransparency = 1,
    Text = "IPUY HUB",
    Font = Enum.Font.GothamBold,
    TextSize = BRAND_SIZE,
    TextColor3 = Color3.fromRGB(255, 255, 255),
    TextXAlignment = Enum.TextXAlignment.Left,
}, brandRow)

if LOGO then
    local m = narrow and 24 or 28
    local mh = math.floor(m * 691 / 780)
    local mx = narrow and 14 or 12
    local my = narrow and 9 or math.floor((52 - mh) / 2)
    logoCard(brandRow, mx, my, m, mh, LOGO, Enum.ScaleType.Fit)
    brandName.Position = UDim2.fromOffset(mx + m + 8, narrow and 8 or math.floor(52 / 2) - 15)
    brandName.Size = UDim2.new(1, -(mx + m + 16), 0, narrow and 24 or 30)
else
    brandName.Position = UDim2.fromOffset(14, narrow and 8 or 11)
    brandName.Size = UDim2.new(1, -28, 0, narrow and 24 or 30)
end
brandName.TextYAlignment = Enum.TextYAlignment.Center

local sideList
if narrow then
    sideList = new("ScrollingFrame", {
        Size = UDim2.new(1, -16, 0, 42),
        Position = UDim2.fromOffset(8, 44),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 0,
        ScrollingDirection = Enum.ScrollingDirection.X,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.X,
    }, side)
    local h = new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, sideList)
    h.Parent = sideList
else
    sideList = new("Frame", {
        Size = UDim2.new(1, 0, 1, -110),
        Position = UDim2.fromOffset(0, 56),
        BackgroundTransparency = 1,
    }, side)
    new("UIListLayout", {
        Padding = UDim.new(0, 4),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, sideList)
    -- tab tidak menempel ke tepi sidebar
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
        PaddingTop = UDim.new(0, 4),
    }, sideList)
end

-- ============================================================
-- CONTENT AREA
-- ============================================================

local content = new("Frame", {
    Size = narrow and UDim2.new(1, 0, 1, -92) or UDim2.new(1, -SIDE_W, 1, 0),
    Position = narrow and UDim2.fromOffset(0, 88) or UDim2.fromOffset(SIDE_W, 0),
    BackgroundTransparency = 1,
}, frame)

local headBar = new("Frame", {
    Size = UDim2.new(1, 0, 0, narrow and 40 or 46),
    BackgroundTransparency = 1,
}, content)
new("TextLabel", {
    Size = UDim2.new(1, -120, 1, 0),
    Position = UDim2.fromOffset(16, 0),
    BackgroundTransparency = 1,
    Text = "DASHBOARD",
    Font = FONTB,
    TextSize = 10,
    TextColor3 = COL.dim,
    TextXAlignment = Enum.TextXAlignment.Left,
}, headBar)

local closeBtn = new("TextButton", {
    Size = UDim2.fromOffset(26, 26),
    Position = UDim2.new(1, -34, 0.5, -13),
    BackgroundColor3 = COL.card2,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Text = "X",
    Font = FONTB,
    TextSize = 11,
    TextColor3 = COL.dim,
}, headBar)
corner(closeBtn, 7)
closeBtn.MouseButton1Click:Connect(function()
    frame.Visible = false
end)

local pages = {}
local pageOrder = {}
local tabs = {}
local activeTab = nil

local function pageFrame(id, order)
    -- sisakan ruang footer (40) + jarak (12) supaya kartu terakhir tidak
    -- ketutup panel status di layar pendek
    local p = new("ScrollingFrame", {
        Name = id,
        -- bawah: 50 px footer + 8 px jarak, tidak ada pita kosong di atas footer
        Size = UDim2.new(1, -32, 1, -(headBar.Size.Y.Offset + 62)),
        Position = UDim2.fromOffset(16, headBar.Size.Y.Offset),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        -- scrollbar disembunyikan: gulir tetap jalan lewat wheel/touch,
        -- tapi tidak ada garis tipis yang nongol di tepi kanan
        ScrollBarThickness = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = false,
    }, content)
    new("UIListLayout", {
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, p)
    new("UIPadding", {
        PaddingTop = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 12),
    }, p)
    -- AutomaticCanvasSize tidak ikut menghitung PaddingBottom, jadi kartu
    -- terakhir tidak bisa digeser penuh ke atas layar. Spacer ini yang memberi
    -- ruang napas di ujung daftar.
    new("Frame", {
        Name = "Tail",
        Size = UDim2.new(1, 0, 0, 14),
        BackgroundTransparency = 1,
        LayoutOrder = 999,
    }, p)
    pages[id] = p
    return p
end

-- Tepi bawah daftar dibuat memudar, bukan terpotong tajam. Tanpa ini baris
-- yang kena batas kelihatan seperti gagal render, padahal cuma perlu digeser.
-- Gradien ditumpuk dari frame tipis; tidak perlu aset gambar.
do
    local FADE_H, STEPS = 18, 9
    local fade = new("Frame", {
        Name = "FadeEdge",
        Size = UDim2.new(1, -32, 0, FADE_H),
        Position = UDim2.new(0, 16, 1, -(62 + FADE_H)),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 6,
    }, content)
    for i = 0, STEPS - 1 do
        local t = i / (STEPS - 1)
        new("Frame", {
            Size = UDim2.new(1, 0, 0, FADE_H / STEPS + 1),
            Position = UDim2.fromOffset(0, math.floor(i * FADE_H / STEPS)),
            BackgroundColor3 = COL.bg,
            -- 0.86, bukan 0.98: baris terakhir masih terbaca samar, jadi tidak
            -- terlihat seperti kartu yang gagal digambar.
            BackgroundTransparency = 1 - t * 0.86,
            BorderSizePixel = 0,
            ZIndex = 6,
        }, fade)
    end
end

local function selectTab(id)
    for tid, p in pairs(pages) do
        p.Visible = (tid == id)
    end
    for tid, btn in pairs(tabs) do
        local on = tid == id
        btn.BackgroundColor3 = on and COL.card2 or COL.side
        local t = btn:FindFirstChild("Caption")
        if t then
            t.TextColor3 = on and COL.gold or COL.tabOff
            t.Font = on and FONTB or FONTM
        end
        local acc = btn:FindFirstChild("Accent")
        if acc then
            acc.Visible = on
        end
    end
    activeTab = id
end

local function addTab(id, text, order)
    local btn = new("TextButton", {
        Size = narrow and UDim2.fromOffset(78, 34) or UDim2.new(1, 0, 0, 34),
        Position = UDim2.fromOffset(0, 0),
        BackgroundColor3 = COL.side,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
        LayoutOrder = order,
        ClipsDescendants = true,
    }, sideList)
    corner(btn, 8)

    local t = new("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = text,
        Font = FONTM,
        TextSize = narrow and 11 or 12,
        TextColor3 = COL.tabOff,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, btn)
    t.Name = "Caption"

    -- penanda tab aktif: garis tipis di kiri (desktop) / bawah (mobile).
    -- Tidak pakai UIStroke, stroke bikin bar terlihat tebal dan berantakan.
    local acc
    if narrow then
        acc = new("Frame", {
            Name = "Accent",
            Size = UDim2.fromOffset(26, 2),
            Position = UDim2.new(0.5, -13, 1, -5),
            BackgroundColor3 = COL.pink,
            BorderSizePixel = 0,
            Visible = false,
        }, btn)
    else
        acc = new("Frame", {
            Name = "Accent",
            Size = UDim2.fromOffset(3, 16),
            Position = UDim2.new(0, 0, 0.5, -8),
            BackgroundColor3 = COL.pink,
            BorderSizePixel = 0,
            Visible = false,
        }, btn)
    end
    corner(acc, 2)

    btn.MouseButton1Click:Connect(function()
        selectTab(id)
    end)
    tabs[id] = btn
    return btn
end

-- ============================================================
-- KOMPONEN
-- ============================================================

local switches = {}
local switchSet = {}

local function makeSwitch(parent, initial, onChanged)
    local track = new("Frame", {
        Size = UDim2.fromOffset(narrow and 44 or 40, 22),
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        BackgroundColor3 = initial and COL.pink or COL.off,
        BorderSizePixel = 0,
    }, parent)
    corner(track, 11)

    local knob = new("Frame", {
        Size = UDim2.fromOffset(16, 16),
        Position = UDim2.fromOffset(initial and 25 or 3, 3),
        BackgroundColor3 = initial and COL.bg or COL.text,
        BorderSizePixel = 0,
    }, track)
    corner(knob, 8)

    local hit = new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
    }, track)

    local state = initial and true or false

    local apply

    local function fire()
        state = not state
        apply(true)
        if onChanged then
            onChanged(state)
        end
    end

    function apply(animate)
        local info = TweenInfo.new(0.14)
        if animate then
            TweenService:Create(track, info, { BackgroundColor3 = state and COL.pink or COL.off }):Play()
            TweenService:Create(knob, info, {
                Position = UDim2.fromOffset(state and (track.Size.X.Offset - 19) or 3, 3),
                BackgroundColor3 = state and COL.bg or COL.text,
            }):Play()
        else
            track.BackgroundColor3 = state and COL.pink or COL.off
            knob.Position = UDim2.fromOffset(state and (track.Size.X.Offset - 19) or 3, 3)
            knob.BackgroundColor3 = state and COL.bg or COL.text
        end
    end

    apply(false)

    hit.MouseButton1Click:Connect(fire)

    return {
        get = function() return state end,
        toggle = fire,
        set = function(v)
            state = v and true or false
            apply(true)
        end,
    }
end

local function rowCard(parent, order, title, sub, key, onChanged)
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, ROW_H),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = order,
    }, parent)
    corner(row, 9)

    local t = label(row, title, 12, COL.text, FONTM)
    t.Size = UDim2.new(1, -78, 0, 16)
    t.Position = UDim2.fromOffset(12, narrow and 9 or 7)

    local s = label(row, sub or "", 10, COL.sub, FONT)
    s.Name = "Sub"
    s.Size = UDim2.new(1, -78, 0, 14)
    s.Position = UDim2.fromOffset(12, narrow and 28 or 25)
    s.TextTruncate = Enum.TextTruncate.AtEnd

    local apply = function(v)
        if key then
            CFG[key] = v
        end
        if onChanged then
            onChanged(v)
        end
    end

    local sw = makeSwitch(row, key and CFG[key] and true or false, apply)
    if key then
        switches[key] = sw
        -- dipakai __GDSet: ubah toggle dari luar tanpa harus klik
        switchSet[key] = function(v)
            sw.set(v)
            apply(v and true or false)
        end
    end

    -- target sentuh penuh selebar kartu: di mobile 22 px terlalu kecil untuk jempol
    local rowHit = new("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        ZIndex = 0,
    }, row)
    rowHit.MouseButton1Click:Connect(function()
        sw.toggle()
    end)
    rowHit.ZIndex = 0
    for _, c in ipairs(row:GetChildren()) do
        if c ~= rowHit and c:IsA("GuiObject") then
            c.ZIndex = 2
        end
    end
    return row, sw
end

local function section(parent, order, text)
    local l = new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        Text = text,
        Font = FONTB,
        TextSize = 10,
        TextColor3 = COL.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        LayoutOrder = order,
    }, parent)
    return l
end

-- kartu stepper: nilai di tengah, tombol - dan + besar supaya nyaman di layar sentuh
local function stepCard(parent, order, title, get, set, step, minV, maxV, fmt)
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, narrow and 56 or 50),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = order,
    }, parent)
    corner(row, 9)

    local t = label(row, title, 11, COL.text, FONTM)
    t.Size = UDim2.new(1, -150, 1, 0)
    t.Position = UDim2.fromOffset(12, 0)

    local box = new("Frame", {
        Size = UDim2.fromOffset(124, 30),
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        BackgroundColor3 = COL.card2,
        BorderSizePixel = 0,
    }, row)
    corner(box, 8)

    local minus = new("TextButton", {
        Size = UDim2.fromOffset(34, 30),
        BackgroundTransparency = 1,
        Text = "-",
        Font = FONTB,
        TextSize = 16,
        TextColor3 = COL.gold,
    }, box)
    local plus = new("TextButton", {
        Size = UDim2.fromOffset(34, 30),
        Position = UDim2.fromOffset(90, 0),
        BackgroundTransparency = 1,
        Text = "+",
        Font = FONTB,
        TextSize = 16,
        TextColor3 = COL.gold,
    }, box)

    local value = new("TextLabel", {
        Size = UDim2.fromOffset(56, 30),
        Position = UDim2.fromOffset(34, 0),
        BackgroundTransparency = 1,
        Text = "",
        Font = FONTM,
        TextSize = 11,
        TextColor3 = COL.text,
    }, box)

    local function render()
        value.Text = fmt(get())
    end

    minus.MouseButton1Click:Connect(function()
        set(math.max(minV, get() - step))
        render()
    end)
    plus.MouseButton1Click:Connect(function()
        set(math.min(maxV, get() + step))
        render()
    end)

    render()
    return row, render
end

-- ============================================================
-- TAB: MAIN
-- ============================================================

local mainPage = pageFrame("main", 1)

-- banner aslinya 3:1. Kartu dibuat 3:1 juga supaya gambarnya tampil utuh
-- (logo di kanan tidak terpotong), bukan di-crop atau di-stretch.
local HERO_W = WIN_W - SIDE_W - 32
local HERO_H = math.floor(HERO_W / 3)

local hero = new("Frame", {
    Size = UDim2.new(1, 0, 0, HERO_H),
    BackgroundColor3 = COL.card2,
    BorderSizePixel = 0,
    ClipsDescendants = true,
    LayoutOrder = 1,
}, mainPage)
corner(hero, 22)
stroke(hero, COL.line, 1)

local HERO_BG = logoSource(narrow and CFG.HeroPhone or CFG.HeroWide)
if HERO_BG then
    local bg = new("ImageLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = HERO_BG,
        ScaleType = Enum.ScaleType.Stretch,
        ZIndex = 1,
    }, hero)
    bg.Name = "HeroBackground"
end

local HERO_SIZE = narrow and 17 or 20
local textX = 16
local textW = -(textX + 24)
local lineY = function(f) return math.floor(HERO_H * f) end

-- teks polos di atas artwork, susunan seperti kartu Ronix: judul, subjudul,
-- satu baris status. Wordmark bergaya di sini cuma bikin tabrakan warna.
--
-- UIStroke TIDAK dipakai di teks hero. Garis 1-2 px pada huruf 10-20 px lebih
-- tebal dari batang hurufnya sendiri, jadi yang terlihat cuma outline gelap dan
-- judul terbaca hitam di atas banner terang. Bayangan offset 2 px memberi
-- kontras yang sama tanpa memakan isi huruf.
local function heroText(text, size, yOffset, font, color, height)
    local h = height or (size + 8)
    new("TextLabel", {
        Size = UDim2.new(1, textW, 0, h),
        Position = UDim2.fromOffset(textX + 2, yOffset + 2),
        BackgroundTransparency = 1,
        Text = text,
        Font = font,
        TextSize = size,
        TextColor3 = Color3.fromRGB(48, 5, 30),
        TextTransparency = 0.22,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 2,
    }, hero)
    return new("TextLabel", {
        Size = UDim2.new(1, textW, 0, h),
        Position = UDim2.fromOffset(textX, yOffset),
        BackgroundTransparency = 1,
        Text = text,
        Font = font,
        TextSize = size,
        TextColor3 = color,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 3,
    }, hero)
end

local heroTitle = heroText("IPUY HUB", HERO_SIZE, lineY(0.14), Enum.Font.GothamBlack,
    Color3.fromRGB(255, 255, 255), HERO_SIZE + 8)
local heroSub = heroText("Grow & Defend  |  v" .. CFG.Version, 10, lineY(0.44), FONT,
    Color3.fromRGB(255, 238, 248), 14)
local heroHint = heroText("semua fitur mati - nyalakan sendiri", 10, lineY(0.64), FONT,
    Color3.fromRGB(255, 255, 255), 14)

-- kartu hero tidak lagi punya cincin ping di kanan

section(mainPage, 2, "QUICK ACTIONS")

local masterRow = new("Frame", {
    Size = UDim2.new(1, 0, 0, ROW_H),
    BackgroundColor3 = COL.card2,
    BorderSizePixel = 0,
    LayoutOrder = 3,
}, mainPage)
corner(masterRow, 9)
stroke(masterRow, COL.line, 1)
local masterTitle = label(masterRow, "Aktifkan Semua", 12, COL.text, FONTB)
masterTitle.Size = UDim2.new(1, -78, 0, 16)
masterTitle.Position = UDim2.fromOffset(12, narrow and 9 or 7)
local masterSub = label(masterRow, "farm + turret + wave + klaim UGC", 10, COL.sub, FONT)
masterSub.Size = UDim2.new(1, -78, 0, 14)
masterSub.Position = UDim2.fromOffset(12, narrow and 28 or 25)

local masterSwitch
masterSwitch = makeSwitch(masterRow, false, function(v)
    for _, k in ipairs({ "Farm", "Sell", "Turret", "Wave", "Ugc" }) do
        CFG[k] = v
        local sw = switches[k]
        if sw then
            sw.set(v)
        end
    end
    S.status = v and "semua fitur menyala" or "semua fitur mati"
end)

rowCard(mainPage, 4, "Auto Farm", "beli seed, tanam 8 bed, panen", "Farm")
rowCard(mainPage, 5, "Auto Sell", "jual hasil panen, bahan upgrade disisakan", "Sell")
rowCard(mainPage, 6, "Auto Turret", "craft, upgrade, dan ganti turret", "Turret")
rowCard(mainPage, 7, "Auto Wave", "AUTO NEXT game + milestone", "Wave")
rowCard(mainPage, 8, "Auto Claim UGC", "klaim begitu gate wave lolos", "Ugc")

-- ============================================================
-- TAB: FARM
-- ============================================================

local farmPage = pageFrame("farm", 2)
section(farmPage, 1, "FARM")
rowCard(farmPage, 2, "Auto Farm", "tanam + panen berjalan kaki", "Farm")
rowCard(farmPage, 3, "Auto Sell", "jual per nama crop", "Sell")
rowCard(farmPage, 4, "Proteksi Crop Langka", "rarity Rare ke atas tidak dijual", "ProtectRare")
section(farmPage, 5, "TUNING")
stepCard(farmPage, 6, "Sisa crop untuk upgrade", function() return CFG.FeedTarget end, function(v) CFG.FeedTarget = v end, 50, 0, 5000, function(v)
    return tostring(v)
end)
stepCard(farmPage, 7, "Beli seed per putaran", function() return CFG.SeedBuyAmount end, function(v) CFG.SeedBuyAmount = v end, 1, 1, 20, function(v)
    return tostring(v)
end)

-- ============================================================
-- TAB: SHOP
-- ============================================================

local shopPage = pageFrame("shop", 3)
section(shopPage, 1, "SHOP")
stepCard(shopPage, 2, "Harga seed maksimal", function() return CFG.MaxSeedPrice end, function(v) CFG.MaxSeedPrice = v end, 50, 50, 3000, function(v)
    return tostring(v)
end)
stepCard(shopPage, 3, "Simpan coins minimal", function() return CFG.KeepCoins end, function(v) CFG.KeepCoins = v end, 500, 0, 100000, function(v)
    return v >= 1000 and string.format("%.0fk", v / 1000) or tostring(v)
end)
stepCard(shopPage, 4, "Stock watch interval", function() return CFG.StockPollSeconds end, function(v) CFG.StockPollSeconds = v end, 60, 60, 900, function(v)
    return tostring(v) .. "s"
end)
section(shopPage, 5, "UGC")
rowCard(shopPage, 6, "Stock Watch UGC", "pantau sisa stok tiap interval", "Stock")

-- ============================================================
-- TAB: PLAYER
-- ============================================================

local playerPage = pageFrame("player", 4)
section(playerPage, 1, "PLAYER")
rowCard(playerPage, 2, "Anti AFK", "reset idle tanpa gerak", "AntiAfk")
rowCard(playerPage, 3, "Targeting Strongest", "bos dan tanky dibunuh dulu", "TargetStrongest")
rowCard(playerPage, 4, "Auto Boost", "pakai boost gratis 300 detik", "AutoBoost")
section(playerPage, 5, "TURRET")
stepCard(playerPage, 6, "Ambang tukar turret", function() return math.floor(CFG.SwapFactor * 10) end, function(v) CFG.SwapFactor = v / 10 end, 5, 10, 80, function(v)
    return string.format("%.1fx", v / 10)
end)
stepCard(playerPage, 7, "Jeda upgrade wave", function() return CFG.BuildWindow end, function(v) CFG.BuildWindow = v end, 5, 5, 60, function(v)
    return tostring(v) .. "s"
end)

-- ============================================================
-- TAB: PERFORMANCE / SETTINGS
-- ============================================================

local cfgPage = pageFrame("cfg", 5)
section(cfgPage, 1, "LAINNYA")
rowCard(cfgPage, 2, "Auto Path", "beli layout lane terbaik", "AutoPath")
rowCard(cfgPage, 3, "Anti Next Otomatis", "pakai toggle AUTO NEXT game", "AutoNext")
rowCard(cfgPage, 4, "Debug Log", "log detail farm ke console", "Debug")
stepCard(cfgPage, 5, "Batas wave gagal", function() return CFG.MaxWaveFails end, function(v) CFG.MaxWaveFails = v end, 1, 0, 9, function(v)
    return v == 0 and "tanpa batas" or (tostring(v) .. "x")
end)

-- Hotkey panel: klik kartu untuk ganti tombol. Berlaku juga saat panel
-- disembunyikan, jadi tidak perlu buka tab apa pun untuk memunculkannya.
local keyOrder = { "Insert", "RightShift", "RightControl", "RightAlt", "F6", "F7", "F8", "Home", "PageUp" }
local hotkeyRow = new("Frame", {
    Size = UDim2.new(1, 0, 0, ROW_H),
    BackgroundColor3 = COL.card,
    BorderSizePixel = 0,
    LayoutOrder = 9,
}, cfgPage)
corner(hotkeyRow, 9)
local hotkeyTitle = label(hotkeyRow, "Hotkey panel", 12, COL.text, FONTM)
hotkeyTitle.Size = UDim2.new(1, -110, 0, 16)
hotkeyTitle.Position = UDim2.fromOffset(12, narrow and 9 or 7)
local hotkeySub = label(hotkeyRow, "", 10, COL.sub, FONT)
hotkeySub.Name = "Sub"
hotkeySub.Size = UDim2.new(1, -110, 0, 14)
hotkeySub.Position = UDim2.fromOffset(12, narrow and 28 or 25)
hotkeySub.TextTruncate = Enum.TextTruncate.AtEnd
local hotkeyBtn = new("TextButton", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Text = "",
}, hotkeyRow)
local hotkeyBadge = new("TextLabel", {
    Size = UDim2.fromOffset(86, 24),
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -12, 0.5, 0),
    BackgroundColor3 = COL.card2,
    BorderSizePixel = 0,
    Text = "",
    Font = FONTM,
    TextSize = 11,
    TextColor3 = COL.pink2,
}, hotkeyRow)
corner(hotkeyBadge, 7)

local function renderHotkey()
    hotkeyBadge.Text = CFG.ToggleKey
    hotkeySub.Text = "tekan " .. CFG.ToggleKey .. " untuk buka/tutup"
end
renderHotkey()

hotkeyBtn.MouseButton1Click:Connect(function()
    local idx = 1
    for i, k in ipairs(keyOrder) do
        if k == CFG.ToggleKey then
            idx = i
            break
        end
    end
    CFG.ToggleKey = keyOrder[(idx % #keyOrder) + 1]
    renderHotkey()
    S.status = "hotkey panel: " .. CFG.ToggleKey
end)

section(cfgPage, 10, "PANEL")
local hideRow = new("Frame", {
    Size = UDim2.new(1, 0, 0, ROW_H),
    BackgroundColor3 = COL.card,
    BorderSizePixel = 0,
    LayoutOrder = 11,
}, cfgPage)
corner(hideRow, 9)
local hideBtn = new("TextButton", {
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    Text = "",
}, hideRow)
local hideTitle = label(hideRow, "Sembunyikan panel", 12, COL.text, FONTM)
hideTitle.Size = UDim2.new(1, -100, 0, 16)
hideTitle.Position = UDim2.fromOffset(12, narrow and 9 or 7)
local hideSub = label(hideRow, "buka lagi lewat tombol IP atau hotkey", 10, COL.sub, FONT)
hideSub.Size = UDim2.new(1, -100, 0, 14)
hideSub.Position = UDim2.fromOffset(12, narrow and 28 or 25)
hideBtn.MouseButton1Click:Connect(function()
    frame.Visible = false
end)

local stopRow = new("Frame", {
    Size = UDim2.new(1, 0, 0, ROW_H),
    BackgroundColor3 = COL.card,
    BorderSizePixel = 0,
    LayoutOrder = 12,
}, cfgPage)
corner(stopRow, 9)
local stopBtn = new("TextButton", {
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    Text = "",
}, stopRow)
local stopTitle = label(stopRow, "Matikan script", 12, COL.bad, FONTM)
stopTitle.Size = UDim2.new(1, -100, 0, 16)
stopTitle.Position = UDim2.fromOffset(12, narrow and 9 or 7)
local stopSub = label(stopRow, "hapus GUI dan hentikan semua loop", 10, COL.sub, FONT)
stopSub.Size = UDim2.new(1, -100, 0, 14)
stopSub.Position = UDim2.fromOffset(12, narrow and 28 or 25)
stopBtn.MouseButton1Click:Connect(function()
    S.running = false
    if gui and gui.Parent then
        gui.Parent = nil
    end
    print("[IPUY GD] stopped")
end)

section(cfgPage, 13, "INFO")
local infoCard = new("Frame", {
    Size = UDim2.new(1, 0, 0, 44),
    BackgroundColor3 = COL.card,
    BorderSizePixel = 0,
    LayoutOrder = 14,
}, cfgPage)
corner(infoCard, 9)
local infoLabel = label(infoCard, "v" .. CFG.Version .. "  |  semua toggle default OFF", 10, COL.dim, FONT)
infoLabel.Position = UDim2.fromOffset(12, 0)
infoLabel.Size = UDim2.new(1, -24, 1, 0)
infoLabel.TextWrapped = true

-- ============================================================
-- FOOTER STATUS
-- ============================================================

local footer = new("Frame", {
    Size = UDim2.new(1, -32, 0, 48),
    Position = UDim2.new(0, 16, 1, -54),
    BackgroundColor3 = COL.card,
    BorderSizePixel = 0,
}, content)
corner(footer, 9)

local footMain = label(footer, "menunggu state...", 10, COL.text, FONTM)
footMain.Size = UDim2.new(1, -20, 0, 16)
footMain.Position = UDim2.fromOffset(10, 7)
footMain.TextTruncate = Enum.TextTruncate.AtEnd

local footLog = label(footer, "", 9, COL.sub, FONT)
footLog.Size = UDim2.new(1, -20, 0, 14)
footLog.Position = UDim2.fromOffset(10, 26)
footLog.TextTruncate = Enum.TextTruncate.AtEnd

local lastStatus = ""
local function renderStatus()
    local state = S.state
    if not state then
        footMain.Text = "menunggu state..."
        return
    end

    local owned, total = 0, #UgcCfg.Slots
    for i = 1, total do
        if S.owned[i] then
            owned = owned + 1
        end
    end

    -- hitung sendiri, jangan bergantung pada turretStep: panel harus tetap
    -- menampilkan angka walau modul Turret dimatikan
    local dps, lvlSum, n = 0, 0, 0
    for _, t in pairs(state.Turrets or {}) do
        n = n + 1
        lvlSum = lvlSum + (t.Level or 1)
        dps = dps + turretDps(t.TurretId, t.Level or 1)
    end
    S.totalDps = math.floor(dps + 0.5)
    S.avgLevel = n > 0 and string.format("%.1f", lvlSum / n) or "0"

    local text = string.format(
        "wave %s  |  coins %s  |  turret %d  lv%s  dps %s  |  ugc %d/%d",
        tostring(state.HighestWave or 0),
        tostring(state.Coins or 0),
        turretCount(state),
        tostring(S.avgLevel or "1"),
        tostring(S.totalDps or 0),
        owned,
        total
    )
    -- saat wave ditahan, kebutuhan DPS ditampilkan: ini angka yang harus dikejar
    if S.waveBlock and S.waveLoad then
        text = text .. string.format("  |  butuh %d", math.floor(S.waveLoad.need))
    end
    if text ~= lastStatus then
        lastStatus = text
        footMain.Text = text
    end

    footLog.Text = S.log[1] and S.log[1]:gsub("%[", ""):gsub("%]", "") or S.status
end

-- ============================================================
-- TAB BUILD + DRAG
-- ============================================================

addTab("main", "Main", 1)
addTab("farm", "Farm", 2)
addTab("shop", "Shop", 3)
addTab("player", "Player", 4)
addTab("cfg", "Settings", 5)

selectTab("main")

local dragging = false
local dragStart = nil
local startPos = nil

-- Panel boleh digeser dari header, brand bar, dan strip tab. Bukan dari area
-- kartu, supaya toggle/stepper tetap bisa diklik tanpa ikut menyeret panel.
local function clampPanel(x, y)
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local w, h = frame.AbsoluteSize.X, frame.AbsoluteSize.Y
    -- sisakan minimal 80 px panel di layar, jangan sampai hilang total
    local minX = -w + 80
    local maxX = math.max(0, vp.X - 80)
    local minY = 0
    local maxY = math.max(0, vp.Y - 48)
    return math.clamp(x, minX, maxX), math.clamp(y, minY, maxY)
end

local function attachDrag(obj)
    if not obj then
        return
    end
    -- Frame hanya menerima InputBegan kalau Active; ini yang bikin drag mati
    -- di beberapa versi engine walaupun koneksinya ada.
    obj.Active = true
    obj.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = Vector2.new(input.Position.X, input.Position.Y)
            startPos = Vector2.new(frame.Position.X.Offset, frame.Position.Y.Offset)
        end
    end)
end

attachDrag(brandRow)
attachDrag(headBar)
attachDrag(side)

UserInputService.InputChanged:Connect(function(input)
    if not dragging then
        return
    end
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        local dx = input.Position.X - dragStart.X
        local dy = input.Position.Y - dragStart.Y
        local x, y = clampPanel(startPos.X + dx, startPos.Y + dy)
        frame.Position = UDim2.fromOffset(x, y)
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

local function togglePanel()
    frame.Visible = not frame.Visible
end

genv.__GDGui = togglePanel

-- Hotkey panel. Insert (default) dan pilihan lain di tab Settings.
-- Dilewati kalau user sedang mengetik di chat/TextBox, dan kalau game
-- menangkap tombolnya sendiri (CoreGui chat pakai KeyCode yang sama).
UserInputService.InputBegan:Connect(function(input, processed)
    if processed then
        return
    end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then
        return
    end
    if CFG.ToggleKey == "none" then
        return
    end
    if input.KeyCode.Name ~= CFG.ToggleKey then
        return
    end
    local focused = UserInputService:GetFocusedTextBox()
    if focused then
        return
    end
    togglePanel()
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
    genv.__GDSet = nil
    print("[IPUY GD] stopped")
end

-- Ubah toggle dari luar: getgenv().__GDSet("Wave", true). Dipakai untuk
-- menyalakan modul tanpa klik setelah reload.
genv.__GDSet = function(key, value)
    local setter = switchSet[key]
    if setter then
        setter(value and true or false)
        return true
    end
    return false
end

-- Meja penyetel untuk debugging: getgenv().__GDCfg.MaxWaveFails = 0
genv.__GDCfg = CFG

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
    -- GetState cuma baca, tidak mengubah apa pun; panel tetap bisa menampilkan
    -- wave/coins walau semua modul mati.
    fetchState()
    renderStatus()
end)

-- sekali di awal supaya footer tidak kosong sebelum modul dinyalakan
task.spawn(function()
    fetchState(true)
    renderStatus()
end)
