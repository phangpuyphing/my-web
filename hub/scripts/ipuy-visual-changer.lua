--!nocheck
--[[
    ============================================================
    IPUY VISUAL CHANGER - ubah tampilan karakter (client-side)
    ============================================================
    Fitur:
      - Copy Avatar (ambil tampilan player lain)
      - Korblox (kaki kanan)
      - Fiery Horns of the Netherworld
      - 8-Bit Royal Crown
      - Headless (kepala dihilangkan)
      - Headless Deathwalker (hood + mata neon)

    Semua visual dibuat di client (instance lokal + LocalTransparencyModifier),
    jadi hanya terlihat oleh kamu sendiri.
    ============================================================
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local LP = Players.LocalPlayer

local ASSETS = {
    KorbloxLeg = 139607718,
    Horns = 215718515,
    Crown = 10159600649,
    DeathwalkerHead = 99223542650102,
}

local CONFIG = {
    ToggleKey = Enum.KeyCode.RightShift,
}

local genv = (type(getgenv) == "function" and getgenv()) or _G
if genv.__VisualStop then
    pcall(genv.__VisualStop)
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
    danger = Color3.fromRGB(255, 110, 110),
}

local S = {
    korblox = false,
    horns = false,
    crown = false,
    headless = false,
    deathwalker = false,
}

local added = {}          -- { obj = Instance, group = "korblox" | ... }
local hidden = {}         -- [BasePart] = group
local hideOwnAcc = false  -- sembunyikan accessory sendiri selama copy avatar
local hideSelf = false    -- sembunyikan seluruh karakter saat clone avatar aktif
local hideConn = nil
local cloneModel = nil    -- model clone avatar yang aktif
local suppressed = {}     -- efek kita yang dimatikan saat clone aktif
local suppressedSet = {}
local ui = {}
local notify = function() end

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

local function char()
    local c = LP.Character
    if c and c.Parent then
        return c
    end
    return nil
end

-- karakter yang sedang tampil (clone avatar kalau ada, kalau tidak karakter asli)
local function bodyChar()
    if cloneModel and cloneModel.Parent then
        return cloneModel
    end
    return char()
end

local function headPart()
    local c = char()
    return c and c:FindFirstChild("Head")
end

-- ============================================================
-- Hide / show (client-side saja)
-- LocalTransparencyModifier di-reset engine tiap frame,
-- jadi diset ulang lewat RenderStepped.
-- ============================================================
local function refreshHide()
    for part in pairs(hidden) do
        if part and part.Parent then
            part.LocalTransparencyModifier = 1
        end
    end
    if hideOwnAcc then
        local c = char()
        if c then
            for _, o in ipairs(c:GetDescendants()) do
                if o:IsA("Accessory") or o:IsA("Hat") then
                    local h = o:FindFirstChild("Handle")
                    if h and h:IsA("BasePart") then
                        h.LocalTransparencyModifier = 1
                    end
                end
            end
        end
    end
    if hideSelf then
        local c = char()
        if c then
            for _, p in ipairs(c:GetDescendants()) do
                if p:IsA("BasePart") then
                    p.LocalTransparencyModifier = 1
                end
                -- matikan efek accessory kita (particle, light, beam, trail, fire, smoke)
                if p:IsA("ParticleEmitter") or p:IsA("Light") or p:IsA("Beam")
                    or p:IsA("Trail") or p:IsA("Fire") or p:IsA("Smoke") or p:IsA("Sparkles") then
                    if p.Enabled then
                        if not suppressedSet[p] then
                            suppressedSet[p] = true
                            table.insert(suppressed, p)
                        end
                        p.Enabled = false
                    end
                end
            end
        end
    end
end

local function ensureHideLoop()
    if hideConn then
        return
    end
    hideConn = RunService.RenderStepped:Connect(refreshHide)
end

local function hidePart(part, group)
    if not part then
        return
    end
    hidden[part] = group
    ensureHideLoop()
    refreshHide()
end

local function unhideGroup(group)
    for part, g in pairs(hidden) do
        if g == group then
            if part and part.Parent then
                pcall(function()
                    part.LocalTransparencyModifier = 0
                end)
            end
            hidden[part] = nil
        end
    end
    if next(hidden) == nil and hideConn then
        hideConn:Disconnect()
        hideConn = nil
    end
end

-- ============================================================
-- Grup instance visual
-- ============================================================
local function track(obj, group)
    table.insert(added, { obj = obj, group = group })
end

local function removeGroup(group)
    for i = #added, 1, -1 do
        if added[i].group == group then
            pcall(function()
                added[i].obj:Destroy()
            end)
            table.remove(added, i)
        end
    end
end

local function clearAllGroups()
    for i = #added, 1, -1 do
        pcall(function()
            added[i].obj:Destroy()
        end)
    end
    added = {}
end

-- ============================================================
-- Asset loader + accessory
-- ============================================================
local function loadAsset(id)
    local ok, objs = pcall(function()
        return game:GetObjects("rbxassetid://" .. tostring(id))
    end)
    if not ok or type(objs) ~= "table" or not objs[1] then
        return nil
    end
    return objs[1]
end

local function findAttachment(part, name)
    for _, c in ipairs(part:GetChildren()) do
        if c:IsA("Attachment") and c.Name == name then
            return c
        end
    end
    return nil
end

local function findPartWithAttachment(character, name)
    for _, c in ipairs(character:GetChildren()) do
        if c:IsA("BasePart") then
            local att = findAttachment(c, name)
            if att then
                return c, att
            end
        end
    end
    return nil
end

local function attachAccessory(assetId, label, group)
    local c = bodyChar()
    if not c then
        return false
    end

    local asset = loadAsset(assetId)
    if not asset then
        return false
    end

    local handle = asset:FindFirstChild("Handle") or asset
    if not handle or not handle:IsA("BasePart") then
        pcall(function()
            asset:Destroy()
        end)
        return false
    end

    local clone = handle:Clone()
    clone.Name = label or clone.Name
    clone.Anchored = false
    clone.CanCollide = false
    clone.CanQuery = false
    clone.CanTouch = false
    clone.Massless = true

    local attached = false
    for _, att in ipairs(clone:GetChildren()) do
        if att:IsA("Attachment") then
            local part, targetAtt = findPartWithAttachment(c, att.Name)
            if part and targetAtt then
                local w = Instance.new("Weld")
                w.Part0 = part
                w.Part1 = clone
                w.C0 = targetAtt.CFrame
                w.C1 = att.CFrame
                w.Parent = clone
                clone.Parent = c
                attached = true
                break
            end
        end
    end

    pcall(function()
        asset:Destroy()
    end)

    if attached then
        track(clone, group)
    end
    return attached
end

-- ============================================================
-- Fitur
-- ============================================================
local refreshToggles = function() end

local function applyKorblox()
    local c = bodyChar()
    if not c then
        return
    end

    local folder = loadAsset(ASSETS.KorbloxLeg)
    if not folder then
        return
    end

    local byName = {}
    for _, p in ipairs(folder:GetChildren()) do
        if p:IsA("BasePart") then
            byName[p.Name] = p
        end
    end

    local hum = c:FindFirstChildOfClass("Humanoid")
    local r15 = hum and hum.RigType == Enum.HumanoidRigType.R15

    local targets
    if r15 then
        targets = { "RightUpperLeg", "RightLowerLeg", "RightFoot" }
    else
        targets = { "Right Leg" }
    end

    for _, name in ipairs(targets) do
        local original = c:FindFirstChild(name)
        local source = byName[name] or byName.RightUpperLeg
        if original and original:IsA("BasePart") and source then
            local clone = source:Clone()
            clone.Name = "Korblox" .. name
            clone.CFrame = original.CFrame
            clone.Anchored = false
            clone.CanCollide = false
            clone.CanQuery = false
            clone.CanTouch = false
            clone.Massless = true
            clone.Parent = c

            local w = Instance.new("Weld")
            w.Part0 = original
            w.Part1 = clone
            w.Parent = clone

            track(clone, "korblox")
            hidePart(original, "korblox")
        end
    end

    pcall(function()
        folder:Destroy()
    end)
end

local function syncHead()
    local c = bodyChar()
    local h = c and c:FindFirstChild("Head")
    if not h then
        return
    end
    if S.headless then
        hidePart(h, "head")
    else
        unhideGroup("head")
    end
end

local dwHeadRestore = nil

local function applyDeathwalker()
    local c = bodyChar()
    if not c then
        return
    end
    local h = c:FindFirstChild("Head")
    if not h then
        return
    end

    -- ganti mesh kepala pakai Korblox Deathwalker Head
    local headAsset = loadAsset(ASSETS.DeathwalkerHead)
    if headAsset then
        local mesh = nil
        if headAsset:IsA("SpecialMesh") or headAsset:IsA("MeshPart") then
            mesh = headAsset.MeshId
        end
        if mesh and h:IsA("MeshPart") then
            if not dwHeadRestore then
                dwHeadRestore = { part = h, mesh = h.MeshId, tex = h.TextureID }
            end
            pcall(function()
                h.MeshId = mesh
            end)
        end
        pcall(function()
            headAsset:Destroy()
        end)
    end

    -- hanya mata api (tanpa hood/jubah)
    local sx, sy, sz = h.Size.X, h.Size.Y, h.Size.Z
    for _, x in ipairs({ -0.13 * sx, 0.13 * sx }) do
        local eye = Instance.new("Part")
        eye.Name = "IPUYDWEye"
        eye.Shape = Enum.PartType.Ball
        eye.Size = Vector3.new(0.13, 0.28, 0.08)
        eye.Color = Color3.fromRGB(215, 250, 255)
        eye.Transparency = 0.05
        eye.Material = Enum.Material.Neon
        eye.Anchored = false
        eye.CanCollide = false
        eye.CanQuery = false
        eye.CanTouch = false
        eye.Massless = true
        eye.Parent = c

        local w = Instance.new("Weld")
        w.Part0 = h
        w.Part1 = eye
        w.C0 = CFrame.new(x, 0.06 * sy, -0.46 * sz)
        w.Parent = eye

        local light = Instance.new("PointLight")
        light.Color = Color3.fromRGB(140, 240, 255)
        light.Range = 7
        light.Brightness = 2.2
        light.Parent = eye

        -- inti api (putih-cyan terang)
        local core = Instance.new("ParticleEmitter")
        core.Texture = "rbxasset://textures/particles/fire_main.dds"
        core.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(235, 255, 255)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 225, 255)),
        })
        core.LightEmission = 1
        core.LightInfluence = 0
        core.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.13),
            NumberSequenceKeypoint.new(1, 0.02),
        })
        core.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.1),
            NumberSequenceKeypoint.new(1, 1),
        })
        core.Lifetime = NumberRange.new(0.18, 0.3)
        core.Rate = 34
        core.Speed = NumberRange.new(0.5, 1.1)
        core.SpreadAngle = Vector2.new(4, 4)
        core.Acceleration = Vector3.new(0, 4, 0)
        core.EmissionDirection = Enum.NormalId.Top
        core.Parent = eye

        -- lapisan glow luar
        local glow = Instance.new("ParticleEmitter")
        glow.Texture = "rbxasset://textures/particles/fire_main.dds"
        glow.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(120, 235, 255)),
            ColorSequenceKeypoint.new(0.5, Color3.fromRGB(60, 190, 255)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(20, 70, 170)),
        })
        glow.LightEmission = 1
        glow.LightInfluence = 0
        glow.Size = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.26),
            NumberSequenceKeypoint.new(1, 0.04),
        })
        glow.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.35),
            NumberSequenceKeypoint.new(1, 1),
        })
        glow.Lifetime = NumberRange.new(0.3, 0.5)
        glow.Rate = 20
        glow.Speed = NumberRange.new(0.7, 1.5)
        glow.SpreadAngle = Vector2.new(8, 8)
        glow.Acceleration = Vector3.new(0, 4, 0)
        glow.EmissionDirection = Enum.NormalId.Top
        glow.Parent = eye

        track(eye, "dw")
    end

    -- bloom biar mata makin nyala (client-side saja)
    local Lighting = game:GetService("Lighting")
    if not Lighting:FindFirstChild("IPUYDeathwalkerBloom") then
        local bloom = Instance.new("BloomEffect")
        bloom.Name = "IPUYDeathwalkerBloom"
        bloom.Intensity = 0.45
        bloom.Size = 14
        bloom.Threshold = 0.98
        bloom.Parent = Lighting
        track(bloom, "dw")
    end
