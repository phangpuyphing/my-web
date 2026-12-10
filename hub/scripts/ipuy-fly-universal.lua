--!nocheck
--[[
    ============================================================
    IPUY FLY UNIVERSAL - Fly untuk semua game (PC + Mobile)
    ============================================================
    Fitur:
      - Fly halus (BodyVelocity + PlatformStand), arah ikut kamera
      - PC  : WASD untuk arah, Space naik, LeftCtrl turun, F toggle
      - HP  : joystick untuk arah, tombol NAIK/TURUN di panel
      - GUI simple, bisa digeser (mouse & sentuh), ada slider kecepatan
      - Thumbnail bisa diambil dari web hub (URL) atau file lokal
      - Aman untuk respawn, dan otomatis mati saat script di-reload

    Catatan:
      - Fly memanfaatkan network ownership karakter. Game dengan
        anti-cheat server-side ketat bisa menarik/menendang karakter.
      - Butuh Humanoid + HumanoidRootPart (game dengan karakter custom
        tanpa Humanoid tidak bisa memakai fly tipe ini).
    ============================================================
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local LP = Players.LocalPlayer

-- ============================================================
-- Konfigurasi
-- ============================================================
local CONFIG = {
    Speed = 60,
    MinSpeed = 5,
    MaxSpeed = 300,

    ToggleKey = Enum.KeyCode.F,
    UpKey = Enum.KeyCode.Space,
    DownKey = Enum.KeyCode.LeftControl,

    -- URL gambar thumbnail langsung (png/jpg), kalau ada host gambar
    ThumbUrl = "",
    -- URL file base64 (.b64) berisi gambar, dipakai kalau tidak ada host gambar
    ThumbB64 = "https://raw.githubusercontent.com/phangpuyphing/my-web/main/hub/assets/thumbs/ipuy-fly.b64",
    -- Lokasi cache lokal untuk gambar (relatif ke workspace executor)
    ThumbFile = "flyhub/thumbnail.png",
}

-- ============================================================
-- Kompatibilitas executor + reload guard
-- ============================================================
local genv = (type(getgenv) == "function" and getgenv()) or _G
if genv.__FlyHubStop then
    pcall(genv.__FlyHubStop)
end

local THEME = {
    bg = Color3.fromRGB(16, 17, 22),
    panel = Color3.fromRGB(27, 29, 37),
    panel2 = Color3.fromRGB(23, 25, 32),
    track = Color3.fromRGB(42, 45, 56),
    accent = Color3.fromRGB(86, 132, 255),
    accent2 = Color3.fromRGB(150, 92, 255),
    text = Color3.fromRGB(240, 242, 250),
    muted = Color3.fromRGB(148, 154, 172),
    ok = Color3.fromRGB(74, 214, 132),
}

local Fly = {
    on = false,
    speed = CONFIG.Speed,
    touchUp = false,
    touchDown = false,
    bv = nil,
    bg = nil,
    hum = nil,
    hrp = nil,
    controls = nil,
    conns = {},
}

-- ============================================================
-- Util
-- ============================================================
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

local function corner(obj, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = obj
    return c
end

local function stroke(obj, color, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color or Color3.fromRGB(255, 255, 255)
    s.Transparency = transparency or 0.85
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = obj
    return s
end

local function track(conn)
    table.insert(Fly.conns, conn)
    return conn
end

local function getChar()
    local char = LP.Character
    if not char or not char.Parent then
        return nil
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local hrp = char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
    if not hum or not hrp then
        return nil
    end
    return char, hrp, hum
end

-- ============================================================
-- Thumbnail (web hub URL / file lokal)
-- ============================================================
local function b64decode(data)
    local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local map = {}
    for i = 1, 64 do
        map[chars:sub(i, i)] = i - 1
    end
    local out = {}
    local buf, bits = 0, 0
    for i = 1, #data do
        local c = data:sub(i, i)
        if c == "=" then
            break
        end
        local v = map[c]
        if v then
            buf = buf * 64 + v
            bits += 6
            if bits >= 8 then
                bits -= 8
                local byte = math.floor(buf / 2 ^ bits) % 256
                buf = buf % 2 ^ bits
                table.insert(out, string.char(byte))
            end
        end
    end
    return table.concat(out)
end

local function saveAsset(bytes, ext)
    if type(writefile) ~= "function" or type(getcustomasset) ~= "function" then
        return nil
    end
    if type(makefolder) == "function" then
        pcall(makefolder, "flyhub")
    end
    local path = "flyhub/thumbnail." .. (ext or "png")
    if not pcall(writefile, path, bytes) then
        return nil
    end
    local ok, asset = pcall(getcustomasset, path)
    if ok and type(asset) == "string" then
        return asset
    end
    return nil
end

local function loadThumbnail()
    -- 1. cache lokal
    if type(isfile) == "function" and type(getcustomasset) == "function" then
        for _, path in ipairs({ CONFIG.ThumbFile, "flyhub/thumbnail.jpg" }) do
            local okFile, exists = pcall(isfile, path)
            if okFile and exists then
                local ok, asset = pcall(getcustomasset, path)
                if ok and type(asset) == "string" then
                    return asset
                end
            end
        end
    end

    -- 2. URL gambar langsung
    local url = CONFIG.ThumbUrl
    if type(genv.FlyHubThumbUrl) == "string" and genv.FlyHubThumbUrl ~= "" then
        url = genv.FlyHubThumbUrl
    end
    if url ~= "" and type(request) == "function" then
        local okReq, res = pcall(request, { Url = url, Method = "GET" })
        if okReq and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then
            local asset = saveAsset(res.Body, "jpg")
            if asset then
                return asset
            end
        end
    end

    -- 3. URL base64 (.b64)
    local b64url = CONFIG.ThumbB64
    if type(genv.FlyHubThumbB64) == "string" and genv.FlyHubThumbB64 ~= "" then
        b64url = genv.FlyHubThumbB64
    end
    if b64url ~= "" and type(request) == "function" then
        local okReq, res = pcall(request, { Url = b64url, Method = "GET" })
        if okReq and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then
            local asset = saveAsset(b64decode(res.Body), "jpg")
            if asset then
                return asset
            end
        end
    end

    return nil
end

-- ============================================================
-- Fly core
-- ============================================================
local UI = {}

local function refreshUI()
    if not UI or not UI.swKnob then
        return
    end
    local onPos = UDim2.new(1, -23, 0.5, 0)
    local offPos = UDim2.new(0, 3, 0.5, 0)
    local goalPos = Fly.on and onPos or offPos
    local goalColor = Fly.on and THEME.accent or THEME.track

    pcall(function()
        local ti = TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
        TweenService:Create(UI.swKnob, ti, { Position = goalPos }):Play()
        TweenService:Create(UI.swTrack, TweenInfo.new(0.16), { BackgroundColor3 = goalColor }):Play()
    end)

    if Fly.on then
        UI.status.Text = "FLY: AKTIF"
        UI.status.TextColor3 = THEME.ok
    else
        UI.status.Text = "FLY: OFF"
        UI.status.TextColor3 = THEME.muted
    end
end

local function stopFly()
    Fly.on = false
    if Fly.bv then
        pcall(function()
            Fly.bv:Destroy()
        end)
        Fly.bv = nil
    end
    if Fly.bg then
        pcall(function()
            Fly.bg:Destroy()
        end)
        Fly.bg = nil
    end
    local char, hrp, hum = getChar()
    if hum and hum.Parent then
        pcall(function()
            hum.PlatformStand = false
            hum.AutoRotate = true
        end)
    end
    pcall(refreshUI)
end

local function startFly()
    local char, hrp, hum = getChar()
    if not char then
        if UI.status then
            UI.status.Text = "CHARACTER BELUM SIAP"
            UI.status.TextColor3 = Color3.fromRGB(255, 120, 120)
            task.delay(1.5, refreshUI)
        end
        return false
    end

    hum.PlatformStand = true
    pcall(function()
        hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
    end)

    local bv = Instance.new("BodyVelocity")
    bv.Name = "FlyHubVelocity"
    bv.MaxForce = Vector3.new(1e6, 1e6, 1e6)
    bv.Velocity = Vector3.zero
    bv.Parent = hrp

    -- BodyGyro: karakter ikut menghadap arah kamera
    local bg = Instance.new("BodyGyro")
    bg.Name = "FlyHubGyro"
    bg.MaxTorque = Vector3.new(1e6, 1e6, 1e6)
    bg.P = 3000
    bg.D = 500
    bg.CFrame = hrp.CFrame
    bg.Parent = hrp

    Fly.bv = bv
    Fly.bg = bg
    Fly.hum = hum
    Fly.hrp = hrp
    Fly.on = true
    pcall(function()
        hum.AutoRotate = false
    end)
    refreshUI()
    return true
end

local function toggleFly()
    if Fly.on then
        stopFly()
    else
        startFly()
    end
end

local function flat(v)
    local f = Vector3.new(v.X, 0, v.Z)
    if f.Magnitude < 1e-4 then
        return Vector3.zero
    end
    return f.Unit
end

local function isDown(key)
    return UserInputService:IsKeyDown(key)
end

local function updateFly()
    if not Fly.on then
        return
    end

    local char, hrp, hum = getChar()
    if not char then
        stopFly()
        return
    end
    if hum.Health <= 0 then
        stopFly()
        return
    end

    if not Fly.bv or not Fly.bv.Parent then
        local bv = Instance.new("BodyVelocity")
        bv.Name = "FlyHubVelocity"
        bv.MaxForce = Vector3.new(1e6, 1e6, 1e6)
        bv.Velocity = Vector3.zero
        bv.Parent = hrp
        Fly.bv = bv
    end

    if not Fly.bg or not Fly.bg.Parent then
        local bg = Instance.new("BodyGyro")
        bg.Name = "FlyHubGyro"
        bg.MaxTorque = Vector3.new(1e6, 1e6, 1e6)
        bg.P = 3000
        bg.D = 500
        bg.CFrame = hrp.CFrame
        bg.Parent = hrp
        Fly.bg = bg
    end

    if not hum.PlatformStand then
        hum.PlatformStand = true
    end

    local cam = workspace.CurrentCamera
    if not cam then
        return
    end

    local dir = Vector3.zero
    local look = cam.CFrame.LookVector
    local right = cam.CFrame.RightVector
    local flatLook = flat(look)
    local flatRight = flat(right)

    -- Karakter ikut menghadap arah kamera penuh (naik/turun ikut miring)
    if Fly.bg then
        local gyroUp = Vector3.new(0, 1, 0)
        if math.abs(look.Y) > 0.99 then
            gyroUp = cam.CFrame.UpVector
        end
        Fly.bg.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + look, gyroUp)
    end

    -- Arah dari joystick / PlayerModule: input diproyeksikan ke kamera penuh,
    -- jadi dorong joystick ke depan = terbang ke arah pandang kamera (bisa naik/turun).
    local md = hum.MoveDirection
    if md.Magnitude > 0.01 then
        local fwdAmt = md:Dot(flatLook)
        if flatLook.Magnitude < 0.01 then
            fwdAmt = md.Magnitude
        end
        dir += look * fwdAmt
        dir += right * md:Dot(flatRight)
    end

    -- Fallback keyboard (game yang mengganti PlayerModule)
    if UserInputService.KeyboardEnabled then
        if isDown(Enum.KeyCode.W) then
            dir += look
        end
        if isDown(Enum.KeyCode.S) then
            dir -= look
        end
        if isDown(Enum.KeyCode.D) then
            dir += right
        end
        if isDown(Enum.KeyCode.A) then
            dir -= right
        end
    end

    -- Vertikal
    local up = 0
    if isDown(CONFIG.UpKey) then
        up += 1
    end
    if isDown(CONFIG.DownKey) or isDown(Enum.KeyCode.LeftShift) then
        up -= 1
    end
    if Fly.touchUp then
        up += 1
    end
    if Fly.touchDown then
        up -= 1
    end
    dir += Vector3.new(0, up, 0)

    if dir.Magnitude > 1 then
        dir = dir.Unit
    end

    Fly.bv.Velocity = dir * Fly.speed
end

-- ============================================================
-- GUI
-- ============================================================
local function buildGUI()
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local panelW = math.clamp(vp.X - 40, 260, 290)

    local gui = Instance.new("ScreenGui")
    gui.Name = "IPUYFly"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999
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
        if not ok or not hui then
            parentGui = LP:FindFirstChild("PlayerGui") or LP:WaitForChild("PlayerGui")
        else
            parentGui = hui
        end
    end

    gui.Parent = parentGui

    -- ---------- FAB (tombol buka panel) ----------
    local fab = new("TextButton", {
        Name = "OpenButton",
        Size = UDim2.fromOffset(44, 44),
        Position = UDim2.new(1, -58, 0, 12),
        BackgroundColor3 = THEME.accent,
        Text = "F",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 18,
        AutoButtonColor = false,
        ZIndex = 50,
    }, gui)
    corner(fab, 22)
    stroke(fab, Color3.fromRGB(255, 255, 255), 0.75)

    -- ---------- Panel ----------
    local headerH = 42
    local pad = 12
    local thumbH = 100
    local gap = 8
    local toggleH = 42
    local sliderH = 48
    local buttonH = 42
    local hintH = 16
    local panelH = headerH + pad + thumbH + gap + toggleH + gap + sliderH + gap + buttonH + gap + hintH + pad

    local panel = new("Frame", {
        Name = "Panel",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.fromOffset(panelW, panelH),
        BackgroundColor3 = THEME.bg,
        BorderSizePixel = 0,
        ClipsDescendants = false,
        Active = true,
        ZIndex = 20,
    }, gui)
    corner(panel, 12)
    stroke(panel, Color3.fromRGB(255, 255, 255), 0.88)

    local y = 0

    -- Header
    local header = new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, headerH),
        Position = UDim2.fromOffset(0, 0),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 21,
    }, panel)

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2 - 30, 0, 20),
        Position = UDim2.fromOffset(pad, 4),
        BackgroundTransparency = 1,
        Text = "IPUY FLY UNIVERSAL",
        TextColor3 = THEME.text,
        Font = Enum.Font.GothamBold,
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2 - 30, 0, 14),
        Position = UDim2.fromOffset(pad, 23),
        BackgroundTransparency = 1,
        Text = "universal fly - PC & mobile",
        TextColor3 = THEME.muted,
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)

    local closeBtn = new("TextButton", {
        Size = UDim2.fromOffset(26, 26),
        Position = UDim2.new(1, -pad - 26, 0, 8),
        BackgroundColor3 = THEME.panel,
        Text = "X",
        TextColor3 = THEME.muted,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        AutoButtonColor = false,
        ZIndex = 22,
    }, header)
    corner(closeBtn, 8)
    closeBtn.MouseButton1Click:Connect(function()
        panel.Visible = false
    end)

    y = headerH

    -- Thumbnail
    local thumbFrame = new("Frame", {
        Name = "Thumbnail",
        Size = UDim2.new(1, -pad * 2, 0, thumbH),
        Position = UDim2.fromOffset(pad, y),
        BackgroundColor3 = THEME.panel2,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 21,
    }, panel)
    corner(thumbFrame, 8)

    local fallback = new("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = THEME.panel2,
        BorderSizePixel = 0,
        ZIndex = 22,
    }, thumbFrame)
    new("UIGradient", {
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, THEME.accent),
            ColorSequenceKeypoint.new(1, THEME.accent2),
        }),
        Rotation = 20,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.35),
            NumberSequenceKeypoint.new(1, 0.75),
        }),
    }, fallback)
    new("TextLabel", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Text = "IPUY FLY",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBlack,
        TextSize = 26,
        ZIndex = 23,
    }, fallback)
    new("TextLabel", {
        Size = UDim2.new(1, 0, 1, 0),
        Position = UDim2.fromOffset(0, 12),
        BackgroundTransparency = 1,
        Text = "UNIVERSAL",
        TextColor3 = Color3.fromRGB(235, 240, 255),
        Font = Enum.Font.Gotham,
        TextSize = 10,
        ZIndex = 23,
    }, fallback)

    local thumb = new("ImageLabel", {
        Name = "Image",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        ScaleType = Enum.ScaleType.Crop,
        ImageTransparency = 1,
        ZIndex = 24,
    }, thumbFrame)

    task.spawn(function()
        local asset = loadThumbnail()
        if asset and thumb.Parent then
            thumb.Image = asset
            thumb.ImageTransparency = 0
        end
    end)

    y += thumbH + gap

    -- Toggle Fly
    UI.status = new("TextLabel", {
        Size = UDim2.new(1, -pad * 2 - 60, 0, toggleH),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "FLY: OFF",
        TextColor3 = THEME.muted,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)

    local swTrack = new("Frame", {
        Name = "FlySwitch",
        Size = UDim2.fromOffset(46, 26),
        Position = UDim2.new(1, -pad - 46, 0, y + toggleH / 2 - 13),
        BackgroundColor3 = THEME.track,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 22,
    }, panel)
    corner(swTrack, 13)
    local swKnob = new("Frame", {
        Name = "Knob",
        Size = UDim2.fromOffset(20, 20),
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 3, 0.5, 0),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 23,
    }, swTrack)
    corner(swKnob, 10)

    swTrack.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            toggleFly()
        end
    end)

    y += toggleH + gap

    -- Speed slider
    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2 - 50, 0, 16),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "KECEPATAN",
        TextColor3 = THEME.muted,
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)

    local speedValue = new("TextLabel", {
        Size = UDim2.new(0, 50, 0, 16),
        Position = UDim2.new(1, -pad - 50, 0, y),
        BackgroundTransparency = 1,
        Text = tostring(Fly.speed),
        TextColor3 = THEME.text,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 22,
    }, panel)

    local trackBar = new("Frame", {
        Name = "Track",
        Size = UDim2.new(1, -pad * 2, 0, 8),
        Position = UDim2.fromOffset(pad, y + 22),
        BackgroundColor3 = THEME.track,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 22,
    }, panel)
    corner(trackBar, 4)

    local fill = new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = THEME.accent,
        BorderSizePixel = 0,
        ZIndex = 23,
    }, trackBar)
    corner(fill, 4)

    local knob = new("Frame", {
        Size = UDim2.fromOffset(16, 16),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 24,
    }, trackBar)
    corner(knob, 8)

    local function setSpeed(v)
        Fly.speed = math.clamp(math.floor(v + 0.5), CONFIG.MinSpeed, CONFIG.MaxSpeed)
        local rel = (Fly.speed - CONFIG.MinSpeed) / (CONFIG.MaxSpeed - CONFIG.MinSpeed)
        fill.Size = UDim2.new(rel, 0, 1, 0)
        knob.Position = UDim2.new(rel, 0, 0.5, 0)
        speedValue.Text = tostring(Fly.speed)
    end

    local function setSpeedFromX(x)
        local rel = math.clamp((x - trackBar.AbsolutePosition.X) / math.max(trackBar.AbsoluteSize.X, 1), 0, 1)
        setSpeed(CONFIG.MinSpeed + rel * (CONFIG.MaxSpeed - CONFIG.MinSpeed))
    end

    local sliderDrag = false
    trackBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            sliderDrag = true
            setSpeedFromX(input.Position.X)
        end
    end)
    track(UserInputService.InputChanged:Connect(function(input)
        if not sliderDrag then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            setSpeedFromX(input.Position.X)
        end
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            sliderDrag = false
        end
    end))

    setSpeed(Fly.speed)

    y += sliderH + gap

    -- Tombol NAIK / TURUN (tekan tahan)
    local btnW = (panelW - pad * 2 - 8) / 2

    local function makeHoldButton(text, xOffset, field, color)
        local btn = new("TextButton", {
            Size = UDim2.fromOffset(btnW, buttonH),
            Position = UDim2.fromOffset(pad + xOffset, y),
            BackgroundColor3 = color,
            Text = text,
            TextColor3 = THEME.text,
            Font = Enum.Font.GothamBold,
            TextSize = 11,
            AutoButtonColor = false,
            ZIndex = 22,
        }, panel)
        corner(btn, 8)

        local function press(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                Fly[field] = true
                btn.BackgroundColor3 = THEME.accent
            end
        end
        local function release(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                Fly[field] = false
                btn.BackgroundColor3 = color
            end
        end

        btn.InputBegan:Connect(press)
        btn.InputEnded:Connect(release)
        btn.MouseLeave:Connect(function()
            Fly[field] = false
            btn.BackgroundColor3 = color
        end)
        return btn
    end

    makeHoldButton("NAIK", 0, "touchUp", THEME.panel)
    makeHoldButton("TURUN", btnW + 8, "touchDown", THEME.panel)

    y += buttonH + gap

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, hintH),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "PC: WASD ikut kamera + Space/Ctrl   |   HP: joystick ikut kamera",
        TextColor3 = THEME.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)

    -- Simpan referensi UI
    UI.panel = panel
    UI.swTrack = swTrack
    UI.swKnob = swKnob
    UI.fab = fab

    -- FAB: geser (PC & HP), tap = buka/tutup panel
    local fabDrag = false
    local fabMoved = false
    local fabStart, fabStartPos

    fab.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            fabDrag = true
            fabMoved = false
            fabStart = input.Position
            fabStartPos = fab.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    fabDrag = false
                end
            end)
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not fabDrag then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local d = input.Position - fabStart
            if math.abs(d.X) > 6 or math.abs(d.Y) > 6 then
                fabMoved = true
            end
            local nx = math.clamp(fabStartPos.X.Offset + d.X, -vp.X + 52, 0)
            local ny = math.clamp(fabStartPos.Y.Offset + d.Y, 0, vp.Y - 52)
            fab.Position = UDim2.new(fabStartPos.X.Scale, nx, fabStartPos.Y.Scale, ny)
        end
    end)

    fab.MouseButton1Click:Connect(function()
        if fabMoved then
            fabMoved = false
            return
        end
        panel.Visible = not panel.Visible
    end)

    -- Drag panel (mouse + sentuh)
    local dragging = false
    local dragStart, startPos
    local function beginDrag(input)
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
    end
    header.InputBegan:Connect(beginDrag)

    track(UserInputService.InputChanged:Connect(function(input)
        if not dragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local d = input.Position - dragStart
            local size = panel.AbsoluteSize
            local halfW, halfH = size.X / 2, size.Y / 2
            local limitX = math.max(vp.X / 2 - halfW, 0)
            local limitY = math.max(vp.Y / 2 - halfH, 0)
            local ox = math.clamp(startPos.X.Offset + d.X, -limitX, limitX)
            local oy = math.clamp(startPos.Y.Offset + d.Y, -limitY, limitY)
            panel.Position = UDim2.new(0.5, ox, 0.5, oy)
        end
    end))

    return gui
