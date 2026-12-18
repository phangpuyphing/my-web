--!nocheck
--[[
    ============================================================
    IPUY SD - Giftsplosion 2026 Event  v1.0.0 TURBO
    Game: Sniper Duels (placeId 109397169461300)
    ============================================================
    Fitur:
      - Auto Event: antre Casual Christmas_<diff> (default Easy, solo)
      - Auto Retry saat Failed (VoteRetry -> VoteRestart -> Leave)
      - Auto Requeue setelah Results / Won (Leave lalu antre lagi)
      - Auto Epilogue: jalan ke prompt Gifts / ReturnToSledPoint lalu tahan tombol
      - Auto Aim: kamera dikunci ke kepala/body musuh (RenderStep Camera+2)
      - Auto Fire: lewat callback ContextActionServiceWrapper (bukan remote langsung)
      - Auto Reload: panggil callback Reload saat ammo habis
      - Status snapshot Remotes.ChristmasEvent.State + cek record & badge
      - Setting tersimpan, panel PC & mobile, semua toggle OFF saat inject
    ============================================================
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local BadgeService = game:GetService("BadgeService")

local LP = Players.LocalPlayer
local RS = game:GetService("ReplicatedStorage")
local Workspace = workspace

local VERSION = "1.0.0"
local CONFIG = {
    ToggleKey = Enum.KeyCode.RightShift,
    SettingsFile = "IPUY/IPUY_SD_settings.json",
    BadgeId = 3576972892198586,
    TickSeconds = 0.35,
    RenderName = "IPUY_SD_AIM",
    AimRange = 1500,
    QueueCooldown = 6,
    PendingTimeout = 28,
    PlayNowEvery = 5,
    ResultDelay = 2.0,
    LeaveThrottle = 5,
    FailRetryAt = 1.0,
    FailRestartAt = 6.0,
    FailLeaveAt = 12.0,
    RecordEvery = 15,
    BadgeEvery = 60,
    AntiAfkEvery = 45,
}

local genv = (type(getgenv) == "function" and getgenv()) or _G
if genv.__SDStop then
    pcall(genv.__SDStop)
end

-- Palet IPUY HUB (acuan ipuy-pfa.lua / ipuy-gd.lua v3.2.0)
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

local DEFAULTS = {
    autoEvent = false,
    autoRetry = false,
    autoRequeue = false,
    autoEpilogue = false,
    autoAim = false,
    autoFire = false,
    autoReload = false,
    antiAfk = false,
    difficulty = "Easy",
    aimBody = false,
    ignoreWalls = false,
    aimDelay = 0.62,
    fireInterval = 0.55,
    aimFov = 140,
    aimSmooth = 0.5,
    requeueDelay = 6,
    hotkey = "RightShift",
    tab = "main",
}

local FEATURE_KEYS = {
    "autoEvent",
    "autoRetry",
    "autoRequeue",
    "autoEpilogue",
    "autoAim",
    "autoFire",
    "autoReload",
    "antiAfk",
}

local S = {}
local conns = {}
local ui = {}
local toastToken = 0

local function track(conn)
    table.insert(conns, conn)
    return conn
end

local function clampNum(v, lo, hi, fallback)
    v = tonumber(v)
    if not v then
        return fallback
    end
    return math.clamp(v, lo, hi)
end

local function sanitizeSettings()
    for k, v in pairs(DEFAULTS) do
        if S[k] == nil then
            S[k] = v
        end
    end
    if S.difficulty ~= "Easy" and S.difficulty ~= "Normal" and S.difficulty ~= "Hard" then
        S.difficulty = "Easy"
    end
    S.aimDelay = clampNum(S.aimDelay, 0.30, 1.50, DEFAULTS.aimDelay)
    S.fireInterval = clampNum(S.fireInterval, 0.20, 2.00, DEFAULTS.fireInterval)
    S.aimFov = clampNum(S.aimFov, 10, 360, DEFAULTS.aimFov)
    S.aimSmooth = clampNum(S.aimSmooth, 0.05, 1.0, DEFAULTS.aimSmooth)
    S.requeueDelay = clampNum(S.requeueDelay, 1, 30, DEFAULTS.requeueDelay)
    if S.tab ~= "main" and S.tab ~= "combat" and S.tab ~= "settings" and S.tab ~= "set" then
        S.tab = "main"
    end
    if type(S.hotkey) ~= "string" or not Enum.KeyCode[S.hotkey] then
        S.hotkey = DEFAULTS.hotkey
    end
    CONFIG.ToggleKey = Enum.KeyCode[S.hotkey]
    for _, k in ipairs({
        "autoEvent", "autoRetry", "autoRequeue", "autoEpilogue",
        "autoAim", "autoFire", "autoReload", "antiAfk",
        "aimBody", "ignoreWalls",
    }) do
        S[k] = S[k] == true
    end
end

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
    for k, v in pairs(DEFAULTS) do
        S[k] = v
    end
    local ok, raw = pcall(function()
        if type(isfile) ~= "function" or not isfile(CONFIG.SettingsFile) then
            return nil
        end
        return readfile(CONFIG.SettingsFile)
    end)
    if ok and raw then
        local ok2, data = pcall(function()
            return HttpService:JSONDecode(raw)
        end)
        if ok2 and type(data) == "table" then
            for k, v in pairs(DEFAULTS) do
                if data[k] ~= nil and type(data[k]) == type(v) then
                    S[k] = data[k]
                end
            end
        end
    end
    sanitizeSettings()
    -- semua toggle selalu OFF saat script baru di-inject
    for k, v in pairs(DEFAULTS) do
        if type(v) == "boolean" then
            S[k] = false
        end
    end
end

local function fmtNum(n)
    n = tonumber(n) or 0
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    out = out:gsub("^,", "")
    return out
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
-- Akses modul game (di-require sekali, sama tabel dengan punya game)
-- ============================================================
local moduleCache = {}
local function moduleAt(key, path)
    local cached = moduleCache[key]
    if cached ~= nil then
        return cached
    end
    local node = RS
    for _, name in ipairs(path) do
        if not node then
            return nil
        end
        node = node:FindFirstChild(name)
    end
    if not (node and node:IsA("ModuleScript")) then
        return nil
    end
    local ok, res = pcall(require, node)
    if ok and type(res) == "table" then
        moduleCache[key] = res
        return res
    end
    return nil
end

local function getMatchController()
    return moduleAt("MatchController", { "Modules", "Controllers", "MatchController" })
end

local function currentMatch()
    local mc = getMatchController()
    if not mc then
        return nil
    end
    local cm = mc.CurrentMatch
    if type(cm) ~= "table" then
        return nil
    end
    return cm
end

local function getInputMap()
    return moduleAt("InputMap", { "Modules", "Configs", "Settings", "InputMap" })
end

local function getCasw()
    return moduleAt("CASW", { "Modules", "Misc", "ContextActionServiceWrapper" })
end

local function getEventConfig()
    return moduleAt("ChristmasEventConfig", { "Modules", "Configs", "Misc", "ChristmasEventConfig" })
end

local function stageNameOf(stageId)
    local id = tostring(stageId or "-")
    local cfg = getEventConfig()
    local stages = cfg and cfg.Stages
    if type(stages) == "table" then
        for _, st in pairs(stages) do
            if type(st) == "table" and tostring(st.Id) == id and st.Name then
                return tostring(st.Name)
            end
        end
    end
    return id
end

local function stageIdOf(snap)
    if type(snap) ~= "table" then
        return nil
    end
    local st = snap.Stage
    if type(st) == "table" then
        return st.Id or st.Name
    end
    return st
end

-- ============================================================
-- Remotes ChristmasEvent
-- ============================================================
local function getCE()
    local rem = RS:FindFirstChild("Remotes")
    return rem and rem:FindFirstChild("ChristmasEvent") or nil
end

local function ceFire(action, ...)
    local ce = getCE()
    local act = ce and ce:FindFirstChild("Act")
    if not (act and act:IsA("RemoteEvent")) then
        return false
    end
    return (pcall(function(...)
        act:FireServer(...)
    end, action, ...))
end

local function cePlayNow()
    local ce = getCE()
    local pn = ce and ce:FindFirstChild("PlayNow")
    if pn and pn:IsA("RemoteEvent") then
        pcall(function()
            pn:FireServer()
        end)
        return true
    end
    return false
end

-- ============================================================
-- State event / controller
-- ============================================================
local ev = {
    boundEvent = false,
    snap = nil,
    lastSnapAt = 0,
    lastSyncCall = 0,
    lastSeedTry = 0,
    lastPhase = nil,
    inMatch = false,
    pendingQueue = false,
    queueAt = 0,
    lastPlayNow = 0,
    lastQueueTry = 0,
    queueOkText = "-",
    wantRequeue = false,
    lastLeaveAt = 0,
    ignoreSnapUntil = 0,
    failedAt = nil,
    retryStage = 0,
    resultsAt = nil,
    leftResults = false,
    recordBusy = false,
    lastRecordAt = 0,
    recordOk = false,
    recordSummary = "belum dicek",
    badgeBusy = false,
    lastBadgeAt = 0,
    badgeOwned = nil,
    status = "idle",
    lastAntiAfk = 0,
    -- epilogue
    epiloguePrompts = nil,
    promptScanAt = 0,
    lastPromptAt = 0,
    lastMoveTo = 0,
    epilogueStatus = "OFF",
}

local function clearMatchState(keepSnap)
    ev.failedAt = nil
    ev.retryStage = 0
    ev.resultsAt = nil
    ev.leftResults = false
    ev.epiloguePrompts = nil
    ev.lastPromptAt = 0
    ev.lastMoveTo = 0
    if not keepSnap then
        ev.snap = nil
        ev.lastPhase = nil
    end
end

local function leaveMatch(reason)
    local now = os.clock()
    ev.lastLeaveAt = now
    ev.wantRequeue = true
    ev.ignoreSnapUntil = now + 3
    clearMatchState(false)
    ev.pendingQueue = false
    ceFire("Leave")
    ev.status = reason or "Leave"
end

local function onSnapshot(snap)
    if type(snap) ~= "table" then
        return
    end
    local now = os.clock()
    if now < ev.ignoreSnapUntil then
        return
    end
    ev.snap = snap
    ev.lastSnapAt = now
    local phase = snap.Phase
    if phase ~= ev.lastPhase then
        ev.leftResults = false
        if phase ~= "Failed" then
            ev.failedAt = nil
            ev.retryStage = 0
        end
        if phase == "Results" or phase == "Won" then
            ev.resultsAt = ev.resultsAt or now
        else
            ev.resultsAt = nil
        end
        ev.lastPhase = phase
    end
    if phase ~= "Failed" then
        ev.failedAt = nil
        ev.retryStage = 0
    end
    if phase == "Play" or phase == "Cutscene" or phase == "Route" then
        ev.pendingQueue = false
    end
end

local function bindEvent()
    local ce = getCE()
    local st = ce and ce:FindFirstChild("State")
    if st and st:IsA("RemoteEvent") then
        track(st.OnClientEvent:Connect(onSnapshot))
        ev.boundEvent = true
        ev.lastSyncCall = os.clock()
        ceFire("Sync")
        return true
    end
    return false
end

local function refreshRecord()
    if ev.recordBusy then
        return
    end
    ev.recordBusy = true
    local okCall, okRemote, okRes, earned = pcall(function()
        local ce = getCE()
        local gr = ce and ce:FindFirstChild("GetRecord")
        if not (gr and gr:IsA("RemoteFunction")) then
            return false
        end
        local a, b = gr:InvokeServer()
        return a, b
    end)
    if okCall and okRemote == true and type(okRes) == "table" then
        ev.recordOk = true
        local keys = {}
        for k, v in pairs(okRes) do
            if type(v) == "string" then
                table.insert(keys, v)
            elseif v then
                table.insert(keys, tostring(k))
            end
        end
        table.sort(keys)
        if #keys == 0 then
            ev.recordSummary = "0 hadiah (belum ada)"
        else
            ev.recordSummary = tostring(#keys) .. " hadiah: " .. table.concat(keys, ", ")
        end
    elseif okCall and okRemote == false and okRes == nil then
        ev.recordOk = false
        ev.recordSummary = "GetRecord belum ada"
    elseif okCall then
        ev.recordOk = okRemote == true
        ev.recordSummary = okRemote == true and "tabel hadiah kosong" or ("respons: " .. tostring(okRes))
    else
        ev.recordOk = false
        ev.recordSummary = "gagal panggil GetRecord"
    end
    ev.recordBusy = false
end

local function refreshBadge()
    if ev.badgeBusy then
        return
    end
    ev.badgeBusy = true
    local ok, owns = pcall(function()
        return BadgeService:UserHasBadgeAsync(LP.UserId, CONFIG.BadgeId)
    end)
    ev.badgeOwned = ok and (owns == true) or nil
    ev.badgeBusy = false
end

-- ============================================================
-- Queue event
-- ============================================================
local function tryQueue()
    local now = os.clock()
    local rem = RS:FindFirstChild("Remotes")
    local mm = rem and rem:FindFirstChild("Match")
    local mk = mm and mm:FindFirstChild("Matchmaking")
    local gl = mk and mk:FindFirstChild("Global")
    local qu = gl and gl:FindFirstChild("QueueUp")
    ev.lastQueueTry = now
    if not (qu and qu:IsA("RemoteFunction")) then
        ev.queueOkText = "remote belum ada"
        ev.status = "QueueUp remote belum ada"
        return false
    end
    local mode = "Christmas_" .. tostring(S.difficulty)
    local ok, res = pcall(function()
        return qu:InvokeServer("Casual", { mode }, false, false, true)
    end)
    ev.queueOkText = ok and tostring(res) or ("err: " .. tostring(res))
    if ok and res == true then
        ev.pendingQueue = true
        ev.queueAt = now
        ev.queueWaits = 0
        ev.lastPlayNow = now
        ev.wantRequeue = false
        cePlayNow()
        ev.status = "antre " .. mode .. " (solo, play now)"
        return true
    end
    ev.pendingQueue = false
    ev.status = "QueueUp gagal: " .. tostring(res)
    return false
end

-- ============================================================
-- Epilogue: jalan ke prompt lalu tahan tombol
-- ============================================================
local function isEpilogueStage()
    if not ev.snap then
        return false
    end
    local id = stageIdOf(ev.snap)
    return tostring(id) == "Epilogue"
end

-- CEC_Epilogue.resolve: arena.Folder.Map.Parts.Interactable.<PlaceGift|ReturnToSledPoint>
local function interactableRoot(arena)
    local folder = arena:FindFirstChildOfClass("Folder")
    if not folder then
        return nil
    end
    local node = folder
    for _, name in ipairs({ "Map", "Parts", "Interactable" }) do
        node = node and node:FindFirstChild(name)
        if not node then
            -- fallback: kadang folder langsung punya Interactable
            if name == "Map" then
                local direct = folder:FindFirstChild("Interactable")
                if direct then
                    return direct
                end
            end
            return nil
        end
    end
    return node
end

local function promptKindOf(prompt)
    local n = prompt
    while n and not n:IsA("Model") do
        local nm = n.Name
        if nm == "PlaceGift" or nm == "Gifts" then
            return "Gifts"
        elseif nm == "ReturnToSledPoint" then
            return "Sled"
        end
        n = n.Parent
    end
    return nil
end

local function resolveEpiloguePrompts(arena)
    local found = {}
    if not arena then
        return found
    end
    local root = interactableRoot(arena)
    if root then
        local gp = root:FindFirstChild("PlaceGift")
        local p1 = gp and gp:FindFirstChildWhichIsA("ProximityPrompt", true)
        if p1 then
            found["Gifts"] = p1
        end
        local rp = root:FindFirstChild("ReturnToSledPoint")
        local p2 = rp and rp:FindFirstChildWhichIsA("ProximityPrompt", true)
        if p2 then
            found["Sled"] = p2
        end
    end
    if next(found) then
        return found
    end
    -- fallback: sapu descendant arena dan cocokkan nama ancestor
    local ok, desc = pcall(function()
        return arena:GetDescendants()
    end)
    if not ok or type(desc) ~= "table" then
        return found
    end
    local total = 0
    for _, inst in ipairs(desc) do
        if inst:IsA("ProximityPrompt") then
            total += 1
            local kind = promptKindOf(inst)
            if kind and not found[kind] then
                found[kind] = inst
            end
        end
    end
    if next(found) == nil and total == 1 then
        for _, inst in ipairs(desc) do
            if inst:IsA("ProximityPrompt") then
                found["Gifts"] = inst
                break
            end
        end
    end
    return found
end

local function promptTargetPos(prompt)
    local p = prompt.Parent
    if p and p:IsA("Attachment") then
        return p.WorldPosition
    end
    if p and p:IsA("BasePart") then
        return p.Position
    end
    if p then
        local ok, cf = pcall(function()
            return p:GetPivot()
        end)
        if ok and typeof(cf) == "CFrame" then
            return cf.Position
        end
    end
    return nil
end

local function epilogueTick(now)
    if not S.autoEpilogue then
        ev.epilogueStatus = "OFF"
        ev.epiloguePrompts = nil
        return
    end
    local snap = ev.snap
    if not snap or snap.Phase ~= "Play" or stageIdOf(snap) ~= "Epilogue" then
        ev.epilogueStatus = "menunggu Epilogue"
        ev.epiloguePrompts = nil
        return
    end
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local root = ch and (ch:FindFirstChild("HumanoidRootPart") or ch:FindFirstChild("UpperTorso"))
    if not (hum and root and root:IsA("BasePart")) or hum.Health <= 0 then
        ev.epilogueStatus = "karakter belum siap"
        return
    end
    local cm = currentMatch()
    local arena = cm and cm.Arena
    if not arena then
        ev.epilogueStatus = "arena belum ada"
        return
    end
    local delivery = snap.Delivery
    local step = type(delivery) == "table" and tostring(delivery.Step or "") or ""
    local wantKind = (step == "Sled") and "Sled" or "Gifts"
    local wantLabel = (wantKind == "Sled") and "ReturnToSledPoint" or "PlaceGift"
    if (now - ev.promptScanAt) > 1.0 or not ev.epiloguePrompts then
        ev.promptScanAt = now
        ev.epiloguePrompts = resolveEpiloguePrompts(arena)
    end
    local prompts = ev.epiloguePrompts or {}
    local prompt = prompts[wantKind]
    if not (prompt and prompt.Parent and prompt.Enabled) then
        ev.epilogueStatus = "cari prompt " .. wantLabel .. "..."
        ev.epiloguePrompts = nil
        return
    end
    local pos = promptTargetPos(prompt)
    if not pos then
        ev.epilogueStatus = "posisi prompt tidak terbaca"
        return
    end
    local dist = (pos - root.Position).Magnitude
    local reach = math.max(tonumber(prompt.MaxActivationDistance) or 8, 4)
    if dist > reach * 0.65 then
        ev.epilogueStatus = string.format("jalan ke %s (%.0f stud)", wantLabel, dist)
        if now - ev.lastMoveTo > 0.2 then
            ev.lastMoveTo = now
            pcall(function()
                hum:MoveTo(pos)
            end)
        end
        return
    end
    if now - ev.lastMoveTo > 0.2 then
        ev.lastMoveTo = now
        pcall(function()
            hum:MoveTo(root.Position)
        end)
    end
    if now - ev.lastPromptAt < 1.2 then
        ev.epilogueStatus = "tahan tombol " .. wantLabel .. ", tunggu server..."
        return
    end
    ev.lastPromptAt = now
    ev.epilogueStatus = "tekan prompt " .. wantLabel
    task.spawn(function()
        pcall(function()
            prompt:InputHoldBegin()
        end)
        task.wait(math.max(tonumber(prompt.HoldDuration) or 0, 0.1) + 0.12)
        pcall(function()
            prompt:InputHoldEnd()
        end)
    end)
end

-- ============================================================
-- Event loop
-- ============================================================
local function eventTick()
    local now = os.clock()
    local cm = currentMatch()
    local inMatch = cm ~= nil

    if not ev.boundEvent then
        bindEvent()
    end

    -- snapshot getter dari modul controller (seed awal)
    if not ev.snap and now - ev.lastSeedTry > 1.5 and not inMatch then
        ev.lastSeedTry = now
        local ctl = moduleAt("CEController", { "Modules", "Controllers", "ChristmasEventController" })
        if ctl and type(ctl.Snapshot) == "function" then
            local ok, s = pcall(ctl.Snapshot)
            if ok and type(s) == "table" then
                ev.snap = s
                ev.lastSnapAt = now
                ev.lastPhase = s.Phase
            end
        end
    end

    if now - ev.lastSyncCall >= 10 then
        ev.lastSyncCall = now
        if ev.snap == nil then
            ceFire("Sync")
        end
    end

    if now - ev.lastRecordAt >= CONFIG.RecordEvery then
        ev.lastRecordAt = now
        task.spawn(refreshRecord)
    end
    if now - ev.lastBadgeAt >= CONFIG.BadgeEvery then
        ev.lastBadgeAt = now
        task.spawn(refreshBadge)
    end

    ev.inMatch = inMatch

    -- anti AFK
    if S.antiAfk and now - ev.lastAntiAfk >= CONFIG.AntiAfkEvery then
        ev.lastAntiAfk = now
        local ch = LP.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 and not (S.autoAim or S.autoFire) then
            pcall(function()
                hum.Jump = true
            end)
        end
    end

    -- snapshot basi setelah keluar match
    if not inMatch and ev.snap then
        local stale = now - ev.lastSnapAt > 8
        local justLeft = ev.lastLeaveAt > 0 and now - ev.lastLeaveAt < 20
        if stale or justLeft then
            ev.snap = nil
            ev.lastPhase = nil
            ev.resultsAt = nil
            ev.leftResults = false
            ev.failedAt = nil
            ev.retryStage = 0
        end
    end

    local snap = ev.snap
    local phase = snap and snap.Phase or nil

    epilogueTick(now)

    if phase == "Failed" and (inMatch or now - ev.lastSnapAt < 6) then
        if S.autoRetry then
            if ev.failedAt == nil then
                ev.failedAt = now
                ev.retryStage = 0
            end
            local el = now - ev.failedAt
            if ev.retryStage == 0 and el >= CONFIG.FailRetryAt then
                ev.retryStage = 1
                ceFire("VoteRetry")
                ev.status = "Failed: VoteRetry dikirim"
            elseif ev.retryStage == 1 and el >= CONFIG.FailRestartAt then
                ev.retryStage = 2
                ceFire("VoteRestart")
                ev.status = "Failed: VoteRestart dikirim"
            elseif ev.retryStage == 2 and el >= CONFIG.FailLeaveAt then
                ev.retryStage = 3
                ev.lastLeaveAt = now
                ev.ignoreSnapUntil = now + 3
                ev.pendingQueue = false
                ev.wantRequeue = (S.autoRequeue or S.autoEvent) and true or false
                clearMatchState(false)
                ceFire("Leave")
                ev.status = "Failed: keluar dari match"
            end
        end
        return
    end

    if (phase == "Results" or phase == "Won") and S.autoRequeue and (inMatch or now - ev.lastSnapAt < 6) then
        if ev.leftResults then
            return
        end
        ev.resultsAt = ev.resultsAt or now
        if now - ev.resultsAt >= CONFIG.ResultDelay and now - ev.lastLeaveAt >= CONFIG.LeaveThrottle then
            ev.leftResults = true
            leaveMatch("selesai: Leave, antre ulang")
        end
        return
    end

    if ev.pendingQueue then
        if inMatch or (ev.snap ~= nil and phase ~= nil) then
            ev.pendingQueue = false
            ev.queueWaits = 0
        elseif now - ev.queueAt > CONFIG.PendingTimeout then
            ev.queueWaits = (ev.queueWaits or 0) + 1
            ev.queueAt = now
            if ev.queueWaits <= 2 then
                ev.lastPlayNow = now
                cePlayNow()
                ev.status = "masih antre (" .. tostring(ev.queueWaits) .. "/2), PlayNow ulang"
            else
                ev.pendingQueue = false
                ev.queueWaits = 0
                ev.lastQueueTry = now
                ev.status = "antrean timeout, coba lagi"
            end
        elseif now - ev.lastPlayNow >= CONFIG.PlayNowEvery then
            ev.lastPlayNow = now
            cePlayNow()
        end
        return
    end

    if not inMatch then
        local wantQueue = S.autoEvent or ((S.autoRetry or S.autoRequeue) and ev.wantRequeue)
        if wantQueue then
            if ev.wantRequeue and now - ev.lastLeaveAt < S.requeueDelay then
                return
            end
            if now - ev.lastQueueTry >= CONFIG.QueueCooldown then
                tryQueue()
            end
        elseif ev.status ~= "idle" then
            ev.status = "idle"
        end
    end
end

-- ============================================================
-- Combat: auto aim (override kamera) + fire/reload lewat
-- callback ContextActionServiceWrapper milik game sendiri.
-- Tidak ada remote senjata yang dipanggil langsung.
-- ============================================================
local combat = {
    target = nil,
    part = nil,
    aimPos = nil,
    aimAt = 0,
    keepUntil = 0,
    fireAt = 0,
    fireHeld = false,
    fireReleaseAt = 0,
    lastFire = 0,
    lastReload = 0,
    aimLocal = false,
    lockStarted = 0,
    status = "OFF",
    ammo = nil,
    maxAmmo = nil,
    targetName = "-",
    lastPickAt = 0,
}

local autoRay = RaycastParams.new()
autoRay.FilterType = Enum.RaycastFilterType.Exclude
autoRay.IgnoreWater = true
pcall(function()
    autoRay.CollisionGroup = "BulletsAndProjectiles"
end)

local function getBoundCb(inputName, actionName)
    local casw = getCasw()
    if not casw then
        return nil
    end
    local byInput = casw._bound and casw._bound[inputName]
    local entry = byInput and byInput[actionName]
    if type(entry) == "table" and type(entry.callback) == "function" then
        return entry.callback
    end
    return nil
end

local function invokeBound(inputName, actionName, state)
    local cb = getBoundCb(inputName, actionName)
    if not cb then
        return false
    end
    pcall(cb, actionName, state, nil)
    return true
end

local function aimToggleOn()
    local im = getInputMap()
    return im ~= nil and im.AimToggle == true
end

local function characterHumanoid()
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    return ch, hum
end

local function currentAiming(hum)
    local v = hum:GetAttribute("Aiming")
    if v ~= nil then
        return v == true
    end
    return combat.aimLocal == true
end

local function requestAim(want)
    local ch, hum = characterHumanoid()
    if not hum then
        return
    end
    local cur = currentAiming(hum)
    if cur == want then
        return
    end
    local cb = getBoundCb("AltFire", "AimWeapon")
    if not cb then
        return
    end
    if want then
        pcall(cb, "AimWeapon", Enum.UserInputState.Begin, nil)
        combat.weAimed = true
    elseif aimToggleOn() then
        pcall(cb, "AimWeapon", Enum.UserInputState.Begin, nil)
        combat.weAimed = false
    else
        pcall(cb, "AimWeapon", Enum.UserInputState.End, nil)
        combat.weAimed = false
    end
    local after = hum:GetAttribute("Aiming")
    if after ~= nil then
        combat.aimLocal = after == true
    else
        combat.aimLocal = want
    end
end

local function releaseFire()
    if not combat.fireHeld then
        return
    end
    combat.fireHeld = false
    invokeBound("Fire", "FireWeapon", Enum.UserInputState.End)
end

local function tapFireBegin()
    if combat.fireHeld then
        return false
    end
    local cb = getBoundCb("Fire", "FireWeapon")
    if not cb then
        return false
    end
    combat.fireHeld = true
    combat.fireReleaseAt = os.clock() + 0.07
    pcall(cb, "FireWeapon", Enum.UserInputState.Begin, nil)
    return true
end

local function sendReload()
    local cb = getBoundCb("Reload", "ReloadWeapon")
    if not cb then
        return false
    end
    pcall(cb, "ReloadWeapon", Enum.UserInputState.Begin, nil)
    task.delay(0.06, function()
        local cb2 = getBoundCb("Reload", "ReloadWeapon")
        if cb2 then
            pcall(cb2, "ReloadWeapon", Enum.UserInputState.End, nil)
        end
    end)
    return true
end

local function enemyUnits()
    local out = {}
    local ch = LP.Character
    if not ch then
        return out
    end
    local team = ch.Parent
    local match = team and team.Parent
    if not (team and match) then
        return out
    end
    for _, folder in ipairs(match:GetChildren()) do
        if folder ~= team and folder:IsA("Model") then
            for _, model in ipairs(folder:GetChildren()) do
                if model ~= ch and model:IsA("Model") then
                    local hum = model:FindFirstChildOfClass("Humanoid")
                    local head = model:FindFirstChild("Head")
                    if hum and hum.Health > 0
                        and not model:HasTag("Dead")
                        and model:GetAttribute("UnitKind") ~= "Ally"
                        and head and head:IsA("BasePart") then
                        table.insert(out, model)
                    end
                end
            end
        end
    end
    return out
end

local function aimPartOf(model)
    if S.aimBody then
        local upper = model:FindFirstChild("UpperTorso")
        if upper and upper:IsA("BasePart") then
            return upper
        end
        local torso = model:FindFirstChild("Torso")
        if torso and torso:IsA("BasePart") then
            return torso
        end
    end
    local head = model:FindFirstChild("Head")
    if head and head:IsA("BasePart") then
        return head
    end
    return nil
end

local function isAliveEnemy(model)
    if not (model and model.Parent) then
        return false
    end
    local hum = model:FindFirstChildOfClass("Humanoid")
    local head = model:FindFirstChild("Head")
    return hum ~= nil and hum.Health > 0 and not model:HasTag("Dead")
        and head ~= nil and head:IsA("BasePart")
end

local function wallBlocked(eyePos, targetPos, targetModel)
    if S.ignoreWalls then
        return false
    end
    local ch = LP.Character
    local cam = Workspace.CurrentCamera
    local filter = { cam, ch }
    if Workspace:FindFirstChild("Debris") then
        table.insert(filter, Workspace.Debris)
    end
    autoRay.FilterDescendantsInstances = filter
    local delta = targetPos - eyePos
    local dist = delta.Magnitude
    if dist < 0.05 then
        return false
    end
    local hit = Workspace:Raycast(eyePos, delta, autoRay)
    if not hit then
        return false
    end
    if hit.Instance and hit.Instance:IsDescendantOf(targetModel) then
        return false
    end
    return hit.Distance < dist - 0.8
end

local function pickTarget(cam, eyePos, enemies, now)
    local look = cam.CFrame.LookVector
    local maxAngle = math.rad(math.clamp(S.aimFov, 10, 360) * 0.5)
    local bestModel, bestPart, bestScore, bestAngle = nil, nil, nil, nil
    for _, model in ipairs(enemies) do
        local part = aimPartOf(model)
        if part then
            local delta = part.Position - eyePos
            local dist = delta.Magnitude
            if dist > 0.5 and dist <= CONFIG.AimRange then
                local dir = delta / dist
                local dot = math.clamp(look:Dot(dir), -1, 1)
                local ang = math.acos(dot)
                if ang <= maxAngle then
                    if not wallBlocked(eyePos, part.Position, model) then
                        local score = ang + dist * 0.00035
                        if not bestScore or score < bestScore then
                            bestModel, bestPart, bestScore, bestAngle = model, part, score, ang
                        end
                    end
                end
            end
        end
    end
    combat.lastPickAt = now
    combat.lastPickAngle = bestAngle
    return bestModel, bestPart
end

local function combatReset(releaseAim)
    combat.target = nil
    combat.part = nil
    combat.aimPos = nil
    combat.aimAt = 0
    combat.keepUntil = 0
    releaseFire()
    if releaseAim ~= false then
        requestAim(false)
    end
end

local function combatTick()
    local now = os.clock()
    local ch, hum = characterHumanoid()
    local cam = Workspace.CurrentCamera
    local anyOn = S.autoAim or S.autoFire
    if not (anyOn and ch and hum and cam) or hum.Health <= 0 then
        combat.aimPos = nil
        combat.target = nil
        combat.part = nil
        combat.status = "OFF"
        combat.targetName = "-"
        releaseFire()
        if combat.weAimed then
            requestAim(false)
        end
        combat.aimLocal = hum and (hum:GetAttribute("Aiming") == true) or false
        return
    end
    if combat.fireHeld and now >= combat.fireReleaseAt then
        releaseFire()
    end

    local ammo = ch:GetAttribute("Ammo")
    local maxAmmo = ch:GetAttribute("MaxAmmo")
    combat.ammo = type(ammo) == "number" and ammo or nil
    combat.maxAmmo = type(maxAmmo) == "number" and maxAmmo or nil
    local reloading = hum:GetAttribute("Reloading") == true

    if S.autoReload and not reloading and combat.ammo ~= nil and combat.ammo <= 0
        and now - combat.lastReload >= 0.6 then
        combat.lastReload = now
        sendReload()
        combat.status = "reload..."
    end

    local enemies = enemyUnits()
    local eyePos = cam.CFrame.Position

    local keepTarget = combat.part ~= nil and combat.part.Parent ~= nil
        and combat.target ~= nil and isAliveEnemy(combat.target)

    if not keepTarget then
        if now < combat.keepUntil then
            -- biarkan kamera diam di posisi terakhir sampai buffered shot selesai
            requestAim(true)
            combat.status = "tunggu shot"
            return
        end
        combat.target = nil
        combat.part = nil
        combat.aimPos = nil
        -- kamera lepas dulu sebelum memilih target baru
        requestAim(false)
        local bm, bp = pickTarget(cam, eyePos, enemies, now)
        if bm and bp then
            combat.target = bm
            combat.part = bp
            combat.lockStarted = now
            combat.aimAt = now + S.aimDelay
            combat.keepUntil = now + S.aimDelay + 0.05
            combat.targetName = bm.Name
        else
            combat.status = "cari target..."
            combat.targetName = "-"
            releaseFire()
            requestAim(false)
            return
        end
    end

    local part = combat.part
    local target = combat.target
    if part and part.Parent and target and isAliveEnemy(target) then
        combat.aimPos = part.Position
        local delta = part.Position - eyePos
        local dist = delta.Magnitude
        local ang = 0
        if dist > 0.05 then
            local dot = math.clamp(cam.CFrame.LookVector:Dot(delta / dist), -1, 1)
            ang = math.acos(dot)
        end
        combat.currentAngle = ang
        combat.currentDist = dist

        requestAim(true)

        local aimingNow = currentAiming(hum)
        local canShoot = S.autoFire
            and not reloading
            and not combat.fireHeld
            and not (combat.ammo ~= nil and combat.ammo <= 0)
            and now >= combat.aimAt
            and now >= combat.keepUntil
            and now - combat.lastFire >= S.fireInterval

        if canShoot then
            local aligned = aimingNow and ang <= math.rad(1.2)
            if aligned and not wallBlocked(eyePos, part.Position, target) then
                combat.lastFire = now
                combat.keepUntil = now + 0.5
                if tapFireBegin() then
                    combat.status = "fire " .. target.Name
                end
            else
                combat.status = aimingNow and "lock..." or "aim..."
            end
        elseif S.autoFire then
            combat.status = "lock " .. target.Name
        else
            combat.status = "aim " .. target.Name
        end
    else
        combat.aimPos = nil
        combat.target = nil
        combat.part = nil
        releaseFire()
    end
end

local function applyCameraOverride()
    if not ((S.autoAim or S.autoFire) and combat.aimPos) then
        return
    end
    local cam = Workspace.CurrentCamera
    if not cam then
        return
    end
    local pos = cam.CFrame.Position
    local dir = combat.aimPos - pos
    if dir.Magnitude < 0.05 then
        return
    end
    local want = CFrame.lookAt(pos, combat.aimPos)
    local smooth = math.clamp(S.aimSmooth, 0.05, 1)
    local dt = combat.lastRenderDt or 0.016
    local alpha = math.clamp(1 - (1 - smooth) ^ (dt * 60), 0, 1)
    cam.CFrame = cam.CFrame:Lerp(want, alpha)
end

local function aimRenderStep(dt)
    combat.lastRenderDt = math.clamp(tonumber(dt) or 0.016, 0.001, 0.1)
    if not (S.autoAim or S.autoFire) then
        return
    end
    pcall(applyCameraOverride)
end

RunService:BindToRenderStep(CONFIG.RenderName, Enum.RenderPriority.Camera.Value + 2, aimRenderStep)

-- ============================================================
-- Status helpers (dipakai GUI + loop)
-- ============================================================
local function roundText(snap)
    local r = snap and snap.Round
    if type(r) == "table" then
        local kind = r.Kind or r.Name or ""
        local num = r.Number
        if num ~= nil then
            return tostring(kind) .. " #" .. tostring(num)
        end
        return tostring(kind)
    end
    return tostring(r or "-")
end

local function phaseText(snap)
    if not snap then
        return "belum ada snapshot"
    end
    return tostring(snap.Phase or "?")
end

local function deliveryText(snap)
    local d = snap and snap.Delivery
    if type(d) == "table" then
        local step = d.Step or "-"
        if d.GiftsAt ~= nil then
            return tostring(step) .. " (" .. tostring(d.GiftsAt) .. "/" .. tostring(d.Gifts or "?") .. ")"
        end
        return tostring(step)
    end
    return "-"
end

local function combatStatusText()
    if not (S.autoAim or S.autoFire) then
        return "Auto Aim: OFF\nAuto Fire: OFF"
    end
    local lines = {}
    table.insert(lines, "Status: " .. tostring(combat.status))
    table.insert(lines, "Target: " .. tostring(combat.targetName or "-"))
    local dist = combat.currentDist and string.format("%.0f stud", combat.currentDist) or "-"
    local ang = combat.currentAngle and string.format("%.2f deg", math.deg(combat.currentAngle)) or "-"
    table.insert(lines, "Jarak: " .. dist .. " | Sudut: " .. ang)
    local ammo = combat.ammo ~= nil and tostring(combat.ammo) or "?"
    local maxAmmo = combat.maxAmmo ~= nil and tostring(combat.maxAmmo) or "?"
    table.insert(lines, "Ammo: " .. ammo .. "/" .. maxAmmo)
    return table.concat(lines, "\n")
end

local function eventStatusText()
    local snap = ev.snap
    local lines = {}
    local phase = phaseText(snap)
    local stage = snap and stageNameOf(stageIdOf(snap)) or "-"
    table.insert(lines, "Phase: " .. phase .. " | Stage: " .. stage)
    table.insert(lines, "Round: " .. roundText(snap) .. " | Delivery: " .. deliveryText(snap))
    if snap and snap.Difficulty then
        table.insert(lines, "Difficulty: " .. tostring(snap.Difficulty))
    end
    table.insert(lines, "Kontrol: " .. ev.status)
    table.insert(lines, "Epilogue: " .. ev.epilogueStatus)
    table.insert(lines, "QueueUp: " .. ev.queueOkText)
    local badge = "belum dicek"
    if ev.badgeOwned == true then
        badge = "SUDAH DIMILIKI"
    elseif ev.badgeOwned == false then
        badge = "belum dimiliki"
    end
    table.insert(lines, "Badge 3576972892198586: " .. badge)
    table.insert(lines, "BadgeService: " .. tostring(LP.UserId) .. " | Record: " .. tostring(ev.recordSummary))
    return table.concat(lines, "\n")
end

local function refreshUI()
    if ui.heroStatus then
        local snap = ev.snap
        local text
        if snap then
            text = "PAID build - " .. phaseText(snap) .. " | " .. stageNameOf(stageIdOf(snap))
        else
            text = "PAID build - idle | Giftsplosion 2026"
        end
        if ui.heroStatus.Text ~= text then
            ui.heroStatus.Text = text
            if ui.heroShadow then
                ui.heroShadow.Text = text
            end
        end
    end
    if ui.mainStatus then
        local text = eventStatusText()
        if ui.mainStatus.Text ~= text then
            ui.mainStatus.Text = text
        end
    end
    if ui.combatStatus then
        local text = combatStatusText()
        if ui.combatStatus.Text ~= text then
            ui.combatStatus.Text = text
        end
    end
end

-- ============================================================
-- GUI IPUY HUB
-- ============================================================
local function buildGUI()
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
        for _, name in ipairs({ "IPUYSD", "IPUYSDCh1" }) do
            local old = oldParent:FindFirstChild(name)
            if old then
                pcall(function()
                    old:Destroy()
                end)
            end
        end
    end

    local parentGui = oldParent or LP:WaitForChild("PlayerGui")
    local gui = Instance.new("ScreenGui")
    gui.Name = "IPUYSD"
    gui.ResetOnSpawn = false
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

    local viewportSize = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
    local narrow = viewportSize.X < 720 or isMobile
    local WIN_W = math.clamp(viewportSize.X - 20, 300, 640)
    local WIN_H = narrow
        and math.clamp(viewportSize.Y - 48, 300, 580)
        or math.clamp(viewportSize.Y - 120, 300, 430)
    local SIDE_W = narrow and 0 or 148
    local ROW_H = narrow and 54 or 48

    local function corner(o, r)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, r or 8)
        c.Parent = o
    end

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
            fabStartInput = input
            fabStartPos = Vector2.new(fab.Position.X.Offset, fab.Position.Y.Offset)
        end
    end))
    track(UserInputService.InputChanged:Connect(function(input)
        if not fabDragging or input ~= fabStartInput then
            return
        end
        local dx = input.Position.X - fabStartInput.Position.X
        local dy = input.Position.Y - fabStartInput.Position.Y
        if math.abs(dx) + math.abs(dy) > 6 then
            fabMoved = true
        end
        local x, y = clampFab(fabStartPos.X + dx, fabStartPos.Y + dy)
        fab.Position = UDim2.fromOffset(x, y)
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        if input == fabStartInput then
            fabDragging = false
            local dx = input.Position.X - fabStartInput.Position.X
            local dy = input.Position.Y - fabStartInput.Position.Y
            local dist = math.sqrt(dx * dx + dy * dy)
            fabTapOk = (not fabMoved) and dist <= 8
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
        Text = "SNIPER DUELS",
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
        corner(b, 8)
        b.MouseButton1Click:Connect(function()
            if cb then
                cb()
            end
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
        local function commit(v)
            set(v)
            saveSettings()
            render()
        end
        minus.MouseButton1Click:Connect(function()
            commit(math.clamp(get() - step, minV, maxV))
        end)
        plus.MouseButton1Click:Connect(function()
            commit(math.clamp(get() + step, minV, maxV))
        end)
        render()
        return row, render
    end

    -- pages
    local mainPage = pageFrame("main")
    local combatPage = pageFrame("combat")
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
    heroText("Sniper Duels | v" .. VERSION, 10, lineY(0.44), FONT, Color3.fromRGB(255, 238, 248))
    local heroStatus, heroShadow = heroText(
        "PAID build - idle | Giftsplosion 2026",
        10,
        lineY(0.64),
        FONT,
        Color3.fromRGB(255, 255, 255)
    )
    ui.heroStatus = heroStatus
    ui.heroShadow = heroShadow

    -- ================= MAIN =================
    section(mainPage, 2, "AUTO EVENT - GIFTPLOSION 2026")
    local function featureRow(parent, order, key, title, sub, after)
        return rowCard(parent, order, title, sub, function()
            return S[key] == true
        end, function(v)
            S[key] = v
            saveSettings()
            refreshUI()
            if after then
                after(v)
            end
        end)
    end
    featureRow(mainPage, 3, "autoEvent", "Auto Event (antre solo)", "queue Casual Christmas_<diff> then PlayNow")
    featureRow(mainPage, 4, "autoRetry", "Auto Retry saat Failed", "VoteRetry > VoteRestart > Leave > antre ulang")
    featureRow(mainPage, 5, "autoRequeue", "Auto Requeue setelah Selesai", "Results / Won: Leave lalu antre lagi")
    featureRow(mainPage, 6, "autoEpilogue", "Auto Epilogue (antar hadiah)", "jalan ke prompt Gifts / ReturnToSledPoint")
    featureRow(mainPage, 7, "antiAfk", "Anti AFK", "lompat ringan tiap 45 detik saat aim/fire OFF")

    section(mainPage, 10, "STATUS EVENT")
    local statCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 152),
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
        TextSize = 10,
        TextColor3 = COL.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        RichText = false,
    }, statCard)

    -- ================= COMBAT =================
    section(combatPage, 1, "AIM & FIRE (CALLBACK GAME)")
    featureRow(combatPage, 2, "autoAim", "Auto Aim (kamera)", "kunci kamera ke musuh lewat RenderStep")
    featureRow(combatPage, 3, "autoFire", "Auto Fire (tap callback Fire)", "aim > tunggu > tap Fire > jeda, tanpa remote")
    featureRow(combatPage, 4, "autoReload", "Auto Reload", "panggil callback Reload saat Ammo habis")
    featureRow(combatPage, 5, "aimBody", "Target Body", "OFF = kepala, ON = UpperTorso / Torso")
    featureRow(combatPage, 6, "ignoreWalls", "Abaikan Penghalang saat Aim", "OFF = cek raycast dulu, ON = tembak lewat tembok")

    section(combatPage, 10, "TUNING")
    stepCard(combatPage, 11, "Jeda sebelum tembak (AimTime+)", function()
        return S.aimDelay
    end, function(v)
        S.aimDelay = v
    end, 0.02, 0.30, 1.50, function(v)
        return string.format("%.2fs", v)
    end)
    stepCard(combatPage, 12, "Interval tembakan", function()
        return S.fireInterval
    end, function(v)
        S.fireInterval = v
    end, 0.05, 0.20, 2.00, function(v)
        return string.format("%.2fs", v)
    end)
    stepCard(combatPage, 13, "Kecepatan geser kamera", function()
        return S.aimSmooth
    end, function(v)
        S.aimSmooth = v
    end, 0.05, 0.05, 1.00, function(v)
        return string.format("%.2f", v)
    end)
    stepCard(combatPage, 14, "Sudut bidik (FOV konus)", function()
        return S.aimFov
    end, function(v)
        S.aimFov = v
    end, 10, 10, 360, function(v)
        return string.format("%d deg", math.floor(v + 0.5))
    end)
    stepCard(combatPage, 15, "Jeda antre ulang", function()
        return S.requeueDelay
    end, function(v)
        S.requeueDelay = v
    end, 1, 1, 30, function(v)
        return string.format("%ds", math.floor(v + 0.5))
    end)

    section(combatPage, 20, "STATUS KOMBAT")
    local combatCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 108),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 21,
    }, combatPage)
    corner(combatCard, 9)
    ui.combatStatus = mk("TextLabel", {
        Size = UDim2.new(1, -20, 1, -16),
        Position = UDim2.fromOffset(10, 8),
        BackgroundTransparency = 1,
        Text = "Auto Aim: OFF\nAuto Fire: OFF",
        Font = FONT,
        TextSize = 10,
        TextColor3 = COL.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
    }, combatCard)

    -- ================= SETTINGS =================
    section(setPage, 2, "EVENT")
    local _, diffBtn, diffSub = actionBtn(setPage, 3, "Difficulty Event", "klik untuk ganti Easy / Normal / Hard", COL.pink, nil)
    local function renderDifficulty()
        diffBtn.Text = string.upper(S.difficulty)
        diffSub.Text = "mode: Christmas_" .. tostring(S.difficulty) .. " (Casual, solo)"
    end
    diffBtn.MouseButton1Click:Connect(function()
        if S.difficulty == "Easy" then
            S.difficulty = "Normal"
        elseif S.difficulty == "Normal" then
            S.difficulty = "Hard"
        else
            S.difficulty = "Easy"
        end
        saveSettings()
        renderDifficulty()
        notify("Difficulty: " .. tostring(S.difficulty))
    end)
    renderDifficulty()
    actionBtn(setPage, 4, "Cek Record & Badge", "GetRecord + BadgeService (Festively Wrapped Sniper)", COL.pink2, function()
        task.spawn(function()
            refreshRecord()
            refreshBadge()
            refreshUI()
            notify("Record: " .. tostring(ev.recordSummary))
        end)
    end)
    actionBtn(setPage, 5, "Keluar Match Sekarang", "kirim Act Leave (tidak menghapus setting)", COL.maroon, function()
        leaveMatch("Leave manual")
        refreshUI()
        notify("Act: Leave dikirim")
    end)

    -- Hotkey panel bisa diganti (klik lalu tekan tombol apa saja)
    local captureHotkey = false
    local hotkeySwallowUntil = 0
    local _, hkBtn, hkSub = actionBtn(setPage, 6, "Hotkey Panel", "hotkey aktif: " .. tostring(CONFIG.ToggleKey.Name)
        .. " (klik lalu tekan tombol baru)", COL.card2, nil)
    hkBtn.Text = CONFIG.ToggleKey.Name
    hkBtn.Size = UDim2.fromOffset(112, 28)
    hkBtn.MouseButton1Click:Connect(function()
        captureHotkey = true
        hkBtn.Text = "..."
        hkSub.Text = "tekan tombol keyboard untuk hotkey baru (Esc batal)"
        task.delay(5, function()
            if captureHotkey then
                captureHotkey = false
                hkBtn.Text = CONFIG.ToggleKey.Name
                hkSub.Text = "hotkey aktif: " .. tostring(CONFIG.ToggleKey.Name) .. " (klik lalu tekan tombol baru)"
            end
        end)
    end)
    track(UserInputService.InputBegan:Connect(function(input, gp)
        if not captureHotkey or gp then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.Keyboard then
            return
        end
        local kc = input.KeyCode
        if kc == Enum.KeyCode.Unknown or kc == Enum.KeyCode.Escape then
            captureHotkey = false
            hkBtn.Text = CONFIG.ToggleKey.Name
            hkSub.Text = "hotkey aktif: " .. tostring(CONFIG.ToggleKey.Name) .. " (klik lalu tekan tombol baru)"
            return
        end
        captureHotkey = false
        hotkeySwallowUntil = os.clock() + 0.25
        CONFIG.ToggleKey = kc
        S.hotkey = kc.Name
        saveSettings()
        hkBtn.Text = kc.Name
        hkSub.Text = "hotkey aktif: " .. kc.Name .. " (klik lalu tekan tombol baru)"
        notify("Hotkey panel: " .. kc.Name)
    end))

    section(setPage, 10, "PANEL & TOOLS")
    actionBtn(setPage, 11, "Reset Setting", "kembalikan semua setting ke default OFF", COL.card2, function()
        for k, v in pairs(DEFAULTS) do
            S[k] = v
        end
        saveSettings()
        notify("Setting direset. Reload script untuk menerapkan.")
    end)
    actionBtn(setPage, 12, "Sembunyikan Panel", "buka lagi lewat bubble IP atau hotkey", COL.card2, function()
        frame.Visible = false
    end)
    actionBtn(setPage, 13, "Hentikan Script", "unbind kamera + tutup panel", COL.bad, function()
        if type(genv.__SDStop) == "function" then
            genv.__SDStop()
        end
    end)

    local infoCard = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 74),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = 20,
    }, setPage)
    corner(infoCard, 9)
    mk("TextLabel", {
        Size = UDim2.new(1, -20, 1, -12),
        Position = UDim2.fromOffset(10, 6),
        BackgroundTransparency = 1,
        Text = "Kontrol: " .. tostring(CONFIG.ToggleKey.Name) .. " buka/tutup panel, bubble IP bisa digeser.\n"
            .. "Aim lewat kamera (RenderStep " .. tostring(Enum.RenderPriority.Camera.Value + 2)
            .. "), tembak lewat callback ContextActionServiceWrapper.\n"
            .. "Semua toggle OFF saat inject. Verifikasi live menunggu device yang tidak kena block.",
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
        Text = "IPUY SD v" .. VERSION .. " | TURBO",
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
    addTab("combat", "Combat", 2)
    addTab("set", "Settings", 3)
    selectTab(pages[S.tab] and S.tab or "main")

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
            local dx = input.Position.X - dragStart.X
            local dy = input.Position.Y - dragStart.Y
            local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
            local x = math.clamp(startPos.X + dx, -(WIN_W - 60), vp.X - 60)
            local y = math.clamp(startPos.Y + dy, 0, vp.Y - 40)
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

    -- hotkey buka/tutup panel
    local function togglePanel()
        frame.Visible = not frame.Visible
    end
    genv.__SDToggle = togglePanel
    track(UserInputService.InputBegan:Connect(function(input, gp)
        if gp or captureHotkey or os.clock() < hotkeySwallowUntil then
            return
        end
        if input.KeyCode == CONFIG.ToggleKey then
            togglePanel()
        end
    end))

    ui.gui = gui
    ui.frame = frame
    return ui
end

-- ============================================================
-- Start
-- ============================================================
buildGUI()
refreshUI()

local running = true
genv.__SDRun = true

genv.__SDStop = function()
    genv.__SDRun = false
    running = false
    pcall(combatReset, true)
    pcall(function()
        RunService:UnbindFromRenderStep(CONFIG.RenderName)
    end)
    for _, c in ipairs(conns) do
        pcall(function()
            if c.Disconnect then
                c:Disconnect()
            end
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

genv.__SD = {
    state = function()
        return {
            phase = ev.snap and ev.snap.Phase or nil,
            stage = ev.snap and stageIdOf(ev.snap) or nil,
            status = ev.status,
            queueOkText = ev.queueOkText,
            recordSummary = ev.recordSummary,
            badgeOwned = ev.badgeOwned,
            combat = combat.status,
            target = combat.targetName,
        }
    end,
    queue = tryQueue,
    leave = leaveMatch,
    refresh = refreshUI,
    record = refreshRecord,
    badge = refreshBadge,
}

task.spawn(function()
    local nextEvent = 0
    local nextUI = 0
    while running and genv.__SDRun do
        local now = os.clock()
        if now >= nextEvent then
            nextEvent = now + CONFIG.TickSeconds
            local ok, err = pcall(eventTick)
            if not ok then
                ev.status = "eventTick error: " .. tostring(err)
            end
        end
        local ok2, err2 = pcall(combatTick)
        if not ok2 then
            combat.status = "combat error: " .. tostring(err2)
        end
        if now >= nextUI then
            nextUI = now + 0.3
            pcall(refreshUI)
        end
        task.wait(0.05)
    end
end)