end

local function setFeature(key, on)
    S[key] = on
    if key == "korblox" then
        removeGroup("korblox")
        unhideGroup("korblox")
        if on then
            task.spawn(applyKorblox)
        end
    elseif key == "horns" then
        removeGroup("horns")
        if on then
            task.spawn(function()
                if not attachAccessory(ASSETS.Horns, "IPUYHorns", "horns") then
                    notify("Gagal memuat Fiery Horns")
                end
            end)
        end
    elseif key == "crown" then
        removeGroup("crown")
        if on then
            task.spawn(function()
                if not attachAccessory(ASSETS.Crown, "IPUYCrown", "crown") then
                    notify("Gagal memuat 8-Bit Crown")
                end
            end)
        end
    elseif key == "headless" then
        syncHead()
    elseif key == "deathwalker" then
        removeGroup("dw")
        if not on and dwHeadRestore then
            pcall(function()
                dwHeadRestore.part.MeshId = dwHeadRestore.mesh
                dwHeadRestore.part.TextureID = dwHeadRestore.tex
            end)
            dwHeadRestore = nil
        end
        syncHead()
        if on then
            task.spawn(applyDeathwalker)
        end
    end
    refreshToggles()
end

-- ============================================================
-- Copy avatar
-- ============================================================
local copyRestore = {}

