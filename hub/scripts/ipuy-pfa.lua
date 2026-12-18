--!nocheck
--[[
    ============================================================
    IPUY PFA - Limited UGC & Utility  v2.1.0 TURBO
    Game: Punch For Animals!
    ============================================================
    Fitur:
      - Tracker Limited UGC (Top 100 harian): item, wins, rank, likes
      - Auto claim reward Limited UGC + hadiah harian
      - Auto KO farm TURBO: lempar food, battle (punch), ultimate, taruh pet tanpa jeda
      - Peak-timing Hit: rush tier tiap pukulan (damage 7, ult 21) -> KO ~5-6 detik
      - Mode Turbo bisa dimatikan (mode Aman = jeda lama v1) dari tab FARM
      - Auto jual pet kalau base penuh
      - Latihan Strength otomatis (pull-up)
      - Server hop ke server paling sepi + auto hop
      - Anti AFK, setting tersimpan, panel PC & mobile
    ============================================================
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")

local LP = Players.LocalPlayer
local RS = game:GetService("ReplicatedStorage")

local VERSION = "2.1.0"
local CONFIG = {
    ToggleKey = Enum.KeyCode.RightShift,
    PollSeconds = 4,
    RewardsSeconds = 120,
    SettingsFile = "IPUY/IPUY_PFA_settings.json",
    -- battle timing: dipakai hanya saat mode Turbo OFF (mode Aman = perilaku v1)
    HitDelay = 0.33,
    MinBattleTime = 0.9,
    EndDelay = 0.2,
    BetweenBattles = 0.2,
    -- batas polling tight wait saat Turbo (detik per putaran task.wait)
    TurboPoll = 0.01,
}

local genv = (type(getgenv) == "function" and getgenv()) or _G
if genv.__BFAStop then
    pcall(genv.__BFAStop)
end

-- Palet IPUY HUB (maroon tua, magenta, kuning) - acuan ipuy-gd.lua v3.2.0.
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
local FONTM = Enum.Font.GothamMedium
local FONTB = Enum.Font.GothamBold
-- Alias lama supaya refreshUI()/kode fitur yang sudah ada tetap jalan.
local C = {
    bg = COL.bg,
    panel = COL.card,
    panel2 = COL.card2,
    track = COL.off,
    accent = COL.pink,
    accent2 = COL.pink2,
    text = COL.text,
    muted = COL.dim,
    ok = COL.ok,
    warn = COL.gold,
    danger = COL.bad,
}

local DEFAULTS = {
    autoClaim = false,
    autoConfirm = false,
    autoRewards = false,
    antiAfk = false,
    autoFarm = false,
    autoDropPet = false,
    autoHopAfterClaim = false,
    turbo = false,
    farmZone = 1,
    farmSpeed = 60,
    hopMaxPlayers = 0,
    tab = "tracker",
    history = {},
    bestWins = 0,
    lastDayKey = "",
}

local S = {}
for k, v in pairs(DEFAULTS) do
    if type(v) == "table" then
        S[k] = {}
        for k2, v2 in pairs(v) do
            S[k][k2] = v2
        end
    else
        S[k] = v
    end
end

local ui = {}
local conns = {}
local state = nil
local toastToken = 0
local lastBattleInfo = nil
local activeBattleId = nil
local lastBattleAt = 0
local farmRunning = false
local hopping = false
local lastHopAt = 0
local sessionWins = 0
local sessionBattles = 0
local remoteOk = false
local claimedThisSession = false
local lastClaimAttempt = 0

-- ============================================================
-- Utils
-- ============================================================
local function track(conn)
    table.insert(conns, conn)
    return conn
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

local function corner(obj, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = obj
end

local function stroke(obj, transparency)
    local s = Instance.new("UIStroke")
    s.Color = Color3.new(1, 1, 1)
    s.Transparency = transparency or 0.88
    s.Parent = obj
    return s
end

local function fmtNum(n)
    n = tonumber(n) or 0
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    out = out:gsub("^,", "")
    return out
end

local function fmtTime(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    local d = math.floor(sec / 86400)
    local h = math.floor((sec % 86400) / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if d > 0 then
        return string.format("%dd %02dh %02dm", d, h, m)
    end
    if h > 0 then
        return string.format("%dh %02dm %02ds", h, m, s)
    end
    return string.format("%dm %02ds", m, s)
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

-- ============================================================
-- Settings persistence
-- ============================================================
local function saveSettings()
    local ok = pcall(function()
        if type(writefile) ~= "function" then
            return
        end
        pcall(function()
            makefolder("IPUY")
        end)
        writefile(CONFIG.SettingsFile, HttpService:JSONEncode(S))
    end)
    return ok
end

local function loadSettings()
    local ok, raw = pcall(function()
        if type(isfile) ~= "function" or not isfile(CONFIG.SettingsFile) then
            return nil
        end
        return readfile(CONFIG.SettingsFile)
    end)
    if not ok or not raw then
        return
    end
    local ok2, data = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not ok2 or type(data) ~= "table" then
        return
    end
    for k, v in pairs(DEFAULTS) do
        if data[k] ~= nil and type(data[k]) == type(v) then
            S[k] = data[k]
        end
    end
    if type(S.history) ~= "table" then
        S.history = {}
    end
end

loadSettings()
-- auto farm selalu OFF saat script baru di-inject (nyalakan manual dari panel)
S.autoFarm = false

-- ============================================================
-- Remotes (Knit)
-- ============================================================
local function knitFolder(service)
    local knit = RS:FindFirstChild("_KnitRemotes")
    return knit and knit:FindFirstChild(service)
end

local function knitRF(service, name)
    local svc = knitFolder(service)
    local rf = svc and svc:FindFirstChild("RF")
    return rf and rf:FindFirstChild(name) or nil
end

local function knitRE(service, name)
    local svc = knitFolder(service)
    local re = svc and svc:FindFirstChild("RE")
    return re and re:FindFirstChild(name) or nil
end

local function invoke(service, name, ...)
    local f = knitRF(service, name)
    if not f then
        return false, "remote tidak ada"
    end
    local ok, res = pcall(function(...)
        return f:InvokeServer(...)
    end, ...)
    return ok, res
end

local function getState()
    local ok, res = invoke("LimitedUgcService", "GetState")
    if ok and type(res) == "table" then
        return res
    end
    return nil
end

-- ============================================================
-- Limited UGC tracker
-- ============================================================
local function recordHistory(st)
    local key = tostring(st.DayKey or "")
    if key == "" then
        return
    end
    local wins = tonumber(st.MyWins) or 0
    S.history[key] = math.max(tonumber(S.history[key]) or 0, wins)
    if wins > (tonumber(S.bestWins) or 0) then
        S.bestWins = wins
    end
    if S.lastDayKey ~= key then
        S.lastDayKey = key
        saveSettings()
    end
    -- simpan 14 hari terakhir saja
    local keys = {}
    for k in pairs(S.history) do
        table.insert(keys, k)
    end
    if #keys > 14 then
        table.sort(keys)
        for i = 1, #keys - 14 do
            S.history[keys[i]] = nil
        end
    end
end

local function previousDayWins()
    local keys = {}
    for k in pairs(S.history) do
        if k ~= S.lastDayKey then
            table.insert(keys, k)
        end
    end
    if #keys == 0 then
        return nil
    end
    table.sort(keys)
    return tonumber(S.history[keys[#keys]]) or 0
end

local function refreshUI()
    if not ui.panel then
        return
    end
    if not state then
        return
    end

    local wins = tonumber(state.MyWins) or 0
    local rank = tonumber(state.MyRank) or 0
    local topLimit = tonumber(state.TopLimit) or 10
    local inTop = rank > 0 and rank <= topLimit

    if ui.wins then
        ui.wins.Text = "Wins hari ini: " .. fmtNum(wins)
    end
    if ui.rank then
        ui.rank.Text = "Rank: #" .. tostring(rank) .. (inTop and "  (TOP " .. topLimit .. ")" or "")
        ui.rank.TextColor3 = inTop and C.ok or C.text
    end
    if ui.timer then
        local left = (tonumber(state.DayEndTimestamp) or 0) - (tonumber(state.ServerNow) or os.time())
        ui.timer.Text = "Reset hari ini: " .. fmtTime(left)
    end
    if ui.campaign then
        local d = tonumber(state.DayIndex) or 0
        local total = tonumber(state.TotalDays) or 0
        local phase = tostring(state.Phase or "-")
        ui.campaign.Text = string.format("Campaign: D%d/%d  •  %s", d, total, phase)
    end
    if ui.campaignEnd then
        local left = (tonumber(state.EndTimestamp) or 0) - (tonumber(state.ServerNow) or os.time())
        ui.campaignEnd.Text = "Campaign berakhir: " .. fmtTime(left)
    end
    if ui.claim then
        if state.IsWinner then
            ui.claim.Text = state.Claimed and "Hadiah: sudah diklaim" or "Hadiah: BISA DIKLAIM"
            ui.claim.TextColor3 = state.Claimed and C.muted or C.ok
        elseif state.AlreadyWon then
            ui.claim.Text = "Hadiah: sudah pernah menang (periode lain)"
            ui.claim.TextColor3 = C.muted
        else
            ui.claim.Text = "Hadiah: belum masuk Top " .. topLimit
            ui.claim.TextColor3 = C.muted
        end
    end
    if ui.itemName then
        ui.itemName.Text = tostring(state.ItemName or "Limited UGC")
    end
    if ui.assetId then
        ui.assetId.Text = "Asset ID: " .. tostring(state.AssetId or "-")
    end
    if ui.thumb and state.AssetId then
        ui.thumb.Image = "rbxthumb://type=Asset&id=" .. tostring(state.AssetId) .. "&w=420&h=420"
    end

    -- likes
    local likes = tonumber(state.Likes) or 0
    local goal = math.max(1, tonumber(state.LikesGoal) or 1)
    if ui.likesText then
        ui.likesText.Text = string.format("Likes item: %s / %s", fmtNum(likes), fmtNum(goal))
    end
    if ui.likesFill then
        local ratio = math.clamp(likes / goal, 0, 1)
        ui.likesFill.Size = UDim2.new(ratio, 0, 1, 0)
        ui.likesFill.BackgroundColor3 = ratio >= 1 and C.ok or C.accent2
    end

    -- history
    if ui.history then
        local prev = previousDayWins()
        local best = tonumber(S.bestWins) or 0
        ui.history.Text = string.format(
            "Best: %s  •  Kemarin: %s  •  Sesi ini: %d win",
            fmtNum(best),
            prev and fmtNum(prev) or "-",
            sessionWins
        )
    end

    -- top list
    if ui.list then
        for _, c in ipairs(ui.list:GetChildren()) do
            if c:IsA("TextLabel") then
                c:Destroy()
            end
        end
        local top = state.Top
        local n = 0
        if type(top) == "table" then
            for i = 1, math.min(#top, 10) do
                local e = top[i]
                n += 1
                local name = type(e) == "table" and (e.Name or e.Username or "?") or tostring(e)
                local w = type(e) == "table" and (e.Wins or e.Score or "") or ""
                local me = type(e) == "table" and e.UserId == LP.UserId
                new("TextLabel", {
                    Size = UDim2.new(1, -8, 0, 18),
                    Position = UDim2.fromOffset(4, (n - 1) * 18),
                    BackgroundTransparency = 1,
                    Text = string.format("%2d. %s  —  %s", i, tostring(name), fmtNum(w)),
                    TextColor3 = me and C.ok or C.muted,
                    Font = me and Enum.Font.GothamBold or Enum.Font.Gotham,
                    TextSize = 10,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    ZIndex = 23,
                }, ui.list)
            end
        end
        ui.list.CanvasSize = UDim2.new(0, 0, 0, math.max(n, 1) * 18)
    end

    if ui.remoteStatus then
        ui.remoteStatus.Text = remoteOk and "Remote: OK" or "Remote: GAGAL"
        ui.remoteStatus.TextColor3 = remoteOk and C.ok or C.danger
    end
    if ui.session then
        ui.session.Text = string.format("Sesi: %d battle  •  %d win", sessionBattles, sessionWins)
    end
end

local autoConfirming = false
local function autoConfirmPrompt(duration)
    if not S.autoConfirm then
        return false
    end
    if autoConfirming then
        return false
    end
    autoConfirming = true
    local VIM = game:GetService("VirtualInputManager")
    local t0 = os.clock()
    local function getRoots()
        local list = { game:GetService("CoreGui") }
        local ok, hui = pcall(function()
            return gethui()
        end)
        if ok and hui then
            table.insert(list, hui)
        end
        return list
    end
    local function promptName(name)
        local n = string.lower(name or "")
        return string.find(n, "prompt", 1, true) or string.find(n, "purchase", 1, true) or string.find(n, "roblox", 1, true)
    end
    local function findPrompt()
        for _, root in ipairs(getRoots()) do
            for _, d in ipairs(root:GetDescendants()) do
                if (d:IsA("ScreenGui") or d:IsA("Frame") or d:IsA("CanvasGroup")) and d.Visible and promptName(d.Name) then
                    return d
                end
            end
        end
        return nil
    end
    local function pickButton(prompt)
        local best, bestScore = nil, -1
        for _, b in ipairs(prompt:GetDescendants()) do
            if (b:IsA("TextButton") or b:IsA("ImageButton")) and b.Visible and b.AbsoluteSize.X > 30 and b.AbsoluteSize.Y > 20 then
                local n = string.lower(b.Name or "")
                local txt = string.lower((b.Text or ""):gsub("%s+", " "))
                local cancel = string.find(n, "cancel", 1, true) or string.find(n, "close", 1, true) or string.find(n, "back", 1, true) or txt == "cancel" or txt == "batal" or txt == "tutup"
                if not cancel then
                    local score = (b.AbsoluteSize.X * b.AbsoluteSize.Y) / 100
                    if string.find(n, "confirm", 1, true) or string.find(n, "buy", 1, true) or string.find(n, "purchase", 1, true) or string.find(n, "primary", 1, true) or string.find(n, "action", 1, true) then
                        score += 100000
                    end
                    if txt == "get" or txt == "buy" or txt == "beli" or txt == "dapatkan" or txt == "claim" or txt == "klaim" or txt == "confirm" or txt == "konfirmasi" then
                        score += 50000
                    end
                    local c = b.BackgroundColor3
                    if c.G > c.R and c.G > c.B then
                        score += 20000
                    end
                    score += (b.AbsolutePosition.X + b.AbsolutePosition.Y) / 10
                    if score > bestScore then
                        best, bestScore = b, score
                    end
                end
            end
        end
        return best
    end
    while os.clock() - t0 < (duration or 6) do
        local prompt = findPrompt()
        if prompt then
            local btn = pickButton(prompt)
            if btn then
                print("[AutoConfirm] prompt=" .. prompt:GetFullName() .. " btn=" .. btn:GetFullName() .. " text=" .. tostring(btn.Text))
                local x = btn.AbsolutePosition.X + btn.AbsoluteSize.X / 2
                local y = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y / 2
                pcall(function()
                    VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
                end)
                task.wait(0.05)
                pcall(function()
                    VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
                end)
                autoConfirming = false
                return true
            end
        end
        task.wait(0.15)
    end
    autoConfirming = false
    return false
end

local function claimNow(reason)
    if not state then
        return
    end
    local f = knitRF("LimitedUgcService", "ClaimReward")
    if not f then
        notify("Remote ClaimReward tidak ada")
        return
    end
    local ok = false
    local r1, r2
    for i = 1, 3 do
        local okI, a, b = pcall(function()
            return f:InvokeServer()
        end)
        if okI then
            ok = true
            r1, r2 = a, b
            if a == true or (type(b) == "string" and (string.find(b, "http", 1, true) or string.find(b, "roblox.com", 1, true))) then
                break
            end
        end
        task.wait(0.05)
    end
    task.wait(0.2)
    task.spawn(function()
        autoConfirmPrompt(6)
    end)
    local fresh = getState()
    if fresh then
        state = fresh
    end
    local extra = (r2 ~= nil and tostring(r2)) or (r1 ~= nil and tostring(r1)) or ""
    if type(r2) == "string" and (string.find(r2, "http", 1, true) or string.find(r2, "roblox.com", 1, true)) then
        pcall(setclipboard, r2)
    end
    if fresh and fresh.Claimed then
        claimedThisSession = true
        notify("Reward diklaim! " .. extra)
        refreshUI()
    elseif ok and r1 ~= false then
        claimedThisSession = true
        notify("Claim: " .. extra)
        refreshUI()
    else
        notify("Claim gagal: " .. tostring(r1))
    end
end

local function claimRewards()
    local list = {
        "ClaimDaily",
        "ClaimOffline",
        "ClaimPlaytime",
        "ClaimFreeGift",
        "ClaimExitGift",
        "ClaimFreeShopPet",
        "ClaimIndexSpeed",
    }
    local got = 0
    for _, name in ipairs(list) do
        local ok, res = invoke("MetaService", name)
        if ok and res ~= nil and res ~= false then
            got += 1
        end
    end
    if got > 0 then
        notify("Hadiah otomatis: " .. got .. " diklaim")
    end
end

-- ============================================================
-- Server hop
-- ============================================================
local function httpGet(url)
    if type(request) == "function" then
        local ok, res = pcall(request, { Url = url, Method = "GET" })
        if ok and type(res) == "table" and res.Body then
            return res.Body
        end
    end
    if type(game.HttpGet) == "function" then
        local ok, body = pcall(function()
            return game:HttpGet(url)
        end)
        if ok then
            return body
        end
    end
    return nil
end

local function hopLowest(reason)
    if hopping then
        return
    end
    hopping = true
    lastHopAt = os.time()
    notify("Mencari server sepi...")
    task.spawn(function()
        local url = string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100&excludeFullGames=true",
            game.PlaceId
        )
        local body = httpGet(url)
        local servers = nil
        if body then
            local ok, parsed = pcall(function()
                return HttpService:JSONDecode(body)
            end)
            if ok and parsed and type(parsed.data) == "table" then
                servers = parsed.data
            end
        end

        if not servers or #servers == 0 then
            notify("Gagal ambil daftar server")
            hopping = false
            return
        end

        local best = nil
        for _, srv in ipairs(servers) do
            local playing = tonumber(srv.playing) or 99
            local maxp = tonumber(srv.maxPlayers) or 99
            if srv.id ~= game.JobId and playing < maxp then
                if not best or playing < (tonumber(best.playing) or 0) then
                    best = srv
                end
            end
        end

        if not best then
            notify("Tidak ada server lain yang tersedia")
            hopping = false
            return
        end

        notify(string.format("Pindah ke server %s pemain...", tostring(best.playing)))
        task.wait(0.6)
        local ok, err = pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, best.id, LP)
        end)
        if not ok then
            notify("Teleport gagal: " .. tostring(err))
            hopping = false
        end
    end)
end

-- ============================================================
-- Battle / auto farm
-- ============================================================
local autoclick = { tap = nil, flee = nil, active = false, enabled = false }
local hudHooked = false
local battleEndCount = 0
local lastBattleEnd = nil

-- Bungkus modul Hud milik game supaya kita bisa memakai callback tap asli
-- (onHitTap). Dengan cara ini seluruh alur battle (OpenStrikeWindow, Hit,
-- CompleteEnd, ConfirmLanded) dijalankan oleh controller game sendiri.
local function installHudHooks()
    local ok, Hud = pcall(function()
        return require(RS.BattleFx.Hud)
    end)
    if not ok or type(Hud) ~= "table" or type(Hud.open) ~= "function" then
        return false
    end
    if Hud.__ipuyOrig then
        Hud.open = Hud.__ipuyOrig.open
        Hud.visible = Hud.__ipuyOrig.visible
        Hud.close = Hud.__ipuyOrig.close
    end
    Hud.__ipuyOrig = { open = Hud.open, visible = Hud.visible, close = Hud.close }

    Hud.open = function(a1, a2, a3, onHitTap, onFlee, a6)
        autoclick.tap = onHitTap
        autoclick.flee = onFlee
        autoclick.active = true
        return Hud.__ipuyOrig.open(a1, a2, a3, onHitTap, onFlee, a6)
    end

    if type(Hud.visible) == "function" then
        Hud.visible = function(show, dur, data)
            local r = Hud.__ipuyOrig.visible(show, dur, data)
            if show and autoclick.enabled and autoclick.active and autoclick.tap then
                -- tap setelah window terbuka; 0.45s masih aman & damage lumayan
                task.delay(0.45, function()
                    if autoclick.active and autoclick.tap then
                        pcall(autoclick.tap)
                    end
                end)
            end
            return r
        end
    end

    if type(Hud.close) == "function" then
        Hud.close = function(...)
            autoclick.active = false
            return Hud.__ipuyOrig.close(...)
        end
    end

    hudHooked = true
    return true
end

local function uninstallHudHooks()
    local ok, Hud = pcall(function()
        return require(RS.BattleFx.Hud)
    end)
    if ok and type(Hud) == "table" and Hud.__ipuyOrig then
        Hud.open = Hud.__ipuyOrig.open
        Hud.visible = Hud.__ipuyOrig.visible
        Hud.close = Hud.__ipuyOrig.close
        Hud.__ipuyOrig = nil
    end
    hudHooked = false
    autoclick.active = false
end

local function nearbyWilds(maxZone)
    local list = {}
    local runtime = workspace:FindFirstChild("Runtime")
    local wilds = runtime and runtime:FindFirstChild("WildPets")
    if not wilds then
        return list
    end
    local char = LP.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    for _, d in ipairs(wilds:GetChildren()) do
        local wid = d:GetAttribute("WildId")
        local zone = tonumber(d:GetAttribute("ZoneOrder"))
        if wid and zone and zone <= maxZone then
            local power = tonumber(d:GetAttribute("PetPower")) or math.huge
            local weight = tonumber(d:GetAttribute("Weight")) or 99
            local dist = 0
            if hrp then
                local ok, pivot = pcall(function()
                    return d:GetPivot()
                end)
                if ok then
                    dist = (pivot.Position - hrp.Position).Magnitude
                end
            end
            table.insert(list, {
                m = d,
                power = power,
                weight = weight,
                zone = zone,
                dist = dist,
                score = dist + power * 0.03,
            })
        end
    end
    table.sort(list, function(a, b)
        if a.power ~= b.power then
            return a.power < b.power
        end
        if a.weight ~= b.weight then
            return a.weight < b.weight
        end
        return a.dist < b.dist
    end)
    return list
end

local function hideBattleGui()
    local pg = LP:FindFirstChild("PlayerGui")
    if not pg then
        return
    end
    local t = pg:FindFirstChild("BattleTransitionGui")
    if t and t.Enabled then
        t.Enabled = false
    end
    local h = pg:FindFirstChild("BattleHud")
    if h and h.Enabled then
        h.Enabled = false
    end
end

local function getHRP()
    local char = LP.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function setFarmStatus(msg, color)
    if ui.farmStatus then
        ui.farmStatus.Text = tostring(msg)
        ui.farmStatus.TextColor3 = color or C.muted
    end
end

local function moveToWild(wild)
    local hrp = getHRP()
    if not hrp then
        return false
    end
    local char = hrp.Parent
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then
        return false
    end
    local target = wild:GetPivot().Position
    local dist = (hrp.Position - target).Magnitude

    if dist > 12 then
        local flat = Vector3.new(hrp.Position.X - target.X, 0, hrp.Position.Z - target.Z)
        if flat.Magnitude < 0.1 then
            flat = Vector3.new(1, 0, 0)
        end
        hrp.CFrame = CFrame.new(target + flat.Unit * 6 + Vector3.new(0, 2, 0), target)
        task.wait(0.5)
    end

    local oldSpeed = hum.WalkSpeed
    hum.WalkSpeed = math.clamp(tonumber(S.farmSpeed) or 60, 16, 200)
    local deadline = os.clock() + 10
    while os.clock() < deadline and farmRunning do
        local parent = wild.Parent
        if not parent then
            hum.WalkSpeed = oldSpeed
            return false
        end
        local p = wild:GetPivot().Position
        if (hrp.Position - p).Magnitude <= 6.5 then
            break
        end
        hum:MoveTo(p)
        task.wait(0.15)
    end
    hum:MoveTo(hrp.Position)
    hum.WalkSpeed = oldSpeed
    return true
end

local function ensureHandsFree()
    for _ = 1, 5 do
        local count = tonumber(LP:GetAttribute("CarriedCount")) or 0
        if count <= 0 then
            return true
        end
        local ok = invoke("CarryService", "DropLast")
        if not ok then
            break
        end
        task.wait(0.45)
    end
    return (tonumber(LP:GetAttribute("CarriedCount")) or 0) <= 0
end

-- ============================================================
-- Latihan Strength (pull-up)
-- ============================================================
local trainRunning = false

local function findPullUpAnchor()
    local map = workspace:FindFirstChild("Map")
    local plots = map and map:FindFirstChild("Plots")
    local plot = plots and plots:FindFirstChild(tostring(LP:GetAttribute("PlotId") or ""))
    if plot then
        local a = plot:FindFirstChild("PullUpBarAnchor", true)
        if a then
            return a
        end
    end
    for _, d in ipairs(workspace:GetDescendants()) do
        if d.Name == "PullUpBarAnchor" then
            return d
        end
    end
    return nil
end

local function trainStrength(seconds)
    if trainRunning then
        return
    end
    local anchor = findPullUpAnchor()
    local hrp = getHRP()
    if not anchor or not hrp then
        setFarmStatus("Pull-up bar tidak ditemukan", C.danger)
        return
    end
    trainRunning = true
    task.spawn(function()
        local ok, err = pcall(function()
            hrp.CFrame = CFrame.new(anchor.Position + Vector3.new(0, 4, 3))
            task.wait(0.8)
            invoke("TrainingService", "RequestStart")
            local t0 = os.clock()
            while trainRunning and os.clock() - t0 < (seconds or 30) do
                invoke("TrainingService", "ReportReps", 4)
                setFarmStatus("Latihan Strength... " .. tostring(math.floor(os.clock() - t0)) .. "s")
                task.wait(0.5)
            end
            invoke("TrainingService", "RequestStop")
        end)
        trainRunning = false
        if not ok then
            setFarmStatus("Latihan gagal: " .. tostring(err), C.danger)
        else
            setFarmStatus("Latihan selesai", C.ok)
            refreshUI()
        end
    end)
end

local function currentWins()
    local st = getState()
    if st then
        state = st
        return tonumber(st.MyWins) or 0
    end
    return tonumber(state and state.MyWins) or 0
end

-- Protocol manual (fallback kalau modul Hud tidak bisa di-hook).
local function fightWildManual(wid, existingBattleId)
    autoclick.enabled = false
    autoclick.active = false
    local battleId = existingBattleId
    if not battleId then
        if S.autoDropPet and not ensureHandsFree() then
            return false, "tangan penuh (gagal drop pet)"
        end
        lastBattleInfo = nil
        local ok, res = invoke("BattleService", "RequestStartBattle", wid)
        if not (ok and res) then
            return false, "battle ditolak server"
        end

        local deadline = os.clock() + 8
        while not lastBattleInfo and os.clock() < deadline and farmRunning do
            task.wait(0.05)
        end
        if not lastBattleInfo then
            return false, "battle tidak dimulai"
        end
        battleId = lastBattleInfo.BattleId
    end

    local hits = 0
    local lost = false
    local battleClock = os.clock()

    local function openWindow()
        local d = os.clock() + 6
        while os.clock() < d do
            if not farmRunning then
                return nil
            end
            local okw, win = invoke("BattleService", "OpenStrikeWindow", battleId)
            if okw and type(win) == "table" and win.windowId then
                return win.windowId
            end
            task.wait(0.25)
        end
        return nil
    end

    for _ = 1, 40 do
        if not farmRunning then
            break
        end
        local windowId = openWindow()
        if not windowId then
            break
        end
        task.wait(CONFIG.HitDelay)
        local okh, hit = invoke("BattleService", "Hit", battleId, windowId, workspace:GetServerTimeNow())
        hits += 1
        if not okh or type(hit) ~= "table" then
            break
        end
        if hit.lost then
            lost = true
            break
        end
        if hit.killed or (tonumber(hit.hp) or 1) <= 0 then
            break
        end
    end

    local elapsed = os.clock() - battleClock
    if elapsed < CONFIG.MinBattleTime then
        task.wait(CONFIG.MinBattleTime - elapsed)
    end
    task.wait(1.4)
    invoke("BattleService", "CompleteEnd", battleId)
    task.wait(0.15)
    invoke("BattleService", "ConfirmLanded")
    sessionBattles += 1
    if lost then
        return false, "kalah battle"
    end
    return true, string.format("win (%d hit)", hits)
end

local function fightWild(wild)
    local wid = wild:GetAttribute("WildId")
    if not wid then
        return false, "WildId kosong"
    end

    local waitStart = os.clock()
    while LP:GetAttribute("InBattle") == true and os.clock() - waitStart < 5 do
        task.wait(0.1)
    end

    if LP:GetAttribute("Training") == true then
        pcall(function()
            invoke("TrainingService", "RequestStop")
        end)
        task.wait(0.3)
    end

    if S.autoDropPet and not ensureHandsFree() then
        return false, "tangan penuh (gagal drop pet)"
    end

    -- Mode cepat: buka strike window langsung (server siap ~1 detik),
    -- tidak menunggu animasi intro 5 detik.
    lastBattleInfo = nil
    autoclick.enabled = false
    autoclick.active = false

    local ok, res = invoke("BattleService", "RequestStartBattle", wid)
    if not (ok and res) then
        return false, "battle ditolak server"
    end

    local t0 = os.clock()
    while not lastBattleInfo and os.clock() - t0 < 6 and farmRunning do
        task.wait(0.05)
    end
    if not lastBattleInfo then
        return false, "battle tidak dimulai"
    end
    local battleId = lastBattleInfo.BattleId

    hideBattleGui()
    local window, tw = nil, os.clock()
    while os.clock() - tw < 5 and farmRunning do
        hideBattleGui()
        local okw, win = invoke("BattleService", "OpenStrikeWindow", battleId)
        if okw and type(win) == "table" and win.windowId then
            window = win
            break
        end
        task.wait(0.18)
    end
    if not window then
        pcall(function()
            invoke("BattleService", "Flee", battleId)
        end)
        sessionBattles += 1
        return false, "window tidak terbuka"
    end

    local hits = 0
    local lost = false
    local won = false
    local hp = nil
    for _ = 1, 25 do
        if not farmRunning then
            break
        end
        hideBattleGui()
        -- tap di puncak meter: openedAt + 0.8s (period meter 1.6s)
        local waitS = CONFIG.HitDelay
        if type(window) == "table" and tonumber(window.openedAt) then
            local now = workspace:GetServerTimeNow()
            local target = tonumber(window.openedAt) + 0.8
            while target < now + 0.03 do
                target += 1.6
            end
            waitS = target - now
        end
        if waitS > 0 then
            task.wait(waitS)
        end
        local okh, hit = invoke("BattleService", "Hit", battleId, window.windowId, workspace:GetServerTimeNow())
        hits += 1
        if not okh or type(hit) ~= "table" then
            break
        end
        hp = tonumber(hit.hp)
        if hit.lost then
            lost = true
            break
        end
        if hit.killed or (hp and hp <= 0) then
            won = true
            break
        end
        local got, t2 = nil, os.clock()
        while os.clock() - t2 < 4 and farmRunning do
            local okw, win = invoke("BattleService", "OpenStrikeWindow", battleId)
            if okw and type(win) == "table" and win.windowId then
                got = win
                break
            end
            task.wait(0.18)
        end
        if not got then
            break
        end
        window = got
    end

    local elapsed = os.clock() - t0
    if elapsed < CONFIG.MinBattleTime then
        task.wait(CONFIG.MinBattleTime - elapsed)
    end
    invoke("BattleService", "CompleteEnd", battleId)
    task.wait(0.15)
    invoke("BattleService", "ConfirmLanded")
    hideBattleGui()
    sessionBattles += 1
    if lost then
        return false, "kalah battle"
    end
    if won then
        return true, string.format("win (%d hit)", hits)
    end
    return false, "battle selesai"
end

-- ============================================================
-- KO For Animals: throw -> battle -> ultimate -> place pet
-- ============================================================
local koFails = 0

local function findCastSpot()
    local CS = game:GetService("CollectionService")
    local hrp = getHRP()
    local best, bd
    for _, p in ipairs(CS:GetTagged("CastSpot")) do
        if p:IsA("BasePart") then
            local d = hrp and (p.Position - hrp.Position).Magnitude or 0
            if not bd or d < bd then
                best, bd = p, d
            end
        end
    end
    return best
end

-- Turbo: semua jeda lokal 0; ke server tetap sinkron karena InvokeServer blocking.
local function isTurbo()
    return S.turbo ~= false
end

local function bwait(sec)
    if isTurbo() then
        return
    end
    task.wait(sec)
end

local function bpoll(sec)
    task.wait(isTurbo() and CONFIG.TurboPoll or sec)
end

local function throwOnce()
    local spot = findCastSpot()
    local hrp = getHRP()
    if not spot or not hrp then
        return false, "throw pad tidak ada"
    end
    hrp.CFrame = CFrame.new(spot.Position + Vector3.new(0, 4, 0))
    bwait(0.25)
    -- sesi aim harus di-reset tiap throw, kalau tidak server menolak Begin
    invoke("ThrowService", "SetAiming", false)
    bwait(0.3)
    invoke("ThrowService", "SetAiming", true)
    bwait(0.3)
    -- the teleport has to register server-side before Begin is accepted; retry a beat
    local cast
    for _ = 1, 3 do
        local ok, res = invoke("ThrowService", "Begin", 1)
        if ok and type(res) == "table" and res.CastId then
            cast = res
            break
        end
        task.wait(isTurbo() and 0.12 or 0.3)
    end
    if not cast then
        return false, "throw ditolak"
    end
    bwait(0.25)
    invoke("ThrowService", "Tap", cast.CastId, 1)
    bwait(0.35)
    local ok2, fin = invoke("ThrowService", "Finish", cast.CastId)
    if not (ok2 and type(fin) == "table" and fin.EncounterId) then
        return false, "encounter gagal"
    end
    return true, fin
end

-- Peak-hit timing (turbo): server scores Hit by arrival time against
-- power = 1 - meterPos(t - (openedAt - phase)), cycle 1.09 s, triangle wave.
-- power = 1 at base + k*1.09; power = 0 at base + (k+0.5)*1.09.
-- Round trip is ~200 ms here, so send lead = forward latency measured live.
local PEAK_CYCLE = 1.09
local fwdLatency = 0.10

local function noteRtt(sec)
    -- Polling calls (OpenStrikeWindow, PlacePet, UltFinish) return in ~10-40 ms
    -- and would drag the one-way estimate down; only blocking round trips count.
    if sec < 0.08 then
        return
    end
    local sample = math.clamp(sec * 0.5, 0.05, 0.25)
    fwdLatency = fwdLatency * 0.5 + sample * 0.5
end

local function timedInvoke(service, name, ...)
    local t0 = workspace:GetServerTimeNow()
    local ok, res = invoke(service, name, ...)
    noteRtt(workspace:GetServerTimeNow() - t0)
    return ok, res
end

local function waitForPeak(win)
    local open = tonumber(win.openedAt) or workspace:GetServerTimeNow()
    local base = open - (tonumber(win.phase) or 0)
    local now = workspace:GetServerTimeNow()
    local fwd = math.clamp(fwdLatency, 0.03, 0.30)
    local k = math.ceil((now + fwd - base) / PEAK_CYCLE)
    local peak = base + k * PEAK_CYCLE
    local sendAt = peak - fwd
    if sendAt < now then
        peak = base + (k + 1) * PEAK_CYCLE
        sendAt = peak - fwd
    end
    local waitS = sendAt - workspace:GetServerTimeNow()
    if waitS > 0 then
        task.wait(waitS)
    end
end

local function koBattle(encounterId)
    lastBattleInfo = nil
    local ok, res = timedInvoke("ThrowService", "StartEncounterBattle", encounterId)
    if not (ok and res) then
        return false, "battle ditolak"
    end
    local t0 = os.clock()
    while not lastBattleInfo and os.clock() - t0 < 6 and farmRunning do
        bpoll(0.05)
    end
    if not lastBattleInfo then
        return false, "battle tidak mulai"
    end
    local bid = lastBattleInfo.BattleId
    local killed, lost = false, false
    local rounds = 0
    local turbo = isTurbo()
    local window = nil
    for _ = 1, 20 do
        hideBattleGui()
        if not window then
            local tw = os.clock()
            while os.clock() - tw < 4 do
                local okw, win = timedInvoke("BattleService", "OpenStrikeWindow", bid)
                if okw and type(win) == "table" and win.windowId then
                    window = win
                    break
                end
                bpoll(0.08)
            end
        end
        if not window then
            break
        end
        rounds += 1
        if turbo then
            waitForPeak(window)
        else
            bwait(CONFIG.HitDelay)
        end
        local okh, h = timedInvoke("BattleService", "Hit", bid, window.windowId)
        window = nil
        if not okh or type(h) ~= "table" then
            break
        end
        if h.ultPending then
            local tBase = tonumber(h.t0) or workspace:GetServerTimeNow()
            local lead = turbo and math.clamp(fwdLatency, 0.03, 0.30) or CONFIG.HitDelay
            local winList = h.windows or {}
            for i, win in ipairs(winList) do
                local at = tBase + (tonumber(win[1]) or 0)
                local waitS = (at - lead) - workspace:GetServerTimeNow()
                if waitS > 0 then
                    task.wait(waitS)
                end
                timedInvoke("BattleService", "UltTap", bid, i)
            end
            local ult
            for _ = 1, 10 do
                local oku, ru = timedInvoke("BattleService", "UltFinish", bid)
                if oku and type(ru) == "table" then
                    ult = ru
                    break
                end
                task.wait(isTurbo() and 0.05 or 0.15)
            end
            if ult and (ult.killed or (tonumber(ult.hp) or 1) <= 0) then
                killed = true
                break
            elseif ult and (ult.lost or (tonumber(ult.playerHp) or 1) <= 0) then
                lost = true
                break
            end
        elseif h.killed or (tonumber(h.hp) or 1) <= 0 then
            killed = true
            break
        elseif h.lost or (tonumber(h.playerHp) or 1) <= 0 then
            lost = true
            break
        end
    end
    bwait(0.3)
    invoke("BattleService", "CompleteEnd", bid)
    bwait(0.15)
    invoke("BattleService", "ConfirmLanded")
    hideBattleGui()
    -- let the server finish landing so the next cycle does not start InBattle
    local tl = os.clock() + 2
    while LP:GetAttribute("InBattle") == true and os.clock() < tl do
        task.wait(0.03)
    end
    if lost then
        return false, "kalah battle"
    end
    if killed then
        return true, "KO"
    end
    return false, "battle selesai"
end

local function placeCaptured()
    local uid = LP:GetAttribute("SelectedInventoryPetUID")
    local deadline = os.clock() + 2
    while not uid and os.clock() < deadline do
        bpoll(0.03)
        uid = LP:GetAttribute("SelectedInventoryPetUID")
    end
    if not uid then
        return false, "pet tidak ada"
    end
    local home = LP:GetAttribute("PlotHomePos")
    local hrp = getHRP()
    if not home or not hrp then
        return false, "base tidak ada"
    end
    -- ConfirmLanded already put us on the plot; try placing right where we stand
    -- (no teleport, no wait), fall back to the plot home position.
    local ok, res = timedInvoke("PlotService", "PlacePet", uid, hrp.Position.X, hrp.Position.Z)
    if ok and res then
        return true
    end
    hrp.CFrame = CFrame.new(home + Vector3.new(0, 5, 0))
    bwait(0.3)
    ok, res = timedInvoke("PlotService", "PlacePet", uid, home.X, home.Z)
    if ok and res then
        return true
    end
    local okd, data = pcall(function()
        local rf = knitRF("PlayerDataManager", "RequestData")
        return rf and rf:InvokeServer()
    end)
    if okd and type(data) == "table" and type(data.PlacedPets) == "table" then
        for _, p in ipairs(data.PlacedPets) do
            if p.UID then
                invoke("PlotService", "SellPlacedPet", p.UID)
            end
        end
        bwait(0.5)
        local ok2, res2 = invoke("PlotService", "PlacePet", uid, hrp.Position.X, hrp.Position.Z)
        if ok2 and res2 then
            return true
        end
    end
    return false, "gagal taruh pet"
end

local function runEncounter()
    local ok, fin = throwOnce()
    if not ok then
        return false, fin
    end
    local ok2, why = koBattle(fin.EncounterId)
    if not ok2 then
        return false, why
    end
    local ok3, why2 = placeCaptured()
    if not ok3 then
        return false, why2
    end
    return true, "KO + simpan"
end

-- A stopped farm / reloaded script can leave InBattle=true; close that battle
-- before throwing again or every Begin is rejected.
local function recoverStuckBattle()
    if LP:GetAttribute("InBattle") ~= true then
        return true
    end
    local bid = activeBattleId or (lastBattleInfo and lastBattleInfo.BattleId) or genv.__BFALastBid
    if bid then
        invoke("BattleService", "CompleteEnd", bid)
    end
    invoke("BattleService", "ConfirmLanded")
    local deadline = os.clock() + 1.5
    while LP:GetAttribute("InBattle") == true and os.clock() < deadline do
        task.wait(0.05)
    end
    if LP:GetAttribute("InBattle") == true then
        invoke("BattleService", "Flee", bid)
        invoke("BattleService", "ConfirmLanded")
        deadline = os.clock() + 1.5
        while LP:GetAttribute("InBattle") == true and os.clock() < deadline do
            task.wait(0.05)
        end
    end
    return LP:GetAttribute("InBattle") ~= true
end

local function farmTick()
    if not S.autoFarm then
        return
    end
    if not recoverStuckBattle() then
        return false, "masih di battle"
    end
    setFarmStatus("Lempar bait...")
    local ok, why = runEncounter()
    if ok then
        koFails = 0
        sessionWins += 1
        sessionBattles += 1
        setFarmStatus("Sukses! Total sesi: " .. sessionWins .. " KO", C.ok)
        refreshUI()
        bwait(CONFIG.BetweenBattles)
        return
    end
    if not S.autoFarm or not farmRunning then
        setFarmStatus("Auto farm nonaktif")
        return
    end
    koFails += 1
    setFarmStatus("Gagal: " .. tostring(why), C.danger)
    if koFails >= 6 then
        S.autoFarm = false
        saveSettings()
        if ui.autoFarmSwitch then
            ui.autoFarmSwitch(false)
        end
        setFarmStatus("Farm berhenti: " .. tostring(why), C.danger)
        return
    end
    task.wait(isTurbo() and 0.35 or 0.8)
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
                setFarmStatus("Farm error, coba lagi...", C.warn)
                task.wait(1)
            else
                task.wait(isTurbo() and 0.01 or 0.15)
            end
        end
        farmRunning = false
        if not S.autoFarm then
            setFarmStatus("Auto farm nonaktif")
        end
    end)
end

-- An in-flight battle always finishes and counts; the loop stops afterwards.
local function stopFarm()
    S.autoFarm = false
end

local function buildGUI()
    local viewportSize = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
    local narrow = viewportSize.X < 720 or isMobile
    local WIN_W = math.clamp(viewportSize.X - 20, 300, 640)
    local WIN_H = narrow
        and math.clamp(viewportSize.Y - 48, 300, 580)
        or math.clamp(viewportSize.Y - 120, 300, 430)
    local SIDE_W = narrow and 0 or 148
    local ROW_H = narrow and 54 or 48

    local function mk(class, props, parent)
        local o = Instance.new(class)
        for k, v in pairs(props or {}) do
            o[k] = v
        end
        if parent then
            o.Parent = parent
        end
        return o
    end

    local function outline(o, color, th)
        local s = Instance.new("UIStroke")
        s.Color = color
        s.Thickness = th or 1
        s.Parent = o
        return s
    end

    local function label(p, text, size, color, font, xAlign)
        return mk("TextLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = text,
            TextSize = size,
            TextColor3 = color,
            Font = font or FONT,
            TextXAlignment = xAlign or Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
        }, p)
    end

    -- Aset IPUY HUB (mark, banner) - cache ke folder IPUY di workspace executor.
    local LOGO_BASE = "https://raw.githubusercontent.com/phangpuyphing/my-web/main/hub/assets/"
    local function ensureAsset(path, url)
        if type(isfile) == "function" and isfile(path) then
            return true
        end
        if type(writefile) ~= "function" then
            return false
        end
        pcall(function()
            if type(makefolder) == "function" then
                makefolder("IPUY")
            end
        end)
        local ok, body = pcall(function()
            return game:HttpGet(url, true)
        end)
        if not ok or type(body) ~= "string" or #body < 200 then
            return false
        end
        local ok2 = pcall(function()
            writefile(path, body)
        end)
        return ok2 and type(isfile) == "function" and isfile(path)
    end
    local function logoSource(file)
        if file and file ~= "" and type(getcustomasset) == "function" then
            ensureAsset(file, LOGO_BASE .. file:match("[^/]+$"))
            local ok, id = pcall(function()
                return getcustomasset(file)
            end)
            if ok and type(id) == "string" and id ~= "" then
                return id
            end
        end
        return nil
    end
    local function logoCard(parent, x, y, w, h, src)
        local card = mk("Frame", {
            Size = UDim2.fromOffset(w, h),
            Position = UDim2.fromOffset(x, y),
            BackgroundColor3 = COL.card,
            BorderSizePixel = 0,
            ClipsDescendants = true,
        }, parent)
        corner(card, math.max(4, math.floor(math.min(w, h) * 0.18)))
        mk("ImageLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Image = src,
            ScaleType = Enum.ScaleType.Fit,
        }, card)
        return card
    end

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
    for _, name in ipairs({ "IPUY_PFA", "IPUYPFA", "IPUYPFACh1", "IPUYBFA", "IPUYBFACh1" }) do
        local old = parentGui:FindFirstChild(name)
        if old then
            pcall(function()
                old:Destroy()
            end)
        end
    end

    local gui = Instance.new("ScreenGui")
    gui.Name = "IPUY_PFA"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 1000000
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    pcall(function()
        if type(syn) == "table" and type(syn.protect_gui) == "function" then
            syn.protect_gui(gui)
        end
    end)
    pcall(function()
        if type(protect_gui) == "function" then
            protect_gui(gui)
        end
    end)
    gui.Parent = parentGui

    local frame = mk("Frame", {
        Name = "Window",
        Size = UDim2.fromOffset(WIN_W, WIN_H),
        Position = narrow and UDim2.fromOffset(10, 60) or UDim2.fromOffset(24, 80),
        BackgroundColor3 = COL.bg,
        BorderSizePixel = 0,
        Active = true,
    }, gui)
    corner(frame, 12)
    outline(frame, COL.line, 1)

    -- bubble "IP" (bisa digeser)
    local FAB = 46
    local fab = mk("TextButton", {
        Name = "Bubble",
        Size = UDim2.fromOffset(FAB, FAB),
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
    corner(fab, FAB / 2)
    local fabStroke = outline(fab, COL.pink, 2)
    fabStroke.Transparency = 0.25

    local fabDragging, fabMoved, fabTapOk, fabStartInput, fabStartPos = false, false, false, nil, nil
    local function clampFab(x, y)
        local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
        return math.clamp(x, 0, math.max(0, vp.X - FAB)), math.clamp(y, 0, math.max(0, vp.Y - FAB))
    end
    track(fab.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            fabDragging = true
            fabMoved = false
            fabTapOk = false
            fabStartInput = Vector2.new(input.Position.X, input.Position.Y)
            fabStartPos = Vector2.new(fab.Position.X.Offset, fab.Position.Y.Offset)
        end
    end))
    track(UserInputService.InputChanged:Connect(function(input)
        if not fabDragging then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local dx, dy = input.Position.X - fabStartInput.X, input.Position.Y - fabStartInput.Y
        if math.abs(dx) + math.abs(dy) > 8 then
            fabMoved = true
        end
        local x, y = clampFab(fabStartPos.X + dx, fabStartPos.Y + dy)
        fab.Position = UDim2.fromOffset(x, y)
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        if not fabDragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            fabDragging = false
            local dist = 0
            if fabStartInput then
                dist = (Vector2.new(input.Position.X, input.Position.Y) - fabStartInput).Magnitude
            end
            fabTapOk = dist <= 8
            if fabTapOk then
                frame.Visible = true
            end
        end
    end))
    track(fab.MouseButton1Click:Connect(function()
        if fabTapOk then
            frame.Visible = true
        end
    end))
    track(frame:GetPropertyChangedSignal("Visible"):Connect(function()
        fab.Visible = not frame.Visible
    end))
    fab.Visible = not frame.Visible

    -- sidebar / content
    local side = mk("Frame", {
        Size = narrow and UDim2.new(1, 0, 0, 88) or UDim2.new(0, SIDE_W, 1, 0),
        BackgroundColor3 = COL.side,
        BorderSizePixel = 0,
    }, frame)
    corner(side, 12)

    local brandRow = mk("Frame", {
        Size = narrow and UDim2.new(1, 0, 0, 40) or UDim2.new(1, 0, 0, 52),
        BackgroundTransparency = 1,
    }, side)
    local BRAND_SIZE = narrow and 13 or 14
    local logo = logoSource("IPUY/ipuy-hub-mark.png")
    local brandName = mk("TextLabel", {
        BackgroundTransparency = 1,
        Text = "IPUY HUB",
        Font = FONTB,
        TextSize = BRAND_SIZE,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextXAlignment = Enum.TextXAlignment.Left,
    }, brandRow)
    if logo then
        local m = narrow and 24 or 28
        local mh = math.floor(m * 691 / 780)
        local mx = narrow and 14 or 12
        local my = narrow and 9 or math.floor((52 - mh) / 2)
        logoCard(brandRow, mx, my, m, mh, logo)
        brandName.Position = UDim2.fromOffset(mx + m + 8, narrow and 8 or math.floor(52 / 2) - 15)
        brandName.Size = UDim2.new(1, -(mx + m + 16), 0, narrow and 24 or 30)
    else
        brandName.Position = UDim2.fromOffset(14, narrow and 8 or 11)
        brandName.Size = UDim2.new(1, -28, 0, narrow and 24 or 30)
    end
    brandName.TextYAlignment = Enum.TextYAlignment.Center

    local sideList
    if narrow then
        sideList = mk("ScrollingFrame", {
            Size = UDim2.new(1, -16, 0, 42),
            Position = UDim2.fromOffset(8, 44),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 0,
            ScrollingDirection = Enum.ScrollingDirection.X,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.X,
        }, side)
        mk("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            Padding = UDim.new(0, 6),
            SortOrder = Enum.SortOrder.LayoutOrder,
            VerticalAlignment = Enum.VerticalAlignment.Center,
        }, sideList)
    else
        sideList = mk("Frame", {
            Size = UDim2.new(1, 0, 1, -110),
            Position = UDim2.fromOffset(0, 56),
            BackgroundTransparency = 1,
        }, side)
        mk("UIListLayout", {
            Padding = UDim.new(0, 4),
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, sideList)
        mk("UIPadding", {
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8),
            PaddingTop = UDim.new(0, 4),
        }, sideList)
    end

    local content = mk("Frame", {
        Size = narrow and UDim2.new(1, 0, 1, -92) or UDim2.new(1, -SIDE_W, 1, 0),
        Position = narrow and UDim2.fromOffset(0, 88) or UDim2.fromOffset(SIDE_W, 0),
        BackgroundTransparency = 1,
    }, frame)
    local headBar = mk("Frame", {
        Size = UDim2.new(1, 0, 0, narrow and 40 or 46),
        BackgroundTransparency = 1,
    }, content)
    mk("TextLabel", {
        Size = UDim2.new(1, -120, 1, 0),
        Position = UDim2.fromOffset(16, 0),
        BackgroundTransparency = 1,
        Text = "PUNCH FOR ANIMALS",
        Font = FONTB,
        TextSize = 10,
        TextColor3 = COL.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, headBar)
    local closeBtn = mk("TextButton", {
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

    local pages, tabs = {}, {}
    local function pageFrame(id)
        local p = mk("ScrollingFrame", {
            Name = id,
            Size = UDim2.new(1, -32, 1, -(headBar.Size.Y.Offset + 62)),
            Position = UDim2.fromOffset(16, headBar.Size.Y.Offset),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 0,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            Visible = false,
        }, content)
        mk("UIListLayout", {
            Padding = UDim.new(0, 8),
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, p)
        mk("UIPadding", {
            PaddingTop = UDim.new(0, 4),
            PaddingBottom = UDim.new(0, 12),
        }, p)
        mk("Frame", {
            Name = "Tail",
            Size = UDim2.new(1, 0, 0, 14),
            BackgroundTransparency = 1,
            LayoutOrder = 999,
        }, p)
        pages[id] = p
        return p
    end
    local function selectTab(id)
        if not pages[id] then
            id = "main"
        end
        for tid, p in pairs(pages) do
            p.Visible = (tid == id)
        end
        for tid, btn in pairs(tabs) do
            local on = tid == id
            btn.BackgroundColor3 = on and COL.card2 or COL.side
            local t = btn:FindFirstChild("Caption")
            if t then
                t.TextColor3 = on and COL.gold or Color3.fromRGB(198, 150, 170)
                t.Font = on and FONTB or FONTM
            end
            local acc = btn:FindFirstChild("Accent")
            if acc then
                acc.Visible = on
            end
        end
    end
    local function addTab(id, text, order)
        local btn = mk("TextButton", {
            Size = narrow and UDim2.fromOffset(78, 34) or UDim2.new(1, 0, 0, 34),
            BackgroundColor3 = COL.side,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = "",
            LayoutOrder = order,
            ClipsDescendants = true,
        }, sideList)
        corner(btn, 8)
        local t = mk("TextLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = text,
            Font = FONTM,
            TextSize = narrow and 11 or 12,
            TextColor3 = Color3.fromRGB(198, 150, 170),
            TextXAlignment = Enum.TextXAlignment.Center,
        }, btn)
        t.Name = "Caption"
        local acc
        if narrow then
            acc = mk("Frame", {
                Name = "Accent",
                Size = UDim2.fromOffset(26, 2),
                Position = UDim2.new(0.5, -13, 1, -5),
                BackgroundColor3 = COL.pink,
                BorderSizePixel = 0,
                Visible = false,
            }, btn)
        else
            acc = mk("Frame", {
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
            S.tab = id
            saveSettings()
        end)
        tabs[id] = btn
        return btn
    end

    -- components
    local function makeSwitch(parent, initial, onChanged)
        local trackFrame = mk("Frame", {
            Size = UDim2.fromOffset(narrow and 44 or 40, 22),
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -12, 0.5, 0),
            BackgroundColor3 = initial and COL.pink or COL.off,
            BorderSizePixel = 0,
        }, parent)
        corner(trackFrame, 11)
        local knob = mk("Frame", {
            Size = UDim2.fromOffset(16, 16),
            Position = UDim2.fromOffset(initial and (trackFrame.Size.X.Offset - 19) or 3, 3),
            BackgroundColor3 = initial and COL.bg or COL.text,
            BorderSizePixel = 0,
        }, trackFrame)
        corner(knob, 8)
        local hit = mk("TextButton", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = "",
        }, trackFrame)
        local stateSw = initial and true or false
        local function apply(animate)
            local pos = UDim2.fromOffset(stateSw and (trackFrame.Size.X.Offset - 19) or 3, 3)
            local col = stateSw and COL.pink or COL.off
            local kcol = stateSw and COL.bg or COL.text
            if animate then
                TweenService:Create(trackFrame, TweenInfo.new(0.14), { BackgroundColor3 = col }):Play()
                TweenService:Create(knob, TweenInfo.new(0.14), { Position = pos, BackgroundColor3 = kcol }):Play()
            else
                trackFrame.BackgroundColor3 = col
                knob.Position = pos
                knob.BackgroundColor3 = kcol
            end
        end
        local function fire()
            stateSw = not stateSw
            apply(true)
            if onChanged then
                onChanged(stateSw)
            end
        end
        hit.MouseButton1Click:Connect(fire)
        apply(false)
        return {
            get = function()
                return stateSw
            end,
            toggle = fire,
            set = function(v)
                stateSw = v and true or false
                apply(true)
            end,
        }
    end

    local function rowCard(parent, order, title, sub, getFn, setFn)
        local row = mk("Frame", {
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
        s.Size = UDim2.new(1, -78, 0, 14)
        s.Position = UDim2.fromOffset(12, narrow and 28 or 25)
        s.TextTruncate = Enum.TextTruncate.AtEnd
        local sw = makeSwitch(row, getFn(), function(v)
            setFn(v)
        end)
        local rowHit = mk("TextButton", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = "",
            ZIndex = 0,
        }, row)
        rowHit.MouseButton1Click:Connect(function()
            sw.toggle()
        end)
        for _, c in ipairs(row:GetChildren()) do
            if c ~= rowHit and c:IsA("GuiObject") then
                c.ZIndex = 2
            end
        end
        return row, sw, s
    end

    local function section(parent, order, text)
        return mk("TextLabel", {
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
    end

    local function actionBtn(parent, order, text, sub, color, cb)
        local row = mk("Frame", {
            Size = UDim2.new(1, 0, 0, ROW_H),
            BackgroundColor3 = COL.card,
            BorderSizePixel = 0,
            LayoutOrder = order,
        }, parent)
        corner(row, 9)
        local t = label(row, text, 12, COL.text, FONTM)
        t.Size = UDim2.new(1, -120, 0, 16)
        t.Position = UDim2.fromOffset(12, narrow and 9 or 7)
        local s = label(row, sub or "", 10, COL.sub, FONT)
        s.Size = UDim2.new(1, -120, 0, 14)
        s.Position = UDim2.fromOffset(12, narrow and 28 or 25)
        s.TextTruncate = Enum.TextTruncate.AtEnd
        local b = mk("TextButton", {
            Size = UDim2.fromOffset(84, 28),
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -10, 0.5, 0),
            BackgroundColor3 = color or COL.pink,
            BorderSizePixel = 0,
            Text = "RUN",
            Font = FONTB,
            TextSize = 11,
            TextColor3 = Color3.fromRGB(255, 255, 255),
            AutoButtonColor = false,
        }, row)
        corner(b, 7)
        b.MouseButton1Click:Connect(function()
            pcall(cb)
        end)
        return row, b, s
    end

    local function stepCard(parent, order, title, get, set, step, minV, maxV, fmt)
        local row = mk("Frame", {
            Size = UDim2.new(1, 0, 0, narrow and 56 or 50),
            BackgroundColor3 = COL.card,
            BorderSizePixel = 0,
            LayoutOrder = order,
        }, parent)
        corner(row, 9)
        local t = label(row, title, 11, COL.text, FONTM)
        t.Size = UDim2.new(1, -150, 1, 0)
        t.Position = UDim2.fromOffset(12, 0)
        local box = mk("Frame", {
            Size = UDim2.fromOffset(124, 30),
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -10, 0.5, 0),
            BackgroundColor3 = COL.card2,
            BorderSizePixel = 0,
        }, row)
        corner(box, 8)
        local minus = mk("TextButton", {
            Size = UDim2.fromOffset(34, 30),
            BackgroundTransparency = 1,
            Text = "-",
            Font = FONTB,
            TextSize = 16,
            TextColor3 = COL.gold,
        }, box)
        local plus = mk("TextButton", {
            Size = UDim2.fromOffset(34, 30),
            Position = UDim2.fromOffset(90, 0),
            BackgroundTransparency = 1,
            Text = "+",
            Font = FONTB,
            TextSize = 16,
            TextColor3 = COL.gold,
        }, box)
        local value = mk("TextLabel", {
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

    -- pages
    local mainPage = pageFrame("main")
    local farmPage = pageFrame("farm")
    local ugcPage = pageFrame("ugc")
    local serverPage = pageFrame("server")
    local setPage = pageFrame("set")

    -- hero 3:1
    local HERO_W = WIN_W - SIDE_W - 32
    local HERO_H = math.floor(HERO_W / 3)
    local hero = mk("Frame", {
        Size = UDim2.new(1, 0, 0, HERO_H),
        BackgroundColor3 = COL.card2,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        LayoutOrder = 1,
    }, mainPage)
    corner(hero, 22)
    outline(hero, COL.line, 1)
    local HERO_BG = logoSource(narrow and "IPUY/ipuy-hero-phone-v3.png" or "IPUY/ipuy-hero-wide-v3.png")
    if HERO_BG then
        mk("ImageLabel", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Image = HERO_BG,
            ScaleType = Enum.ScaleType.Stretch,
            ZIndex = 1,
        }, hero)
    end
    local function heroText(text, size, yOffset, font, color)
        local h = size + 8
        local shadow = mk("TextLabel", {
            Size = UDim2.new(1, -40, 0, h),
            Position = UDim2.fromOffset(18, yOffset + 2),
            BackgroundTransparency = 1,
            Text = text,
            Font = font,
            TextSize = size,
            TextColor3 = Color3.fromRGB(48, 5, 30),
            TextTransparency = 0.22,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 2,
        }, hero)
        local front = mk("TextLabel", {
            Size = UDim2.new(1, -40, 0, h),
            Position = UDim2.fromOffset(16, yOffset),
            BackgroundTransparency = 1,
            Text = text,
            Font = font,
            TextSize = size,
            TextColor3 = color,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 3,
        }, hero)
        return front, shadow
    end
    local function lineY(f)
        return math.floor(HERO_H * f)
    end
    heroText("IPUY HUB", narrow and 17 or 20, lineY(0.14), Enum.Font.GothamBlack, Color3.fromRGB(255, 255, 255))
    heroText("Punch For Animals | v" .. VERSION, 10, lineY(0.44), FONT, Color3.fromRGB(255, 238, 248))
    local heroStatus, heroShadow = heroText("PAID build - TURBO farm + auto claim UGC", 10, lineY(0.64), FONT, Color3.fromRGB(255, 255, 255))
    ui.heroStatus = heroStatus
    ui.heroShadow = heroShadow

    local autoFarmSwitches = {}
    ui.autoFarmSwitch = function(on)
        for _, sw in ipairs(autoFarmSwitches) do
            sw.set(on and true or false)
        end
    end
    local function addAutoFarmRow(parent, order, title, sub)
        local row, sw = rowCard(parent, order, title, sub, function()
            return S.autoFarm
        end, function(v)
            S.autoFarm = v
            saveSettings()
            if v then
                startFarm()
            else
                stopFarm()
            end
        end)
        table.insert(autoFarmSwitches, sw)
        return row, sw
    end

    -- ================= MAIN =================
    section(mainPage, 2, "QUICK ACTIONS")
    addAutoFarmRow(mainPage, 3, "Auto Farm Wins", "lempar bait > KO > simpan pet")
    rowCard(mainPage, 4, "Auto Claim UGC", "claim otomatis saat eligible", function()
        return S.autoClaim
    end, function(v)
        S.autoClaim = v
        saveSettings()
    end)
    rowCard(mainPage, 5, "Auto Claim Hadiah", "daily / offline / playtime / gift", function()
        return S.autoRewards
    end, function(v)
        S.autoRewards = v
        saveSettings()
        if v then
            task.spawn(function()
                pcall(claimRewards)
            end)
        end
    end)
    rowCard(mainPage, 6, "Anti AFK", "jaga sesi tetap hidup", function()
        return S.antiAfk
    end, function(v)
        S.antiAfk = v
        saveSettings()
    end)

    section(mainPage, 10, "STATUS")
    local statCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 118),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 11,
    }, mainPage)
    corner(statCard, 9)
    ui.mainStatus = mk("TextLabel", {
        Size = UDim2.new(1, -20, 1, -16),
        Position = UDim2.fromOffset(10, 8),
        BackgroundTransparency = 1,
        Text = "Loading...",
        Font = FONT,
        TextSize = 11,
        TextColor3 = COL.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
    }, statCard)

    -- ================= FARM =================
    section(farmPage, 1, "AUTO FARM (TURBO)")
    ui.farmStatus = mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        Text = "Idle",
        Font = FONTM,
        TextSize = 11,
        TextColor3 = COL.sub,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 2,
    }, farmPage)
    addAutoFarmRow(farmPage, 3, "Auto Farm Wins", "loop lempar > KO > taruh pet")
    rowCard(farmPage, 4, "Mode Turbo (tanpa jeda)", "OFF = mode aman dengan jeda lama", function()
        return S.turbo
    end, function(v)
        S.turbo = v
        saveSettings()
        notify(v and "Mode Turbo ON - pukulan di puncak meter" or "Mode Aman ON - jeda versi lama")
        refreshUI()
    end)
    rowCard(farmPage, 5, "Auto Drop Pet Sebelum Battle", "drop pet bawaan biar bisa taruh hasil", function()
        return S.autoDropPet
    end, function(v)
        S.autoDropPet = v
        saveSettings()
    end)
    stepCard(farmPage, 6, "Zone maksimal", function()
        return S.farmZone
    end, function(v)
        S.farmZone = v
        saveSettings()
    end, 1, 1, 10, function(v)
        return "Zone " .. tostring(v)
    end)
    stepCard(farmPage, 7, "Kecepatan jalan (farm)", function()
        return S.farmSpeed
    end, function(v)
        S.farmSpeed = v
        saveSettings()
    end, 5, 20, 140, function(v)
        return tostring(v)
    end)
    actionBtn(farmPage, 8, "Coba 1 Battle", "tes 1x lempar + battle + simpan pet", COL.pink2, function()
        if farmRunning then
            notify("Farm sedang berjalan")
            return
        end
        farmRunning = true
        task.spawn(function()
            setFarmStatus("Coba 1 battle...", C.muted)
            local ok, why = runEncounter()
            farmRunning = false
            if ok then
                sessionWins += 1
                sessionBattles += 1
                setFarmStatus("Sukses! " .. tostring(why), C.ok)
                notify("1 battle sukses: " .. tostring(why))
            else
                setFarmStatus("Gagal: " .. tostring(why), C.danger)
                notify("Gagal: " .. tostring(why))
            end
            refreshUI()
        end)
    end)
    actionBtn(farmPage, 9, "Latihan Strength 30 detik", "pull-up otomatis (opsional)", COL.card2, function()
        if trainRunning then
            notify("Latihan sedang berjalan")
            return
        end
        if farmRunning then
            notify("Matikan auto farm dulu")
            return
        end
        trainStrength(30)
        notify("Latihan Strength 30 detik dimulai")
    end)
    actionBtn(farmPage, 10, "Stop Farm", "hentikan setelah battle sekarang selesai", COL.bad, function()
        S.autoFarm = false
        saveSettings()
        stopFarm()
        setFarmStatus("Auto farm nonaktif", C.warn)
        if ui.autoFarmSwitch then
            ui.autoFarmSwitch(false)
        end
        notify("Auto farm dihentikan")
    end)

    -- ================= UGC TRACKER =================
    section(ugcPage, 1, "LIMITED UGC TRACKER")
    local itemCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 90),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 2,
    }, ugcPage)
    corner(itemCard, 9)
    ui.thumb = mk("ImageLabel", {
        Size = UDim2.fromOffset(64, 64),
        Position = UDim2.fromOffset(10, 13),
        BackgroundColor3 = COL.card2,
        BorderSizePixel = 0,
        Image = "",
    }, itemCard)
    corner(ui.thumb, 8)
    ui.itemName = mk("TextLabel", {
        Size = UDim2.new(1, -96, 0, 30),
        Position = UDim2.fromOffset(84, 10),
        BackgroundTransparency = 1,
        Text = "Limited UGC",
        Font = FONTB,
        TextSize = 12,
        TextColor3 = COL.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
    }, itemCard)
    ui.assetId = mk("TextLabel", {
        Size = UDim2.new(1, -96, 0, 14),
        Position = UDim2.fromOffset(84, 44),
        BackgroundTransparency = 1,
        Text = "Asset ID: -",
        Font = FONT,
        TextSize = 9,
        TextColor3 = COL.dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, itemCard)
    ui.wins = mk("TextLabel", {
        Size = UDim2.new(1, -96, 0, 14),
        Position = UDim2.fromOffset(84, 60),
        BackgroundTransparency = 1,
        Text = "Wins hari ini: 0",
        Font = FONTM,
        TextSize = 10,
        TextColor3 = COL.gold,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, itemCard)

    local rankCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 74),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 3,
    }, ugcPage)
    corner(rankCard, 9)
    ui.rank = label(rankCard, "Rank: #-", 11, COL.text, FONTB)
    ui.rank.Size = UDim2.new(1, -20, 0, 16)
    ui.rank.Position = UDim2.fromOffset(10, 8)
    ui.claim = label(rankCard, "Hadiah: -", 10, COL.muted, FONT)
    ui.claim.Size = UDim2.new(1, -20, 0, 14)
    ui.claim.Position = UDim2.fromOffset(10, 27)
    ui.claim.TextTruncate = Enum.TextTruncate.AtEnd
    ui.timer = label(rankCard, "Reset hari ini: -", 9, COL.dim, FONT)
    ui.timer.Size = UDim2.new(1, -20, 0, 14)
    ui.timer.Position = UDim2.fromOffset(10, 46)

    local campaignCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 52),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 4,
    }, ugcPage)
    corner(campaignCard, 9)
    ui.campaign = label(campaignCard, "Campaign: -", 10, COL.text, FONTM)
    ui.campaign.Size = UDim2.new(1, -20, 0, 14)
    ui.campaign.Position = UDim2.fromOffset(10, 8)
    ui.campaignEnd = label(campaignCard, "Campaign berakhir: -", 9, COL.dim, FONT)
    ui.campaignEnd.Size = UDim2.new(1, -20, 0, 14)
    ui.campaignEnd.Position = UDim2.fromOffset(10, 27)

    local likesCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 50),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 5,
    }, ugcPage)
    corner(likesCard, 9)
    ui.likesText = label(likesCard, "Likes item: 0 / 0", 10, COL.text, FONTM)
    ui.likesText.Size = UDim2.new(1, -20, 0, 14)
    ui.likesText.Position = UDim2.fromOffset(10, 7)
    local likesBar = mk("Frame", {
        Size = UDim2.new(1, -20, 0, 8),
        Position = UDim2.fromOffset(10, 28),
        BackgroundColor3 = COL.card2,
        BorderSizePixel = 0,
    }, likesCard)
    corner(likesBar, 4)
    ui.likesFill = mk("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = COL.pink,
        BorderSizePixel = 0,
    }, likesBar)
    corner(ui.likesFill, 4)

    ui.history = label(ugcPage, "Best: 0", 10, COL.sub, FONT)
    ui.history.Size = UDim2.new(1, 0, 0, 18)
    ui.history.LayoutOrder = 6

    section(ugcPage, 7, "TOP 10 HARI INI")
    local topCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 200),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 8,
    }, ugcPage)
    corner(topCard, 9)
    ui.list = mk("ScrollingFrame", {
        Size = UDim2.new(1, -16, 1, -16),
        Position = UDim2.fromOffset(8, 8),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        CanvasSize = UDim2.new(0, 0, 0, 0),
    }, topCard)

    actionBtn(ugcPage, 9, "Refresh State", "tarik state Limited UGC sekarang", COL.pink2, function()
        poll(true)
        notify("State di-refresh")
    end)
    actionBtn(ugcPage, 10, "Klaim UGC Sekarang", "claim paksa kalau server bilang eligible", COL.pink, function()
        task.spawn(function()
            poll(true)
            if state and state.CanClaim and not state.Claimed then
                claimNow("manual")
            else
                notify("Belum eligible / sudah claimed")
            end
        end)
    end)
    actionBtn(ugcPage, 11, "Copy Asset ID", "salin Asset ID UGC aktif", COL.card2, function()
        local id = state and (state.ClaimTarget and state.ClaimTarget.AssetId or state.AssetId)
        if id and type(setclipboard) == "function" then
            pcall(setclipboard, tostring(id))
            notify("Asset ID dicopy: " .. tostring(id))
        else
            notify("Belum ada Asset ID")
        end
    end)
    rowCard(ugcPage, 12, "Auto Claim UGC", "claim otomatis saat eligible", function()
        return S.autoClaim
    end, function(v)
        S.autoClaim = v
        saveSettings()
    end)
    rowCard(ugcPage, 13, "Auto Confirm Prompt", "klik confirm prompt Roblox kalau perlu", function()
        return S.autoConfirm
    end, function(v)
        S.autoConfirm = v
        saveSettings()
    end)

    -- ================= SERVER =================
    section(serverPage, 1, "SERVER SEKARANG")
    local srvCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 96),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 2,
    }, serverPage)
    corner(srvCard, 9)
    ui.jobId = label(srvCard, "JobId: -", 9, COL.dim, FONT)
    ui.jobId.Size = UDim2.new(1, -20, 0, 14)
    ui.jobId.Position = UDim2.fromOffset(10, 8)
    ui.jobId.TextTruncate = Enum.TextTruncate.AtEnd
    ui.players = label(srvCard, "Pemain: -", 10, COL.text, FONTM)
    ui.players.Size = UDim2.new(1, -20, 0, 14)
    ui.players.Position = UDim2.fromOffset(10, 27)
    ui.remoteStatus = label(srvCard, "Remote: -", 10, COL.text, FONTM)
    ui.remoteStatus.Size = UDim2.new(1, -20, 0, 14)
    ui.remoteStatus.Position = UDim2.fromOffset(10, 46)
    ui.session = label(srvCard, "Sesi: 0 battle - 0 win", 10, COL.sub, FONT)
    ui.session.Size = UDim2.new(1, -20, 0, 14)
    ui.session.Position = UDim2.fromOffset(10, 65)

    actionBtn(serverPage, 3, "Hop ke Server Paling Sepi", "pilih server dengan pemain paling sedikit", COL.pink, function()
        hopLowest("manual")
    end)
    rowCard(serverPage, 4, "Auto Hop Setelah Claim UGC", "pindah server otomatis setelah claim", function()
        return S.autoHopAfterClaim
    end, function(v)
        S.autoHopAfterClaim = v
        saveSettings()
    end)
    stepCard(serverPage, 5, "Hop kalau pemain lebih dari", function()
        return S.hopMaxPlayers
    end, function(v)
        S.hopMaxPlayers = v
        saveSettings()
    end, 1, 0, 40, function(v)
        return v == 0 and "off" or tostring(v)
    end)

    -- ================= SETTINGS =================
    section(setPage, 1, "SETTINGS")
    rowCard(setPage, 2, "Anti AFK", "VirtualUser + input pulse", function()
        return S.antiAfk
    end, function(v)
        S.antiAfk = v
        saveSettings()
    end)
    rowCard(setPage, 3, "Auto Claim Hadiah", "daily / offline / playtime / gift", function()
        return S.autoRewards
    end, function(v)
        S.autoRewards = v
        saveSettings()
    end)
    rowCard(setPage, 4, "Auto Drop Pet Sebelum Battle", "drop pet bawaan sebelum lempar", function()
        return S.autoDropPet
    end, function(v)
        S.autoDropPet = v
        saveSettings()
    end)
    rowCard(setPage, 5, "Auto Hop Setelah Claim UGC", "pindah server setelah claim berhasil", function()
        return S.autoHopAfterClaim
    end, function(v)
        S.autoHopAfterClaim = v
        saveSettings()
    end)
    rowCard(setPage, 6, "Mode Turbo", "OFF = mode aman dengan jeda lama", function()
        return S.turbo
    end, function(v)
        S.turbo = v
        saveSettings()
        refreshUI()
    end)

    section(setPage, 10, "PANEL & TOOLS")
    actionBtn(setPage, 11, "Coba 1 Battle", "tes 1x encounter seperti tombol farm", COL.pink2, function()
        if farmRunning then
            notify("Farm sedang berjalan")
            return
        end
        farmRunning = true
        task.spawn(function()
            setFarmStatus("Coba 1 battle...", C.muted)
            local ok, why = runEncounter()
            farmRunning = false
            if ok then
                sessionWins += 1
                sessionBattles += 1
                setFarmStatus("Sukses! " .. tostring(why), C.ok)
                notify("1 battle sukses: " .. tostring(why))
            else
                setFarmStatus("Gagal: " .. tostring(why), C.danger)
                notify("Gagal: " .. tostring(why))
            end
            refreshUI()
        end)
    end)
    actionBtn(setPage, 12, "Reset Setting", "kembalikan semua setting ke default OFF", COL.card2, function()
        for k, v in pairs(DEFAULTS) do
            if type(v) == "table" then
                S[k] = {}
            else
                S[k] = v
            end
        end
        S.tab = "main"
        saveSettings()
        stopFarm()
        notify("Setting direset (reload script untuk menerapkan)")
    end)
    actionBtn(setPage, 13, "Sembunyikan Panel", "buka lagi lewat bubble IP atau hotkey", COL.card2, function()
        frame.Visible = false
    end)
    actionBtn(setPage, 14, "Stop Script", "matikan loop + hapus GUI", COL.bad, function()
        if type(genv.__BFAStop) == "function" then
            genv.__BFAStop()
        end
    end)
    local infoCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 62),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 15,
    }, setPage)
    corner(infoCard, 9)
    local info = mk("TextLabel", {
        Size = UDim2.new(1, -20, 1, -12),
        Position = UDim2.fromOffset(10, 6),
        BackgroundTransparency = 1,
        Text = "Kontrol: " .. tostring(CONFIG.ToggleKey.Name) .. " buka/tutup panel, bubble IP bisa digeser.\n" .. VERSION .. " | IPUY HUB - Punch For Animals",
        Font = FONT,
        TextSize = 10,
        TextColor3 = COL.sub,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
    }, infoCard)

    -- footer
    local footer = mk("Frame", {
        Size = UDim2.new(1, -32, 0, 48),
        Position = UDim2.new(0, 16, 1, -54),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
    }, content)
    corner(footer, 9)
    ui.footerMain = mk("TextLabel", {
        Size = UDim2.new(1, -20, 0, 16),
        Position = UDim2.fromOffset(10, 7),
        BackgroundTransparency = 1,
        Text = "IPUY PFA v" .. VERSION .. " | TURBO",
        Font = FONTM,
        TextSize = 10,
        TextColor3 = COL.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, footer)
    ui.footerLog = mk("TextLabel", {
        Size = UDim2.new(1, -20, 0, 14),
        Position = UDim2.fromOffset(10, 26),
        BackgroundTransparency = 1,
        Text = "IPUY HUB",
        Font = FONT,
        TextSize = 9,
        TextColor3 = COL.sub,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, footer)

    -- tabs
    addTab("main", "Main", 1)
    addTab("farm", "Farm", 2)
    addTab("ugc", "UGC", 3)
    addTab("server", "Server", 4)
    addTab("set", "Settings", 5)
    local initialTab = S.tab == "tracker" and "ugc" or S.tab
    selectTab(pages[initialTab] and initialTab or "main")

    -- drag
    local dragging, dragStart, startPos = false, nil, nil
    local function attachDrag(obj)
        obj.Active = true
        track(obj.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                dragStart = Vector2.new(input.Position.X, input.Position.Y)
                startPos = Vector2.new(frame.Position.X.Offset, frame.Position.Y.Offset)
            end
        end))
    end
    attachDrag(headBar)
    attachDrag(side)
    attachDrag(brandRow)
    track(UserInputService.InputChanged:Connect(function(input)
        if not dragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            local dx, dy = input.Position.X - dragStart.X, input.Position.Y - dragStart.Y
            local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
            local x = math.clamp(startPos.X + dx, -WIN_W + 80, math.max(0, vp.X - 80))
            local y = math.clamp(startPos.Y + dy, 0, math.max(0, vp.Y - 60))
            frame.Position = UDim2.fromOffset(x, y)
        end
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))

    -- toast
    local toast = mk("TextLabel", {
        Name = "Toast",
        Size = UDim2.new(0, 320, 0, 32),
        Position = UDim2.new(0.5, -160, 1, -116),
        BackgroundColor3 = COL.card2,
        BorderSizePixel = 0,
        Text = "",
        Font = FONTB,
        TextSize = 11,
        TextColor3 = COL.gold,
        TextWrapped = true,
        Visible = false,
        ZIndex = 100,
    }, gui)
    corner(toast, 8)
    local toastStroke = outline(toast, COL.pink, 1)
    toastStroke.Transparency = 0.35
    ui.toast = toast

    -- hotkey
    local function togglePanel()
        frame.Visible = not frame.Visible
    end
    genv.__BFAToggle = togglePanel
    track(UserInputService.InputBegan:Connect(function(input, gp)
        if gp then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.Keyboard then
            return
        end
        if input.KeyCode.Name ~= CONFIG.ToggleKey.Name then
            return
        end
        if UserInputService:GetFocusedTextBox() then
            return
        end
        togglePanel()
    end))

    ui.panel = frame
    ui.gui = gui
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
    for _, name in ipairs({ "IPUYPFA", "IPUYPFACh1", "IPUYKO", "IPUYKOCh1", "IPUYFAPR", "IPUYFAPRCh1", "IPUYBFA", "IPUYBFACh1" }) do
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

-- battle event listener (dipakai auto farm)
local battleStarted = knitRE("BattleService", "BattleStarted")
if battleStarted then
    track(battleStarted.OnClientEvent:Connect(function(info)
        lastBattleInfo = info
        activeBattleId = info and info.BattleId or activeBattleId
        genv.__BFALastBid = activeBattleId
        lastBattleAt = os.clock()
    end))
end

local battleEnded = knitRE("BattleService", "BattleEnded")
if battleEnded then
    track(battleEnded.OnClientEvent:Connect(function(...)
        battleEndCount += 1
        lastBattleEnd = table.pack(...)
        activeBattleId = nil
        genv.__BFALastBid = nil
        autoclick.active = false
    end))
end

local winnerUnlocked = knitRE("LimitedUgcService", "WinnerUnlocked")
if winnerUnlocked then
    track(winnerUnlocked.OnClientEvent:Connect(function()
        notify("Kamu masuk Top 10! Klaim reward...")
        task.spawn(function()
            task.wait(0.05)
            poll()
        end)
    end))
end

-- ============================================================
-- Poll
-- ============================================================
function poll()
    local st = getState()
    if not st then
        remoteOk = false
        if ui.remoteStatus then
            ui.remoteStatus.Text = "Remote: GAGAL"
            ui.remoteStatus.TextColor3 = C.danger
        end
        return
    end
    remoteOk = true
    state = st
    recordHistory(st)
    refreshUI()

    local canClaim = st.IsWinner == true or st.CanClaim == true
    if S.autoClaim and canClaim and not st.Claimed and os.time() - lastClaimAttempt >= 1 then
        lastClaimAttempt = os.time()
        claimNow("auto")
        if S.autoHopAfterClaim and claimedThisSession then
            task.delay(2, function()
                hopLowest("after-claim")
            end)
        end
    end

    if ui.jobId then
        ui.jobId.Text = "JobId: " .. tostring(game.JobId)
    end
    if ui.players then
        ui.players.Text = "Pemain: " .. tostring(#Players:GetPlayers()) .. " / " .. tostring(Players.MaxPlayers)
    end

    if S.hopMaxPlayers > 0 and #Players:GetPlayers() > S.hopMaxPlayers and os.time() - lastHopAt > 90 then
        hopLowest("server-ramai")
    end
end

local lastPoll = 0
track(RunService.Heartbeat:Connect(function()
    local now = os.clock()
    local hot = state and (state.IsWinner == true or state.CanClaim == true) and not state.Claimed
    if state and not hot and state.EndTimestamp then
        hot = (state.EndTimestamp - (state.ServerNow or os.time())) < 120
    end
    local interval = hot and 1 or CONFIG.PollSeconds
    if now - lastPoll >= interval then
        lastPoll = now
        pcall(poll)
    end
end))

-- auto rewards
task.spawn(function()
    task.wait(3)
    if S.autoRewards then
        pcall(claimRewards)
    end
    while genv.__BFARun do
        task.wait(CONFIG.RewardsSeconds)
        if S.autoRewards then
            pcall(claimRewards)
        end
    end
end)

-- anti afk
local function antiAfkPulse()
    pcall(function()
        local VIM = game:GetService("VirtualInputManager")
        local key = (os.time() % 2 == 0) and Enum.KeyCode.Z or Enum.KeyCode.X
        VIM:SendKeyEvent(true, key, false, game)
        task.wait(0.05)
        VIM:SendKeyEvent(false, key, false, game)
    end)
    pcall(function()
        local VU = game:GetService("VirtualUser")
        VU:CaptureController()
        VU:Button1Down(Vector2.new(0, 0))
        VU:Button1Up(Vector2.new(0, 0))
    end)
end

track(LP.Idled:Connect(function()
    if S.antiAfk then
        antiAfkPulse()
    end
end))

task.spawn(function()
    while genv.__BFARun do
        task.wait(12)
        if S.antiAfk then
            antiAfkPulse()
        end
    end
end)

genv.__BFARun = true
installHudHooks()

-- auto farm TIDAK dinyalakan otomatis; nyalakan manual dari panel (tab FARM)

genv.__BFAStop = function()
    genv.__BFARun = false
    farmRunning = false
    pcall(uninstallHudHooks)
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

genv.__BFA = {
    state = function()
        return state
    end,
    poll = poll,
    hop = hopLowest,
    claimRewards = claimRewards,
    farm = startFarm,
    stopFarm = stopFarm,
    train = trainStrength,
    setAutoFarm = function(on)
        S.autoFarm = on and true or false
        saveSettings()
        if S.autoFarm then
            startFarm()
        else
            stopFarm()
        end
        if ui.autoFarmSwitch then
            ui.autoFarmSwitch(S.autoFarm)
        end
    end,
    settings = S,
    version = VERSION,
    hudHooked = function()
        return hudHooked
    end,
    battleInfo = function()
        return lastBattleInfo, battleEndCount
    end,
    stats = function()
        return sessionWins, sessionBattles, koFails, fwdLatency, farmRunning
    end,
    autoclick = autoclick,
}

-- poll pertama dijalankan async: InvokeServer bisa hang saat loading/reconnect
task.spawn(function()
    pcall(poll)
end)

notify("v" .. VERSION .. " aktif - " .. tostring(state and state.ItemName or ""))
