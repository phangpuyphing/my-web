--[[ ============================================================
  IPUY HUB â€” Family Zone Free UGC
  place 91329411318364 (Roblox Family Zone hub)

  Tiga remote di game ini longgar, dan ketiganya dipakai script ini:

  1. ProgressionEventService.RF.FireEvent("PlayerRoleSelected")
     Config server untuk event ini punya CanEnter = return true, jadi
     tidak ada yang dicek. Sekali panggil, tiga badge langsung turun:
     Sparkbearer, GuardianOfPlay, FamilyHubCertified.

  2. BadgeService.RF.AwardBadge(nama)
     Sebagian badge tidak dijaga sama sekali (BetterTogether,
     NoSparkLeftBehind). Sisanya menolak dengan diam.

  3. UGCClaimService.RF.ClaimUGC(assetId)
     Beli + klaim UGC dalam satu panggilan. Dua item dibalas
     BADGE_AWARDED, artinya server memakai jalur badge dan harganya
     tidak dipotong. Empat sisanya kena harga Coin.

  Coin satu-satunya sumber yang bisa dipanen: trivia. Seluruh
  CorrectAnswerIndex ada di config client, jadi tidak perlu menebak.
  Video quest menambah 90 coin sekali.

  Catatan jujur yang perlu dibaca sebelum beli:
  - UGC tidak bisa dipalsukan. Yang dilakukan script ini adalah
    menekan jalur resmi game secepat mungkin, bukan membuat item
    dari udara. Server tetap yang menyerahkan item ke akun.
  - Pool hadiah trivia per akun 385 coin (76 soal x 5). Setelah
    RewardsExhausted = true, coin tidak bisa dipanen lagi dari situ.
  - Antennae Headband (200) dan Skyling Wings (240) masuk gratis.
    Egg Hat 400, Book Bag 280, Nerba Shirt 320, Crown 360.
  - Claim limit 1 per item. Kalau sudah pernah klaim, dibalas
    ALREADY_CLAIMED dan itu bukan error.
============================================================ ]]

local PlaceId_FZ = 91329411318364
local VERSION = "1.2.0"
local GAME_NAME = "Family Zone"

-- ============================================================ services
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")

local LocalPlayer = Players.LocalPlayer
local playerGui = LocalPlayer:WaitForChild("PlayerGui")

-- ============================================================ config
local CFG = {
    LogoAsset = 0,
    Hotkey = Enum.KeyCode.Insert,
    PollSeconds = 1.0,
}

local ASSETS = "https://raw.githubusercontent.com/phangpuyphing/my-web/main/hub/assets/"
local HERO_WIDE = "IPUY/ipuy-hero-wide-v3.png"
local HERO_PHONE = "IPUY/ipuy-hero-phone-v3.png"
local MARK_FILE = "IPUY/ipuy-hub-mark.png"

-- Harga diambil dari Shared.Configurations.UGCStoreConfig di game. Di-hardcode
-- supaya panel bisa tampil sebelum remote disentuh.
local ITEMS = {
    { Id = "Antennae_Headband", AssetId = 130325197766469, Name = "Big Brain Antennae Headband", Price = 200 },
    { Id = "Wings", AssetId = 91218196809721, Name = "Definitely Real Skyling Wings", Price = 240 },
    { Id = "BookBag", AssetId = 96179557480255, Name = "Nerba's Literal Book Bag Backpack", Price = 280 },
    { Id = "Nerba_Shirt", AssetId = 114124627353227, Name = "Official Nerba Appreciation Shirt", Price = 320 },
    { Id = "Crown_Hat", AssetId = 124250671392407, Name = "Feeling Fancy Play Spark Crown", Price = 360 },
    { Id = "Egg_Hat", AssetId = 83979903251280, Name = "Handle With Care Skyling Egg Hat", Price = 400 },
}

-- ============================================================ palette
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
    pink = Color3.fromRGB(255, 61, 154),
    maroon = Color3.fromRGB(128, 13, 70),
    off = Color3.fromRGB(85, 19, 47),
    ok = Color3.fromRGB(74, 222, 128),
    bad = Color3.fromRGB(255, 90, 122),
}