local function clearCopyRestore()
    for _, entry in ipairs(copyRestore) do
        pcall(function()
            if entry.kind == "shirt" then
                entry.obj.ShirtTemplate = entry.value
            elseif entry.kind == "pants" then
                entry.obj.PantsTemplate = entry.value
            elseif entry.kind == "decal" then
                entry.obj.Texture = entry.value
            elseif entry.kind == "color" then
                entry.obj.Color = entry.value
            elseif entry.kind == "mesh" then
                entry.obj.MeshId = entry.mesh
                entry.obj.TextureID = entry.tex
                if entry.size then
                    entry.obj.Size = entry.size
                end
            end
        end)
    end
    copyRestore = {}
end

local function copyOneAccessory(acc, myChar)
    local handle = acc:FindFirstChild("Handle")
    if not handle then
        return
    end
    for _, att in ipairs(handle:GetChildren()) do
        if att:IsA("Attachment") then
            local part, targetAtt = findPartWithAttachment(myChar, att.Name)
            if part and targetAtt then
                local clone = handle:Clone()
                clone.Anchored = false
                clone.CanCollide = false
                clone.CanQuery = false
                clone.CanTouch = false
                clone.Massless = true
                local w = Instance.new("Weld")
                w.Part0 = part
                w.Part1 = clone
                w.C0 = targetAtt.CFrame
                w.C1 = att.CFrame
                w.Parent = clone
                clone.Parent = myChar
                track(clone, "copy")
                return
            end
        end
    end
