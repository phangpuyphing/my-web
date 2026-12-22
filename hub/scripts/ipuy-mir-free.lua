--!nocheck
--[[ ============================================================
  IPUY HUB - Mir Spasibo / Mir Spasibo (Мир Спасибо)
  place 71748051263408 | universe 7666687220 | FREE CARD (dinerf)

  Versi gratis dari kartu paid. Sengaja dipangkas:
  - Zona farm cuma 1-2 (butuh pull tinggi untuk zona 3-4 dilewati).
  - Sapuan 4 arah (bukan 8), jeda lebih lama, coverage lebih kecil.
  - Deposit tetap ada tapi jeda teleport lebih panjang.
  - Upgrade cuma speed + tank, tanpa dana cadangan model.
  - TIDAK ada auto beli model, auto rebirth, auto anomaly, auto UGC
    (locator / core / claim), dan tidak ada prioritas blok target.
  - Anti-idle tetap ada (basic).

  Anti-cheat yang sama seperti paid: semua aksi lewat Core.Net
  (NooAction, rate limit 28/detik), server pegang progresi, posisi
  karakter tidak divalidasi sehingga teleport farm tetap jalan.
============================================================ ]]

local VERSION = "1.0.0"
local PLACE_ID = 71748051263408
local TIER = "free"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local lp = Players.LocalPlayer

local genv = (type(getgenv) == "function" and getgenv()) or _G
local prev = genv.IPUY_MIR_SPASIBO_FREE
if type(prev) == "table" and type(prev.destroy) == "function" then
    pcall(prev.destroy)
end

local CFG = {
    CellSize = 24,
    TeleportY = 4,
    RotSteps = 4,
    RotStepTime = 0.3,
    SettleTime = 0.3,
    PostWait = 0.35,
    CellPause = 0.35,
    MinFireGap = 0.16,
    SuctionRefresh = 0.32,
    FarmPasses = 2,
    PassMinGain = 1,
    MaxZone = 2,
    UpgradeFields = { "speed", "tank" },
    HitKey = Enum.KeyCode.Insert,
    MaxCellsPerQueue = 2500,
    PollGui = 0.3,
}

local COL = {
    bg = Color3.fromRGB(23, 3, 16),
    side = Color3.fromRGB(30, 4, 21),
    card = Color3.fromRGB(39, 7, 27),
    card2 = Color3.fromRGB(52, 11, 35),
    line = Color3.fromRGB(78, 18, 52),
    text = Color3.fromRGB(255, 246, 250),
    dim = Color3.fromRGB(192, 140, 168),
    sub = Color3.fromRGB(214, 168, 192),
    gold = Color3.fromRGB(255, 210, 63),
    ink = Color3.fromRGB(32, 4, 16),
    pink = Color3.fromRGB(255, 61, 154),
    maroon = Color3.fromRGB(128, 13, 70),
    off = Color3.fromRGB(60, 14, 38),
    ok = Color3.fromRGB(74, 222, 128),
    bad = Color3.fromRGB(255, 90, 122),
}

local FONT = Enum.Font.Gotham
local FONTB = Enum.Font.GothamBold

local okNet, Net = pcall(function()
    return require(RS:WaitForChild("Core", 15):WaitForChild("Net", 15))
end)
if not okNet or type(Net) ~= "table" or type(Net.FireServer) ~= "function" then
    warn("[IPUY-MIR-FREE] Core.Net tidak ketemu - map beda atau module berubah.")
    return
end

local okWL, WL = pcall(function()
    return require(RS:WaitForChild("Game", 15):WaitForChild("WorldLayout", 15))
end)
local okBal, Balance = pcall(function()
    return require(RS:WaitForChild("Game", 15):WaitForChild("Balance", 15))
end)
if not okWL or type(WL) ~= "table" or type(WL.Rows) ~= "table" then
    warn("[IPUY-MIR-FREE] Game.WorldLayout tidak ketemu.")
    return
end

local events = RS:FindFirstChild("AetherNet") and RS.AetherNet:FindFirstChild("Events")
local worldEv = events and events:FindFirstChild("NooWorld")
if not worldEv then
    warn("[IPUY-MIR-FREE] AetherNet.Events.NooWorld tidak ketemu.")
    return
