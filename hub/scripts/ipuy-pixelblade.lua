--[[
    ============================================================
    IPUY PIXEL BLADE - Frost Invasion Auto Farm
    ============================================================
    Event  : Giftsplosion (Winter Holiday 2026)
    Reward : Giftsplosion Badge + Candy Cane Pixel Blade (UGC)

    Cara kerja:
      - Cari musuh terdekat: Humanoid (fase liberation / sisa musuh)
        dan Root di workspace.swarm_visuals (fase wave).
      - Orbit serang: keliling target di radius aman sambil menekan
        serang, melebar kalau HP di bawah 55%.
      - Auto pilih banner run (banner_intents.pick_banner) dan auto
        vote upgrade pohon (network raid_tree_vote_pick).
      - Bertahan sampai wave 5 selesai -> badge Giftsplosion keluar.

    Catatan:
      - Jalankan DI DALAM raid FrostInvasion (teleporter pad 7 /
        pad Frost Invasion), setelah karakter spawn.
      - Semua duty butuh executor dengan require module game.
      - Tombol STOP menghentikan serangan dan gerak.
    ============================================================
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LP = Players.LocalPlayer

local CONFIG = {
    AttackInterval = 0.25,
    AttackHold = 0.09,
    OrbitRadius = 6.5,
    OrbitRadiusHurt = 11,
    OrbitTangent = 3,
    MaxEngageDist = 32,
    OrbitFlipSeconds = 2.5,
    HurtThreshold = 0.55,
    VoteRetrySeconds = 3,
    BannerRetrySeconds = 2,
}

local function tryRequire(path)
    local ok, mod = pcall(require, path)
    if ok then
        return mod
    end
    return nil
end

local Src = ReplicatedStorage:FindFirstChild("src")
local Input = Src and tryRequire(Src.client.user_input)
local Intents = Src and tryRequire(Src.client.banner_intents)

local voteRemote = nil
local remoteFolder = ReplicatedStorage:FindFirstChild("_network_remotes")
if remoteFolder then
    voteRemote = remoteFolder:FindFirstChild("raid_tree_vote_pick")
end

local state = {
    running = false,
    autoBanner = true,
    autoVote = true,
    status = "Idle",
    wave = "WAVE -",
    session = 0,
    lastAtk = 0,
    lastVote = 0,
    lastBanner = 0,
    orbit = 1,
    lastOrbitFlip = 0,
}

local TOKEN = {}
if getgenv then
    getgenv().__IPUY_PIXELBLADE_TOKEN = TOKEN
end

local function isCurrent()
    if getgenv and getgenv().__IPUY_PIXELBLADE_TOKEN ~= TOKEN then
        state.running = false
        return false
    end
    return true
end

local function getCharacter()
    local char = LP.Character
    if not char then
        return nil, nil, nil
    end
    return char, char:FindFirstChildOfClass("Humanoid"), char:FindFirstChild("HumanoidRootPart")
end

local function findEnemy(hrp)
    local best, bestDist = nil, 1e9
    for _, model in ipairs(workspace:GetChildren()) do
        if not Players:FindFirstChild(model.Name) then
            local hum = model:FindFirstChild("Humanoid")
            local root = model:FindFirstChild("HumanoidRootPart")
            if hum and root and hum.Health > 0 and root.Position.Y < 5000 then
                local dist = (root.Position - hrp.Position).Magnitude
                if dist < bestDist then
                    bestDist = dist
                    best = root
                end
            end
        end
    end
    local swarm = workspace:FindFirstChild("swarm_visuals")
    if swarm then
        for _, unit in ipairs(swarm:GetChildren()) do
            local root = unit:FindFirstChild("Root")
            if root and root.Position.Y < 5000 then
                local dist = (root.Position - hrp.Position).Magnitude
                if dist < bestDist then
                    bestDist = dist
                    best = root
                end
            end
        end
    end
    return best, bestDist
end

local function scanGui(pg)
    local waveText = nil
    local bannerText = nil
    local bannerCard1 = nil
    local votePrompt = false
    for _, d in ipairs(pg:GetDescendants()) do
        if d:IsA("TextLabel") and d.Visible and d.Text ~= "" then
            local t = d.Text:gsub("<[^>]->", "")
            if not waveText and #t < 70 and t:find("WAVE") then
                waveText = t
            end
            if #t < 70 and (t:find("UPGRADE THE TREE") or t:find("PICK AN UPGRADE")) then
                votePrompt = true
            end
        end
    end
    local bp = pg:FindFirstChild("banner_picker")
    if bp then
        for _, d in ipairs(bp:GetDescendants()) do
            if d:IsA("TextLabel") and d.Visible and d.Text ~= "" then
                local t = d.Text:gsub("<[^>]->", "")
                if t:find("CHOOSE ONE BANNER") then
                    bannerText = t
                end
                if not votePrompt and (t:find("UPGRADE THE TREE") or t:find("PICK AN UPGRADE")) then
                    votePrompt = true
                end
            end
        end
        local card1 = bp:FindFirstChild("card1", true)
        local nm = card1 and card1:FindFirstChild("name", true)
        if nm then
            bannerCard1 = nm.Text
        end
    end
    return waveText, bannerText, bannerCard1, votePrompt
end

local function pickBannerForName(name)
    local up = string.upper(name or "")
    if up:find("CRITICAL") then
        return "CriticalBoost"
    elseif up:find("ELEMENT CIRCLE") then
        return "ElementCircle"
    elseif up:find("WEAPON RANGE") then
        return "WeaponRange"
    elseif up:find("HEALTH") then
        return "HealthBoost"
    elseif up:find("LIFE STEAL") then
        return "LifeSteal"
    elseif up:find("FLAME ELEMENT") then
        return "FlameElement"
    elseif up:find("FROST ELEMENT") then
        return "FrostElement"
    elseif up:find("POISON ELEMENT") then
        return "PoisonElement"
    elseif up:find("AGILITY") then
        return "Agility"
    elseif up:find("STAMINA") then
        return "Stamina"
    elseif up:find("RECOVERY") then
        return "Recovery"
    elseif up:find("RAGE SPIRITS") then
        return "RageSpirits"
    elseif up:find("THORNS") then
        return "Thorns"
    end
    return "SpiritCapacity"
end

local function runLoop(session)
    while state.running and isCurrent() and state.session == session do
        local char, hum, hrp = getCharacter()
        if not char or not hum or not hrp or hum.Health <= 0 then
            state.status = "Menunggu karakter / respawn..."
            task.wait(0.3)
        else
            local pg = LP:FindFirstChild("PlayerGui")
            if pg then
                local waveText, bannerText, bannerName, votePrompt = scanGui(pg)
                if waveText then
                    state.wave = waveText
                end
                if state.autoVote and votePrompt and os.clock() - state.lastVote > CONFIG.VoteRetrySeconds then
                    state.lastVote = os.clock()
                    if voteRemote then
                        pcall(function()
                            voteRemote:FireServer(1)
                        end)
                    end
                elseif state.autoBanner and bannerText and Intents and os.clock() - state.lastBanner > CONFIG.BannerRetrySeconds then
                    state.lastBanner = os.clock()
                    local pick = pickBannerForName(bannerName)
                    pcall(function()
                        Intents.pick_banner:Fire(pick)
                    end)
                end
            end

            local target, dist = findEnemy(hrp)
            if target then
                local zp = target.Position
                local away = zp - hrp.Position
                away = Vector3.new(away.X, 0, away.Z)
                if away.Magnitude < 0.01 then
                    away = Vector3.new(1, 0, 0)
                end
                local dirUnit = away.Unit
                local hpFrac = hum.Health / math.max(hum.MaxHealth, 1)
                local radius = CONFIG.OrbitRadius
                if hpFrac < CONFIG.HurtThreshold then
                    radius = CONFIG.OrbitRadiusHurt
                end
                local tangent = Vector3.new(-dirUnit.Z, 0, dirUnit.X) * state.orbit
                local desired = zp - dirUnit * radius + tangent * CONFIG.OrbitTangent
                if dist < CONFIG.MaxEngageDist then
                    local newPos = hrp.Position:Lerp(Vector3.new(desired.X, hrp.Position.Y, desired.Z), 0.5)
                    hrp.CFrame = CFrame.lookAt(newPos, zp)
                end
                if os.clock() - state.lastOrbitFlip > CONFIG.OrbitFlipSeconds then
                    state.lastOrbitFlip = os.clock()
                    state.orbit = -state.orbit
                end
                if os.clock() - state.lastAtk > CONFIG.AttackInterval then
                    state.lastAtk = os.clock()
                    if Input then
                        Input.set_attack_held(true)
                        task.delay(CONFIG.AttackHold, function()
                            if Input then
                                Input.set_attack_held(false)
                            end
                        end)
                    end
                end
                state.status = hpFrac < CONFIG.HurtThreshold and "HP rendah - mundur & serang" or "Serang musuh terdekat"
            else
                state.status = "Menunggu musuh..."
            end
        end
        task.wait(0.06)
    end
end

local function start()
    if state.running then
        return
    end
    if not Input then
        state.status = "Modul user_input game tidak bisa di-require."
        return
    end
    state.running = true
    state.session = state.session + 1
    state.status = "Mulai..."
    local session = state.session
    task.spawn(function()
        runLoop(session)
    end)
end

local function stop()
    state.running = false
    state.session = state.session + 1
    state.status = "Berhenti"
    if Input then
        pcall(function()
            Input.set_attack_held(false)
        end)
    end
end

-- GUI
local COLORS = {
    Pink = Color3.fromRGB(255, 92, 170),
    Yellow = Color3.fromRGB(255, 209, 46),
    Dark = Color3.fromRGB(24, 18, 30),
    Panel = Color3.fromRGB(38, 27, 48),
    Text = Color3.fromRGB(255, 245, 250),
    Muted = Color3.fromRGB(196, 178, 208),
    Green = Color3.fromRGB(108, 255, 92),
}

local oldGui = LP.PlayerGui:FindFirstChild("IPUY_PixelBlade")
if oldGui then
    oldGui:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "IPUY_PixelBlade"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = LP.PlayerGui

local frame = Instance.new("Frame")
frame.Name = "Main"
frame.Size = UDim2.fromOffset(340, 200)
frame.Position = UDim2.new(0, 28, 0.5, -100)
frame.BackgroundColor3 = COLORS.Dark
frame.BorderSizePixel = 0
frame.Active = true
frame.Draggable = true
frame.Parent = gui

local stroke = Instance.new("UIStroke")
stroke.Color = COLORS.Pink
stroke.Thickness = 2
stroke.Parent = frame

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = frame

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 46)
header.BackgroundColor3 = COLORS.Panel
header.BorderSizePixel = 0
header.Parent = frame

local headerCorner = Instance.new("UICorner")
headerCorner.CornerRadius = UDim.new(0, 12)
headerCorner.Parent = header

local headerFix = Instance.new("Frame")
headerFix.Size = UDim2.new(1, 0, 0, 14)
headerFix.Position = UDim2.new(0, 0, 1, -14)
headerFix.BackgroundColor3 = COLORS.Panel
headerFix.BorderSizePixel = 0
headerFix.Parent = header

local title = Instance.new("TextLabel")
title.Text = "IPUY  PIXEL BLADE"
title.Font = Enum.Font.GothamBlack
title.TextSize = 16
title.TextColor3 = COLORS.Yellow
title.BackgroundTransparency = 1
title.TextXAlignment = Enum.TextXAlignment.Left
title.Position = UDim2.new(0, 16, 0, 0)
title.Size = UDim2.new(1, -90, 1, 0)
title.Parent = header

local sub = Instance.new("TextLabel")
sub.Text = "Frost Invasion Auto Farm  •  Pixel Blade"
sub.Font = Enum.Font.Gotham
sub.TextSize = 11
sub.TextColor3 = COLORS.Muted
sub.BackgroundTransparency = 1
sub.TextXAlignment = Enum.TextXAlignment.Left
sub.Position = UDim2.new(0, 16, 0, 25)
sub.Size = UDim2.new(1, -90, 0, 16)
sub.Parent = header

local close = Instance.new("TextButton")
close.Text = "×"
close.Font = Enum.Font.GothamBold
close.TextSize = 22
close.TextColor3 = COLORS.Muted
close.BackgroundTransparency = 1
close.Position = UDim2.new(1, -42, 0, 6)
close.Size = UDim2.fromOffset(32, 32)
close.Parent = header

local waveLabel = Instance.new("TextLabel")
waveLabel.Text = "WAVE -"
waveLabel.Font = Enum.Font.GothamBold
waveLabel.TextSize = 24
waveLabel.TextColor3 = COLORS.Pink
waveLabel.BackgroundTransparency = 1
waveLabel.Position = UDim2.new(0, 16, 0, 58)
waveLabel.Size = UDim2.new(1, -32, 0, 32)
waveLabel.TextXAlignment = Enum.TextXAlignment.Left
waveLabel.Parent = frame

local status = Instance.new("TextLabel")
status.Text = "Idle"
status.Font = Enum.Font.Gotham
status.TextSize = 12
status.TextColor3 = COLORS.Muted
status.BackgroundTransparency = 1
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextWrapped = true
status.Position = UDim2.new(0, 16, 0, 92)
status.Size = UDim2.new(1, -32, 0, 28)
status.Parent = frame

local toggle = Instance.new("TextButton")
toggle.Text = "MULAI"
toggle.Font = Enum.Font.GothamBlack
toggle.TextSize = 14
toggle.TextColor3 = COLORS.Dark
toggle.BackgroundColor3 = COLORS.Yellow
toggle.Position = UDim2.new(0, 16, 1, -50)
toggle.Size = UDim2.new(0.34, -20, 0, 36)
toggle.AutoButtonColor = false
toggle.Parent = frame

local toggleCorner = Instance.new("UICorner")
toggleCorner.CornerRadius = UDim.new(0, 9)
toggleCorner.Parent = toggle

local bannerBtn = Instance.new("TextButton")
bannerBtn.Text = "Banner: ON"
bannerBtn.Font = Enum.Font.GothamBold
bannerBtn.TextSize = 11
bannerBtn.TextColor3 = COLORS.Green
bannerBtn.BackgroundColor3 = COLORS.Panel
bannerBtn.Position = UDim2.new(0.34, 0, 1, -50)
bannerBtn.Size = UDim2.new(0.33, -12, 0, 36)
bannerBtn.AutoButtonColor = false
bannerBtn.Parent = frame

local bannerCorner = Instance.new("UICorner")
bannerCorner.CornerRadius = UDim.new(0, 9)
bannerCorner.Parent = bannerBtn

local voteBtn = Instance.new("TextButton")
voteBtn.Text = "Vote: ON"
voteBtn.Font = Enum.Font.GothamBold
voteBtn.TextSize = 11
voteBtn.TextColor3 = COLORS.Green
voteBtn.BackgroundColor3 = COLORS.Panel
voteBtn.Position = UDim2.new(0.67, 0, 1, -50)
voteBtn.Size = UDim2.new(0.33, -16, 0, 36)
voteBtn.AutoButtonColor = false
voteBtn.Parent = frame

local voteCorner = Instance.new("UICorner")
voteCorner.CornerRadius = UDim.new(0, 9)
voteCorner.Parent = voteBtn

toggle.MouseButton1Click:Connect(function()
    if state.running then
        stop()
    else
        start()
    end
end)

bannerBtn.MouseButton1Click:Connect(function()
    state.autoBanner = not state.autoBanner
    bannerBtn.Text = state.autoBanner and "Banner: ON" or "Banner: OFF"
    bannerBtn.TextColor3 = state.autoBanner and COLORS.Green or COLORS.Muted
end)

voteBtn.MouseButton1Click:Connect(function()
    state.autoVote = not state.autoVote
    voteBtn.Text = state.autoVote and "Vote: ON" or "Vote: OFF"
    voteBtn.TextColor3 = state.autoVote and COLORS.Green or COLORS.Muted
end)

close.MouseButton1Click:Connect(function()
    stop()
    gui:Destroy()
end)

task.spawn(function()
    while gui.Parent do
        waveLabel.Text = state.wave
        status.Text = state.status
        if state.running then
            toggle.Text = "STOP"
            toggle.BackgroundColor3 = COLORS.Pink
            toggle.TextColor3 = COLORS.Text
        else
            toggle.Text = "MULAI"
            toggle.BackgroundColor3 = COLORS.Yellow
            toggle.TextColor3 = COLORS.Dark
        end
        task.wait(0.2)
    end
end)

state.status = "Siap. Tekan MULAI di dalam raid FrostInvasion."