local FONT = Enum.Font.Gotham
local FONTB = Enum.Font.GothamBold

local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local narrow = viewport.X < 720 or isMobile

local WIN_W = math.clamp(viewport.X - 20, 300, 620)
local WIN_H = narrow and math.clamp(viewport.Y - 60, 320, 560) or math.clamp(viewport.Y - 140, 360, 470)

-- ============================================================ helpers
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

local function ensureFile(path, url)
    if typeof(isfile) ~= "function" or typeof(writefile) ~= "function" then
        return false
    end
    if isfile(path) then
        return true
    end
    local ok, body = pcall(function()
        return game:HttpGet(url, true)
    end)
    if not ok or type(body) ~= "string" or #body < 512 then
        return false
    end
    pcall(writefile, path, body)
    return isfile(path)
end

local function assetUri(file)
    if typeof(getcustomasset) ~= "function" then
        return nil
    end
    ensureFile(file, ASSETS .. (file:match("[^/]+$") or file))
    local ok, uri = pcall(getcustomasset, file)
    if ok and type(uri) == "string" and uri ~= "" then
        return uri
    end
    return nil
end

-- ============================================================ state
local S = {
    running = false,
    coins = 0,
    badges = 0,
    owned = {},
    log = {},
    lastLine = "",
}

local remotes = nil

local function log(msg)
    local line = string.format("%s  %s", os.date("%H:%M:%S"), msg)
    S.lastLine = line
    table.insert(S.log, line)
    while #S.log > 40 do
        table.remove(S.log, 1)
    end
    print("[fz] " .. line)
end

-- ============================================================ remote bind
local function bindRemotes()
    if remotes and remotes.UGC and remotes.UGC.Parent then
        return remotes
    end

    local packages = ReplicatedStorage:FindFirstChild("Packages")
    local index = packages and packages:FindFirstChild("_Index")
    if not index then
        return nil
    end

    local knitPkg = nil
    for _, child in ipairs(index:GetChildren()) do
        if child.Name:find("knit", 1, true) then
            knitPkg = child
            break
        end
    end
    local root = knitPkg and knitPkg:FindFirstChild("knit")
    local services = root and root:FindFirstChild("Services")
    if not services then
        return nil
    end

    local function svc(name)
        return services:FindFirstChild(name)
    end

    local badge, ugc, currency = svc("BadgeService"), svc("UGCClaimService"), svc("CurrencyService")
    local trivia, video, progression = svc("TriviaService"), svc("VideoQuestService"), svc("ProgressionEventService")
    local quest = svc("QuestService")
    if not (badge and ugc and currency) then
        return nil
    end

    remotes = {
        Badge = badge,
        UGC = ugc,
        Currency = currency,
        Trivia = trivia,
        Video = video,
        Progression = progression,
        Quest = quest,
    }
    return remotes
end

local function readCoins()
    local r = bindRemotes()
    if not r then
        return 0
    end
    local ok, wallet = pcall(function()
        return r.Currency.RF.GetWallet:InvokeServer()
    end)
    if ok and type(wallet) == "table" then
        return wallet.Coin or 0
    end
    return 0
end

-- ============================================================ UGC steps

-- Kirim satu panggilan klaim dan terjemahkan balasan server jadi status panel.
local function claimOne(assetId)
    local r = bindRemotes()
    if not r then
        return "NO_REMOTE"
    end
    local ok, result = pcall(function()
        return r.UGC.RF.ClaimUGC:InvokeServer(assetId)
    end)
    if not ok then
        return "ERROR"
    end
    if type(result) ~= "table" then
        return "UNKNOWN"
    end
    if result.Success then
        return "OK:" .. tostring(result.Code)
    end
    return tostring(result.Code)
end