end

local function copyAppearanceFrom(tChar)
    local myChar = char()
    if not myChar or not tChar then
        notify("Karakter target tidak ada")
        return false
    end

    clearCopyRestore()
    removeGroup("copy")
    unhideGroup("ownacc")
    hideOwnAcc = true
    ensureHideLoop()

    -- sembunyikan accessory kita sendiri dulu (termasuk yang di dalam folder)
    for _, obj in ipairs(myChar:GetDescendants()) do
        if obj:IsA("Accessory") or obj:IsA("Hat") then
            local handle = obj:FindFirstChild("Handle")
            if handle and handle:IsA("BasePart") then
                hidePart(handle, "ownacc")
            end
        end
    end

    for _, obj in ipairs(tChar:GetChildren()) do
        if obj:IsA("Accessory") then
            copyOneAccessory(obj, myChar)
        end
    end

    -- wajah
    local tHead = tChar:FindFirstChild("Head")
    local mHead = myChar:FindFirstChild("Head")
    if tHead and mHead then
        local tFace = nil
        for _, d in ipairs(tHead:GetChildren()) do
            if d:IsA("Decal") and d.Name == "face" then
                tFace = d
                break
            end
        end
        local mine = mHead:FindFirstChild("face")
        if tFace then
            if mine and mine:IsA("Decal") then
                table.insert(copyRestore, { kind = "decal", obj = mine, value = mine.Texture })
                mine.Texture = tFace.Texture
            else
                local clone = tFace:Clone()
                clone.Name = "IPUYFace"
                clone.Parent = mHead
                track(clone, "copy")
            end
        elseif mine and mine:IsA("Decal") then
            table.insert(copyRestore, { kind = "decal", obj = mine, value = mine.Texture })
            mine.Texture = ""
        end
    end

    -- baju & celana
    for _, cls in ipairs({ "Shirt", "Pants" }) do
        local tItem = tChar:FindFirstChildOfClass(cls)
        if tItem then
            local prop = cls == "Shirt" and "ShirtTemplate" or "PantsTemplate"
            local mItem = myChar:FindFirstChildOfClass(cls)
            if mItem then
                table.insert(copyRestore, { kind = cls == "Shirt" and "shirt" or "pants", obj = mItem, value = mItem[prop] })
                mItem[prop] = tItem[prop]
            else
                local clone = tItem:Clone()
                clone.Name = "IPUY" .. cls
                clone.Parent = myChar
                track(clone, "copy")
            end
        else
            local mItem = myChar:FindFirstChildOfClass(cls)
            if mItem then
                local prop = cls == "Shirt" and "ShirtTemplate" or "PantsTemplate"
                table.insert(copyRestore, { kind = cls == "Shirt" and "shirt" or "pants", obj = mItem, value = mItem[prop] })
                pcall(function()
                    mItem[prop] = ""
                end)
            end
        end
    end

    -- warna badan
    for _, part in ipairs(myChar:GetChildren()) do
        if part:IsA("BasePart") then
            local tp = tChar:FindFirstChild(part.Name)
            if tp and tp:IsA("BasePart") then
                table.insert(copyRestore, { kind = "color", obj = part, value = part.Color })
                part.Color = tp.Color
            end
        end
    end

    -- mesh badan (tanpa ubah ukuran, biar sendi R15 tetap rapi)
    for _, part in ipairs(myChar:GetChildren()) do
        local tp = tChar:FindFirstChild(part.Name)
        if tp and part:IsA("MeshPart") and tp:IsA("MeshPart") then
            table.insert(copyRestore, {
                kind = "mesh",
                obj = part,
                mesh = part.MeshId,
                tex = part.TextureID,
            })
            pcall(function()
                part.MeshId = tp.MeshId
                part.TextureID = tp.TextureID
            end)
        end
    end

    -- skala tubuh
    local tHum = tChar:FindFirstChildOfClass("Humanoid")
    local mHum = myChar:FindFirstChildOfClass("Humanoid")
    if tHum and mHum then
        for _, k in ipairs({ "BodyHeightScale", "BodyWidthScale", "BodyDepthScale", "HeadScale", "BodyTypeScale", "ProportionScale" }) do
            pcall(function()
                mHum[k] = tHum[k]
            end)
        end
    end

    return true