end

-- ============================================================
-- Start
-- ============================================================
-- Hapus GUI sisa run sebelumnya
local oldParent
do
    local ok, hui = pcall(function()
        if type(gethui) == "function" then
            return gethui()
        end
        return game:GetService("CoreGui")
    end)
    oldParent = (ok and hui) or (LP:FindFirstChild("PlayerGui"))
end
if oldParent then
    for _, name in ipairs({ "IPUYFly", "FlyHub" }) do
        local old = oldParent:FindFirstChild(name)
        if old then
            pcall(function()
                old:Destroy()
            end)
        end
    end
end

Fly.gui = buildGUI()
refreshUI()

-- Keybind
track(UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then
        return
    end
    if input.KeyCode == CONFIG.ToggleKey then
        toggleFly()
    end
end))

-- Respawn
track(LP.CharacterAdded:Connect(function()
    if Fly.on then
        stopFly()
    end
end))

-- Render loop
track(RunService.RenderStepped:Connect(updateFly))

-- Stop handler (dipanggil saat script di-reload)
genv.__FlyHubStop = function()
    Fly.on = false
    if Fly.bv then
        pcall(function()
            Fly.bv:Destroy()
        end)
        Fly.bv = nil
    end
    if Fly.bg then
        pcall(function()
            Fly.bg:Destroy()
        end)
        Fly.bg = nil
    end
    for _, conn in ipairs(Fly.conns) do
        pcall(function()
            conn:Disconnect()
        end)
    end
    Fly.conns = {}
    if Fly.gui then
        pcall(function()
            Fly.gui:Destroy()
        end)
        Fly.gui = nil
    end
    local char, hrp, hum = getChar()
    if hum and hum.Parent then
        pcall(function()
            hum.PlatformStand = false
            hum.AutoRotate = true
        end)
    end
end

genv.__FlyHub = Fly
