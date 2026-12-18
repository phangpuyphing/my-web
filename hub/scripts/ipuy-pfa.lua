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
    warn = Color3.fromRGB(255, 196, 92),
    danger = Color3.fromRGB(255, 110, 110),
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

-- ============================================================
-- GUI
-- ============================================================
local function buildSwitch(parent, state, onChange)
    local sw = new("Frame", {
        Size = UDim2.fromOffset(46, 24),
        Position = UDim2.new(1, -46, 0.5, -12),
        BackgroundColor3 = state and C.accent or C.track,
        BorderSizePixel = 0,
        ZIndex = 23,
    }, parent)
    corner(sw, 12)
    local knob = new("Frame", {
        Size = UDim2.fromOffset(18, 18),
        AnchorPoint = Vector2.new(0, 0.5),
        Position = state and UDim2.new(1, -21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 24,
    }, sw)
    corner(knob, 9)

    local function apply(on, animate)
        state = on
        if animate then
            local ti = TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
            TweenService:Create(knob, ti, {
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

    local function set(on)
        apply(on, true)
        if onChange then
            onChange(on)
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
        state = not state
        set(state)
    end))

    return apply
end

local function buildGUI()
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local W = 330

    local gui = Instance.new("ScreenGui")
    gui.Name = "IPUYPFA"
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
        Text = "B",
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
        Size = UDim2.fromOffset(W, 540),
        BackgroundColor3 = C.bg,
        BorderSizePixel = 0,
        Active = true,
        ClipsDescendants = true,
        ZIndex = 20,
    }, gui)
    corner(panel, 12)
    stroke(panel)

    -- skala panel mengikuti ukuran layar (HP tidak kegedean)
    local uiScale = Instance.new("UIScale")
    uiScale.Parent = panel
    local function applyUiScale()
        local cam = workspace.CurrentCamera
        local size = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local s = math.min(size.X / 440, size.Y / 640, 1)
        uiScale.Scale = math.clamp(s, 0.85, 1)
    end
    applyUiScale()
    track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(applyUiScale))
    if workspace.CurrentCamera then
        track(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(applyUiScale))
    end

    local header = new("Frame", {
        Size = UDim2.new(1, 0, 0, 44),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 21,
    }, panel)

    new("TextLabel", {
        Size = UDim2.new(1, -80, 0, 18),
        Position = UDim2.fromOffset(12, 6),
        BackgroundTransparency = 1,
        Text = "IPUY PFA  v" .. VERSION,
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)

    new("TextLabel", {
        Size = UDim2.new(1, -80, 0, 14),
        Position = UDim2.fromOffset(12, 24),
        BackgroundTransparency = 1,
        Text = "limited ugc • farm • server hop",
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

    -- tab bar
    local tabBar = new("Frame", {
        Size = UDim2.new(1, -24, 0, 30),
        Position = UDim2.fromOffset(12, 48),
        BackgroundColor3 = C.panel2,
        BorderSizePixel = 0,
        ZIndex = 21,
    }, panel)
    corner(tabBar, 8)

    local tabs = {}
    local tabButtons = {}
    local tabOrder = { { "tracker", "TRACKER" }, { "farm", "FARM" }, { "server", "SERVER" }, { "set", "SET" } }

    local body = new("Frame", {
        Size = UDim2.new(1, -24, 1, -132),
        Position = UDim2.fromOffset(12, 84),
        BackgroundTransparency = 1,
        ClipsDescendants = false,
        ZIndex = 21,
    }, panel)

    local function makeTab(name)
        local s = new("ScrollingFrame", {
            Name = "Tab_" .. name,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 3,
            ScrollBarImageColor3 = C.track,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ZIndex = 22,
        }, body)
        local layout = new("UIListLayout", {
            Padding = UDim.new(0, 8),
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, s)
        layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
        tabs[name] = s
        return s
    end

    local function setTab(name)
        for k, f in pairs(tabs) do
            f.Visible = (k == name)
        end
        for k, b in pairs(tabButtons) do
            b.BackgroundColor3 = (k == name) and C.accent or C.panel
            b.TextColor3 = (k == name) and Color3.new(1, 1, 1) or C.muted
        end
        S.tab = name
    end

    for i, pair in ipairs(tabOrder) do
        local b = new("TextButton", {
            Size = UDim2.new(0.25, 0, 1, 0),
            Position = UDim2.new((i - 1) * 0.25, 0, 0, 0),
            BackgroundColor3 = C.panel,
            Text = pair[2],
            TextColor3 = C.muted,
            Font = Enum.Font.GothamBold,
            TextSize = 10,
            AutoButtonColor = false,
            ZIndex = 22,
        }, tabBar)
        tabButtons[pair[1]] = b
        b.MouseButton1Click:Connect(function()
            setTab(pair[1])
        end)
        makeTab(pair[1])
    end

    for _, name in ipairs({ "tracker", "farm", "server", "set" }) do
        tabs[name].Visible = false
    end

    local function section(tab, title)
        local l = new("TextLabel", {
            Size = UDim2.new(1, -8, 0, 14),
            BackgroundTransparency = 1,
            Text = string.upper(title),
            TextColor3 = C.muted,
            Font = Enum.Font.GothamBold,
            TextSize = 9,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 22,
        }, tab)
        return l
    end

    local function card(tab, height)
        local f = new("Frame", {
            Size = UDim2.new(1, -8, 0, height),
            BackgroundColor3 = C.panel,
            BorderSizePixel = 0,
            ZIndex = 22,
        }, tab)
        corner(f, 9)
        return f
    end

    local function text(parent, txt, color, size, height)
        local l = new("TextLabel", {
            Size = UDim2.new(1, -16, 0, height or 16),
            Position = UDim2.fromOffset(8, 0),
            BackgroundTransparency = 1,
            Text = txt,
            TextColor3 = color or C.text,
            Font = Enum.Font.Gotham,
            TextSize = size or 11,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true,
            ZIndex = 23,
        }, parent)
        return l
    end

    -- ================= TRACKER =================
    local tracker = tabs.tracker

    local itemCard = card(tracker, 74)
    ui.thumb = new("ImageLabel", {
        Size = UDim2.fromOffset(54, 54),
        Position = UDim2.fromOffset(8, 10),
        BackgroundColor3 = C.panel2,
        Image = "",
        BorderSizePixel = 0,
        ZIndex = 23,
    }, itemCard)
    corner(ui.thumb, 7)

    ui.itemName = new("TextLabel", {
        Size = UDim2.new(1, -78, 0, 18),
        Position = UDim2.fromOffset(70, 10),
        BackgroundTransparency = 1,
        Text = "Limited UGC",
        TextColor3 = C.accent2,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 23,
    }, itemCard)

    ui.assetId = new("TextLabel", {
        Size = UDim2.new(1, -78, 0, 14),
        Position = UDim2.fromOffset(70, 30),
        BackgroundTransparency = 1,
        Text = "Asset ID: -",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, itemCard)

    local copyBtn = new("TextButton", {
        Size = UDim2.fromOffset(86, 22),
        Position = UDim2.fromOffset(70, 46),
        BackgroundColor3 = C.accent,
        Text = "Copy Asset ID",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 9,
        AutoButtonColor = false,
        ZIndex = 24,
    }, itemCard)
    corner(copyBtn, 6)
    copyBtn.MouseButton1Click:Connect(function()
        local id = state and state.AssetId
        if id then
            pcall(setclipboard, tostring(id))
            notify("Asset ID dicopy: " .. tostring(id))
        else
            notify("Asset ID belum tersedia")
        end
    end)

    section(tracker, "Status hari ini")
    local statCard = card(tracker, 96)
    ui.wins = text(statCard, "Wins hari ini: -", C.text, 11)
    ui.wins.Position = UDim2.fromOffset(8, 8)
    ui.rank = text(statCard, "Rank: -", C.text, 11)
    ui.rank.Position = UDim2.fromOffset(8, 26)
    ui.claim = text(statCard, "Hadiah: -", C.ok, 10)
    ui.claim.Position = UDim2.fromOffset(8, 44)
    ui.timer = text(statCard, "Reset hari ini: -", C.muted, 9)
    ui.timer.Position = UDim2.fromOffset(8, 62)
    ui.history = text(statCard, "Best: -  •  Kemarin: -  •  Sesi ini: 0", C.muted, 9)
    ui.history.Position = UDim2.fromOffset(8, 78)

    section(tracker, "Likes & campaign")
    local likeCard = card(tracker, 86)
    ui.likesText = text(likeCard, "Likes item: 0 / 0", C.text, 10)
    ui.likesText.Position = UDim2.fromOffset(8, 8)
    local likesTrack = new("Frame", {
        Size = UDim2.new(1, -16, 0, 8),
        Position = UDim2.fromOffset(8, 30),
        BackgroundColor3 = C.track,
        BorderSizePixel = 0,
        ZIndex = 23,
    }, likeCard)
    corner(likesTrack, 4)
    ui.likesFill = new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = C.accent2,
        BorderSizePixel = 0,
        ZIndex = 24,
    }, likesTrack)
    corner(ui.likesFill, 4)
    ui.campaign = text(likeCard, "Campaign: -", C.text, 10)
    ui.campaign.Position = UDim2.fromOffset(8, 44)
    ui.campaignEnd = text(likeCard, "Campaign berakhir: -", C.muted, 9)
    ui.campaignEnd.Position = UDim2.fromOffset(8, 62)

    section(tracker, "Top 10 hari ini")
    ui.list = new("ScrollingFrame", {
        Size = UDim2.new(1, -8, 0, 196),
        BackgroundColor3 = C.panel2,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ZIndex = 22,
    }, tracker)
    corner(ui.list, 8)

    -- ================= FARM =================
    local farm = tabs.farm
    section(farm, "Auto farm")
    local farmCard = card(farm, 44)
    local farmLabel = text(farmCard, "Auto farm wins", C.text, 11)
    farmLabel.Position = UDim2.fromOffset(8, 7)
    ui.farmStatus = text(farmCard, "Idle", C.muted, 9)
    ui.farmStatus.Position = UDim2.fromOffset(8, 25)
    ui.farmStatus.TextWrapped = false
    ui.farmStatus.TextTruncate = Enum.TextTruncate.AtEnd
    ui.autoFarmSwitch = buildSwitch(farmCard, S.autoFarm, function(on)
        S.autoFarm = on
        saveSettings()
        if on then
            startFarm()
        else
            stopFarm()
        end
    end)
    ui.autoFarmSwitch(S.autoFarm)

    local turboCard = card(farm, 42)
    text(turboCard, "Mode Turbo (tanpa jeda)", C.text, 10).Position = UDim2.fromOffset(8, 5)
    text(turboCard, "OFF = jeda versi lama yang aman", C.muted, 8).Position = UDim2.fromOffset(8, 22)
    ui.turboSwitch = buildSwitch(turboCard, isTurbo(), function(on)
        S.turbo = on
        saveSettings()
        notify(on and "Turbo ON - jeda lokal 0" or "Turbo OFF - jeda lama")
    end)
    ui.turboSwitch(isTurbo())

    local farmStat = card(farm, 40)
    ui.session = text(farmStat, "Sesi: 0 battle  •  0 win", C.text, 10)
    ui.session.Position = UDim2.fromOffset(8, 6)
    ui.remoteStatus = text(farmStat, "Remote: -", C.muted, 9)
    ui.remoteStatus.Position = UDim2.fromOffset(8, 24)

    local dropCard = card(farm, 38)
    text(dropCard, "Auto drop pet sebelum battle", C.text, 10).Position = UDim2.fromOffset(8, 6)
    buildSwitch(dropCard, S.autoDropPet, function(on)
        S.autoDropPet = on
        saveSettings()
    end)(S.autoDropPet)

    section(farm, "Pengaturan farm")
    local zoneCard = card(farm, 46)
    text(zoneCard, "Zone maksimal", C.text, 10).Position = UDim2.fromOffset(8, 5)
    ui.zoneValue = new("TextLabel", {
        Size = UDim2.fromOffset(40, 16),
        Position = UDim2.new(1, -48, 0, 5),
        BackgroundTransparency = 1,
        Text = tostring(S.farmZone),
        TextColor3 = C.accent,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 23,
    }, zoneCard)
    local zoneTrack = new("Frame", {
        Size = UDim2.new(1, -16, 0, 8),
        Position = UDim2.fromOffset(8, 26),
        BackgroundColor3 = C.track,
        BorderSizePixel = 0,
        ZIndex = 23,
    }, zoneCard)
    corner(zoneTrack, 4)

    local speedCard = card(farm, 46)
    text(speedCard, "Kecepatan jalan (farm)", C.text, 10).Position = UDim2.fromOffset(8, 5)
    ui.speedValue = new("TextLabel", {
        Size = UDim2.fromOffset(40, 16),
        Position = UDim2.new(1, -48, 0, 5),
        BackgroundTransparency = 1,
        Text = tostring(S.farmSpeed),
        TextColor3 = C.accent,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 23,
    }, speedCard)
    local speedTrack = new("Frame", {
        Size = UDim2.new(1, -16, 0, 8),
        Position = UDim2.fromOffset(8, 26),
        BackgroundColor3 = C.track,
        BorderSizePixel = 0,
        ZIndex = 23,
    }, speedCard)
    corner(speedTrack, 4)

    local function makeSlider(trackFrame, minV, maxV, getV, setV, valueLabel)
        local fill = new("Frame", {
            Size = UDim2.new(0, 0, 1, 0),
            BackgroundColor3 = C.accent,
            BorderSizePixel = 0,
            ZIndex = 24,
        }, trackFrame)
        corner(fill, 4)
        local dragging = false
        local function updateFromX(x)
            local abs = trackFrame.AbsolutePosition.X
            local size = trackFrame.AbsoluteSize.X
            local ratio = math.clamp((x - abs) / math.max(1, size), 0, 1)
            local v = math.floor(minV + (maxV - minV) * ratio + 0.5)
            setV(v)
            fill.Size = UDim2.new(ratio, 0, 1, 0)
            if valueLabel then
                valueLabel.Text = tostring(v)
            end
        end
        local function paint()
            local ratio = math.clamp((getV() - minV) / math.max(1, maxV - minV), 0, 1)
            fill.Size = UDim2.new(ratio, 0, 1, 0)
        end
        paint()
        track(trackFrame.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                updateFromX(input.Position.X)
            end
        end))
        track(UserInputService.InputChanged:Connect(function(input)
            if not dragging then
                return
            end
            if input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch then
                updateFromX(input.Position.X)
            end
        end))
        track(UserInputService.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end))
        return paint
    end

    makeSlider(zoneTrack, 1, 10, function()
        return S.farmZone
    end, function(v)
        S.farmZone = v
        saveSettings()
    end, ui.zoneValue)

    makeSlider(speedTrack, 20, 140, function()
        return S.farmSpeed
    end, function(v)
        S.farmSpeed = v
        saveSettings()
    end, ui.speedValue)

    section(farm, "Battle sekali coba")
    local testBtn = new("TextButton", {
        Size = UDim2.new(1, -8, 0, 30),
        BackgroundColor3 = C.accent2,
        Text = "Coba 1 Battle",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        AutoButtonColor = false,
        ZIndex = 22,
    }, farm)
    corner(testBtn, 8)
    testBtn.MouseButton1Click:Connect(function()
        if farmRunning then
            notify("Farm sedang berjalan")
            return
        end
        farmRunning = true
        task.spawn(function()
            setFarmStatus("Lempar bait...")
            local ok, why = runEncounter()
            if ok then
                sessionWins += 1
                setFarmStatus("Sukses! " .. tostring(why), C.ok)
                refreshUI()
            else
                setFarmStatus("Gagal: " .. tostring(why), C.danger)
            end
            farmRunning = false
        end)
    end)

    section(farm, "Latihan Strength")
    local trainBtn = new("TextButton", {
        Size = UDim2.new(1, -8, 0, 30),
        BackgroundColor3 = C.ok,
        Text = "Latihan Strength 30 detik",
        TextColor3 = Color3.fromRGB(10, 30, 20),
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        AutoButtonColor = false,
        ZIndex = 22,
    }, farm)
    corner(trainBtn, 8)
    trainBtn.MouseButton1Click:Connect(function()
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

    -- ================= SERVER =================
    local server = tabs.server
    section(server, "Server sekarang")
    local srvCard = card(server, 48)
    ui.jobId = text(srvCard, "JobId: -", C.muted, 9)
    ui.jobId.Position = UDim2.fromOffset(8, 7)
    ui.jobId.TextWrapped = false
    ui.jobId.TextTruncate = Enum.TextTruncate.AtEnd
    ui.players = text(srvCard, "Pemain: -", C.text, 10)
    ui.players.Position = UDim2.fromOffset(8, 25)

    local hopBtn = new("TextButton", {
        Size = UDim2.new(1, -8, 0, 32),
        BackgroundColor3 = C.accent,
        Text = "Hop ke Server Paling Sepi",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        AutoButtonColor = false,
        ZIndex = 22,
    }, server)
    corner(hopBtn, 8)
    hopBtn.MouseButton1Click:Connect(function()
        hopLowest("manual")
    end)

    section(server, "Otomatis")
    local hopCard1 = card(server, 38)
    text(hopCard1, "Auto hop setelah claim UGC", C.text, 10).Position = UDim2.fromOffset(8, 6)
    buildSwitch(hopCard1, S.autoHopAfterClaim, function(on)
        S.autoHopAfterClaim = on
        saveSettings()
    end)(S.autoHopAfterClaim)

    local hopCard2 = card(server, 46)
    text(hopCard2, "Hop kalau pemain lebih dari", C.text, 10).Position = UDim2.fromOffset(8, 5)
    ui.hopMaxValue = new("TextLabel", {
        Size = UDim2.fromOffset(40, 16),
        Position = UDim2.new(1, -48, 0, 5),
        BackgroundTransparency = 1,
        Text = S.hopMaxPlayers == 0 and "off" or tostring(S.hopMaxPlayers),
        TextColor3 = C.accent,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 23,
    }, hopCard2)
    local hopTrack = new("Frame", {
        Size = UDim2.new(1, -16, 0, 8),
        Position = UDim2.fromOffset(8, 26),
        BackgroundColor3 = C.track,
        BorderSizePixel = 0,
        ZIndex = 23,
    }, hopCard2)
    corner(hopTrack, 4)
    local hopFill = new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = C.accent,
        BorderSizePixel = 0,
        ZIndex = 24,
    }, hopTrack)
    corner(hopFill, 4)
    local function setHopMax(v)
        S.hopMaxPlayers = v
        ui.hopMaxValue.Text = v == 0 and "off" or tostring(v)
        hopFill.Size = UDim2.new(v / 40, 0, 1, 0)
        saveSettings()
    end
    setHopMax(S.hopMaxPlayers)
    local hopDragging = false
    track(hopTrack.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            hopDragging = true
            local ratio = math.clamp((input.Position.X - hopTrack.AbsolutePosition.X) / math.max(1, hopTrack.AbsoluteSize.X), 0, 1)
            setHopMax(math.floor(ratio * 40 + 0.5))
        end
    end))
    track(UserInputService.InputChanged:Connect(function(input)
        if not hopDragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local ratio = math.clamp((input.Position.X - hopTrack.AbsolutePosition.X) / math.max(1, hopTrack.AbsoluteSize.X), 0, 1)
            setHopMax(math.floor(ratio * 40 + 0.5))
        end
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            hopDragging = false
        end
    end))

    -- ================= SET =================
    local set = tabs.set
    section(set, "Hadiah otomatis")
    local rewardCard = card(set, 38)
    text(rewardCard, "Auto claim hadiah harian", C.text, 10).Position = UDim2.fromOffset(8, 6)
    buildSwitch(rewardCard, S.autoRewards, function(on)
        S.autoRewards = on
        saveSettings()
        if on then
            task.spawn(claimRewards)
        end
    end)(S.autoRewards)

    local claimCard = card(set, 38)
    text(claimCard, "Auto claim reward UGC", C.text, 10).Position = UDim2.fromOffset(8, 6)
    buildSwitch(claimCard, S.autoClaim, function(on)
        S.autoClaim = on
        saveSettings()
    end)(S.autoClaim)

    local confirmCard = card(set, 38)
    text(confirmCard, "Auto-confirm prompt 0 Robux", C.text, 10).Position = UDim2.fromOffset(8, 6)
    buildSwitch(confirmCard, S.autoConfirm, function(on)
        S.autoConfirm = on
        saveSettings()
    end)(S.autoConfirm)

    local afkCard = card(set, 38)
    text(afkCard, "Anti AFK", C.text, 10).Position = UDim2.fromOffset(8, 6)
    buildSwitch(afkCard, S.antiAfk, function(on)
        S.antiAfk = on
        saveSettings()
    end)(S.antiAfk)

    section(set, "Lainnya")
    local linkCard = card(set, 38)
    local linkBtn = new("TextButton", {
        Size = UDim2.new(1, -16, 0, 26),
        Position = UDim2.fromOffset(8, 6),
        BackgroundColor3 = C.panel2,
        Text = "Copy Link Item UGC",
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        AutoButtonColor = false,
        ZIndex = 23,
    }, linkCard)
    corner(linkBtn, 6)
    linkBtn.MouseButton1Click:Connect(function()
        if state and state.AssetId then
            pcall(setclipboard, "https://www.roblox.com/catalog/" .. tostring(state.AssetId))
            notify("Link item dicopy")
        end
    end)

    local claimUgcCard = card(set, 38)
    local claimUgcBtn = new("TextButton", {
        Size = UDim2.new(1, -16, 0, 26),
        Position = UDim2.fromOffset(8, 6),
        BackgroundColor3 = C.ok,
        Text = "Klaim UGC Sekarang",
        TextColor3 = Color3.fromRGB(10, 30, 20),
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        AutoButtonColor = false,
        ZIndex = 23,
    }, claimUgcCard)
    corner(claimUgcBtn, 6)
    claimUgcBtn.MouseButton1Click:Connect(function()
        poll()
        claimNow("manual")
    end)

    local resetCard = card(set, 38)
    local resetBtn = new("TextButton", {
        Size = UDim2.new(1, -16, 0, 26),
        Position = UDim2.fromOffset(8, 6),
        BackgroundColor3 = C.panel2,
        Text = "Reset Setting",
        TextColor3 = C.danger,
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        AutoButtonColor = false,
        ZIndex = 23,
    }, resetCard)
    corner(resetBtn, 6)
    resetBtn.MouseButton1Click:Connect(function()
        for k, v in pairs(DEFAULTS) do
            if type(v) == "table" then
                S[k] = {}
            else
                S[k] = v
            end
        end
        saveSettings()
        notify("Setting direset (reload script untuk menerapkan)")
    end)

    local infoCard = card(set, 96)
    local info = text(infoCard, "Kontrol: RightShift (PC) atau tombol B untuk buka/tutup panel. Panel bisa digeser lewat header. Auto farm memakai battle otomatis; kalau server menolak, coba turunkan zone atau pindah server.", C.muted, 9, 88)
    info.Position = UDim2.fromOffset(8, 6)
    info.TextYAlignment = Enum.TextYAlignment.Top

    -- toast
    ui.toast = new("TextLabel", {
        Size = UDim2.new(1, -24, 0, 26),
        Position = UDim2.new(0, 12, 1, -38),
        BackgroundColor3 = C.panel2,
        Text = "",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 10,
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

    local wanted = S.tab
    if not tabs[wanted] then
        wanted = "tracker"
    end
    setTab(wanted)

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