end

local S = {
    version = VERSION,
    tier = TIER,
    running = false,
    thread = nil,
    state = nil,
    stateAt = 0,
    lastFire = 0,
    suctionOn = false,
    dead = {},
    cellDone = {},
    queue = {},
    qi = 1,
    forceRebuild = true,
    opt = {
        autoFarm = true,
        autoDeposit = true,
        autoUpgrade = true,
        antiAfk = true,
    },
    stats = {
        startedAt = 0,
        stoppedAt = 0,
        cells = 0,
        blocks = 0,
        deposits = 0,
        upgrades = 0,
        cycles = 0,
    },
    conns = {},
}
genv.IPUY_MIR_SPASIBO_FREE = S

-- ==== sinkron blok mati dari instance klien (kalau script di-reload di tengah sesi)
local function hydrateDead()
    local added = 0
    pcall(function()
        local conns = getconnections(game:GetService("RunService").RenderStepped)
        if type(conns) ~= "table" then
            return
        end
        for _, c in ipairs(conns) do
            local fn = c.Function
            if type(fn) == "function" then
                local ups = debug.getupvalues(fn)
                if type(ups) == "table" then
                    for _, v in ipairs(ups) do
                        if type(v) == "table" and rawget(v, "suctionRows") ~= nil and type(v.dead) == "table" then
                            for id, isDead in pairs(v.dead) do
                                if isDead and not S.dead[id] then
                                    S.dead[id] = true
                                    added = added + 1
                                end
                            end
                            return
                        end
                    end
                end
            end
        end
    end)
    return added
end

local MAX_LOG = 50
S.logs = {}

local function log(msg)
    local line = string.format("%s  %s", os.date("%H:%M:%S"), tostring(msg))
    table.insert(S.logs, line)
    while #S.logs > MAX_LOG do
        table.remove(S.logs, 1)
    end
    print("[IPUY-MIR-FREE] " .. line)
end

local function getHRP()
    local ch = lp.Character
    if not ch then
        return nil
    end
    local hum = ch:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health <= 0 then
        return nil
    end
    return ch:FindFirstChild("HumanoidRootPart")
end

local function fire(action, value)
    local gap = CFG.MinFireGap
    local dt = os.clock() - S.lastFire
    if dt < gap then
        task.wait(gap - dt)
    end
    S.lastFire = os.clock()
    local ok, err = pcall(function()
        if value == nil then
            Net:FireServer("NooAction", { action = action })
        else
            Net:FireServer("NooAction", { action = action, value = value })
        end
    end)
    if not ok then
        log("fire " .. tostring(action) .. " gagal: " .. tostring(err))
    end
    return ok
end

S.conns.world = worldEv.OnClientEvent:Connect(function(msg)
    if type(msg) ~= "table" then
        return
    end
    if type(msg.state) == "table" then
        S.state = msg.state
        S.stateAt = os.clock()
    end
    if msg.kind == "toast" then
        local t = tostring(msg.text or "")
        if t ~= "" then
            S.lastToast = t
            S.toastAt = os.clock()
            log("server: " .. t)
        end
    elseif msg.kind == "kills" and type(msg.ids) == "table" then
        for _, id in ipairs(msg.ids) do
            if type(id) == "number" then
                S.dead[id] = true
            end
        end
    end
end)

S.conns.idled = lp.Idled:Connect(function()
    if not S.running or not S.opt.antiAfk then
        return
    end
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new())
    end)
end)

local function pullOf(st)
    if not st then
        return 0
    end
    local p = tonumber(st.pull)
    if p then
        return p
    end
    local stats = st.stats
    local power = stats and stats.power
    return tonumber(power and power.value) or 0
end

local function zoneAllowed(zone, st)
    if not st or zone < 1 or zone > CFG.MaxZone then
        return false
    end
    if Balance and Balance.Zones and Balance.Zones[zone] then
        local minPull = tonumber(Balance.Zones[zone].MinPull) or 0
        return pullOf(st) >= minPull
    end
    return true
end

