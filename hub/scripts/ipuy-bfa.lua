--!nocheck
--[[
    ============================================================
    IPUY BFA - Limited UGC & Utility
    Game: Battle For Animals
    ============================================================
    Fitur:
      - Pantau wins hari ini, rank, dan Top 10
      - Auto claim reward Limited UGC kalau masuk Top 10
      - Server hop ke server dengan pemain paling sedikit (aman)
      - Auto claim hadiah harian / offline / playtime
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

local CONFIG = {
    ToggleKey = Enum.KeyCode.RightShift,
    PollSeconds = 4,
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
    danger = Color3.fromRGB(255, 110, 110),
}

local S = {
    autoClaim = true,
    autoRewards = true,
    antiAfk = true,
    hopping = false,
}

local ui = {}
local conns = {}
local state = nil
local toastToken = 0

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

local function notify(msg)
    if not ui.toast then
        return
    end
    toastToken += 1
    local token = toastToken
    ui.toast.Text = tostring(msg)
    ui.toast.Visible = true
    task.delay(2.5, function()
        if token == toastToken and ui.toast then
            ui.toast.Visible = false
        end
    end)
end

-- ============================================================
-- Remotes (Knit)
-- ============================================================
local function knitRF(service, name)
    local knit = RS:FindFirstChild("_KnitRemotes")
    local svc = knit and knit:FindFirstChild(service)
    local rf = svc and svc:FindFirstChild("RF")
    return rf and rf:FindFirstChild(name) or nil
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

-- ============================================================
-- Limited UGC
-- ============================================================
local function getState()
    local ok, res = invoke("LimitedUgcService", "GetState")
    if ok and type(res) == "table" then
        return res
    end
    return nil
end

local function fmtTime(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    return string.format("%dh %02dm %02ds", h, m, s)
end

local function refreshUI()
    if not state or not ui.panel then
        return
    end
    local wins = tonumber(state.MyWins) or 0
    local rank = tonumber(state.MyRank) or 0
    local topLimit = tonumber(state.TopLimit) or 10
    local inTop = rank > 0 and rank <= topLimit
    ui.wins.Text = "Wins hari ini: " .. wins
    ui.rank.Text = "Rank: #" .. tostring(rank) .. (inTop and " (TOP 10)" or "")
    ui.rank.TextColor3 = inTop and C.ok or C.text
    local left = (tonumber(state.DayEndTimestamp) or 0) - (tonumber(state.ServerNow) or os.time())
    ui.timer.Text = "Reset hari ini: " .. fmtTime(left)
    ui.item.Text = tostring(state.ItemName or "Limited UGC") .. " x" .. tostring(state.TopLimit or 10)
    ui.claim.Text = state.IsWinner and (state.Claimed and "Hadiah: sudah diklaim" or "Hadiah: BISA DIKLAIM") or "Hadiah: belum menang"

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
                local lbl = new("TextLabel", {
                    Size = UDim2.new(1, 0, 0, 18),
                    Position = UDim2.fromOffset(0, (n - 1) * 18),
                    BackgroundTransparency = 1,
                    Text = string.format("%2d. %s  %s", i, tostring(name), tostring(w)),
                    TextColor3 = (tonumber(rank) == i) and C.ok or C.muted,
                    Font = Enum.Font.Gotham,
                    TextSize = 10,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    ZIndex = 23,
                }, ui.list)
                local _ = lbl
            end
        end
        ui.list.CanvasSize = UDim2.new(0, 0, 0, math.max(n, 1) * 18)
    end
end

local function poll()
    local st = getState()
    if st then
        state = st
        refreshUI()
        if S.autoClaim and st.IsWinner and not st.Claimed then
            local ok, res = invoke("LimitedUgcService", "ClaimReward")
            if ok then
                notify("Reward Limited UGC diklaim!")
                task.wait(1)
                state = getState() or state
                refreshUI()
            else
                notify("Claim gagal: " .. tostring(res))
            end
        end
    end
end

-- ============================================================
-- Auto rewards
-- ============================================================
local function claimRewards()
    local list = { "ClaimDaily", "ClaimOffline", "ClaimPlaytime", "ClaimFreeGift" }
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
-- Server hop (pilih server paling sepi)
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

local function hopLow()
    if S.hopping then
        return
    end
    S.hopping = true
    notify("Mencari server sepi...")
    task.spawn(function()
        local url = string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100",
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
            S.hopping = false
            return
        end

        local best = nil
        for _, srv in ipairs(servers) do
            if srv.id ~= game.JobId and (tonumber(srv.playing) or 99) < (tonumber(srv.maxPlayers) or 99) then
                if not best or (tonumber(srv.playing) or 0) < (tonumber(best.playing) or 0) then
                    best = srv
                end
            end
        end

        if not best then
            notify("Tidak ada server lain")
            S.hopping = false
            return
        end

        notify("Pindah ke server " .. tostring(best.playing) .. " pemain...")
        task.wait(0.5)
        local ok, err = pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, best.id, LP)
        end)
        if not ok then
            notify("Teleport gagal: " .. tostring(err))
            S.hopping = false
        end
    end)
end

-- ============================================================
-- GUI
-- ============================================================
local function setSwitch(sw, knob, on)
    pcall(function()
        local ti = TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
        TweenService:Create(knob, ti, { Position = on and UDim2.new(1, -23, 0.5, 0) or UDim2.new(0, 3, 0.5, 0) }):Play()
        TweenService:Create(sw, TweenInfo.new(0.16), { BackgroundColor3 = on and C.accent or C.track }):Play()
    end)
end

local function buildGUI()
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local w = 300

    local gui = Instance.new("ScreenGui")
    gui.Name = "IPUYBFA"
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
        BackgroundColor3 = C.ok,
        Text = "B",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 18,
        AutoButtonColor = false,
        ZIndex = 50,
    }, gui)
    corner(fab, 22)

    local pad = 12
    local panel = new("Frame", {
        Name = "Panel",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.45, 0),
        Size = UDim2.fromOffset(w, 430),
        BackgroundColor3 = C.bg,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 20,
    }, gui)
    corner(panel, 12)
    local st = Instance.new("UIStroke")
    st.Color = Color3.new(1, 1, 1)
    st.Transparency = 0.88
    st.Parent = panel

    local header = new("Frame", {
        Size = UDim2.new(1, 0, 0, 42),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 21,
    }, panel)

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2 - 30, 0, 18),
        Position = UDim2.fromOffset(pad, 5),
        BackgroundTransparency = 1,
        Text = "IPUY BFA - LIMITED UGC",
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)
    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2 - 30, 0, 12),
        Position = UDim2.fromOffset(pad, 23),
        BackgroundTransparency = 1,
        Text = "limited ugc - tracker & server hop",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)

    local close = new("TextButton", {
        Size = UDim2.fromOffset(26, 26),
        Position = UDim2.new(1, -pad - 26, 0, 8),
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

    local y = 46
    ui.item = new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 18),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "Limited UGC",
        TextColor3 = C.accent2,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)
    y += 22
    ui.wins = new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 16),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "Wins hari ini: -",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)
    y += 18
    ui.rank = new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 16),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "Rank: -",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)
    y += 18
    ui.timer = new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 16),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "Reset: -",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)
    y += 18
    ui.claim = new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 16),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "Hadiah: -",
        TextColor3 = C.ok,
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)
    y += 22

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 14),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "TOP 10 HARI INI",
        TextColor3 = C.muted,
        Font = Enum.Font.GothamBold,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)
    y += 16

    ui.list = new("ScrollingFrame", {
        Size = UDim2.new(1, -pad * 2, 0, 120),
        Position = UDim2.fromOffset(pad, y),
        BackgroundColor3 = C.panel2,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ZIndex = 22,
    }, panel)
    corner(ui.list, 8)
    y += 126

    -- toggles
    local function toggleRow(label, key, onChange)
        local row = new("Frame", {
            Size = UDim2.new(1, -pad * 2, 0, 30),
            Position = UDim2.fromOffset(pad, y),
            BackgroundTransparency = 1,
            Active = true,
            ZIndex = 22,
        }, panel)
        new("TextLabel", {
            Size = UDim2.new(1, -56, 1, 0),
            BackgroundTransparency = 1,
            Text = label,
            TextColor3 = C.text,
            Font = Enum.Font.Gotham,
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 23,
        }, row)
        local sw = new("Frame", {
            Size = UDim2.fromOffset(46, 24),
            Position = UDim2.new(1, -46, 0.5, -12),
            BackgroundColor3 = C.track,
            BorderSizePixel = 0,
            ZIndex = 23,
        }, row)
        corner(sw, 12)
        local knob = new("Frame", {
            Size = UDim2.fromOffset(18, 18),
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 3, 0.5, 0),
            BackgroundColor3 = Color3.new(1, 1, 1),
            BorderSizePixel = 0,
            ZIndex = 24,
        }, sw)
        corner(knob, 9)
        setSwitch(sw, knob, S[key])
        row.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                S[key] = not S[key]
                setSwitch(sw, knob, S[key])
                if onChange then
                    onChange(S[key])
                end
            end
        end)
        y += 32
    end

    toggleRow("Auto claim reward UGC", "autoClaim")
    toggleRow("Anti AFK (gerak tiap 25 detik)", "antiAfk")
    toggleRow("Auto claim hadiah harian", "autoRewards", function(on)
        if on then
            claimRewards()
        end
    end)

    local hopBtn = new("TextButton", {
        Size = UDim2.new(1, -pad * 2, 0, 32),
        Position = UDim2.fromOffset(pad, y),
        BackgroundColor3 = C.accent,
        Text = "Server Hop ke Server Sepi",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        AutoButtonColor = false,
        ZIndex = 22,
    }, panel)
    corner(hopBtn, 8)
    hopBtn.MouseButton1Click:Connect(hopLow)
    y += 38

    local refreshBtn = new("TextButton", {
        Size = UDim2.fromOffset(90, 28),
        Position = UDim2.fromOffset(pad, y),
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
        poll()
        notify("Data diperbarui")
    end)

    ui.toast = new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 26),
        Position = UDim2.new(0, pad, 1, -34),
        BackgroundColor3 = C.panel2,
        Text = "",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 10,
        Visible = false,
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
    for _, name in ipairs({ "IPUYBFA", "IPUYBFACh1" }) do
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

local lastPoll = 0
track(RunService.Heartbeat:Connect(function()
    local now = os.clock()
    if now - lastPoll >= CONFIG.PollSeconds then
        lastPoll = now
        pcall(poll)
    end
end))

-- auto rewards tiap 60 detik
task.spawn(function()
    while true do
        task.wait(60)
        if S.autoRewards then
            pcall(claimRewards)
        end
    end
end)

-- anti afk
task.spawn(function()
    local VU = game:GetService("VirtualUser")
    while true do
        task.wait(25)
        if S.antiAfk then
            pcall(function()
                VU:CaptureController()
                VU:Button1Down(Vector2.new(0, 0))
                VU:Button1Up(Vector2.new(0, 0))
            end)
        end
    end
end)

genv.__BFARun = true
poll()

genv.__BFAStop = function()
    genv.__BFARun = false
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
    hop = hopLow,
    claimRewards = claimRewards,
}

notify("Chapter 1 aktif - " .. tostring(state and state.ItemName or ""))
