--[[
    IPUY Cut a Fruit - FREE UGC Helper
    Game: [FREE UGC] Cut a Fruit! (PlaceId 93009544250034)
    Fitur:
      - Status task UGC: Invite, PlayTime, Level, Group, Claimed
      - Invite All + Verify (remote RequestUGCInviteVerify)
      - Join Group (Merge Game! - 649357111)
      - Like Game (buka halaman game / copy link)
      - Claim UGC + pantau hasil UGCClaimResult
      - Auto verify invite & auto claim
]]

local VERSION = "1.0.0"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")
local GroupService = game:GetService("GroupService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local TweenService = game:GetService("TweenService")

local LP = Players.LocalPlayer
local GAME_PLACE_ID = 93009544250034
local GAME_URL = "https://www.roblox.com/games/93009544250034"
local genv = (type(getgenv) == "function" and getgenv()) or _G

if type(genv.__CAFStop) == "function" then
    pcall(genv.__CAFStop)
end

local CONFIG = {}
pcall(function()
    local cfg = require(RS:WaitForChild("Config"):WaitForChild("UGCRewardConfig"))
    CONFIG = cfg or {}
end)
local GROUP_ID = tonumber(CONFIG.GROUP_ID) or 649357111
local LEVEL_REQUIRED = tonumber(CONFIG.LEVEL_REQUIRED) or 25
local PLAY_TIME_REQUIRED = tonumber(CONFIG.PLAY_TIME_REQUIRED_SECONDS) or 1800
local INVITE_VERIFY_SECONDS = tonumber(CONFIG.INVITE_VERIFY_SECONDS) or 40
local UGC_ITEMS = {}
pcall(function()
    local items = require(RS:WaitForChild("Config"):WaitForChild("UGCItems"))
    if type(items) == "table" then
        for _, id in pairs(items) do
            local n = tonumber(id)
            if n then
                table.insert(UGC_ITEMS, n)
            end
        end
    end
end)

local RequestUGCInviteVerify = RS:FindFirstChild("RequestUGCInviteVerify")
local RequestUGCClaim = RS:FindFirstChild("RequestUGCClaim")
local UGCClaimResult = RS:FindFirstChild("UGCClaimResult")

local C = {
    bg = Color3.fromRGB(17, 19, 24),
    panel = Color3.fromRGB(27, 30, 38),
    panel2 = Color3.fromRGB(23, 26, 33),
    text = Color3.fromRGB(240, 242, 250),
    muted = Color3.fromRGB(150, 156, 170),
    ok = Color3.fromRGB(80, 220, 140),
    warn = Color3.fromRGB(255, 196, 87),
    danger = Color3.fromRGB(255, 110, 110),
    accent = Color3.fromRGB(88, 140, 255),
}
local ui = {}
local conns = {}
local S = {
    autoInvite = false,
    autoClaim = false,
    claimIndex = 0,
    lastClaimAt = 0,
    lastInviteAt = 0,
    lastResult = "",
    lastResultOk = true,
}

local function track(c)
    table.insert(conns, c)
    return c
end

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
    c.CornerRadius = UDim.new(0, r or 8)
    c.Parent = o
end

local function notify(text)
    pcall(function()
        game.StarterGui:SetCore("SendNotification", {
            Title = "IPUY Cut a Fruit",
            Text = tostring(text),
            Duration = 4,
        })
    end)
end

local function setStatus(text, color)
    if ui.status then
        ui.status.Text = tostring(text)
        ui.status.TextColor3 = color or C.muted
    end
end

local function isDone(attr)
    return LP:GetAttribute(attr) == true
end

local function playMinutes()
    local sec = tonumber(LP:GetAttribute("UGCPlayTimeSeconds")) or 0
    return math.floor(sec / 60)
end

local function isInGroup()
    local ok, res = pcall(function()
        return LP:IsInGroup(GROUP_ID)
    end)
    return ok and res == true
end

local function tasksReady()
    return (tonumber(LP:GetAttribute("Level")) or 1) >= LEVEL_REQUIRED
        and (tonumber(LP:GetAttribute("UGCPlayTimeSeconds")) or 0) >= PLAY_TIME_REQUIRED
        and isDone("UGCInviteTaskDone")
        and isInGroup()
        and LP:GetAttribute("UGCClaimed") ~= true
end

local function refresh()
    local level = tonumber(LP:GetAttribute("Level")) or 1
    local play = playMinutes()
    local invite = isDone("UGCInviteTaskDone")
    local verifying = LP:GetAttribute("UGCInviteVerifying") == true
    local group = isInGroup()
    local claimed = LP:GetAttribute("UGCClaimed") == true
    local reqMin = math.floor(PLAY_TIME_REQUIRED / 60)

    if ui.level then
        ui.level.Text = string.format("Level: %d / %d", level, LEVEL_REQUIRED)
        ui.level.TextColor3 = level >= LEVEL_REQUIRED and C.ok or C.warn
    end
    if ui.play then
        ui.play.Text = string.format("PlayTime: %d / %d menit", play, reqMin)
        ui.play.TextColor3 = play >= reqMin and C.ok or C.warn
    end
    if ui.inviteStatus then
        if invite then
            ui.inviteStatus.Text = "Invite: DONE"
            ui.inviteStatus.TextColor3 = C.ok
        elseif verifying then
            ui.inviteStatus.Text = "Invite: verifying... (tunggu " .. INVITE_VERIFY_SECONDS .. "s)"
            ui.inviteStatus.TextColor3 = C.warn
        else
            ui.inviteStatus.Text = "Invite: belum"
            ui.inviteStatus.TextColor3 = C.warn
        end
    end
    if ui.groupStatus then
        ui.groupStatus.Text = group and "Group: sudah join" or "Group: belum join"
        ui.groupStatus.TextColor3 = group and C.ok or C.warn
    end
    if ui.claimStatus then
        ui.claimStatus.Text = claimed and "UGC: sudah diklaim" or "UGC: belum diklaim"
        ui.claimStatus.TextColor3 = claimed and C.ok or C.muted
    end
    if ui.result then
        ui.result.Text = S.lastResult ~= "" and S.lastResult or "Hasil claim: -"
        ui.result.TextColor3 = S.lastResultOk and C.ok or C.danger
    end
end

local function fireInviteVerify(silent)
    if isDone("UGCInviteTaskDone") then
        setStatus("Invite task sudah selesai", C.ok)
        if not silent then
            notify("Invite task sudah selesai")
        end
        return
    end
    if LP:GetAttribute("UGCInviteVerifying") == true then
        setStatus("Verifikasi invite sedang berjalan... tunggu " .. INVITE_VERIFY_SECONDS .. "s", C.warn)
        return
    end
    if not RequestUGCInviteVerify then
        setStatus("Remote RequestUGCInviteVerify tidak ditemukan", C.danger)
        return
    end
    pcall(function()
        RequestUGCInviteVerify:FireServer()
    end)
    S.lastInviteAt = os.clock()
    setStatus("Invite verify dikirim. Tunggu " .. INVITE_VERIFY_SECONDS .. "s...", C.warn)
    if not silent then
        notify("Verifikasi invite dikirim, tunggu " .. INVITE_VERIFY_SECONDS .. "s")
    end
end

local function inviteAllAndVerify()
    if isDone("UGCInviteTaskDone") then
        setStatus("Invite task sudah selesai", C.ok)
        return
    end
    -- Kirim verifikasi dulu supaya tidak terblokir prompt invite
    fireInviteVerify(false)
    task.spawn(function()
        pcall(function()
            SocialService:PromptGameInvite(LP)
        end)
    end)
end

local function joinGroup()
    if isInGroup() then
        setStatus("Sudah join group Merge Game!", C.ok)
        notify("Sudah join group")
        return
    end
    setStatus("Membuka prompt join group... klik Join di Roblox.", C.warn)
    task.spawn(function()
        local ok = pcall(function()
            GroupService:PromptJoinAsync(GROUP_ID)
        end)
        if not ok then
            setStatus("Gagal buka prompt. Join manual: group " .. tostring(GROUP_ID), C.danger)
        end
        refresh()
    end)
end

local function likeGame()
    local ok = pcall(function()
        GuiService:OpenUrl(GAME_URL)
    end)
    pcall(function()
        if type(setclipboard) == "function" then
            setclipboard(GAME_URL)
        end
    end)
    if ok then
        setStatus("Link game dibuka + dicopy. Tekan LIKE di halaman game.", C.ok)
        notify("Buka halaman game lalu tekan Like")
    else
        setStatus("Link game dicopy. Buka di browser lalu Like.", C.warn)
        notify("Link game dicopy")
    end
end

local function claimSelected(silent)
    if #UGC_ITEMS == 0 then
        setStatus("UGCItems config kosong", C.danger)
        return
    end
    if not RequestUGCClaim then
        setStatus("Remote RequestUGCClaim tidak ditemukan", C.danger)
        return
    end
    if LP:GetAttribute("UGCClaimed") == true then
        setStatus("UGC sudah diklaim", C.ok)
        return
    end
    S.claimIndex = (S.claimIndex % #UGC_ITEMS) + 1
    local assetId = UGC_ITEMS[S.claimIndex]
    pcall(function()
        RequestUGCClaim:FireServer(assetId)
    end)
    S.lastClaimAt = os.clock()
    setStatus(string.format("Claim dikirim: %s (%d/%d)", tostring(assetId), S.claimIndex, #UGC_ITEMS), C.warn)
    if not silent then
        notify("Claim UGC dikirim: " .. tostring(assetId))
    end
end

local function claimAll()
    if #UGC_ITEMS == 0 then
        return
    end
    if LP:GetAttribute("UGCClaimed") == true then
        setStatus("UGC sudah diklaim", C.ok)
        return
    end
    for _, assetId in ipairs(UGC_ITEMS) do
        pcall(function()
            RequestUGCClaim:FireServer(assetId)
        end)
    end
    S.lastClaimAt = os.clock()
    setStatus("Claim semua item dikirim. Cek hasil di panel.", C.warn)
end

local function buildUI()
    local gui = Instance.new("ScreenGui")
    gui.Name = "IPUYCutAFruit"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    local ok, hui = pcall(function()
        if type(gethui) == "function" then
            return gethui()
        end
        return game:GetService("CoreGui")
    end)
    gui.Parent = ok and hui or LP:WaitForChild("PlayerGui")

    local panel = new("Frame", {
        Name = "Panel",
        Size = UDim2.fromOffset(330, 470),
        Position = UDim2.fromOffset(16, 80),
        BackgroundColor3 = C.bg,
        BorderSizePixel = 0,
        Active = true,
    }, gui)
    corner(panel, 12)
    local scale = Instance.new("UIScale")
    scale.Parent = panel
    ui.scale = scale

    local header = new("Frame", {
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = C.panel,
        BorderSizePixel = 0,
    }, panel)
    corner(header, 12)
    new("TextLabel", {
        Size = UDim2.new(1, -50, 1, 0),
        Position = UDim2.fromOffset(12, 0),
        BackgroundTransparency = 1,
        Text = "IPUY Cut a Fruit  v" .. VERSION,
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, header)
    local closeBtn = new("TextButton", {
        Size = UDim2.fromOffset(26, 24),
        Position = UDim2.new(1, -34, 0.5, -12),
        BackgroundColor3 = C.panel2,
        Text = "X",
        TextColor3 = C.muted,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        AutoButtonColor = false,
    }, header)
    corner(closeBtn, 6)
    closeBtn.MouseButton1Click:Connect(function()
        panel.Visible = false
        if ui.menuBtn then
            ui.menuBtn.Visible = true
        end
    end)

    local menuBtn = new("TextButton", {
        Name = "MenuBtn",
        Size = UDim2.fromOffset(48, 48),
        Position = UDim2.fromOffset(12, 80),
        BackgroundColor3 = C.accent,
        Text = "≡",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 22,
        AutoButtonColor = false,
        Visible = false,
        ZIndex = 50,
    }, gui)
    corner(menuBtn, 24)
    menuBtn.MouseButton1Click:Connect(function()
        panel.Visible = not panel.Visible
        menuBtn.Visible = not panel.Visible
    end)
    ui.menuBtn = menuBtn

    local dragging, dragStart, startPos
    header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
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
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local delta = input.Position - dragStart
        panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end))

    ui.status = new("TextLabel", {
        Size = UDim2.new(1, -24, 0, 30),
        Position = UDim2.fromOffset(12, 42),
        BackgroundTransparency = 1,
        Text = "Siap.",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
    }, panel)

    local function statusLine(y, name)
        local l = new("TextLabel", {
            Size = UDim2.new(1, -24, 0, 16),
            Position = UDim2.fromOffset(12, y),
            BackgroundTransparency = 1,
            Text = name .. ": -",
            TextColor3 = C.text,
            Font = Enum.Font.Gotham,
            TextSize = 9,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, panel)
        return l
    end
    ui.level = statusLine(78, "Level")
    ui.play = statusLine(96, "PlayTime")
    ui.inviteStatus = statusLine(114, "Invite")
    ui.groupStatus = statusLine(132, "Group")
    ui.claimStatus = statusLine(150, "UGC")

    local function makeBtn(y, text, color, cb)
        local b = new("TextButton", {
            Size = UDim2.new(1, -24, 0, 30),
            Position = UDim2.fromOffset(12, y),
            BackgroundColor3 = color,
            Text = text,
            TextColor3 = C.text,
            Font = Enum.Font.GothamBold,
            TextSize = 10,
            AutoButtonColor = false,
        }, panel)
        corner(b, 7)
        b.MouseButton1Click:Connect(function()
            local ok, err = pcall(cb)
            if not ok then
                setStatus("Error: " .. tostring(err), C.danger)
            end
            refresh()
        end)
        return b
    end

    makeBtn(174, "Invite All + Verify", C.accent, inviteAllAndVerify)
    makeBtn(208, "Join Group (Merge Game!)", C.panel2, joinGroup)
    makeBtn(242, "Like Game (buka halaman)", C.panel2, likeGame)
    makeBtn(276, "Claim UGC (semua item)", C.ok, claimAll)
    makeBtn(310, "Claim UGC (satu per satu)", C.panel, function()
        claimSelected(false)
    end)

    local function toggleRow(y, label, key, onChange)
        local row = new("Frame", {
            Size = UDim2.new(1, -24, 0, 32),
            Position = UDim2.fromOffset(12, y),
            BackgroundColor3 = C.panel,
            BorderSizePixel = 0,
        }, panel)
        corner(row, 8)
        new("TextLabel", {
            Size = UDim2.new(1, -70, 1, 0),
            Position = UDim2.fromOffset(10, 0),
            BackgroundTransparency = 1,
            Text = label,
            TextColor3 = C.text,
            Font = Enum.Font.GothamBold,
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, row)
        local btn = new("TextButton", {
            Size = UDim2.fromOffset(52, 22),
            Position = UDim2.new(1, -62, 0.5, -11),
            BackgroundColor3 = S[key] and C.ok or C.muted,
            Text = S[key] and "ON" or "OFF",
            TextColor3 = Color3.fromRGB(15, 20, 15),
            Font = Enum.Font.GothamBold,
            TextSize = 9,
            AutoButtonColor = false,
        }, row)
        corner(btn, 6)
        btn.MouseButton1Click:Connect(function()
            S[key] = not S[key]
            btn.BackgroundColor3 = S[key] and C.ok or C.muted
            btn.Text = S[key] and "ON" or "OFF"
            if onChange then
                onChange(S[key])
            end
        end)
        return btn
    end
    toggleRow(348, "Auto verify invite (tiap 5s)", "autoInvite", function(on)
        if on then
            fireInviteVerify(true)
        end
    end)
    toggleRow(384, "Auto claim UGC (saat task siap)", "autoClaim", function(on)
        if on then
            if tasksReady() then
                claimSelected(true)
            end
        end
    end)

    ui.result = new("TextLabel", {
        Size = UDim2.new(1, -24, 0, 34),
        Position = UDim2.fromOffset(12, 424),
        BackgroundTransparency = 1,
        Text = "Hasil claim: -",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
    }, panel)

    ui.gui = gui
    ui.panel = panel

    local function applyScale()
        local cam = workspace.CurrentCamera
        local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local s = math.clamp(math.min((vp.X - 16) / 380, (vp.Y - 16) / 520), 0.55, 1)
        scale.Scale = s
        if vp.X < 700 then
            panel.Position = UDim2.fromOffset(8, 8)
        end
    end
    applyScale()
    if workspace.CurrentCamera then
        track(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale))
    end
end

buildUI()

if UGCClaimResult then
    track(UGCClaimResult.OnClientEvent:Connect(function(ok, msg)
        S.lastResultOk = ok == true
        S.lastResult = tostring(msg or (ok and "OK" or "Gagal"))
        setStatus("Claim: " .. S.lastResult, S.lastResultOk and C.ok or C.danger)
        refresh()
    end))
end

for _, attr in ipairs({
    "UGCInviteTaskDone",
    "UGCInviteVerifying",
    "UGCPlayTimeSeconds",
    "Level",
    "UGCClaimed",
    "UGCClaimedGender",
}) do
    track(LP:GetAttributeChangedSignal(attr):Connect(refresh))
end

track(LP.Idled:Connect(function()
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
end))

task.spawn(function()
    while ui.gui and ui.gui.Parent do
        local now = os.clock()
        if S.autoInvite and now - S.lastInviteAt > 5 then
            if LP:GetAttribute("UGCInviteTaskDone") ~= true and LP:GetAttribute("UGCInviteVerifying") ~= true then
                fireInviteVerify(true)
            end
        end
        if S.autoClaim and now - S.lastClaimAt > 5 then
            if tasksReady() then
                claimSelected(true)
            end
        end
        refresh()
        task.wait(0.5)
    end
end)

genv.__CAFStop = function()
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
    end
end

genv.__CAF = {
    version = VERSION,
    settings = S,
    attributes = function()
        return {
            inviteDone = LP:GetAttribute("UGCInviteTaskDone"),
            inviteVerifying = LP:GetAttribute("UGCInviteVerifying"),
            playTime = LP:GetAttribute("UGCPlayTimeSeconds"),
            level = LP:GetAttribute("Level"),
            claimed = LP:GetAttribute("UGCClaimed"),
            group = isInGroup(),
            inGroup = isInGroup(),
        }
    end,
}

refresh()
setStatus("Siap. Pilih aksi di bawah.", C.muted)
notify("IPUY Cut a Fruit v" .. VERSION .. " aktif")