end

local function copyAvatar(target)
    if not target or not target.Character then
        notify("Karakter target tidak ada")
        return
    end
    if copyAppearanceFrom(target.Character) then
        notify("Avatar " .. target.Name .. " disalin (visual)")
    end
end

local copied = {}
local cloneConn = nil
local cloneAnim = {}

local function clearClone()
    if cloneConn then
        cloneConn:Disconnect()
        cloneConn = nil
    end
    if cloneModel then
        pcall(function()
            cloneModel:Destroy()
        end)
        cloneModel = nil
    end
    cloneAnim = {}
    hideSelf = false
    for _, p in ipairs(suppressed) do
        pcall(function()
            p.Enabled = true
        end)
    end
    suppressed = {}
    suppressedSet = {}
    if dwHeadRestore then
        local part = dwHeadRestore.part
        if part and part.Parent then
            pcall(function()
                part.MeshId = dwHeadRestore.mesh
                part.TextureID = dwHeadRestore.tex
            end)
        end
        dwHeadRestore = nil
    end
end

local function copyByUsernameExact(name)
    local Players = game:GetService("Players")
    local myChar = char()
    local myHRP = myChar and myChar:FindFirstChild("HumanoidRootPart")
    if not myChar or not myHRP then
        notify("Karakter belum siap")
        return
    end

    local ok, uid = pcall(function()
        return Players:GetUserIdFromNameAsync(name)
    end)
    if not ok or not uid then
        notify("Username tidak ditemukan")
        return
    end

    local ok2, model = pcall(function()
        return Players:CreateHumanoidModelFromUserId(uid)
    end)
    if not ok2 or not model then
        notify("Gagal ambil avatar")
        return
    end

    clearClone()

    -- buang script/sound dari model
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("Sound") then
            d:Destroy()
        end
    end

    local chrp = model:FindFirstChild("HumanoidRootPart")
    local chum = model:FindFirstChildOfClass("Humanoid")
    if not chrp or not chum then
        model:Destroy()
        notify("Model avatar tidak lengkap")
        return
    end

    chum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
    chrp.Anchored = true
    chrp.CFrame = myHRP.CFrame

    -- jangan tabrakan dengan karakter asli (biar nggak kelempar/terbang)
    for _, p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") then
            p.CanCollide = false
            p.CanQuery = false
            p.CanTouch = false
            p.Massless = true
        end
    end
    chum.PlatformStand = true

    model.Name = "IPUYAvatar"
    model.Parent = workspace

    cloneModel = model
    hideSelf = true
    ensureHideLoop()

    -- animasi: kalau target ada di game, tiru track aslinya;
    -- kalau tidak, pakai deskripsi (fallback ke animasi default biar nggak freeze)
    local inGame = nil
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Name:lower() == name:lower() then
            inGame = p
        end
    end
    local srcHum = inGame and inGame.Character and inGame.Character:FindFirstChildOfClass("Humanoid")
    local srcAnimator = srcHum and srcHum:FindFirstChildOfClass("Animator")

    local desc = nil
    pcall(function()
        desc = Players:GetHumanoidDescriptionFromUserId(uid)
    end)
    local defaultAnims = {
        idle = 507766388,
        walk = 507777826,
        run = 507767714,
        jump = 507765000,
        fall = 507767968,
        climb = 507765644,
        swim = 507784897,
    }
    local animId = {
        idle = desc and desc.IdleAnimation or 0,
        walk = desc and desc.WalkAnimation or 0,
        run = desc and desc.RunAnimation or 0,
        jump = desc and desc.JumpAnimation or 0,
        fall = desc and desc.FallAnimation or 0,
        climb = desc and desc.ClimbAnimation or 0,
        swim = desc and desc.SwimAnimation or 0,
    }
    local cloneAnimator = chum:FindFirstChildOfClass("Animator")
    local stateTracks = {}
    local curTrack = nil
    local curKey = nil
    local captured = {}

    -- ambil Animation yang sudah ter-load dari target (kalau target ada di game)
    local function captureFromSource()
        if not srcAnimator then
            return
        end
        for _, t in ipairs(srcAnimator:GetPlayingAnimationTracks()) do
            local id = tonumber(tostring(t.Animation.AnimationId):match("(%d+)%s*$"))
            if id then
                for key, aid in pairs(animId) do
                    if aid == id then
                        captured[key] = t.Animation
                    end
                end
            end
        end
    end

    local function loadAnim(id, key)
        -- pakai Animation instance dari target dulu (pasti bisa load di game ini)
        local src = key and captured[key]
        if src and cloneAnimator then
            local okSrc, ts = pcall(function()
                return cloneAnimator:LoadAnimation(src)
            end)
            if okSrc and ts and ts.Length > 0 then
                return ts
            end
        end
        if not id or id == 0 or not cloneAnimator then
            return nil
        end
        local a = Instance.new("Animation")
        a.AnimationId = "rbxassetid://" .. tostring(id)
        local ok, t = pcall(function()
            return cloneAnimator:LoadAnimation(a)
        end)
        if ok and t and t.Length > 0 then
            return t
        end
        return nil
    end

    local function playState(key)
        if curKey == key then
            return
        end
        local t = nil
        local id = animId[key]
        if id and id ~= 0 then
            t = stateTracks[key]
            if not t then
                t = loadAnim(id, key)
                stateTracks[key] = t
            end
        end
        if not t then
            t = stateTracks["d_" .. key]
            if not t then
                t = loadAnim(defaultAnims[key])
                stateTracks["d_" .. key] = t
            end
        end
        if not t then
            return
        end
        curKey = key
        if curTrack and curTrack ~= t then
            curTrack:Stop(0.15)
        end
        if not t.IsPlaying then
            t:Play(0.15)
        end
        curTrack = t
    end

    local RunService = game:GetService("RunService")
    cloneConn = RunService.RenderStepped:Connect(function()
        local c = char()
        local hrp = c and c:FindFirstChild("HumanoidRootPart")
        local myHum = c and c:FindFirstChildOfClass("Humanoid")
        if not (hrp and cloneModel and cloneModel.Parent and chrp.Parent) then
            return
        end
        chrp.CFrame = hrp.CFrame

        -- Humanoid bisa balikin CanCollide, jadi dipaksa tiap frame
        for _, p in ipairs(cloneModel:GetDescendants()) do
            if p:IsA("BasePart") then
                p.CanCollide = false
                p.CanQuery = false
                p.CanTouch = false
            end
        end

        if myHum and cloneAnimator then
            captureFromSource()
            local st = myHum:GetState()
            local vel = hrp.AssemblyLinearVelocity
            local horiz = Vector3.new(vel.X, 0, vel.Z).Magnitude
            local key = "idle"
            if st == Enum.HumanoidStateType.Jumping then
                key = "jump"
            elseif st == Enum.HumanoidStateType.Freefall then
                key = "fall"
            elseif st == Enum.HumanoidStateType.Climbing then
                key = "climb"
            elseif st == Enum.HumanoidStateType.Swimming then
                key = "swim"
            elseif horiz > 12 then
                key = "run"
            elseif horiz > 0.5 then
                key = "walk"
            end
            playState(key)
        end
    end)

    notify("Avatar " .. name .. " dicopy (visual)")

    -- fitur yang lagi ON dipasang ke clone
    for _, key in ipairs({ "korblox", "horns", "crown", "headless", "deathwalker" }) do
        if S[key] then
            setFeature(key, true)
        end
    end