-- Celah badge: satu event progresi tanpa syarat + sapuan AwardBadge.
local function stageBadges()
    local r = bindRemotes()
    if not r then
        return 0
    end

    local gained = 0

    if r.Progression then
        local ok = pcall(function()
            return r.Progression.RF.FireEvent:InvokeServer("PlayerRoleSelected")
        end)
        if ok then
            log("PlayerRoleSelected dikirim")
        end
        task.wait(1.2)
    end

    local okAll, all = pcall(function()
        return r.Badge.RF.GetAllBadgesData:InvokeServer()
    end)
    if not okAll or type(all) ~= "table" then
        log("daftar badge tidak terbaca")
        return gained
    end

    local names = {}
    for key in pairs(all) do
        names[#names + 1] = key
    end
    table.sort(names)

    local before = {}
    for _, key in ipairs(names) do
        local okHas, has = pcall(function()
            return r.Badge.RF.UserHasBadge:InvokeServer(key)
        end)
        before[key] = okHas and has
    end

    for _, key in ipairs(names) do
        if not before[key] then
            pcall(function()
                return r.Badge.RF.AwardBadge:InvokeServer(key)
            end)
            task.wait(0.12)
        end
    end

    task.wait(1.4)
    S.badges = 0
    for _, key in ipairs(names) do
        local okHas, has = pcall(function()
            return r.Badge.RF.UserHasBadge:InvokeServer(key)
        end)
        if okHas and has then
            S.badges = S.badges + 1
            if not before[key] then
                gained = gained + 1
                log("badge baru: " .. key)
            end
        end
    end

    return gained
end

-- ---------------------------------------------------------------- coin cascade
-- Sumber coin yang tidak kelihatan dari UI:
--   * CurrencyBadgeRewardConfig memberi coin tiap kali badge baru turun
--     (mis. SafetyArchitect 116, TheSkylingsTheLimit 190, LibraryExpert 175).
--   * Trigger ProgressionEventService yang CanInvokeOnClient = true:
--     "ParentalControlsConditionsMet" (args true, true) -> SafetyArchitect
--     "TriviaComplete" -> TheSkylingsTheLimit
--   * QuestService.ResumeObjective("play_roblox_trivia") -> LibraryExpert
--   * QuestService.CompleteObjective untuk semua ObjectiveEnum -> badge
--     yang belum dipegang (BetterTogether dkk).
local function stageQuestCoins()
    local r = bindRemotes()
    if not r then
        return 0
    end

    local before = readCoins()

    if r.Progression then
        pcall(function()
            return r.Progression.RF.FireEvent:InvokeServer("ParentalControlsConditionsMet", true, true)
        end)
        task.wait(0.8)
        pcall(function()
            return r.Progression.RF.FireEvent:InvokeServer("TriviaComplete")
        end)
        task.wait(0.8)
    end

    if r.Quest then
        pcall(function()
            return r.Quest.RF.ResumeObjective:InvokeServer("play_roblox_trivia")
        end)
        task.wait(0.8)

        local okEnum, objectiveEnum = pcall(function()
            local shared = ReplicatedStorage:FindFirstChild("Shared")
            local enums = shared and shared:FindFirstChild("Enums")
            local module = enums and enums:FindFirstChild("ObjectiveEnum")
            if not module then
                return nil
            end
            return require(module)
        end)
        if okEnum and type(objectiveEnum) == "table" then
            local ids = {}
            for _, value in pairs(objectiveEnum) do
                if type(value) == "string" then
                    ids[#ids + 1] = value
                end
            end
            table.sort(ids)
            for _, id in ipairs(ids) do
                pcall(function()
                    return r.Quest.RF.CompleteObjective:InvokeServer(id)
                end)
                task.wait(0.1)
            end
        else
            log("ObjectiveEnum tidak terbaca")
        end
        task.wait(1.0)
    end

    local gained = readCoins() - before
    log(string.format("coin cascade +%d", gained))
    return gained
end

-- Video quest: tiga quest, masing-masing 30 coin, sekali per akun.
local function stageVideo()
    local r = bindRemotes()
    if not r or not r.Video then
        return 0
    end

    local quests = { "OnDeviceParentalControls", "ThisIsRoblox", "GameChangers" }
    local gained = 0

    for _, quest in ipairs(quests) do
        local before = readCoins()
        pcall(function()
            return r.Video.RF.Accept:InvokeServer(quest)
        end)
        task.wait(0.3)
        -- Server membalas nama quest saat coin benar-benar cair, nil kalau
        -- reward untuk quest itu sudah pernah diambil.
        local ok, reply = pcall(function()
            return r.Video.RF.ReportVideoWatched:InvokeServer(quest)
        end)
        task.wait(0.45)
        local after = readCoins()
        if ok and type(reply) == "string" then
            gained = gained + math.max(0, after - before)
            log(string.format("video %s +%d coin", quest, math.max(0, after - before)))
        elseif after > before then
            gained = gained + (after - before)
            log(string.format("video %s +%d coin", quest, after - before))
        end
    end

    return gained
end

-- Kunci jawaban trivia dibaca langsung dari config client: 76 soal, semuanya
-- membawa CorrectAnswerIndex.
local function buildAnswerKey()
    local shared = ReplicatedStorage:FindFirstChild("Shared")
    local configs = shared and shared:FindFirstChild("Configurations")
    local module = configs and configs:FindFirstChild("TriviaConfig")
    if not module then
        return nil
    end
    local ok, config = pcall(require, module)
    if not ok or type(config) ~= "table" then
        return nil
    end
    local key = {}
    for _, section in ipairs(config.Sections or {}) do
        for _, question in ipairs(section.Questions or {}) do
            if question.Id and question.CorrectAnswerIndex then
                key[question.Id] = question.CorrectAnswerIndex
            end
        end
    end
    return key
end

-- Panen coin sampai target. Pool hadiah per akun 385 coin; begitu
-- RewardsExhausted = true, loop berhenti sendiri.
local function stageTrivia(target, onProgress)
    local r = bindRemotes()
    if not r or not r.Trivia then
        return 0
    end

    local key = buildAnswerKey()
    if not key or next(key) == nil then
        log("TriviaConfig tidak terbaca")
        return 0
    end

    local startCoins = readCoins()
    local answered, sessions = 0, 0

    while readCoins() < target and sessions < 40 and S.running do
        sessions = sessions + 1
        local okStart, state = pcall(function()
            return r.Trivia.RF.StartTrivia:InvokeServer()
        end)
        if not okStart or type(state) ~= "table" then
            log("start trivia ditolak")
            break
        end
        if state.RewardsExhausted then
            log("pool trivia habis")
            break
        end

        local question = state.CurrentQuestion
        local guard = 0
        while question and guard < 14 and S.running do
            guard = guard + 1
            local index = key[question.Id]
            if not index then
                break
            end
            local okSub, result = pcall(function()
                return r.Trivia.RF.SubmitAnswer:InvokeServer(question.Id, index)
            end)
            if not okSub or type(result) ~= "table" then
                break
            end
            answered = answered + 1
            if result.RewardsExhausted then
                question = nil
                break
            end
            question = result.CurrentQuestion
            if onProgress then
                onProgress(answered, readCoins())
            end
            task.wait(0.22)
        end
        task.wait(0.3)
    end

    local gained = readCoins() - startCoins
    log(string.format("trivia: %d jawaban, %d sesi, +%d coin", answered, sessions, gained))
    return gained
end

-- ============================================================ UI
local gui = new("ScreenGui", {
    Name = "IPUY_FZ",
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    DisplayOrder = 90,
}, playerGui)

local root = new("Frame", {
    Name = "Panel",
    Size = UDim2.fromOffset(WIN_W, WIN_H),
    Position = UDim2.new(0.5, -math.floor(WIN_W / 2), 0.5, -math.floor(WIN_H / 2)),
    BackgroundColor3 = COL.bg,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, gui)
corner(root, 18)
stroke(root, COL.line, 1)

-- ---------------------------------------------------------- hero card
local heroH = math.floor((WIN_W - 26) / 3)
local hero = new("Frame", {
    Name = "Hero",
    Size = UDim2.new(1, -16, 0, heroH),
    Position = UDim2.fromOffset(8, 8),
    BackgroundColor3 = COL.card,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, root)
corner(hero, 22)

local heroImage = new("ImageLabel", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Image = "",
    ScaleType = Enum.ScaleType.Crop,
}, hero)
corner(heroImage, 22)

local heroShade = new("Frame", {
    Size = UDim2.fromScale(1, 1),
    BackgroundColor3 = COL.maroon,
    BackgroundTransparency = 0.45,
    BorderSizePixel = 0,
}, hero)

local heroTitle = new("TextLabel", {
    Size = UDim2.new(1, -28, 0, 24),
    Position = UDim2.fromOffset(14, 14),
    BackgroundTransparency = 1,
    Text = "IPUY HUB",
    TextSize = narrow and 22 or 26,
    Font = Enum.Font.GothamBlack,
    TextColor3 = COL.text,
    TextXAlignment = Enum.TextXAlignment.Left,
}, hero)

local heroSub = new("TextLabel", {
    Size = UDim2.new(1, -28, 0, 16),
    Position = UDim2.fromOffset(15, 40),
    BackgroundTransparency = 1,
    Text = string.format("%s  |  v%s", GAME_NAME, VERSION),
    TextSize = narrow and 11 or 12,
    Font = FONTB,
    TextColor3 = COL.gold,
    TextXAlignment = Enum.TextXAlignment.Left,
}, hero)

local heroStatus = new("TextLabel", {
    Size = UDim2.new(1, -28, 0, 16),
    Position = UDim2.fromOffset(15, 57),
    BackgroundTransparency = 1,
    Text = "siap",
    TextSize = 11,
    Font = FONT,
    TextColor3 = COL.text,
    TextXAlignment = Enum.TextXAlignment.Left,
}, hero)

-- label bayangan supaya teks terbaca di atas banner terang tanpa UIStroke
for _, layer in ipairs({ heroTitle, heroSub, heroStatus }) do
    local shadow = layer:Clone()
    shadow.Position = UDim2.fromOffset(layer.Position.X.Offset + 1, layer.Position.Y.Offset + 1)
    shadow.TextColor3 = COL.maroon
    shadow.TextTransparency = 0.15
    shadow.ZIndex = layer.ZIndex - 1
    shadow.Parent = hero
    layer.ZIndex = shadow.ZIndex + 1
end

task.spawn(function()
    local uri = assetUri(narrow and HERO_PHONE or HERO_WIDE)
    if uri then
        heroImage.Image = uri
        heroShade.BackgroundTransparency = 0.2
    end
end)

-- ---------------------------------------------------------- action bar
local actionY = 8 + heroH + 8
local action = new("Frame", {
    Name = "Action",
    Size = UDim2.new(1, -16, 0, narrow and 54 or 46),
    Position = UDim2.fromOffset(8, actionY),
    BackgroundColor3 = COL.pink,
    BorderSizePixel = 0,
}, root)
corner(action, 14)

local actionText = label(action, "BUKA SEMUA UGC", narrow and 15 or 14, COL.text, Enum.Font.GothamBlack, Enum.TextXAlignment.Center)

local actionBtn = new("TextButton", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Text = "",
}, action)

-- ---------------------------------------------------------- list
local listY = actionY + (narrow and 54 or 46) + 8
local footerH = narrow and 62 or 54
local listH = math.max(80, WIN_H - listY - footerH - 8)

local scroller = new("ScrollingFrame", {
    Name = "List",
    Size = UDim2.new(1, -16, 0, listH),
    Position = UDim2.fromOffset(8, listY),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 3,
    ScrollBarImageColor3 = COL.off,
    CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, root)

local pad = new("UIPadding", {
    PaddingTop = UDim.new(0, 0),
    PaddingBottom = UDim.new(0, 6),
    PaddingLeft = UDim.new(0, 0),
    PaddingRight = UDim.new(0, 2),
}, scroller)

local layout = new("UIListLayout", {
    SortOrder = Enum.SortOrder.LayoutOrder,
    Padding = UDim.new(0, 6),
}, scroller)

local rows = {}

local function makeRow(item, order)
    local row = new("Frame", {
        Name = item.Id,
        Size = UDim2.new(1, 0, 0, narrow and 56 or 52),
        BackgroundColor3 = COL.card,
        BorderSizePixel = 0,
        LayoutOrder = order,
    }, scroller)
    corner(row, 12)
    stroke(row, COL.line, 1)

    local name = new("TextLabel", {
        Size = UDim2.new(1, -96, 0, 20),
        Position = UDim2.fromOffset(12, 8),
        BackgroundTransparency = 1,
        Text = item.Name,
        TextSize = narrow and 11 or 12,
        Font = FONTB,
        TextColor3 = COL.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, row)

    local meta = new("TextLabel", {
        Size = UDim2.new(1, -96, 0, 16),
        Position = UDim2.fromOffset(12, narrow and 28 or 26),
        BackgroundTransparency = 1,
        Text = string.format("%d coin  Â·  %s", item.Price, tostring(item.AssetId)),
        TextSize = 10,
        Font = FONT,
        TextColor3 = COL.sub,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)

    local pill = new("Frame", {
        Size = UDim2.fromOffset(78, 24),
        Position = UDim2.new(1, -88, 0.5, -12),
        BackgroundColor3 = COL.off,
        BorderSizePixel = 0,
    }, row)
    corner(pill, 12)

    local pillText = label(pill, "BELUM", 10, COL.sub, FONTB, Enum.TextXAlignment.Center)

    rows[item.Id] = { row = row, pill = pill, text = pillText }
end

for i, item in ipairs(ITEMS) do
    makeRow(item, i)
end

-- baris tail: AutomaticCanvasSize mengabaikan PaddingBottom
new("Frame", {
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundTransparency = 1,
    LayoutOrder = 99,
}, scroller)

local function setRow(itemId, state)
    local r = rows[itemId]
    if not r then
        return
    end
    if state == "ok" then
        r.pill.BackgroundColor3 = COL.ok
        r.text.Text = "MASUK"
        r.text.TextColor3 = COL.bg
    elseif state == "owned" then
        r.pill.BackgroundColor3 = COL.card2
        r.text.Text = "PUNYA"
        r.text.TextColor3 = COL.gold
    elseif state == "fail" then
        r.pill.BackgroundColor3 = COL.bad
        r.text.Text = "GAGAL"
        r.text.TextColor3 = COL.bg
    elseif state == "busy" then
        r.pill.BackgroundColor3 = COL.pink
        r.text.Text = "..."
        r.text.TextColor3 = COL.text
    else
        r.pill.BackgroundColor3 = COL.off
        r.text.Text = "BELUM"
        r.text.TextColor3 = COL.sub
    end
end

-- ---------------------------------------------------------- footer
local footer = new("Frame", {
    Name = "Footer",
    Size = UDim2.new(1, -16, 0, footerH - 8),
    Position = UDim2.new(0, 8, 1, -(footerH - 8 + 8)),
    BackgroundColor3 = COL.side,
    BorderSizePixel = 0,
}, root)
corner(footer, 12)
stroke(footer, COL.line, 1)

local statusLine = new("TextLabel", {
    Size = UDim2.new(1, -20, 0, 16),
    Position = UDim2.fromOffset(10, 6),
    BackgroundTransparency = 1,
    Text = "coin 0  Â·  badge 0",
    TextSize = 10,
    Font = FONTB,
    TextColor3 = COL.gold,
    TextXAlignment = Enum.TextXAlignment.Left,
}, footer)

local logLine = new("TextLabel", {
    Size = UDim2.new(1, -20, 0, 14),
    Position = UDim2.fromOffset(10, narrow and 24 or 22),
    BackgroundTransparency = 1,
    Text = "menunggu perintah",
    TextSize = 10,
    Font = FONT,
    TextColor3 = COL.dim,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, footer)

local function refreshStatus()
    statusLine.Text = string.format("coin %d  Â·  badge %d", S.coins, S.badges)
    logLine.Text = S.lastLine ~= "" and S.lastLine or "menunggu perintah"
end

-- Tap satu baris = klaim item itu saja. Dipasang setelah setRow/refreshStatus
-- ada, karena handler-nya memakai keduanya.
for _, item in ipairs(ITEMS) do
    local r = rows[item.Id]
    if r then
        local tap = new("TextButton", {
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
        }, r.row)

        tap.MouseButton1Click:Connect(function()
            if S.running then
                return
            end
            setRow(item.Id, "busy")
            local code = claimOne(item.AssetId)
            if code:sub(1, 3) == "OK:" then
                setRow(item.Id, "ok")
                log(item.Name .. " masuk (" .. code:sub(4) .. ")")
            elseif code == "ALREADY_CLAIMED" then
                setRow(item.Id, "owned")
                log(item.Name .. " sudah pernah diklaim")
            elseif code == "INSUFFICIENT_FUNDS" then
                setRow(item.Id, "idle")
                log(item.Name .. ": coin kurang")
            else
                setRow(item.Id, "fail")
                log(string.format("%s: %s", item.Name, code))
            end
            S.coins = readCoins()
            refreshStatus()
        end)
    end
end

-- ---------------------------------------------------------- bubble
local bubble = new("TextButton", {
    Name = "Bubble",
    Size = UDim2.fromOffset(46, 46),
    Position = UDim2.new(0, 14, 0.5, -23),
    BackgroundColor3 = COL.pink,
    BorderSizePixel = 0,
    Text = "FZ",
    TextSize = 13,
    Font = Enum.Font.GothamBlack,
    TextColor3 = COL.text,
    Visible = false,
    AutoButtonColor = false,
}, gui)
corner(bubble, 23)
stroke(bubble, COL.gold, 2)

-- ---------------------------------------------------------- drag helper
local function makeDraggable(target, handle)
    local dragging, startPos, startInput = false, nil, nil

    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            startInput = input.Position
            startPos = target.Position
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not dragging then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local delta = input.Position - startInput
        local x = startPos.X.Offset + delta.X
        local y = startPos.Y.Offset + delta.Y
        local maxX = math.max(0, viewport.X - target.AbsoluteSize.X)
        local maxY = math.max(0, viewport.Y - target.AbsoluteSize.Y)
        target.Position = UDim2.fromOffset(
            math.clamp(x, 0, maxX),
            math.clamp(y, 0, maxY)
        )
    end)

    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end

makeDraggable(root, hero)
makeDraggable(root, action)
makeDraggable(bubble, bubble)

-- ============================================================ main flow
local function runAll()
    if S.running then
        return
    end
    S.running = true
    action.BackgroundColor3 = COL.card2
    actionText.Text = "MENJALANKAN..."

    for _, item in ipairs(ITEMS) do
        setRow(item.Id, "idle")
    end

    S.coins = readCoins()
    refreshStatus()

    -- 1. badge
    log("tahap 1: badge")
    heroStatus.Text = "badge..."
    local gained = stageBadges()
    log(string.format("%d badge baru", gained))
    S.coins = readCoins()
    refreshStatus()

    -- 1b. coin cascade: trigger progresi + ResumeObjective + CompleteObjective
    log("tahap 1b: coin cascade")
    heroStatus.Text = "coin cascade..."
    stageQuestCoins()
    S.coins = readCoins()
    refreshStatus()

    -- 2. klaim yang badge-nya sudah ada (biasanya gratis)
    log("tahap 2: klaim awal")
    heroStatus.Text = "klaim..."
    for _, item in ipairs(ITEMS) do
        local code = claimOne(item.AssetId)
        if code == "OK:BADGE_AWARDED" then
            setRow(item.Id, "ok")
            log(item.Name .. " masuk gratis")
        elseif code == "ALREADY_CLAIMED" then
            setRow(item.Id, "owned")
        elseif code == "INSUFFICIENT_FUNDS" then
            setRow(item.Id, "idle")
        else
            setRow(item.Id, "fail")
            log(string.format("%s: %s", item.Name, code))
        end
        task.wait(0.25)
    end
    S.coins = readCoins()
    refreshStatus()

    -- 3. coin dari video (sekali per akun)
    log("tahap 3: video quest")
    heroStatus.Text = "video..."
    stageVideo()
    S.coins = readCoins()
    refreshStatus()

    -- 4. coin dari trivia sampai item termurah yang belum punya kebeli
    local need = 0
    for _, item in ipairs(ITEMS) do
        local r = rows[item.Id]
        if r and r.text.Text == "BELUM" and item.Price > need then
            need = item.Price
        end
    end
    if need > 0 and S.coins < need then
        log("tahap 4: trivia")
        heroStatus.Text = "trivia..."
        stageTrivia(need, function(answered, coins)
            S.coins = coins
            heroStatus.Text = string.format("trivia %d jawaban Â· %d coin", answered, coins)
            refreshStatus()
        end)
    end

    -- 5. klaim ulang dengan coin yang sudah terkumpul
    log("tahap 5: klaim akhir")
    heroStatus.Text = "klaim..."
    S.coins = readCoins()
    for _, item in ipairs(ITEMS) do
        local r = rows[item.Id]
        if r and (r.text.Text == "BELUM") then
            local code = claimOne(item.AssetId)
            if code == "OK:BADGE_AWARDED" or code:sub(1, 3) == "OK:" then
                setRow(item.Id, "ok")
                log(item.Name .. " masuk")
            elseif code == "ALREADY_CLAIMED" then
                setRow(item.Id, "owned")
            elseif code == "INSUFFICIENT_FUNDS" then
                setRow(item.Id, "idle")
            else
                setRow(item.Id, "fail")
                log(string.format("%s: %s", item.Name, code))
            end
            S.coins = readCoins()
            refreshStatus()
            task.wait(0.25)
        end
    end

    S.coins = readCoins()
    S.running = false
    action.BackgroundColor3 = COL.pink
    actionText.Text = "BUKA SEMUA UGC"
    heroStatus.Text = string.format("selesai Â· %d coin Â· %d badge", S.coins, S.badges)
    refreshStatus()
end

actionBtn.MouseButton1Click:Connect(function()
    task.spawn(runAll)
end)

bubble.MouseButton1Click:Connect(function()
    root.Visible = true
    bubble.Visible = false
end)

-- tombol sembunyikan: tap hero dua kali
local heroTaps = 0
local heroTapAt = 0
hero.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch then
        return
    end
    local now = os.clock()
    if now - heroTapAt > 0.4 then
        heroTaps = 0
    end
    heroTapAt = now
    heroTaps = heroTaps + 1
    if heroTaps >= 2 then
        heroTaps = 0
        root.Visible = false
        bubble.Visible = true
        bubble.Position = UDim2.new(0, 14, 0.5, -23)
    end
end)

-- hotkey
UserInputService.InputBegan:Connect(function(input, processed)
    if processed then
        return
    end
    if input.KeyCode == CFG.Hotkey then
        root.Visible = not root.Visible
        bubble.Visible = not root.Visible
    end
end)

-- ============================================================ boot
if game.PlaceId ~= PlaceId_FZ then
    heroStatus.Text = "place salah - butuh Family Zone"
    log("script ini untuk place " .. PlaceId_FZ .. ", sekarang " .. game.PlaceId)
    actionText.Text = "PLACE SALAH"
    actionBtn.MouseButton1Click:Connect(function() end)
    return
end

local okBind = bindRemotes()
if not okBind then
    heroStatus.Text = "service tidak ketemu"
    log("Knit services tidak ketemu")
else
    S.coins = readCoins()
    heroStatus.Text = "siap Â· " .. S.coins .. " coin"
    refreshStatus()
    log("siap, " .. S.coins .. " coin di akun")

    task.spawn(function()
        while true do
            task.wait(CFG.PollSeconds * 3)
            if not S.running then
                S.coins = readCoins()
                refreshStatus()
            end
        end
    end)
end