local function fmtNum(n)
    n = tonumber(n) or 0
    if n >= 1e9 then
        return string.format("%.2fB", n / 1e9)
    elseif n >= 1e6 then
        return string.format("%.2fM", n / 1e6)
    elseif n >= 1e4 then
        return string.format("%.1fK", n / 1e3)
    end
    return string.format("%d", math.floor(n + 0.5))
end

local function statusText(text)
    S.status = text
    pcall(function()
        if S.ui and S.ui.lblStatus and S.ui.lblStatus.Parent then
            S.ui.lblStatus.Text = text
        end
    end)
end

local function refreshState()
    fire("suction", true)
    task.wait(0.28)
    fire("suction", false)
    task.wait(0.65)
end

local function buildCells(st)
    local allowed = {}
    for z = 1, 4 do
        allowed[z] = zoneAllowed(z, st)
    end
    local map = {}
    local cells = {}
    for _, r in ipairs(WL.Rows) do
        local z = r.zone
        if allowed[z] and not S.dead[r.id] then
            local p = r.pos
            local key = z .. ":" .. math.floor(p.X / CFG.CellSize) .. ":" .. math.floor(p.Z / CFG.CellSize)
            if not S.cellDone[key] then
                local c = map[key]
                if not c then
                    c = { key = key, zone = z, n = 0, sx = 0, sz = 0, price = 0 }
                    map[key] = c
                    cells[#cells + 1] = c
                end
                c.n = c.n + 1
                c.sx = c.sx + p.X
                c.sz = c.sz + p.Z
                c.price = c.price + (tonumber(r.price) or 1)
            end
        end
    end
    for _, c in ipairs(cells) do
        c.x = c.sx / c.n
        c.z = c.sz / c.n
    end
    return cells
end

local function rebuildQueue()
    hydrateDead()
    S.forceRebuild = false
    local st = S.state
    if not st then
        S.queue = {}
        S.qi = 1
        return
    end
    local cells = buildCells(st)
    table.sort(cells, function(a, b)
        local sa = a.price + a.n * 0.5
        local sb = b.price + b.n * 0.5
        if sa ~= sb then
            return sa > sb
        end
        return a.n > b.n
    end)
    if #cells > CFG.MaxCellsPerQueue then
        for i = #cells, CFG.MaxCellsPerQueue + 1, -1 do
            cells[i] = nil
        end
    end
    S.queue = cells
    S.qi = 1
    log(string.format("antrean %d sel (zona 1-%d)", #S.queue, CFG.MaxZone))
end

local function nextCell()
    if S.forceRebuild or #S.queue == 0 or S.qi > #S.queue then
        if #S.queue > 0 and S.qi > #S.queue and not S.forceRebuild then
            S.stats.cycles = S.stats.cycles + 1
            S.cellDone = {}
        end
        rebuildQueue()
    end
    local c = S.queue[S.qi]
    S.qi = S.qi + 1
    return c
end

local function doDeposit()
    local dep = WL.DepositPosition and WL.DepositPosition()
    local hrp = getHRP()
    if not dep or not hrp then
        return false
    end
    if S.suctionOn then
        fire("suction", false)
        S.suctionOn = false
    end
    for attempt = 1, 2 do
        hrp = getHRP()
        if not hrp then
            return false
        end
        local preTank = tonumber(S.state and S.state.tank) or 0
        pcall(function()
            hrp.CFrame = CFrame.new(dep + Vector3.new(0, 4, 0))
        end)
        task.wait(attempt == 1 and 0.8 or 0.55)
        fire("deposit")
        task.wait(0.85)
        local postTank = tonumber(S.state and S.state.tank) or 0
        if postTank < preTank or postTank == 0 then
            S.stats.deposits = S.stats.deposits + 1
            return true
        end
    end
    return false
end

local function doUpgrades()
    local st0 = S.state
    if not st0 then
        return
    end
    local bytes0 = tonumber(st0.bytes) or 0
    local stats0 = st0.stats or {}
    local any = false
    for _, field in ipairs(CFG.UpgradeFields) do
        local info = stats0[field]
        if type(info) == "table" then
            local lvl = tonumber(info.level) or 0
            local maxLvl = tonumber(info.maxLevel) or 0
            local price = tonumber(info.price) or 0
            if lvl < maxLvl and price > 0 and bytes0 >= price then
                any = true
                break
            end
        end
    end
    if not any then
        return
    end
    local target = nil
    if WL.HubCenter then
        target = WL.HubCenter + Vector3.new(0, 5, 0)
    else
        local ws = WL.StationPosition and WL.StationPosition("Workshop")
        if ws then
            target = ws + Vector3.new(0, 4, 0)
        end
    end
    local wp = getHRP()
    if not target or not wp then
        return
    end
    pcall(function()
        wp.CFrame = CFrame.new(target)
    end)
    task.wait(0.7)
    for _ = 1, 2 do
        local st = S.state
        if not st then
            return
        end
        local bytes = tonumber(st.bytes) or 0
        local stats = st.stats or {}
        local pickField, pickPrice
        for _, field in ipairs(CFG.UpgradeFields) do
            local info = stats[field]
            if type(info) == "table" then
                local lvl = tonumber(info.level) or 0
                local maxLvl = tonumber(info.maxLevel) or 0
                local price = tonumber(info.price) or 0
                if lvl < maxLvl and price > 0 and bytes >= price then
                    if not pickField or price < pickPrice then
                        pickField = field
                        pickPrice = price
                    end
                end
            end
        end
        if not pickField then
            return
        end
        fire("upgrade", pickField)
        task.wait(0.8)
        S.stats.upgrades = S.stats.upgrades + 1
    end
end

local function sweep4(hrp, x, y, z)
    -- Server mematikan suction sendiri setelah ~1 detik; kirim ulang selama menyapu.
    local nextFire = 0
    local steps = CFG.RotSteps
    for i = 0, steps - 1 do
        if not S.running then
            return
        end
        local ang = (i / steps) * math.pi * 2
        local ok = pcall(function()
            hrp.CFrame = CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x + math.cos(ang) * 10, y, z + math.sin(ang) * 10))
        end)
        if not ok then
            return
        end
        if os.clock() >= nextFire then
            fire("suction", true)
            S.suctionOn = true
            nextFire = os.clock() + CFG.SuctionRefresh
        end
        task.wait(CFG.RotStepTime)
    end
end

local function farmCell(c, st)
    local hrp = getHRP()
    if not hrp then
        return
    end
    local before = tonumber(st.cleaned) or 0
    pcall(function()
        hrp.CFrame = CFrame.new(Vector3.new(c.x, CFG.TeleportY, c.z))
    end)
    if not S.suctionOn then
        fire("suction", true)
        S.suctionOn = true
    end
    task.wait(CFG.SettleTime)
    local maxPass = math.max(1, tonumber(CFG.FarmPasses) or 2)
    local minGain = math.max(1, tonumber(CFG.PassMinGain) or 1)
    local passes = 0
    local gained = 0
    repeat
        passes = passes + 1
        local passBefore = tonumber((S.state or st).cleaned) or before
        sweep4(hrp, c.x, CFG.TeleportY, c.z)
        task.wait(CFG.PostWait)
        local now = tonumber((S.state or st).cleaned) or passBefore
        local passGain = now - passBefore
        gained = now - before
        if passGain < minGain then
            break
        end
    until passes >= maxPass or not S.running
    if gained < 0 then
        gained = 0
    end
    task.wait(CFG.CellPause)
    S.stats.cells = S.stats.cells + 1
    S.stats.blocks = S.stats.blocks + gained
    S.cellYield = gained
    S.cellDone[c.key] = true
    return gained
end

local function loop()
    S.running = true
    S.stats.startedAt = os.clock()
    S.suctionOn = false
    S.forceRebuild = true
    S.queue = {}
    S.qi = 1
    local synced = hydrateDead()
    if synced > 0 then
        log("sinkron blok mati: " .. synced)
    end
    statusText("mulai: ambil state game...")
    if not S.state then
        refreshState()
    end
    while S.running do
        local ok, err = pcall(function()
            local st = S.state
            if not st then
                refreshState()
                task.wait(0.6)
                return
            end
            local tank = tonumber(st.tank) or 0
            local capacity = tonumber(st.capacity) or 0
            if S.opt.autoDeposit and capacity > 0 and tank >= capacity then
                statusText("tank penuh: deposit")
                doDeposit()
                st = S.state or st
            end
            if S.opt.autoUpgrade then
                doUpgrades()
            end
            if S.opt.autoFarm then
                local c = nextCell()
                if c then
                    statusText(string.format("farm Zona %d  -  sel %d/%d", c.zone, S.qi - 1, #S.queue))
                    farmCell(c, st)
                else
                    task.wait(0.5)
                end
            else
                task.wait(0.35)
            end
        end)
        if not ok then
            log("loop error: " .. tostring(err))
            task.wait(1.0)
        end
        task.wait(0.05)
    end
    if S.suctionOn then
        fire("suction", false)
        S.suctionOn = false
    end
    S.thread = nil
    S.running = false
    S.stoppedAt = os.clock()
    statusText("berhenti")
    log("loop berhenti")
end

S.start = function()
    if S.running then
        return
    end
    S.thread = task.spawn(loop)
end

S.stop = function()
    if not S.running then
        return
    end
    S.running = false
    S.stoppedAt = os.clock()
    statusText("menghentikan...")
end

-- ============================================================ GUI
local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local W = 400
local HERO_H = 112
local INFO_H = 86
local TOGGLES_TOP = 12 + HERO_H + 8 + INFO_H + 6
local ROW_PITCH = 40
local TOG_H = 36
local TOGGLES_START = TOGGLES_TOP + 16
local TOGGLES = {
    { key = "autoFarm", label = "Auto Farm (Z1-2)" },
    { key = "autoDeposit", label = "Auto Deposit" },
    { key = "autoUpgrade", label = "Auto Upgrade (speed/tank)" },
    { key = "antiAfk", label = "Anti-AFK" },
}
local rows = math.ceil(#TOGGLES / 2)
local START_TOP = TOGGLES_START + rows * ROW_PITCH + 4
local STATS_TOP = START_TOP + 44 + 8
local FOOT_TOP = STATS_TOP + 20
local H = FOOT_TOP + 26

local function mk(class, props, parent)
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
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = o
    return s
end

local function computeScale()
    local s = 1
    if viewport.X < W + 24 then
        s = math.clamp((viewport.X - 12) / W, 0.6, 1)
    end
    if viewport.Y < H + 20 then
        s = math.min(s, math.clamp((viewport.Y - 12) / H, 0.6, 1))
    end
    return s
end

local function makeDraggable(frame, handle)
    local dragging = false
    local dragStart = nil
    local startPos = nil
    -- Panel tetap di dalam layar walau di-drag mepet tepi (penting di layar HP).
    local function clampCenter(px, py)
        local sc = computeScale()
        local halfW = (W * sc) / 2 + 4
        local halfH = (H * sc) / 2 + 4
        local minX, maxX = halfW, viewport.X - halfW
        if minX > maxX then
            minX, maxX = viewport.X / 2, viewport.X / 2
        end
        local minY, maxY = halfH, viewport.Y - halfH
        if minY > maxY then
            minY, maxY = viewport.Y / 2, viewport.Y / 2
        end
        return math.clamp(px, minX, maxX), math.clamp(py, minY, maxY)
    end
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = frame.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    handle.InputChanged:Connect(function(input)
        if dragging and dragStart
            and (input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            local baseX = viewport.X * startPos.X.Scale + startPos.X.Offset
            local baseY = viewport.Y * startPos.Y.Scale + startPos.Y.Offset
            local cx, cy = clampCenter(baseX + delta.X, baseY + delta.Y)
            frame.Position = UDim2.new(
                startPos.X.Scale,
                cx - viewport.X * startPos.X.Scale,
                startPos.Y.Scale,
                cy - viewport.Y * startPos.Y.Scale
            )
        end
    end)
end

local function buildGui()
    local parent = (gethui and gethui()) or game:GetService("CoreGui")
    local old = parent:FindFirstChild("IPUYMirSpasiboFree")
    if old then
        old:Destroy()
    end
    local sg = mk("ScreenGui", {
        Name = "IPUYMirSpasiboFree",
        ResetOnSpawn = false,
        DisplayOrder = 9999,
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, parent)

    local scale = computeScale()

    local main = mk("Frame", {
        Name = "Main",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(W, H),
        BackgroundColor3 = COL.bg,
        BorderSizePixel = 0,
        Active = true,
    }, sg)
    corner(main, 16)
    stroke(main, COL.line, 1.2)
    local uiScale = mk("UIScale", { Scale = scale }, main)

    local hero = mk("Frame", {
        Name = "Hero",
        Position = UDim2.fromOffset(12, 12),
        Size = UDim2.new(1, -24, 0, HERO_H),
        BackgroundColor3 = COL.maroon,
        BorderSizePixel = 0,
        Active = true,
        ClipsDescendants = true,
    }, main)
    corner(hero, 12)
    mk("UIGradient", {
        Rotation = 24,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(120, 20, 78)),
            ColorSequenceKeypoint.new(0.5, Color3.fromRGB(66, 10, 44)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(34, 6, 26)),
        }),
    }, hero)
    local glow = mk("Frame", {
        Position = UDim2.fromOffset(-30, 30),
        Size = UDim2.fromOffset(180, 180),
        BackgroundColor3 = COL.pink,
        BackgroundTransparency = 0.88,
        BorderSizePixel = 0,
    }, hero)
    corner(glow, 90)

    local badge = mk("Frame", {
        Position = UDim2.fromOffset(14, 10),
        Size = UDim2.fromOffset(98, 20),
        BackgroundColor3 = COL.gold,
        BorderSizePixel = 0,
    }, hero)
    corner(badge, 10)
    mk("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.fromScale(1, 1),
        Text = "IPUY HUB  -  FREE",
        Font = FONTB,
        TextSize = 10,
        TextColor3 = COL.ink,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, badge)

    mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(14, 35),
        Size = UDim2.new(1, -88, 0, 28),
        Text = "MIR SPASIBO",
        Font = FONTB,
        TextSize = 22,
        TextColor3 = COL.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, hero)

    mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(14, 63),
        Size = UDim2.new(1, -28, 0, 16),
        Text = "FREE: zona 1-2, sapuan 4 arah, tanpa model/rebirth/UGC",
        Font = FONT,
        TextSize = 10,
        TextColor3 = COL.sub,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, hero)

    local lblHero = mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(14, 84),
        Size = UDim2.new(1, -80, 0, 18),
        Text = "v" .. VERSION .. "  -  menunggu state...",
        Font = FONT,
        TextSize = 10,
        TextColor3 = COL.gold,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, hero)

    local minBtn = mk("TextButton", {
        Position = UDim2.new(1, -44, 0, 8),
        Size = UDim2.fromOffset(34, 26),
        BackgroundColor3 = Color3.fromRGB(22, 5, 15),
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Text = "_",
        Font = FONTB,
        TextSize = 18,
        TextColor3 = COL.gold,
        AutoButtonColor = true,
    }, hero)
    corner(minBtn, 8)
    stroke(minBtn, COL.gold, 1)

    local info = mk("Frame", {
        Position = UDim2.fromOffset(12, 12 + HERO_H + 8),
        Size = UDim2.new(1, -24, 0, INFO_H),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
    }, main)
    corner(info, 10)
    stroke(info, COL.line, 1)

    local lblStatus = mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(10, 4),
        Size = UDim2.new(1, -20, 0, 20),
        Text = "siap",
        Font = FONTB,
        TextSize = 12,
        TextColor3 = COL.gold,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, info)
    local lblState = mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(10, 24),
        Size = UDim2.new(1, -20, 0, 20),
        Text = "state: -",
        Font = FONT,
        TextSize = 11,
        TextColor3 = COL.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, info)
    local lblUgc = mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(10, 46),
        Size = UDim2.new(1, -20, 0, 18),
        Text = "UGC: mode lihat saja (free)",
        Font = FONT,
        TextSize = 10,
        TextColor3 = COL.sub,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, info)
    local lblToast = mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(10, 64),
        Size = UDim2.new(1, -20, 0, 16),
        Text = "",
        Font = FONT,
        TextSize = 10,
        TextColor3 = COL.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, info)

    mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(14, TOGGLES_TOP),
        Size = UDim2.new(1, -28, 0, 14),
        Text = "FITUR (FREE)",
        Font = FONTB,
        TextSize = 9,
        TextColor3 = COL.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, main)

    local innerW = W - 24
    local colW = math.floor((innerW - 6) / 2)
    local toggleRefs = {}
    local refreshToggles
    for i, t in ipairs(TOGGLES) do
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local btn = mk("TextButton", {
            Position = UDim2.fromOffset(12 + col * (colW + 6), TOGGLES_START + row * ROW_PITCH),
            Size = UDim2.fromOffset(colW, TOG_H),
            BackgroundColor3 = COL.off,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = true,
        }, main)
        corner(btn, 9)
        stroke(btn, COL.line, 1)
        local lbl = mk("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 0),
            Size = UDim2.new(1, -48, 1, 0),
            Text = t.label,
            Font = FONTB,
            TextSize = 10,
            TextColor3 = COL.text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, btn)
        local dot = mk("Frame", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -8, 0.5, 0),
            Size = UDim2.fromOffset(28, 15),
            BackgroundColor3 = COL.bg,
            BorderSizePixel = 0,
        }, btn)
        corner(dot, 8)
        local knob = mk("Frame", {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 2, 0.5, 0),
            Size = UDim2.fromOffset(11, 11),
            BackgroundColor3 = COL.dim,
            BorderSizePixel = 0,
        }, dot)
        corner(knob, 6)
        toggleRefs[t.key] = { btn = btn, dot = dot, knob = knob, lbl = lbl }
        btn.Activated:Connect(function()
            S.opt[t.key] = not S.opt[t.key]
            refreshToggles()
        end)
    end

    refreshToggles = function()
        for key, ref in pairs(toggleRefs) do
            local on = S.opt[key] == true
            ref.dot.BackgroundColor3 = on and COL.gold or COL.bg
            ref.knob.BackgroundColor3 = on and COL.ink or COL.dim
            ref.knob.Position = on and UDim2.new(1, -13, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
            ref.lbl.TextColor3 = on and COL.text or COL.sub
            ref.btn.BackgroundColor3 = on and COL.card2 or COL.off
        end
    end
    refreshToggles()

    local startBtn = mk("TextButton", {
        Position = UDim2.fromOffset(12, START_TOP),
        Size = UDim2.new(1, -24, 0, 44),
        BackgroundColor3 = COL.gold,
        BorderSizePixel = 0,
        Text = "MULAI AUTO FARM (FREE)",
        Font = FONTB,
        TextSize = 15,
        TextColor3 = COL.ink,
        AutoButtonColor = true,
    }, main)
    corner(startBtn, 11)
    startBtn.Activated:Connect(function()
        if S.running then
            S.stop()
        else
            S.start()
        end
    end)

    local lblStats = mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, STATS_TOP),
        Size = UDim2.new(1, -24, 0, 18),
        Text = "sel 0  -  blok 0  -  deposit 0  -  upgrade 0",
        Font = FONT,
        TextSize = 10,
        TextColor3 = COL.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, main)

    local lblFoot = mk("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, FOOT_TOP),
        Size = UDim2.new(1, -24, 0, 16),
        Text = isMobile
            and "free card  -  akses penuh pakai kartu PAID  -  tap F buka/tutup"
            or "free card  -  untuk akses penuh pakai kartu PAID  -  Insert sembunyikan",
        Font = FONT,
        TextSize = 9,
        TextColor3 = COL.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, main)

    local bubble = mk("TextButton", {
        Name = "Bubble",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -14, 0.5, 0),
        Size = UDim2.fromOffset(54, 54),
        BackgroundColor3 = COL.maroon,
        BorderSizePixel = 0,
        Text = "F",
        Font = FONTB,
        TextSize = 22,
        TextColor3 = COL.gold,
        AutoButtonColor = true,
        Visible = false,
    }, sg)
    corner(bubble, 27)
    stroke(bubble, COL.gold, 1.5)

    makeDraggable(main, hero)

    local function showMain(show)
        main.Visible = show
        bubble.Visible = not show
    end
    minBtn.Activated:Connect(function()
        showMain(false)
    end)
    bubble.Activated:Connect(function()
        showMain(true)
    end)

    S.conns.input = UserInputService.InputBegan:Connect(function(input, processed)
        if processed then
            return
        end
        if input.KeyCode == CFG.HitKey then
            showMain(not main.Visible)
        end
    end)

    S.ui = {
        sg = sg,
        main = main,
        lblStatus = lblStatus,
        lblState = lblState,
        lblUgc = lblUgc,
        lblToast = lblToast,
        lblHero = lblHero,
        lblStats = lblStats,
        startBtn = startBtn,
        bubble = bubble,
        uiScale = uiScale,
        toggleRefs = toggleRefs,
        refreshToggles = refreshToggles,
    }