end

local function copyByUsername(name)
    name = tostring(name or ""):match("^%s*(.-)%s*$")
    if name == "" then
        notify("Username masih kosong")
        return
    end
    copyByUsernameExact(name)
end

-- ============================================================
-- Reset
-- ============================================================
local function resetAll()
    for k in pairs(S) do
        S[k] = false
    end
    hideOwnAcc = false
    unhideGroup("ownacc")
    if dwHeadRestore then
        pcall(function()
            dwHeadRestore.part.MeshId = dwHeadRestore.mesh
            dwHeadRestore.part.TextureID = dwHeadRestore.tex
        end)
        dwHeadRestore = nil
    end
    clearClone()
    hideSelf = false
    clearCopyRestore()
    clearAllGroups()
    for part in pairs(hidden) do
        if part and part.Parent then
            pcall(function()
                part.LocalTransparencyModifier = 0
            end)
        end
    end
    hidden = {}
    if hideConn then
        hideConn:Disconnect()
        hideConn = nil
    end
    -- pastikan semua part karakter kelihatan lagi
    local c = char()
    if c then
        for _, p in ipairs(c:GetDescendants()) do
            if p:IsA("BasePart") then
                pcall(function()
                    p.LocalTransparencyModifier = 0
                end)
            end
        end
    end
    refreshToggles()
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