end

local function updateGui()
    if not S.ui or not S.ui.main or not S.ui.main.Parent then
        return
    end
    local ui = S.ui
    local running = S.running
    ui.startBtn.Text = running and "STOP AUTO FARM" or "MULAI AUTO FARM (FREE)"
    ui.startBtn.BackgroundColor3 = running and COL.pink or COL.gold
    ui.startBtn.TextColor3 = running and COL.text or COL.ink
    ui.lblStatus.Text = S.running and (S.status or "jalan...") or (S.status or "siap")
    ui.lblStatus.TextColor3 = running and COL.gold or COL.sub
    local toast = S.lastToast or ""
    if os.clock() - (S.toastAt or 0) > 12 then
        toast = ""
    end
    ui.lblToast.Text = toast ~= "" and ("server: " .. toast) or ""
    local st = S.state
    if st then
        local total = tonumber(st.total) or 0
        local cleaned = tonumber(st.cleaned) or 0
        local wp = total > 0 and (cleaned / total * 100) or 0
        ui.lblHero.Text = string.format("v%s  -  Z%s %s  -  %s", VERSION, tostring(st.zone or "?"), tostring(st.sectorName or ""), tostring(st.modelName or ("model " .. tostring(st.model))))
        ui.lblState.Text = string.format("model %s  -  %s B  -  dunia %.2f%%  -  tank %s/%s", tostring(st.model or "?"), fmtNum(st.bytes), wp, tostring(st.tank or "?"), tostring(st.capacity or "?"))
        local ugc = st.ugc
        if type(ugc) == "table" then
            local flags = {}
            if ugc.locator then flags[#flags + 1] = "locator" end
            if ugc.core then flags[#flags + 1] = "core" end
            if ugc.claimed then flags[#flags + 1] = "klaim" end
            ui.lblUgc.Text = string.format("UGC %s  -  %s/%s core  -  sisa %s%s", tostring(ugc.name or "?"), tostring(ugc.cores or 0), tostring(ugc.price or 40), tostring(ugc.remaining or "?"), #flags > 0 and ("  -  " .. table.concat(flags, ", ")) or "")
        else
            ui.lblUgc.Text = "UGC: -"
        end
    else
        ui.lblHero.Text = string.format("v%s  -  menunggu state game...", VERSION)
        ui.lblState.Text = "state: - (tekan MULAI, script panggil suction untuk ambil state)"
        ui.lblUgc.Text = "UGC: -"
    end
    local s = S.stats
    local endAt = running and os.clock() or (S.stoppedAt and S.stoppedAt > 0 and S.stoppedAt or os.clock())
    local elapsed = s.startedAt > 0 and math.max(0, endAt - s.startedAt) or 0
    ui.lblStats.Text = string.format(
        "sel %d  -  blok %s  -  dep %d  -  up %d  -  %.0f dtk",
        s.cells, fmtNum(s.blocks), s.deposits, s.upgrades, elapsed
    )
end

buildGui()
S.destroy = function()
    S.running = false
    S.stoppedAt = os.clock()
    for _, c in pairs(S.conns) do
        pcall(function()
            c:Disconnect()
        end)
    end
    S.conns = {}
    if S.ui and S.ui.sg then
        pcall(function()
            S.ui.sg:Destroy()
        end)
    end
    S.ui = nil
end

task.spawn(function()
    while S.ui and S.ui.sg and S.ui.sg.Parent do
        pcall(updateGui)
        task.wait(CFG.PollGui)
    end
end)

log("IPUY Mir Spasibo FREE v" .. VERSION .. " siap. Tekan MULAI di panel.")