function refreshToggles()
    for key, entry in pairs(ui) do
        if type(entry) == "table" and entry.track and S[key] ~= nil then
            setSwitch(entry.track, entry.knob, S[key])
        end
    end
end

local function makeToast(parent)
    local lbl = new("TextLabel", {
        Size = UDim2.new(1, -24, 0, 26),
        Position = UDim2.new(0, 12, 1, -34),
        BackgroundColor3 = C.panel2,
        Text = "",
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 10,
        Visible = false,
        ZIndex = 30,
    }, parent)
    corner(lbl, 7)
    return lbl
end

local function addToggle(parent, y, label, desc, key)
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        Position = UDim2.fromOffset(0, y),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 22,
    }, parent)

    new("TextLabel", {
        Size = UDim2.new(1, -70, 0, 18),
        Position = UDim2.fromOffset(0, 1),
        BackgroundTransparency = 1,
        Text = label,
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, row)

    new("TextLabel", {
        Size = UDim2.new(1, -70, 0, 14),
        Position = UDim2.fromOffset(0, 19),
        BackgroundTransparency = 1,
        Text = desc,
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 23,
    }, row)

    local sw = new("Frame", {
        Size = UDim2.fromOffset(46, 26),
        Position = UDim2.new(1, -46, 0.5, -13),
        BackgroundColor3 = C.track,
        BorderSizePixel = 0,
        Active = false,
        ZIndex = 23,
    }, row)
    corner(sw, 13)

    local knob = new("Frame", {
        Size = UDim2.fromOffset(20, 20),
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 3, 0.5, 0),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 24,
    }, sw)
    corner(knob, 10)

    -- satu handler di baris saja (switch ikut kena), biar tidak dobel toggle
    row.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            S[key] = not S[key]
            setSwitch(sw, knob, S[key])
            setFeature(key, S[key])
        end
    end)

    ui[key] = { track = sw, knob = knob }
    return row
end

local function buildGUI()
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local w = math.clamp(vp.X - 40, 270, 300)

    local gui = Instance.new("ScreenGui")
    gui.Name = "IPUYVisual"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 998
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
        Name = "OpenButton",
        Size = UDim2.fromOffset(44, 44),
        Position = UDim2.new(1, -110, 0, 12),
        BackgroundColor3 = C.accent2,
        Text = "V",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 18,
        AutoButtonColor = false,
        ZIndex = 50,
    }, gui)
    corner(fab, 22)

    local pad = 12
    local headerH = 40
    local rowH = 38
    local panelH = headerH + 8 + rowH * 5 + 10 + 16 + 18 + 30 + 6 + 14 + 22 + 26 + 8 + 16 + pad

    local panel = new("Frame", {
        Name = "Panel",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.fromOffset(w, panelH),
        BackgroundColor3 = C.bg,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 20,
    }, gui)
    corner(panel, 12)
    local stk = Instance.new("UIStroke")
    stk.Color = Color3.new(1, 1, 1)
    stk.Transparency = 0.88
    stk.Parent = panel

    local header = new("Frame", {
        Size = UDim2.new(1, 0, 0, headerH),
        BackgroundTransparency = 1,
        Active = true,
        ZIndex = 21,
    }, panel)

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2 - 30, 0, 18),
        Position = UDim2.fromOffset(pad, 4),
        BackgroundTransparency = 1,
        Text = "IPUY VISUAL CHANGER",
        TextColor3 = C.text,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2 - 30, 0, 12),
        Position = UDim2.fromOffset(pad, 22),
        BackgroundTransparency = 1,
        Text = "client-side - hanya terlihat olehmu",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, header)

    local close = new("TextButton", {
        Size = UDim2.fromOffset(26, 26),
        Position = UDim2.new(1, -pad - 26, 0, 7),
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

    local y = headerH + 8
    addToggle(panel, y, "Korblox", "Kaki kanan", "korblox")
    y += rowH
    addToggle(panel, y, "Fiery Horns", "Horns of the Netherworld", "horns")
    y += rowH
    addToggle(panel, y, "8-Bit Royal Crown", "Crown pixel", "crown")
    y += rowH
    addToggle(panel, y, "Headless", "Kepala dihilangkan", "headless")
    y += rowH
    addToggle(panel, y, "Deathwalker", "Mata api (tanpa hood)", "deathwalker")
    y += rowH + 10

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 16),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "COPY AVATAR (USERNAME)",
        TextColor3 = C.muted,
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)
    y += 18

    local box = new("TextBox", {
        Size = UDim2.new(1, -pad * 2 - 74, 0, 30),
        Position = UDim2.fromOffset(pad, y),
        BackgroundColor3 = C.panel2,
        Text = "",
        PlaceholderText = "Masukkan username Roblox...",
        PlaceholderColor3 = C.muted,
        TextColor3 = C.text,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        ClearTextOnFocus = false,
        ZIndex = 22,
    }, panel)
    corner(box, 8)

    local copyBtn = new("TextButton", {
        Size = UDim2.fromOffset(66, 30),
        Position = UDim2.new(1, -pad - 66, 0, y),
        BackgroundColor3 = C.accent,
        Text = "Salin",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        AutoButtonColor = false,
        ZIndex = 22,
    }, panel)
    corner(copyBtn, 8)
    copyBtn.MouseButton1Click:Connect(function()
        copyByUsername(box.Text)
    end)
    box.FocusLost:Connect(function(enter)
        if enter then
            copyByUsername(box.Text)
        end
    end)

    y += 36

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 14),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "Username siapa saja, tidak harus ada di game ini",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)
    y += 22

    local resetBtn = new("TextButton", {
        Size = UDim2.fromOffset(90, 26),
        Position = UDim2.fromOffset(pad, y),
        BackgroundColor3 = C.panel,
        Text = "Reset",
        TextColor3 = C.danger,
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        AutoButtonColor = false,
        ZIndex = 22,
    }, panel)
    corner(resetBtn, 7)
    resetBtn.MouseButton1Click:Connect(resetAll)

    y += 32

    new("TextLabel", {
        Size = UDim2.new(1, -pad * 2, 0, 16),
        Position = UDim2.fromOffset(pad, y),
        BackgroundTransparency = 1,
        Text = "Tekan RightShift untuk buka/tutup panel",
        TextColor3 = C.muted,
        Font = Enum.Font.Gotham,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 22,
    }, panel)

    ui.toast = makeToast(panel)

    -- FAB bisa digeser (PC & HP), tap = buka/tutup panel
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
    UserInputService.InputChanged:Connect(function(input)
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
    end)

    ui.panel = panel
    ui.fab = fab

    -- toast handler
    local toastToken = 0
    notify = function(msg)
        if not ui.toast then
            return
        end
        toastToken += 1
        local token = toastToken
        ui.toast.Text = tostring(msg)
        ui.toast.Visible = true
        task.delay(2.2, function()
            if token == toastToken and ui.toast then
                ui.toast.Visible = false
            end
        end)
    end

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
    for _, name in ipairs({ "IPUYVisual", "IPUYVisualChanger" }) do
        local old = oldParent:FindFirstChild(name)
        if old then
            pcall(function()
                old:Destroy()
            end)
        end
    end
end

ui.gui = buildGUI()

UserInputService.InputBegan:Connect(function(input, gp)
    if gp then
        return
    end
    if input.KeyCode == CONFIG.ToggleKey then
        if ui.panel then
            ui.panel.Visible = not ui.panel.Visible
        end
    end
end)

LP.CharacterAdded:Connect(function()
    resetAll()
end)

genv.__VisualStop = function()
    resetAll()
    if ui.gui then
        pcall(function()
            ui.gui:Destroy()
        end)
        ui.gui = nil
    end
end

genv.__VisualState = S
genv.__VisualApi = {
    setFeature = setFeature,
    reset = resetAll,
    copyAvatar = copyAvatar,
    copyByUsername = copyByUsername,
    state = S,
}
