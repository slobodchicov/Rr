-- FE UGC Animations Studio

local Players         = game:GetService("Players")
local AssetService    = game:GetService("AssetService")
local AvatarEditor    = game:GetService("AvatarEditorService")
local RunService      = game:GetService("RunService")
local HttpService     = game:GetService("HttpService")
local TweenService    = game:GetService("TweenService")
local UIS             = game:GetService("UserInputService")
local Lighting        = game:GetService("Lighting")
local ContentProvider = game:GetService("ContentProvider")
local LP              = Players.LocalPlayer

-- настройки
local CFG = {
    KEEP_ANIMS_ON_CLOSE = true,  -- true = animations stay after the menu is closed
    BLUR_SIZE = 14,
    TOGGLE_KEY = Enum.KeyCode.RightShift,
    FETCH_THREADS = 2,            -- сколько GetObjects одновременно (меньше = меньше лагов)
    PREFETCH_OTHER_SLOTS = false, -- true = тихо догружать остальные слоты открытого бандла (может давать микро-лаги)
    ANIMATIONS = true,            -- анимации интерфейса и маскотов (false = всё статично)
    BORDER_SHINE = false,         -- бегущий блик по рамке окна (красиво, но заметно грузит GPU)
    LITE = false,                 -- true = «лёгкий режим» для слабых ПК/телефонов: без блюра, градиентов и анимаций
}
if CFG.LITE then CFG.ANIMATIONS = false; CFG.BORDER_SHINE = false end

-- если скрипт запущен повторно — аккуратно гасим прошлый экземпляр (вернёт дефолтные анимации)
local genv = (typeof(getgenv) == "function" and getgenv()) or _G
if type(genv.FUA_Shutdown) == "function" then pcall(genv.FUA_Shutdown) end

-- theme
local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end
local T = {
    ink = rgb(22, 23, 28), panel = rgb(30, 31, 38), neutral = Color3.new(1, 1, 1), white = Color3.new(1, 1, 1),
    text = rgb(236, 237, 241), sub = rgb(184, 187, 198), dim = rgb(128, 132, 146),
    accent = rgb(92, 124, 250), accent2 = rgb(92, 124, 250), good = rgb(47, 158, 104),
    bad = rgb(224, 82, 92), warn = rgb(184, 122, 40), gold = rgb(240, 190, 70), cyan = rgb(120, 180, 230),
    red = rgb(196, 64, 76), orange = rgb(176, 100, 48),
}

local SLOTS = {
    { key = "idleanimation",     folder = "idle",     label = "Idle",   abbr = "Id", color = rgb(104, 178, 255), child = "Animation1", idx = 1, weight = 9 },
    { key = "idlealtanimation",  folder = "idle",     label = "Alt Idle", short = "A.Idle", abbr = "Ai", color = rgb(150, 140, 255), child = "Animation2", idx = 2, weight = 1 },
    { key = "walkanimation",     folder = "walk",     label = "Walk",   abbr = "Wk", color = rgb(80, 228, 150) },
    { key = "runanimation",      folder = "run",      label = "Run",    abbr = "Rn", color = rgb(255, 150, 60) },
    { key = "jumpanimation",     folder = "jump",     label = "Jump",   abbr = "Jp", color = rgb(210, 96, 255) },
    { key = "fallanimation",     folder = "fall",     label = "Fall",   abbr = "Fl", color = rgb(255, 84, 104) },
    { key = "climbanimation",    folder = "climb",    label = "Climb",  abbr = "Cl", color = rgb(80, 220, 255) },
    { key = "swimidleanimation", folder = "swimidle", label = "S.Idle", abbr = "Si", color = rgb(255, 214, 72) },
    { key = "swimanimation",     folder = "swim",     label = "Swim",   abbr = "Sw", color = rgb(255, 110, 190) },
}
local SLOT = {}
for _, s in ipairs(SLOTS) do SLOT[s.key] = s end

local SPEED_STEPS = { 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3 }
local function fmtSpeed(v) v = tonumber(v) or 1; return (("%.2f"):format(v):gsub("0+$", ""):gsub("%.$", "")) .. "x" end
local PROP = {
    idle = "IdleAnimation", walk = "WalkAnimation", run = "RunAnimation", jump = "JumpAnimation",
    fall = "FallAnimation", climb = "ClimbAnimation", swim = "SwimAnimation", swimidle = "SwimAnimation",
}

local NAV = {
    { id = "Browse",    label = "Browse",    title = "Browse bundles",  sub = "Search the catalog, preview and wear", color = T.accent },
    { id = "Favorites", label = "Favorites", title = "Favorites",       sub = "Your saved bundles",                   color = T.accent },
    { id = "Builder",   label = "Builder",   title = "Set Builder",     sub = "Mix slots from different bundles",     color = T.accent },
    { id = "Sets",      label = "My Sets",   title = "My Sets",         sub = "Saved combinations",                   color = T.accent },
    { id = "Current",   label = "Current",   title = "Equipped now",    sub = "What your character is wearing",       color = T.accent },
    { id = "ById",      label = "By ID",     title = "Wear by ID",      sub = "Apply any animation asset ID",         color = T.accent },
    { id = "Settings",  label = "Settings",  title = "Settings",        sub = "Themes and effects",                    color = T.accent },
}

-- storage
local FILE = "fua40_data.json"
local CAN_FS = typeof(writefile) == "function" and typeof(readfile) == "function" and typeof(isfile) == "function"
local CACHE_VER = 3

local DB = {
    cache = {}, equipped = {}, presets = {}, favs = {}, history = {}, builder = {},
    settings = { lockSpeed = false, glassBlur = true },
    ui = { tab = "Browse", slot = "idleanimation", bundleId = nil, bundleName = "" },
}
if CAN_FS and isfile(FILE) then
    local ok, raw = pcall(readfile, FILE)
    if ok and raw and raw ~= "" then
        local ok2, t = pcall(HttpService.JSONDecode, HttpService, raw)
        if ok2 and type(t) == "table" then
            for k, v in pairs(t) do if type(v) == "table" then DB[k] = v end end
        end
    end
end
-- старый кэш мог содержать неверные/битые записи — сбрасываем при смене версии
if DB.cache.__v ~= CACHE_VER then DB.cache = { __v = CACHE_VER } end
DB.settings = DB.settings or {}
DB.ui = DB.ui or {}

local function saveNow()
    if not CAN_FS then return end
    local n = 0
    for _ in pairs(DB.cache) do n += 1 end
    if n > 600 then DB.cache = { __v = CACHE_VER } end -- кэш не должен пухнуть бесконечно
    pcall(function() writefile(FILE, HttpService:JSONEncode(DB)) end)
end
local saveQueued = false
local function save()
    if not CAN_FS or saveQueued then return end
    saveQueued = true
    -- раньше писали файл каждые 0.5с (JSON всего кэша = фриз кадра); теперь реже и вне клика
    task.delay(2, function() saveQueued = false; task.defer(saveNow) end)
end

-- state
local S = {
    tab = "Browse", slot = SLOT[DB.ui.slot] and DB.ui.slot or "idleanimation",
    results = {}, pages = nil, page = 1, perPage = 10, searchId = 0, loading = false,
    bundleId = DB.ui.bundleId, bundleName = DB.ui.bundleName or "", items = {}, bundleCache = {},
    defaults = {}, defChar = nil, gen = 0, track = nil, wm = nil, cam = nil, vpConn = nil,
    rigChar = nil, rigAnimator = nil, rigTracks = {}, wantId = nil,
    idText = "", slotHint = nil, cardRefs = {}, warmed = {},
}
for _, n in ipairs(NAV) do if n.id == DB.ui.tab then S.tab = n.id end end

local uiConns, coreConns = {}, {}
local function bind(sig, fn, core)
    local c = sig:Connect(fn)
    local list = core and coreConns or uiConns
    list[#list + 1] = c
    return c
end

-- ui helpers
local function new(class, props, kids)
    local o = Instance.new(class)
    local parent
    for k, v in pairs(props or {}) do
        if k == "Parent" then parent = v else o[k] = v end
    end
    for _, k in ipairs(kids or {}) do k.Parent = o end
    if parent then o.Parent = parent end
    return o
end
local function corner(r) return new("UICorner", { CornerRadius = UDim.new(0, r) }) end
local function pad(l, t, r, b)
    return new("UIPadding", { PaddingLeft = UDim.new(0, l or 0), PaddingTop = UDim.new(0, t or 0), PaddingRight = UDim.new(0, r or 0), PaddingBottom = UDim.new(0, b or 0) })
end
-- "кромка" стекла: яркие блики по углам, тусклая середина
local function rim(parent, tr, th)
    local st = new("UIStroke", { Color = T.white, Thickness = th or 1, Transparency = 0.35, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = parent })
    if not CFG.LITE then
        new("UIGradient", { Rotation = 45, Parent = st, Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.28, 0.85),
            NumberSequenceKeypoint.new(0.72, 0.9), NumberSequenceKeypoint.new(1, 0.25),
        }) })
    end
    return st
end
local function sheen(parent)
    if CFG.LITE then return nil end
    return new("UIGradient", { Rotation = 70, Parent = parent, Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.45, 0.55), NumberSequenceKeypoint.new(1, 0.3),
    }) })
end
local function glassFrame(props, r, tr, rimTr)
    props.BackgroundColor3 = props.BackgroundColor3 or T.white
    props.BackgroundTransparency = math.min(tr or 0.88, 0.88)
    props.BorderSizePixel = 0
    local f = new("Frame", props)
    corner(r or 12).Parent = f
    rim(f, rimTr or 0.5)
    sheen(f)
    return f
end
local function tween(o, t, props)
    local tw = TweenService:Create(o, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
    tw:Play(); return tw
end
-- мини-эффекты: «поп» через UIScale и искры. Всё в одной таблице, чтобы не раздувать число локальных переменных
local FX = { speedDirty = true, fgWaiting = 0, stagger = false, tabReady = false, react = function() end, say = function() end }
function FX.pop(gui, to)
    if not CFG.ANIMATIONS or not gui or not gui.Parent then return end
    local sc = gui:FindFirstChild("FXScale") or new("UIScale", { Name = "FXScale", Parent = gui })
    sc.Scale = 1
    TweenService:Create(sc, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = to or 1.15 }):Play()
    task.delay(0.12, function()
        if sc.Parent then TweenService:Create(sc, TweenInfo.new(0.5, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { Scale = 1 }):Play() end
    end)
end
function FX.sparkles() end

local function trunc(s, n)
    s = tostring(s or "?")
    local l = utf8.len(s)
    if l and l > n then return s:sub(1, (utf8.offset(s, n) or n + 1) - 1) .. "…" end
    return s
end
local function timeAgo(t)
    if not t then return "" end
    local d = os.time() - t
    if d < 60 then return "just now" elseif d < 3600 then return math.floor(d / 60) .. "m ago"
    elseif d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end

local function label(parent, text, size, color, pos, sz, font)
    return new("TextLabel", {
        Parent = parent, BackgroundTransparency = 1, Text = text, TextSize = size, TextColor3 = color or T.text,
        Font = font or Enum.Font.GothamMedium, Position = pos or UDim2.new(), Size = sz or UDim2.new(1, 0, 0, size + 4),
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
    })
end

local function btnTr(col) return (col == T.neutral) and 0.84 or 0.18 end
local function button(parent, text, col, size, pos, ts)
    local b = new("TextButton", {
        Parent = parent, Size = size, Position = pos or UDim2.new(), BackgroundColor3 = col, BackgroundTransparency = btnTr(col),
        Text = text, TextColor3 = T.white, Font = Enum.Font.GothamBold, TextSize = ts or 12, AutoButtonColor = false,
        BorderSizePixel = 0, TextTruncate = Enum.TextTruncate.AtEnd,
    }, { corner(10) })
    local sc = new("UIScale", { Parent = b })
    rim(b, 0.5)
    b:SetAttribute("col", col); b:SetAttribute("base", col); b:SetAttribute("btr", btnTr(col)); b:SetAttribute("on", true)
    b.MouseEnter:Connect(function()
        if b:GetAttribute("on") then tween(b, 0.12, { BackgroundTransparency = math.max(0, b:GetAttribute("btr") - 0.14) }) end
    end)
    b.MouseLeave:Connect(function()
        tween(b, 0.15, { BackgroundTransparency = b:GetAttribute("btr") }); tween(sc, 0.12, { Scale = 1 })
    end)
    b.MouseButton1Down:Connect(function() if b:GetAttribute("on") then tween(sc, 0.08, { Scale = 0.95 }) end end)
    b.MouseButton1Up:Connect(function() tween(sc, 0.12, { Scale = 1 }) end)
    return b
end
local function setEnabled(b, on)
    b:SetAttribute("on", on)
    local col = on and b:GetAttribute("col") or T.neutral
    local tr = on and btnTr(col) or 0.92
    b:SetAttribute("base", col); b:SetAttribute("btr", tr)
    b.BackgroundColor3 = col; b.BackgroundTransparency = tr
    b.TextTransparency = on and 0 or 0.55
end
local function recolor(b, col)
    b:SetAttribute("col", col)
    if b:GetAttribute("on") then
        b:SetAttribute("base", col); b:SetAttribute("btr", btnTr(col))
        b.BackgroundColor3 = col; b.BackgroundTransparency = btnTr(col)
    end
end
local function click(b, fn)
    b.MouseButton1Click:Connect(function() if b:GetAttribute("on") ~= false then fn() end end)
end
local function glassInput(props, padX)
    props.BackgroundColor3 = T.ink; props.BackgroundTransparency = 0.5; props.BorderSizePixel = 0
    local tb = new("TextBox", props, { corner(10), pad(padX or 12, 0, padX or 12, 0) })
    rim(tb, 0.5)
    return tb
end

-- engine
local ASSET_DIR = "FUA"
local MASCOT_FILES = {}
for _, n in ipairs({ "head", "chibi", "wall", "i_browse", "i_fav", "i_build", "i_sets", "i_cur", "i_id", "i_set" }) do
    MASCOT_FILES[n] = "v7_" .. n .. ((n == "head" or n == "chibi" or n == "wall") and ".jpg" or ".png")
end

-- Маскоты встроены прямо в скрипт (base64 PNG), интернет не нужен.
-- При первом запуске они распаковываются в папку FUA/ и подключаются через getcustomasset.
local fetchMascot
do
    local PNG_B64 = {
        head = {
            "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAQDAwQDAwQEBAQFBQQFBwsHBwYGBw4KCggLEA4RERAOEA8SFBoWEhMYEw8QFh8XGBsbHR0dERYgIh8cIhocHRz/2wBDAQUFBQcGBw0HBw0cEhASHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBz/wAARCACgAKADASIAAhEBAxEB/8QAHQAAAgMBAQEBAQAAAAAAAAAABQYEBwgDAgEACf/EAEUQAAIBAwIEAwUDCAgFBQEAAAECAwQFEQAGEiExQRNRYQcUInGBMpGhCBUjQlJigrEWJDM0cpKiwUNTk8LwFyWDstHh/8QAGwEAAgMBAQEAAAAAAAAAAAAABQYCAwQHAQD/xAA0EQABBAEDAQUGBQQDAAAAAAABAAIDEQQFEiExBhNBUXEUIjJhkaEjgbHR4QfB8PEVFlL/2gAMAwEAAhEDEQA/AMs2/btZcKQyxRM6gZyBqNTU5gnaGVCpBwQRrfN39im27ZIWo6E25ZxxJNbpCkUgPcIcp+Gqh3b+TRV3aqers24KbxieUNdAYwf/AJEyP9OhTO0+KHmLJaY3DzH7Ib7Q26dwVQ4slukhVsDjOtM/k+0MdD7KvaBPEoVp6ujhY+ajJx/q1Ru6PZZvTYyNPd7JULb1P99psT059eNMgfxY1eP5OtSLj7LfaBTqwYw1VJOMeRyM/wCnVmuFkumSywuBBHULbiu/ECuj2h2A7r9lE0MUZeutKpXQADJKqp41H8BY/MDWVKKtNLUxuhxzznW39qs35so5158UYB9eWs6e0v2Qnb26eOiXw7HcpC9I2MrC5yTCT2I5lfMeoOk7sNrkTmnTMh1OaTtvxF9PUH7LfqeOd3eM8eqLWHcRntXDxcwukbcd0eKpZ1yTnVseyz2SRXGCuN3nk8No5IaOKNyheQDBlJHPCsQAOhIOc41UNciNHwzEeNjDA9Q3f8ddT07IhlkfFGbLOD69UEyGOa0OPihce6mVhxHTLZd1xyyAOoK6r2ttbs+UOATqVb6eem+LhYgHHFg4z5Z6Z0ZIFLGCbV0pcaeaNWUhRjTbt1Qu1JJx9u6VbN84ovgUf5w5+uqLjuUwjAJIA660Nt2jMe1tuwsOa0ELH/E68Z/FzrnX9R8gxadHED8b/sBf60ium13hd5BNV9o8+zm6U2M/+3u2PkvF/tqi6aF4F5AjWnIaOOrpPc5FzFNCYXH7rLg/gdZ9WiekZ6WoX+sUrtBJ/iQlSfrjP10G/pfmVhz47v8A2SPnwL+iv1WO3NeFOtFRTtAVmX4uucaaLPU0S/ChAbSxR06D9XGjNDbUmnQjlzGulP5Q5nCsaz1E2QBkrppiJIUnrpdtNMKdE55wNMSHKjQqcAHhEI7K7g8uuvudcHlRAeI6iNWh2wmqBGT0VthUztzdtMaNKaob3qy1IDpInMxZ/XT/AHGvd4norPKA9bHJE44o3j+IMPpqlKX37atNJIKgvQTYeoh6mmfvIjADK+YwPPzyeorkYYzBP+lo5PiGDkoT+sv/AJz1LWtAZqsXeAVK37/IoblYzHm2q0dubgge5QxUtdw+IcMhyAw8iDyOmGax2Sh/OxtdnorfU3eldKo0kSxid4yGRiF5ZwX56qOxQhLrTlWDoeYYd9Nt4vM1jjt9eGJgp6uMTAnl4b5jb7g+fprnTIZ8dsmMCRuBBHzVOIXQyAJ/2JIJLCkZHxQsUOjt1tlHc7PXw3GBKih8ItLG/QgDOfQjGQRzB0nbUrhaa2enmIWGY9T+q2ni9PEm2L4Q+CaGY5/gbppMxNObLqA3u2g2etc1xX5ppdJbbSbsmQU9woqWEsIqCgSJQzZJYgMxJ7ksxydUJ7avZpV2HelXcaRiLRdpWqadh9lHJy8fzByR6EeR1emzyEu+T1kQjPny/wD5pyvFmotw22e23GHxaSYcwDhkYdGU9mB5g6Y9E7Tv0fUHPntzJK3eYPn+6zz4wnjodQsZW+wVNTNBTRxNNUzusUUajm7k4AH11dPtS2TRbQ9nm1KClCSSU1ZIlVMo/tZ3iLM3+jA9ANSbZtV9hX6rjmInuq5SkqGTCJA+R4qj9sjKn9nBA651P3xabrvC00NpgrrVSxw1PvXFWyuhkPhlMDhRuhY9fTXdC4ztZK34eCgQYI7aeqox7YhopnJCkIxH3a05Q0AjtdvjxyjpolH0QDVFX72Qb7pqGd4LXHc6fgOHttUkp6fsnhY/QHVmbf3FLaWioanxOFVVWppVKypyxyVuY1z7+okT8qGDuedpdfHotWB7pdat2gdIo/Fc8lUfy1W112nDuLdFZcI55YbWMR1Ai+F6moXkwRv1VAwGYcyVwCME6aLtXM1rhgoZgKm4kQQSD9QEEtJ/CoZvmAO+pNGkFI9PRU6xmjijEcaqcmMgd/PPn565ZjZ2RgwjuCWkbgCOvNbifoAPKkXIbJ8SS90bftlmtdBFR2ykp6maqUiVFzLwKjFsucscnhBye+odrRlkTzB0yb9iYraZuH9Gryxk+RYAj8EOg1LVUlBH4lVNFCh5BpGAyfIeZ11/sc+tIje5xJdZJJ8bQzMb+JQCd6OQrEueuNdpK90GNL1HPdq/h/NtpqZYu09V/Vov9Q4iPkp0ZTa92rUHv91jplPWK3xc/wDqSZ/BV0Sn1HHisk38gvmxvqgo9bdlgiM1RMkMI6vI4VR9Tr5a7otw4TQwzVQPSULwRf52wD/DnU1dlWugzUR0izVS9J6lmml+jOSR9Ma5wySLOoJOc6W8ztXJG4MjhoHzPP2VEhMThu5tZdgnjrIeJSGVhgg9vQ6DUhNmrVtsv9ymP9Uc/wDDP/KPp+z93lo8oTGUC/FzyO+od1oEuNFJA4ySMr2wddIBo2FaiVqq5bfXwyRxtKqtkxqMlh3x66frlSxbj27VwxElKqFlXiGCDjpjsdVftS7pLx0dcjPXQgskqsVZ1HRuXccgfXn31Ym3L/crhXR0VUUliRGczMPjwMcs99Ae0WmMmi9sj4e3r8ws8rAPeHVE9tXE3iw0FXIP6w0fhzA9RKnwv/qU6NXW61n9G7pSiQtG9JKuD1A4DyGq+2fWPaN133blR8KSyNW0wPnyDj7uBvqdWBwK6lWGVIwQfLXHc6EMmPHB5CKQS72BwUSO8UtlalqZ6hIzgMoJ5sMas2y3Skv9MtRb6iOZMDiCtkqfIjtrO26bZVQe6tIyyRQJ4CurZyqk8JPkSuM+oOom29zV+2K4VFFMyBsCRAeTjyOpv0mHIaHElXiUtWi/aLbI5Lfb7gQBPRyhGbpmNyBj/NwH79KkyRzUgV8hsllPl6fLXuL2h0m96V7S8fDNU0smBnpIq8S4+oB1Ghl8eKGTHJ0DAfMZ12XsrqAy4nxAEbCKB61Q/uChGaynB3mv1skqqOoU0tV7u+ftZwv11ZFNTNfqVKa/2qjq4iMrMAskZ9fNT8tV4EUZJXPLR/bF7a11SxSuTRycmU9FJ76PZ+P3rLaOQqYH0eUWrvZvt5TFUGoq6SKnRlQCrJjjDEFsCTiAzwj7tJMNbt6S5x0e3K6pqssUluZdfCTngrGVUcbds/ZHmTy1bEO3bPFKJorXQrJniDrTpnPnnGq63v7LY9y3Se77crae3XiMYdouSTSDtKB0P73Ud8jSTn6a2eFwgDWvI6loP+FEWuoi0c3Takr9m1yFp1NMFnV4mHiDg5nBIPMrxDmD10s2uusm3USop6GCOTAxV1DGSZgf32y30Gue0d63SooqywXuieC80TCOpWTA+A4HF6jn1HIgg6qyl8aogp2mdnYRqvM8hgDSG0Twxtwtxb3Ypw8ySTapz3OFPYatXlT79pKlwqzwknzJH89HKW/JM6jgIz3zkaoaniI6d9MNrrKuBo40ndY+IHhB1FzpGG2vQ1uVK0/FavEkFT5aWKZOO4cOO+ilNIzDmxI13orfmtMxxwjWt+LJmSRsYL5+y3vd",
            "34a4eBWCNqbgratZECJI0J4WUSLhvUDOR/LyzpxqfFnoWljDxTJ8QU9flpA2fb7a4/OtxK+KCUgibIZMcmY49cjHp66fzGlwouGmlZQPsnnj5HPbXXMZz3Rgv6rXltjEpEXRK885kqFqYP0NQrcasOeG/wDw9CPI6sjZO4w8wqI1WOYr4EyMM+ETjmPMcuR1X1PJX1dTWW9LXBJJThW4/EVHKnuAcDqCOvl566x0t+opVqKG2TpVR9AzRmOQd0bD9D59uutjeRR6LG4A8FO+9LRXWS+U19hmM0yy+NGzNzJAwUPoVJH10W3Vd5a+3W6roZmNrq04g68jxd1byI5gjzB1B3LWT3dbfJUU0lM4pY+KFyCUYjJGRyPzGgNFczZIqmGdPFtFQeKeEsAUb/mITyDenRvnz1ynWoYjnPELa2H/AH/CpxskRuLT0XLLZ+0SPU6+g8uuukkUckYqaSdKmjc4WaP+RHVW9DrkEOsG5E924WEV23XG33ukqFODGxOfodWzY45zZrc1RC8M/u0bSRuOaEqOR1Xfs12vLuzdtPTBCaCjYS1j9uHtH827+Q+Y1qw2ulkrDUvGC5iMTLj4WU+Y059mmvw9+Q4fGAB+Xiss7e8pvkqo4dTLZRx1tdDTysVWUlcjqDjl+OiG47OLRVgx/wB3lyUz1HmNdNp0Rq7osmPggHGT69tOj8kOhMg8llbEQ6inOzmWGiWCfIlpyYyT3A6H7iNdam3R1EgnRjBVgYWdOvyYfrD0P4a71Q/QOe/Lnr5SvxxKdKbswHL9nd1Ldw+vKJbabaVdyWOS+08ppxFSbkghZIpiMpNGeTL6qfI81OD86svG21tfhTRR8FLMeBOWAGHIp6MMEFT5csjV73GgS4wqokMVRC3iQzJ9qJ+x9R2I7gkarC+XaphqbhHNanqZZVIr7XF8RkdQOGaEnGcrj1BC556H6vgwys753Dh4/wCdaWbIaC3lJ8FIFA5aLUlNzGOudD7HcqSr43dZFWJzGyVQ8KTl0JU9Dg8+2c6ZaCWkrfGejbjiikMZYZxxAAkA9+vbSJkMdETfgg8jSCbT/b0Bp42PUjXa8V72W0yVcKRvPxoiLISASzBe3M4BJwPLXy1oWpYseWlLc98WpvTU6kGnt36P0aZh8R/hUhfmW036BjGV3eV0COMIbEFiqrtEFLWxxQQU9vYsc+8qGWQD9ZQOZP1Hrp6tFTnETVkU/L4QowRqNdaGGtheiNPNUlIWlDOFbIUcyemT3OBqVtixVlutdDKIV8GNFaWYnjZmPPp5Z5c/LT4wmuVAvRCTa90vZhu9talS6UjvBMoJQMw5FWU8iGHCcgjscctH0tddTUtLPVUrRySypFJEJFIjLHAPHkArnlnl1GgE2/abbO4ppW/uNWFWdpmCBJOzcvng+hHlp+tlXLvFqi1xUfDAy8FRUE8SoCPsgd3IOR5dT2zTlZjcWJ8r3UAP9cLPI7aLK/bs21cKx4ZKW21QkA4WRnjC4xyPN8DUKn9mVJVwE3SQzS4HCkZ/Rxnz/ePr93nqxH2fU22iiSCqqKgRqAUnfjIwOx1+igMaRoykMEBI9Triufq8mZI6UUD41wh+UySM+8KtVNX+yitpZmqbXOBJjHFEeBmHkyn4W+uuNl2pcq+pmhqzTUsFOf6zXyfo0g+YOVZvTIx1OnXedZWVFNLbbfV+7O4xJLGSHUeQI6aRzsfxKWjqLlXVFZTGrFMkckhKllHHIQuSMBQFPmX9Do32cYc6dseR73kP7k+XyCuxJJL6rSez9v2faNkiW34WmlAkMzt8UzNzyT3J6/XRCG71E+4IaNEVacQNJLnrknCf/VtU3f8AfRqamGD9IxgUeDR0w4mQDoT0A+bEan7E35NfHvF/qacUyUhenROMNxFPgDZHLmS511F2EWNF9T4Le0m1am6qJbhbhwn9JDKMfPHTUrbtp/NVuSNwPHk+OQjz8vpoLseuev2zbqqdjI9TxVBLebMSPuBA+mmaqq1p4OInmeQ0JmzWx45cT7o5WkMJd81zlqOMSJ25Y14p5lpopWk+FUHESfLQtaks3LS97Rb61u27WQwAvUVCeGiKcFix4QPvOuf4mqPlyBkvPIsD0dZ+y1uj2t5R65bkS0XyjSfnQ18DFHA5o6EfzDH/AC6/bmp6dRS3oRpL7uQHcHojHAcH90nr+yW0uVlXS3602CtidBC7sUabkFBic4J7YI5+WNQtsbpRVkoLi8Ettqg6nw5OJRExKiUZx8Dd/LORyzpszcqMZHsk3wPaKKGveWmz0KjX7dl3r7jNaKS1w01dHhZayeDiFOp/WUsMOcdAMjPU6mUFMtPTpCpYqgxljlmPck9yepOmCC1m92WngncJdaMNDHUHrxxsVPF5q3CCR6+YGhlpha5snhIVYsVdD1jZThlPqCCNKWqwZEgYGkuF7a6kOHh+yyZcL9wo2Cj9yu6bZ2vUXEqHliThhjP/ABJWPCi/ViPpnVPCraCKNJJDJKOckh6u5OWY/Mkn66O793LT3S6U1tpnMlvtrkGVFJSaq4TkAjlhFLD5sf2dJtXKSeXnrpei4Xs+M1ruoA+qsyJKpoVaPeLZUXyWSRDPStI8ccSyeGYH5qxKn7Y5kdeXkRz1E3JdPzZZhRRQB4w4FMkUIDDHnjqAOo76E7grfzNXVdOtOlTFVD3iJXGFJGFfl5/ZP1OlAXgXCq8KlppqdlHGAjM8atzweHoO46dM6wT6pJDI+JzPQ/uP5Ui7wRWphkqaxqqaGc1Eq8Q94ALhcdgpIA+X10e2NeLwB7m1wnWgpHKnwXMZZjzY8IPXmOZ655dNTNlUNx3BVj3FFjraDhkdJpBG0ankc56qfMeej8VsNVeZaeKOMzGQgvGFPoTxDr06+mk7KyiS4SclQBc5wA6q17duKSG10SLW1ZpwyqSxLMik8ye/TnoHU1tRDcaj3WtqWgEjGN2dssM8jpW3N7YdtbAkekjZ7pdVAQUdIc8LAYw79B06cz6az/7Rvyld7z1k1Ak35kA60tEgWVQeYDSNls4PbHy1gg06XIsRMAaT1KYXaDNPGHTO2evX6dVq+JkNE/iRual34hIemO+gO567crwWujtCJNTQmfhJT4oDIysxB6HODjPQnv01/O6+75u9zqZHqq+snkbmWmqHc5+p1+2rcay4XekgN1uFHG0qCSemkfiiQkAvgEdOumTB0efFe2aKXa7pwEM/41jJCxknPpX91uoHcU0E1NFQvSU4y0rp8DMe5aViSfmATo7ZbklF7NqanhbhmqyyNwDC5aVgCPofw1xgNytOz2pbrckuVwgpmR61YvCMwxgMVyfix1IPM89KVnuRrRt+1pIvhU8Rmm9GZiqj8WOtOmalkXkyZL9zmNLR6k0qMdrnyUVrLZ04ptq2pScZiyB8ydT6q4modQGyqjlpEuW4qex0ao7jwqdAiKv62ByA0LXfUNuohNUyLJUyDxCgOEhXyJ0talmSZEQxIh7ooetfyj7IQ33lZUlxgoKZ555AkaDJJOk6Xx9x1lTdEYtBZkWvZF5iQcwE/wCn4h+YXVVXvf5vm4qe2VNV4NDHTNcqyThwi0yHnnP2UJ5Z6tz7A5L+yD27bU3lS3C02LcVBJebo0he23FGp3UleBRGxH6QBAvIZyc9M6803T2wPEuQCW1zQur81lyZQWkBPG13nt92q7FCUY0lQ1bTCTJXw3R1PzGWB/i0xW2yxU9xjhuMUEtXMGLVKIFFSpXDDH6pGfs9Mcx3wes1ojip4VaNWqYoliM/Bh2wADz68+EHHppfrKbcrXisjSS3NT0zrNBSTZWZwOjrJyUA8wQQ3UgkarifPl7XP4Y0AAnpwTX8od3QDADyikF0odnzpbLpUSRDLPFVyZZGUnPxMB8OM45+XXU4VdBZLpV3U1lOLNcITVNOrBkEqAByCOvEvCcDqUPc6Td10Eldf/GuT1s4kk8OjpbeGCsg6cTIeInueageXfR+a2ba2e1JVyxGmucbmZKS",
            "knZnqG4SoLISQ2A32m6eemjTI2mSRoZxdg+f5+Kqa9ziWkcDoqzv+6v6T3fxg6RxgFKWkyMxR9TlR+seRb6DtoRJG+eenK8VlVf7g9dWlQ+OGOJeawpn7IPc9y3c+gAA96Fe456c8aTa0AhZpm24rKVbfLfLL4sdFSQuM86eAKefr10DplqJKxrhTN7rHwsEYnm/yHlkddRa+NYwShcp1IC5J9MaL7X21d983SO30A8SVwGeRlISFOxP3ch3x20jQY7pnhkYslTY0BHLaL5RJbrxWU0xoqqL4aoEtG6N1Bbt8vMadd9xVdH7Oaqqs1Q0FXlDUSwHhLwHIIHcZyCSPLTbZbFW+zG0SUEFymuNHktJ4gChM9eAY6A50Pu7RVVBNDNGzU9RGySY7qwwSMfPWDUo2wTd24ctRzS4nRzsmAujarjbG37XtW1G6qgnqlpzUPUSDJ+zxEL5fz1lySOrvtbXXKfiknqHaZ2PM5JJOty+zjYFNu3YF8t9TVO92ooqigWOPkCeA+E/qGBU/fqsPYV7JqDdu161qt6qOrDSU7JGifA3NcfEwJOewGmeaZr4Iu66EJnxGtdlTvyCTt/Q9FkSKx1FWeMKTnTZsiu3Bs2vr47SY0N6opbbUeJEHLQvgsBn7J+Ecxq6dn+yee4QeE4MdTDI8MsZXBR0Yqyn1BGnfbnsZC70ip6p+OKhopq2YKPs/CUjB/xOeX+E6Ht1GR8wiaEXk7MafjY3tEkvvgbq+/3Txea0Jt2Z3fAamUZJ6kqNImy0SilmrGDMjzj4SeZVew9Mk6fd/wBkinqKm30xMUVMwCRg8iQvIH0zpSt+3XiooYq6cBEX4oqdiOI9TxPyJ5+WProLNNG2SYX1cf1XN8ctZIXlHaq/XHc90aGhppq6sU4EEH2YR+83Rf5+mm6wbLYzpPfplneJgRTJ/YoRzzz+0R5n6Aa5bcu9LRRJT0oSm4F4QsQ4RjTGlcvhsQ2dQE0bWfhiiiluezeeiyb+Ub7Top4bxYqOSsprnWyweKvg8KvRgMVQsTkAkhsY58XkOan+TTsDb3tM30lh3D7zDBVUUzwVdJJwS006EMrr2OADyPnph9rFggu/tG3FWTqSzTJEGI5fBGo/208fkq7Hlo9+W65QxllWCtAAHZQg/wC/R3TcmJzWRNHPF/mjw7NZGNgDOlI2PYSPlxY/Olp72f3y92KuqfZ7u+4G43a2xCe3XhQV/OdHnAZvKROjf+Eutritdv3GqVlXUy3FlIhavlZxwt1EZPIA8umCcary0SC8+0+8XFjmO1U6WuDP7ZPHLj71H01K3xXxbhaGhoqmqjlt8jK1XEyhC2RlQCCWxjGcgZz1xoYdJ9pz5BjfDfnxYS7quI2BscpFOLQT6kX+lfmnKkuVk9n+6q2lnSrQMol94WmefKPnHE4yeRDD6aWppaNr3emoZ4qilkqzLHPGwYSLIiyfa74LkegGND4qi53GqievnSp8CnEC1OOGSQBiV41HLIyeYxnPQY5yqahjg4/CjSPxGLtwKBxMepPmfXTfh4jcdtVXn6oFuAFBS05sNSHAYZxr7S05Y46k6mNROoz20QDqVRCxRfLc1v4pShaNR0UZPy1cnsgu3DQvbdv0/FVP8VTUngSR5D2AZgQOw5dBpD3DDLSmSGSIrIv9pFKCrqfUHmNKVFcau0V61dA/BOvLhP2ZF7q3p/LStpmb7M+3Dr1XrDt6rW9RBUpbYqO4hzNzMyzOHYsfUcgPQaRqizQWVDRCp4lYkhXYEL6emvGzd4z7lo/dHqpkZVy9NN8TIfQnqPUasGj2jTpMJ2gj8Z8M8nCCRnmAPX10R1PTYdRjB3c+BCMYWYYTarSzGv2pePznbnxIV4JFxkSpnOGHoc4PUffqbYqWKz7xrL3YhHBS3Gb3mooJAQElPNyjAHkTzwRyOdWwNq0r4dyztjoTqRTbepqWUGOFVPXJ0Bg0TOj/AA+9AZ9fojT9cYTuDear1HkUnXj2fTX69zbg29OtkrK3D1kUi+NBO+MeIF5FX8znB8tM+3NhpYaGVJKj3ipqpUnraqQ8UtWy/ZB5AIg5YUDGPmSWyjgEahQR9NEFg4wOWmKDT44qd1d5oPkavkyxDHL/AHBxXy8r6keQKoXeG0q2kraipCtLFK5fjA89B7BtyjubyCscgr0XpnWkKi3iRcMoI8saWazYtBVOzrGYpCftIcaA6h2eL3F8DqJ8Chjmlw90pCptjWaJlKwvnz4zotLs6hniX3d5IJPQ5B+mmui2OYCAtfOVHYgHXvcG0L8bNN/Ry4UkV3T4ovzjCZIJP3G4SGXP7Q6eR0C/65qAva4fVQbFltBDX9fmqGltG3dv1u7KPdcSE1Tm4UTFcmckcDxJ5uGVTwjniRdWhsi0p7NNi2iuudOIay02iWSaEgB0knkDiLPcjhC6Y/ZvYN0z2ZLhvegtNDfjJxLTUDGeONRyViXz8fXmp5DvrzvDYVdfZo5Jq2WqRZfF8IgKvFjAJA64HTOjkePPh44eY7eBXH6pvh1J2XFHi5LtrRW7m7obeB4WOvzVX7MjqhEFLutZXyvJLKp5h3JZ2B9M4B88afYNg2220SSzXiRKWJObFEXCjvnp9caIWzZK22sojUhIwwdevTHCcfXH4aejb4aiMpLBDLERjhdAwI+R1r0WCWCHfLYc7qFHWMqHLlto4CqW10NO4qKqnhaGGqkLRq+S5jHJC2e5A4v4saKJSDOANMl1sUdnkNRGhNE5ACnpAx/7T+B9Ne4KeSRTkgjGCpHLTAH2leSOnILBAY8EDUwyM8fAV5anNQ8LDAwh8+3prrHQZ+WvdyqpZmuFYt1gmst1p0rqOIBqU1SYngRhkBXHxLgHpnGdJH/pxTtULLBcamOMEMEYLIP9QOdPDwccwlZQZFGAfTUza9ZYLXdEtl8oFFJUtmnrIyyGPzVsHmP9vkdc9ZM7d7hWxwaRdJk2ZbYqCnxLb41kccRkpkCgr2JGcj5cxqzY3hqBE0Ssq+GoPGMc8aHVFsjppXEFOEp5AvhmNi4kTlzB78vLXeuqZyV8MiCPPMFcsfr2034WY50VzHooNA8F2SuNLIY6jCnmVf8AVcenr6amR1RFQY542ifCsFb9lhkH7v8AfRKz2laqOOaujBVSGSIjm5B5Fs9B6aB76ucVLuMlWDstMgkUA8RIZun399EmncRS+JR2NBkY6aKwDmufLSFZt20lZwJFMCxOOGQFTkdcZ6/TTnQ3GOcgEgE+vbVu0rO4HxRtYw2BjX0Uoz0GvULqwBBGlm93m+2mvmYQwPQH+xZYWYYx+uwJwQc9gMY76zSHbyVONhe7aDSao6dQQcDXcoPLVeSXjc13kpUoTiMuvi+BTlBjPPLuTgfLnqxxqkSWtT4zGBZB9Fz4fTX4oCOmv1VV09FE0tTNHDGvVnYAaV6vfFNIzxW5DLjl7xIpWIH07ufly9dXMY6T4QoXSK1lKlTX0cZAbwuKZh6Y4R+J/A6hXiunKrFQELPxc2kB4VHyHM/hoYL/ADcSU8MU71UwaRpF4csFwOeSMYyMAaFtQVktTmcTTRE5Y1lQxIHkFUkH641YItjqcpGQ0iL7hromallSjuAIKyomV4QR0Ocjn5Z17sw4qdlCTKqOVXxh8XD2z546Z7410pqWFFCRRKiDoqjAGi8MCxoMDXrto6KlzrUGQYBGO+deUcrkAddEHpg3PXFqcIc6rLgoUslVV7pKFh7yxjRujkEgfPy+uu8sVFeIoadqiFVqJURJZH4VjYnk+ewHM/TQq4UJohMZziOIEsT2A66r8SVULGWGOP3aRuP3GRf0YHbHL4W8yOWT00iRYwfz5KwvDRytX7cgpqGnioqPdNvrhF8MY8cLxj5dAfl8tPtGvFhZo1EwAPY/UHWTNq3K03Jyhi91qxgMUAR0P7wHJh5HmD560ftKd/zbBGkgklXrg9vPGj+kOkdKWX0XgPinZ61aKB5Scy4xGvr56QWsN1vFRWzRow8QhPEd",
            "wnFgZJB+bfhp7RhhfEUcXfI1341xkEAfPTGOFEuVQ3e0VVphWOvt0kFIuFV2UPD/AJhkD6kHUVkusMCNZ7maaSNfhjqE8aFvmDhh9D9NXPHcaaMsj1lMoYYZZJFwR5YOgtw2daa4Ga01VLSTnmYUkBhf+EfZ/h5empB5HULy9ypK4flBX3YMoj3XtWYRZwlZb5g8Uny4gOfoTnRG2/lqezYRj84z3ejm/YNCX/FSdMe57APcZ6C9UMctLOOBo5AGRx6efzH4ay9D+TjTn2uUAWZZdplfe2ink+JGDACJieqk4OfJSOuvHssW0qNcrce3N/f0sstLdrTZbiaSrXjgauUU5dD0fhJLKp65IHLQOo3xdq3i8KSnp4QSA0C8RYA4yGbt9NOtult022spUEW/wmjeokJjyBlWbJxgcjg6T/6P2j3inNBNXyWxuFGjEUhKjoGRyvMeYPbmD21gmYZGkNdRVjeCgdRZa+5+HVSVElS3iKHM/wASgFgB1zzAJOBy5ZOvtPt6OStSNY3aVpCQyuQwJ6kEHl9OWnyankkSGjt9MkdLTysWDNw8R4SAc888z11GjpKyzSNVSUaugU8TRvxcK9/Ij7tLJjfK4OY4muvPK0LxbrcsdwqZfHM0UINPE7dScguSe/xDH0OixhVuuoFEYngEtpk8aniX46MnLoPND3Hoc57HsZ8Uiyxq6MGRhkEdxpmin7xocDarIXanp1HPtqWEHEPLURZOHvrqKhQOurCV5tUgqBqJUkDHrr2apADz56gzS+I3XUV8Qv/Z",
        },
        chibi = {
            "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",
        },
        wall = {
            "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgFBgcGBQgHBgcJCAgJDBMMDAsLDBgREg4THBgdHRsYGxofIywlHyEqIRobJjQnKi4vMTIxHiU2OjYwOiwwMTD/2wBDAQgJCQwKDBcMDBcwIBsgMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDD/wAARCAIkA2gDASIAAhEBAxEB/8QAHAAAAQUBAQEAAAAAAAAAAAAAAAECAwQFBgcI/8QAWBAAAQMDAQQGBgcFBAcGAwYHAQACAwQFESEGEjFBEyIyUWFxBxRCUoGRFSMzYnKhsSRDU8HRJTSCkhZEY3OisuEmNVR0g8IXVfA2ZJSz0vEIN0Z1k6Pi/8QAGwEAAgMBAQEAAAAAAAAAAAAAAQIAAwQFBgf/xAAyEQACAwACAgEDAwMDAwUBAAAAAQIDEQQSITEFEyJBMlFhFCNxBjNCFYHBJENSkaGx/9oADAMBAAIRAxEAPwDxxxUbinEph1WspDKUFIkSBJmlSNKiYVI1Qg5yicpXKNyBCIhNwpCE3CGBEaFK1I1qkDUMIxEIKEADgSOBKkZO9vNVt9G+oQ3KGs4arapK4jGq4+nlxhaEFS5p0KDIdaKze5rv/QVb/Wa67Xp4y0AUsR/N354XjgrXL6P9Ets+itgaBr24knBnf4lxys9k+kXL9i2CJ9ua8wULYQes8qbZN39nsHcVze3lV0lwjiHLC3Nkn5oh5rwPIt236j/c2xXgpem62/SXo3uDgMvpNypH+F2v5ZXzq+FfW9wpI7ja6qjlAcypidEQeeRhfLzKF8O9TzfaU7nQuyObSR/Je8okpVpoxS8MxfV/BL6t4Lb9V8EeqDuVpUZMVN4KzFSnPBX46brcFdgpR3JsCmVaakOBotaiojgHCs0lIMDRbdDRjA0RwIy3UfDRb9HRjA0SUVMG8lqQtDRwToUgFMByUUsYCuyPws+ql4q1AZUldhQ9KBzUc8uiqOm14q+KKS+KggpwqSs3pfFOEqfCaWZ6gnOqz55SeafI7KryDRPgGxGynPFWI5iqYbqp42lAQsmYppmKBGcJOjQCHSnKswyZVfcClibgqE0vMcp2FVGFTsOiYmkr3KB5TnOUZOVCFacZysyitX+kW0sFmx+zQ4qa133Aeq34latWehiknk7Ebd4/Bb3ontboLHNd6luJ7tKZjn2Yxo0LjfM8t8bjvPbL6K+0jpLrUMoaINiAaA3cYByC5LV8gHfqtXaGp6aq6Np6rFnU7N55XzFtvZM66/Y6GxxbsRctyiWZQM3KRg71qUaT46W86P8Akln6TzD0wv6TbC1xZyIaKSTyLnY/kuaiGXBb/pRd0u3TRj7Oga35vcViwMxqV9m4v6TjXP7i/RsxhbNLgBZFMcBaMEmArmUs0c6KKQpjZMoJyqWREJGqaQpCE0hAdA3RWYpMDiqwCkbwQwJpU8x01WhBMsen5LQgKqki2LNWOXPNWI3+Kz43cFaiKokh0y61xUzSq0blO06KlosTJUIQlGBCEKBFSpEqhBEqRKoQEIQoQEiVChAQhChAQhChBrgonHCleoJeCaAjGmRN6XxULimq/BC9FJnQqVUonKw1yrcf2GTJkqaDnglSDpipUiAgEVCEKEBCEKEBCEKEBCEKEBCEKEEQhCgp8TFpTMK4+MAKu9uFtZQMSJUiUI9hUzVAwqdihB+Em6n4S4VgCEhJhTEJhCVgBjdVM1uiYwKdo0QGI3M04KJ0Y5K61m8nimBStAMownPFIYitj1MJrqPRJgTLhYchXI2lTMpMFWG04AVbIQxU5nfFABkyyNZ8yF9d0sIpLVTwDQRQtZ+QXzDstRetbUWaEDIfWMBHgNV9R3BwbA48sLDzpdaJMuh7PLb881F7nOcgOwF02y8nRwkLkJXdLXSP73LqbGcRZXz/AJLfTEdKuOnZUz95uPkvD/SRafo3bmvDRiOsxWM8zo/8wvZ6GTqt1XGeme279DQ3ho/ushhkI/hv/wD+gF634LlfVo6v2jFdHGeVFiQsUp14JF3zKMazBVyAYIVVSxvxhMhW8Nukxotmi4Bc5STcFs0c/BPhNOipXYU5kxzWdTTZVgyZTIg6aXAWbVS5yAp6iTis2d/FXxWiSZVnk1VZz9UtS7VVnPIWlLCksh6e1ypCbxTxOO9MkHS2SmkAqv0qcJR3p0hNJ2gdymYB3Ko2RTMkQaDpaAShmUxkinY4JWiCNj8FIyNSNaFKxoQwIzdwk4KUhMIUINQhChDNv0UlwmobNT56S4zhrscmDtFepyCKioCyIBscTAxoHcBhcDsNB6/trW15GY7bAIGeD36uPyXXX+fcibC32tSvnn+ouV9S9Vr0jqceGLTn53GSZzjzKs25m9M0eKr7i0LOzM+e5eYm8jprR0LG4a1vcFapHdZVm8Cp6U9ZZvjp5y4P+QTX2nl+3+vpArP/ACcP6uWa0YC2dv4/+3U7vfo4vyLllbmF9t4f+3pxLf1D4dArUbtFWYMKVpwtLKyyHkc1K1+VVDlNHwCqZCwAXBKIypKZoKtGIKtjopbvglAKs9CEoh8ENCMgaVfhCjiiwFajYkbGRLFxVyJypt0UrX4VMkWo0IyFYjIWdHIVZjeqmh0XQU5V2PUrXKtodMehCEA6OQkSqBBCEKEBCEKEBCEKEBCEKEBCEKEGuChlapyo3DKaPgRlJzU1WZGKIsV2itCMCmYo2jAT28ERCww4T85UIKeCkaLEx4SoQqxhUIQlGBCEKEBCEKEBCEKEBCEIkEQhCgp8aSjQqnIup2j2L2lsR/b7TN0f8SD6xv5LlJJWg4IIPceS2spGp0cZem5BVmmcAkT0hF0ZB1ClY1Sy+CWFuSnAOjZlSdCVapqckq62iJRIYr4yOShctuooyBwWbPAWqEK7VOxQBTMQAWIgchXom6BUI38FdhfogwFtsQQ6IdwTWSodKlaCROjweCAMJxdlKOCoaGOj9G7Ok29sox2ZS75BfQl5/uUv4T+i8D9FDOk9IlrGOyyR3yC98vP9yl/CuX8k847Lq/Z5Qz+8O/Euqs32XwXKs/vDvxLqrP8AZHyXhOT+k6dRvUsm6Ard3oIr3Yqu3TdmojLM9x5H5rLgdg4WvRS4wrfh+Y+Nel+GLyIatPnjckgfJT1Dd2aB5ikHc4HBQV1/patDrZtO24RNxT3NnW7hK3j8xquNcvpEX28o5MvtAnCN5MKTOquRU3pfpn4wtijl4LAhdjC0qSXgmwh0lLKrrZMrFpZeCvskTxiHSWpfk+Sz6h2isSu/NUah2ThaIIqbKVQ7VU5JFYqCqMxV4ghlwkExUDjhNL04pbE/ilEx71RMiBIUxDUZMe9SsnPeskTp4nUIa4qHcirlNVZ0cdVhxzZ5q1DJwStBN9k/ip45teKxY5vFWoZtUrQTV38pucqs2ZPEiUJMo3y9G0v91NMix9pKjds8zec31LfN2irs8RbGj7O29FNGYdlhVyD6yumfUknjgnA/IK5eZelrHEcG6LVoKdtssNJTNAaIIGMx5DX81z87y55J4k5XyPm2fVvlI7FaxEa1rMzrErLAW3Zm81huf24Wo0sYUtOcOTHcU6I4OVg47+ndGS/cMvKOB9Ibd3bGF38SiP5OP9Viro/SczdvllqP4sc8H6OCwOjxxX27gT7VJnEuWSEbwTwlDU4NW3SkapoXclFhDTg5SsJp0z8K+07zVjxPVuKcjgUoUXkuQqpqT3JvrJ7lW0MacZCsMIWVFU5VqKfKGFiL3FJnCiZICpRqkaGRLG5WI3KCNimY1VtDotsKmYVAwaKdqraGJhwQkHBKqxhUIQEAioQhQIIQhQgIQhQgIQhQgiEIUIIhCERRhCY4KZwTCE4CDCMKQhJhOmK0ATwmhKFGQlBSgpgKcCq2hh2UZSBKlwbRUJEoUCCEIQICEIUICEIRIIhCFBTzv1upJIfK5w8TlOismzV7cYbzaaSV7/3m",
            "5g/MKsnjTgur9NP2Z2c5tL6DbdEHSWWunp4zqGSddv56rhKv0W7R0mXUxgq2Dhuv3T8ivoCxXoOaKStOQdGuKs19qOstP12HXC4nMqvp+6lis+VLhZL5bXEV1uniA9rcyPmoaWeMOxLofHRfTU0W7lr2acNRkLLrbDaK8H1u2082eZjGVyf+r20vrdETu0eO2wRSjK36WljMeoW9V+jOzSOL6CWroJDzjk0+Sz5NjNo6Al1BcKasYODZm7rvmFsq+Xqn7ZPqIpT29jhoFiXC37udFtz1l0oDi6WWpiA/eRDpGFUprrbas7jJ2B/NruqR8CulXyqp+mOpI5SeDdzooWLUrSw53SCst3VeQtCnGXoYlYdVMx2OarNKmadExC01/inbyqh+Cnh6bBCy12qla5VGuUzHKqSGO09EP/8AMe3f7mb9F7rfXbtBMfBeBeiuXc9I1o8RI35he+3lu9QzDwXF+VWcdmqr2eVRn68n7y6uz/ZnyXK4xO4feXTWU9XHgvD3x2GnSqNdmhCv00mMKkzkp4jhcdNxkpL8Fs1qGbZ2Rm0mzdRRjAnYOkgd7sg1H9PivBYnPeXCVpZJG4se08nDQr6LppF5X6WNnPoq6C+0Uf7HXHdqWt4Ry8nfEL6N8J8gr6+kvaOTfXhxLuJTCpy1Rlq9MYxWuxhXKaTCqBinhGEcIbVLLoFoRSLGpnHRaNmo6/aW4voLT1I4f7zWPbvNi8G97v0Rc1BawqOlmR+VTmfkrW212Kk2WsrLvb7hWVfqzgattQ/ea+M6EgcARx0WK/UqymxT9CzjhWmGcqpIzKvOao3MWtFLM57FWkbhaMzMKnM1OKVicJC5LIFC44RIPDk8FV2uypAVCFuI+Ktwu8VRiPBWY3IENCJ6tRPWdG9WIpErGNNkmiUyqm2XTikdN4pcCXHTeKqOi9f2hslFjLJaxryPBuqiMq09io/WfSFSgjIo6Z8vkTosnNl9PjTk/wBh6vMj0q+SbsYjacZWA5mq1rs/enx3LOcF8hk9k2djcRG1q3bQPq1jtb4LctjcRAqi3GhkyylCQ8ULnfpZYcz6WIf7Et1d/wCErWF34XZaf1C5xzdV3e2Vu+ldj7lSgDfMJew9zm9YH5hcBapxWW+mqP4jAfyX174W36lCOTyI/cTAIwpjHhN3F3DIRbqbu6qxupNzVAIxjVOwIaxSNaoETCAFLupQxKxiHJBUrJ3NSdGjo0Al2CckhaED8rMp4+C0qdugSsdF2PkrEarxjgrMSqaGRYYFM0KNnBSs4qllg5CEKsYVCRKEQoEIQgEEIQoQMoymJMqEH5SZTMpco4QdlLlMylUAx2UJqAiAc5NKUlImINRhOwjCICPCMJ5CTCOgAFOCYnhBhHBKm5SpQi5S5TMpQcoE0dlGUiVAOioQhQmghCFCaIhCFAHmqcFzVLXPsH2u9Pa3e32nwefe1dLG9ssbZGHLXgOB7wV0oW6xJVYHa8Fs2a+PoyIqg70fDPcsY6cEY3uKvaU1jK8O1qqSKvh6WmwQdSAsOendTvLXDGFFZLvLb5g15JiP5LqZIYbnTiWLBJC8/wA745WbJFc4HJuCBoFdrKN8DyHNOFTIXj7uO6pYzM4sY4NcMOAI8Qs25bOWS5NIr7dBKTzDd0/ktLHikwqouUXqYndo4e4eim2VOXWyvnoXHg13XYfMLlrz6M9prcDNTwxXKnHB1M7B/wApXseO7RSQzyQuy1y218+6v8litw+bJhJSzGGup5qWUaFsrS0qZpBAxwX0pMy33SPo7pQwVDfvsB/Vc9evRVs/dWF9vkktsp1zE7Lfi1drj/MJ+LEXxmmeGpzV2d+9FG0lpDpaRrLlCPag6rwPELjqinnopTFWQvgkGha9u6V3K+RC1amO0K0qQFQNKkaVeQ6b0eSdF6QbE/P7/HzC+kLq3NLKPAr5c2ZqDS7V2afPYq2fmV9TXAZgk8QuN8tHaGaKXrPKJ27tXIMe0t6ynQLHr27tdKPvLVsrtQvC3f7TOjA6KMaKUNwmxDRS4XDkX6OhdgqSuo6e7W6ehrGB8M7Cxw7vH4JjBgKWM4K0cTlT41qnH0UWRUkeEXG1T7PXaey14OYzmml5TR8iPEcClFIvXNt9mYNqLSYsiKsh69PUc2O/ovKaKSppKyS3XWMw18Bw5h4PHvN8F9L4Pydd8fL8nPnVgjKInkfgFK2hPulbtPFk4CsVEUdNE+SQfVtbvOXZUt8lGHMuo6utqoLTbBmtqjgHlEz2nnwAXs2zdmpdn7VBbqFuI4hlxPFzubj4rm/RlZTTUM1/rY8VVfqwEashHZHx4ldPQ1wqZX49k4Xmflud0sjCP7mquHgXa6hFz2XulCdfWKWSP4lpwvFbPIai0UUru0+BpPmBgr37AdFg6gjC8EooTROraHGPU6yaEDw3t5v5Fd3hy+9P90Z7V4JHNwmOCle9QPeuyjGyCUKpK3KuPOVXeNU4pTfGq741puZooHx68ESFIRp7WeCtdGO5HR+ChCKNpBwFK0FI94hY5xTqSQTU5cEoSRhUrXKNrU8NRIiVryguJKYE4IBHrpPRRF020d5rCPsoo4gfPVc0uw9EDcWy81ZGstUW/ADC4/zlnThSL6PMjpqt2/MT4qu4KZ2riUwhfKkdL8iMC26D7ELHaFsUQxCFntZZEm5oQgLHmlhZhwQWPGWuGCDzXklupnWy5XO0v40dS4x/7txy0/Ir11owMrz30hUvqG01uu8YxFVt9TqPxcWH9Qvovx1r4so1SZitj28lbijCRC9hpzxcJWjVIlHFTSEjQpGhRtUjESDwE7CQJwQCIG5Ugj8EMCmYBhQJJBFwWjTwqtTjgtCLgq2x0hwbhTRhIG6J7BhVlhJGpQVC3ipQVTIdD0IHBCrLByEIKhAylyo8pMoiEhKYXJjnqJz0/UHYmc5MMgUJcTzQmUSbpNlAKaOCUDVK0HR6EIQGFQOKEKAY7KMpmUZRFH5Qm5SokFKRCFCAjkhLyRINyk3kpTHJcAPBTg7ChBS7yfAE+8lyoA9ODlOiJpPkJcqEFOBSuIdHoSAoStBBCEJQniDmmmyH6xHiDzUVNUzWA9LSA1FqJy+HPWh8WeHgtaeJkzC1w0KzCTSzGN2reRKdSz0a2tOopp4aunZUUzxJE8ZBCeCFxbBUWOc11rBfSPOamlH/ADs8fDmutoK2mutMyqo3h8ThnRbK7NM04YTrSs11koJRkkxniFmoWj37M7enfB0Fzpt5hBJCwLhQvgeSBos21XCWgmB3iYydQuxjlguNNvMIJwuTzvj42Ipkjj8YSLRudG6CQkDqlZ5C8VyaJUy64ZJLBEZQhZhBQVIyZ7DlriokIE02KS7ubhsnzUtwobLtDCYrnRQ1Id7zRlYSWKZ8TstcQtVPKtpf2suha4nN7Q+hCll3ptm7i6medRDN12rzi/7G7SbOvLrnbpHRD/WIRvM+S+ibbXOcNStgTslYWSNDmniCMhel4vyimsmaoTjM+R4Kno5opRoY5WP+RC+tg/p7dBL/ABImn5hc9tTsNZL1RykUTIJw127JC3d18eSvbL1Rqdlre93aEIY7vBad1XfIWKfHlhprxPwcjfItyvfpxS2dxbIArW0keKve71ToOrMPNeFmthhugzsqbWIKUjRQ0RzA3yVnHVXCsWMtbGt4JQgcEiqQBxOhC5/bLZan2lpBJGfVrhBrBUDi09x8Fv4T/JbePfKqXaBXJaePWqvqIKx9tusBpq+HQg9mUd7StiuD7pV2+zw53q+Ub+OUTdXf0XV7WbK0O0lLuTs6GpZrFUs0cw+B/kub9Gtqr4trri67vZUPtsLaWKVvZcTqXAcjhe8+P+VV1bhP2jLOvz4O9u0jKO3lkIDW7oY0DkAsrZ1xD368U3aqpLp2xNOg4ptgOS5eb+Qu+pOUjRFZE6uF2Wrxv0g0/wBFbb17QMR18MdS38QG479AvXaZ+MZXD+my0dNaaK7Qsy6hl6N+Ocb9D8nYXrPiOQra",
            "Yte0ZLYnm8lXpxUYqvFUXk7owowSvVxnphlE0xPvc1I1+VnRPVuI5VqYmE5OU0t8E5qkDUwpBupcKfo1NbLbJertTWin7dQcyu/hxjtFCUuq0aK02fR3sp9P1guVcw/R9O76tv8AHeP/AGj81l36AQbVXqBrcNbVkgdwc0OXudtoKe20ENHSxhkMLNxjfBeO7aR7m3t6bjttgl/4MfyXPhY3ZppcVFGF0WOSN0q1ugphbqt5mIQxLuKcNRuIkIGtwQfHK7j0UM3Ni3P/AI1VK781xco3YXu91pP5LvPRwzo9grcffDpPm5eb/wBRyziZ/Jq46+413MTCxWSMphavm5vIQFsUn2QWXhatL9kFmtLIjk+IapvNSwDVLxod7ox/kZ+ixjqLA2wtQvez9ZRt+1Ld+M8w8at/NdFJpGqR5r1Py8vo2w6+0kUx8nmFoqvW6COR2krR0co7nt0I+atqLaCi+hNsH7g3aO7fWt7myjiPikrq2ChpjPVSCNg71634/lxu46m2YZ1tSJ1DXV1FQxdJWTxw/icoLfbtoNqWB0H9jW069LI366Tyb7PxXT2XYOx2pwmmp3V1VxNRVHfcT5FYOX89VQ8h5HhQ5HJx7UUUv90p6ur/ANxTucPmrEN9gbNHFW01TROk7InjLB8+C9JjdGxgZCGRNHANGAPgqO2rYKjYy7mpALGUkjut7JDSQfMFZ+D83Lk2dJDSoSWnM5zwTgqVle+W0UUkpzI6njLvxboyroXqU9MzjhK1Ts4KBqmYnFLtPyV+IrOpzwV6I8FVIsRZCkCjapAqiwcFKFEE4OCVjIlBRlR74SdIlwbSbfSbygL0hk8VOoOxM5+FGZFE56YXp1EVyJHPUbnaphckzqrcE0kBUjdQomqRvBLg6ZK1O5prNEo4pWg6PSoWRPexJL0FpgfcJv8AZdhv4ncAkwY1CU3eKzWWC63DrXe5Ohaf3FJ1R8Xc1UoZZ7beaiy1NTJURmIT00sh62M6tPkUYoWRubyN5Vw496eHKzqJpMHJwcoQ4Jwch1J2J95G8og9KHIYNpJlGUzKXKBNFKRKUiVkGlNTzwTE6ICEIRFFDiE9sneo0KEJxIEoeq6XJUDpZDvFCrbxQhiJp5YXKtVxCZh94J5coy7CznTK9NLjMcgzyI8FQe2ostYbjaAXxvOaimHt+LfFTzno6nPIqUv6uAipNPUFwU15OjtVxp7vSNq6J4dEeI5g9xVshefvfUWarNztILs/3mm5SjvH3l2dputPd6COrpHb0bxqObT3Fba7d9mOyjPRaD86FXLXcpKCYYJLDxCz8JRrxWxNSWMyNHexyQ3Km3mkEkLEr6F0DiWjIWPb6+aglDo3dXm3vXYQVMNzpg6IjexqFxfkOArotr2UyicyWlNVu5sbA4kP0HELHlukbeyCSvGW8adcmpGaUML2EYWUbueTUC7O5tSfTA4momkaqgLsOYVqGtilxrgpXW0DDdtzQIwQrnTFoVa37piGFLKw40VsF1Hj4NKiqukGCsXY2To6W40B+0o62SMDwPWH6qxSP3JR4qjaj6ttrd4OAqoYqoeJHVP8l0/quVEos30yINo48yZWPT9WQLo73HvMJXO43SF55I6EWdXaZN6EZK0W8Fi2OTLcFbIXI5EMkX+xEIKUBZQAApA1NCshvVXT+P4b5PbPwhJPCu8aLmtg5SbPWV8vbrKuWUk9wOB+i2doJ/VrJXTZx0cL3D4Bc/s4z1TYm2xcCIN8/HX+a30p1Vyz/Ar8kNbMaiqc7PErVsDdHFYbNXk9y37CdHBZrI7FsY2ojhwUl0oorvaKmgqNYqiMsJ7s8/hxUTVYhkwFs+H5n9PY4t+GV2R1Hz1XWea2189uqdKileWvPvjk74jVV3U+OS9k9I+yn0zRi529oFwpW9n+NGOLT49y8xbGJm7+oPAg8Qe5fSuNapxWHOsiZUdOe5WYosBXBEByUghW1MztFdkamYwKURY5JwZjgn0GETi2BjpZDhrBkr0T0UbPupLbJd6xmKuv6wBGrIuQ/muK2dtTto9oIaEAmmhPSVR+6OA+K9okc2nha1oDQNAByCx3z19UXVxLBOW6Lx/0js6D0gTHlUUEbv8AK8j+a9ZpJeljyvMfTBEI9qbLOB9vTTwE+Ra4KiCySLpejmBhKG5QGp7G6romQVkWVIIvBSMGikx4JgGfc2bttqHd0bl6DsVH0OxFnj7qZv56rgLx/wB01f8Aunr0nZyPc2atjfdp4x+S8p/qeWceK/k18f2WiE0hTkJhavniZsIg3VaFN2FTAVqA6Kua0sTJs6qzTtVdmrlZDtwLf8XCMLfrWfpiNL1g+pdgAKolqZ8qrWVkNvoJq6sf0cELd9zjyCt5939bydgJFYjm/Sc2jGzL3VD9yqa9rqTd1e6bOgaOJysvY7Yuap6G9bVsElb2oKMjqU/w5uV/ZmhqNorp/pReY3M4i3Urv3Efvke8V1krlZbyJcer+nrf+Q4n5Y2SVrG7rQGgcAFXMjpEpYZCpooRhcYYjgbrqsH0pT7uyhoGO3ZblPHSDvwXZd+QK6iOLDlyO2svrO2NpogcsoYX1bh949Vv816D4Hj/AFLu/wCxXa/BEGhjQ1owAMAdyANU4DKe1q+ipYc6XkRgU0YTANVLGE4hYgyMK9DyVOIcFch5KmQ6LTSpAVEE4FVjjyUhckJSFAYC8pN8ppTSdMpkgNjzIU0vUZPekyrMRW2OLikye9GEiOA0XKcCo8qtXXOkooukrKuGBn+0cGpZWQj7YUzRCkauXg2qNaQyy2usuB/iBvRw/wCd2AVdhtd/uIzc7jHb4T/q9G3ed8Xn+QWKfOpi/DLEa1ZcaShZvVlQyLwcdT5KtFcq24aWq2SOjP76p+rYfLmVdtlhtdC/pYqfpZv4sx33n4lbLTkatypDkxs9DGBFs5NU4N4r31A/gQ/Vx/HmVt01NBRwiGkibDG3g1gwFOAO5IQrdGFzouL2t+o2usz/AONHNH+hXaLiduHf9rtnmeE7vyCePsDNLeKN496jyjK1GUnBTwTjio28E8JQkreAShI3gEoVTLUPCeExKClHHpEZQgyCpCEqEoRN1G6nIR1kG7qN1OQppBu6k3U9COkIToUJXcUJhDwu53+CilgjqI39f22cG+avQVMVRGJIXBzT7Y4FY1zhe+kdPCPrab61vw4/MKzRWSGrgZW2Wqdb5ZG7wZjehcDrq3l5hJ106MpdS3VjeOVGDyVKrqK22jF3opIwP38DTLGf5tTY6yGrbvUUzJj3sOo+CDgPG3wXTxWeyep2drDcbeC+ncc1MHJw99viq1srLrPPJSywwzTx/ug7o5HN7xnQq4+4NgPQ1cc9JJ7lQwt/MaJYpphlOMlh21BX09yo4ayjeHwzDLSFPzXnFpuLtmrj0tPmW0VD/rox+5cfab4Lv21LJomyxODmOGQRzC31yZz5xSZOXAcSoIrvNRyB9K8tP6qpUy5VZao+Slo6lszbrTukaSZTq5qx6mEtcdFSo6uWllD4XEEcR3rea6K4wdJEQJAOs1cnncFWfcilx0xHDBSKzUQljiCFXIwV5G6p1y6spawHKWElROGiliVWAOkttVJDCBlX215PaKyqX7EKZRRBhrCZknYWXX1XQbW2Kr5TmSiefEjLf0SxyFh0KwNuJZIbV62z7Shnjqmf4Tr+SurX/E0Vyw7i7MyXLmJG4eR3FdNLVMraGKri7E8bZB8Rlc9VDEjlyJLpNxOjBl6zTbkrdV0w1AcOa42ifuuB7iutopOlp2lYL469NCZKhCULn9O0sGEbxV6LVipbmCrsHYXqfgqp1ch1zWaimz0ct6Speg2PuTuG9FufPRVnfUWilh92nY3/AIUelo/9kpW/xJ4o/m8KKtfqGe60D5ABLzK/pOUf3kwIoxDityxHrlZLGhatoOJcLBYsgyxG4UIQuWOTwzlujlwm3uyUkcz73Y4N8v1rKaMav++3x7xzXaKWGXcPeF6P4v5ifHkq",
            "7HsSmypSXg8SpnNqWCVhy0qwAuk262SfQ1D75Y4yYXdaspIxx/2jB3945rmopGTRiSMhzSvolHJhbHtFnOnW0O0VSsmeHxwUjDJVVBDIGDi5xVmeaOnh35F2Xo72cdQj6cu7MVs7fqYj+4jP8ytEp9fRWom9slYqbZmzBhIfUyfWVEx4yP8A6K5VVQlGAs2/XRkrGx0/AIgJc0ElVwrb+5lm54Nu1O6rguC9NLcVWzkw5VErPmzP8l2tuqI2yhueK4L0w1HS3/Z6jByGGapPgA0NH6qtx/uEb8HNNcpGuCgJTd8hb16M79l0OwOKZJNjmqwlUb3byYBHeqnNnq9eMRXpmztyiNmoYZOpu07P0Xk1+P8AZVQPeaG/Mr0Cjbu0dO3uhYPyXlP9SJOqKf7mzjnZRvbI0Fh3h3hOLDyXO0Va+kIwct7itylrWVLRuHDu5eBsqw1D90qaHRMwcqWPRZmsCmSsOCpCcqIJ2UqlJRa/BcmV5uK5S4yHa/aNtoiObRa3CSseOE8o4R+Q5q9txeHWey9JSs6SuqHiCmZ3yO0B+HFXtkbHFs9ZYqRnWlP1lRIeMkjtXOK6PHSoqd35fhf+RX5ZrBrYYw1gA0xpyVZ5yU6SqiMnQb3WTmsWGc3J+RhsTdFM3RKG4QRgqgJNCMlcDUyes7YXmfiI+ipgfwjJ/Vd/T8V5/SHfuV2l96ulHyAC95/p6tRq7fuZrfJaCcEg4pwC9YYx7Ap42pkbcqxG1DQYOiCtRHGFCBhPacJGFFoFLlVw5LvpC0sZSqFr1IHKaDAcE0hOWFd9sLDapOiqa9j5/wCBB9dJ5brcn5pXbCPtkUdNcpq5g3zaO8HdsGzMlPCeFTdXiIDxEY6ylj2IvNy12l2nqXsPGmt7RTxjw3u0QsNvylNf8kVbZfuu0lntA/tC4wQn3XO63wHNZDdrrhdMN2c2crqsO4VFU31eH5u1PwC6G07GbPWYh9BaoRLzllHSPPm45K2gDjBIAHADRci75ib8QQXXhw7bBtRctbveo7fEe1Bbo+sPDpHZ/ILRtexNjtrxL6n65U8TPWPMrye/rf0XQSDGVEuVby7bP1MzuXV5hMx4Y0NGGgcGtGAFKyRVE4FUxm/yyK0vwv1VxhyFmQu1V+E5C7PDufY0RelkcAgoHAIK9IhgXAbTP9Z9Jdui4imt73nwLnY/ku/XndM76Q9Il+q+LaRkVE0+PaP6qyPsD9G8GJwYpN1GFqTMrQgapGhR7yUPwgyInGE4EKAOKcHeKraLUybKTKbvJpchg2kmT3o3io95G8hgCUOTwVACngqdQ6TAp2QoQ5ODkuB0k0RomZRlKQchCFAhgdyEIUIeEMI6zXatcC0jwUGyFQaaKWjeetSSmM/7s6tKdvrNmmFDe6ep4Q1I6CTwPsn5oxfk3zjqO9ZKHDqnIPJY9x2atFaSXU25Mfbi6jvmE6gnwd0lX/Fa1jXkwybizkK7Za4MG/b64TdF9mJgBK3yeOPxWps9d5Li42y90roa6IY6zMiUd45ZW4Ewgb+9jXvU6oDk2ZVZsvb5yX0jZKN8nKJ+G/5Vj22aq2Umht9dL0tDKcRSnhGfdPguu3vyVO50UFypJKedoIcPkVMwO6Pzva8c6pFgWStmoas2i5O1b/dpz7bfdPiuiV8X4FaInDmFLSVL6aQSRnGOITSEwjmFb4ksYhv9LFXw77MB44hZ8sZacFVIJnwvD4jg8x3rTjmjq2a9WQclw/kOAprvD2I46VMJ8XFD2kHB5JYuK8rKDi8KZRw3KX7EKZQ032IUyUUAszaWIT22aE6iWMxn4grU5KrdI96jce7VW1/qQ8UUvRrcnVWyMcEhzLSPdA/Pe04WtON4krjdhpfUdrbnbScMqAKmMeeh/NdxIxYufDrZ2X5OjX6KjRjgtqz1ePq3FZW6pIX9G8OC5sodi9M6rOeCfHxWfQ1IeACdVfBxqFiinVYpr8Fm6iw8DdUsGjVS6U8FahfovUcH5CF/JU5eMWFUk0jkfSy3/s1H41tP/wA4Vaqb9Y5WPS0//s3B/wCdp/8AnCgqTl70nyUoSl2j+7BEhaFpWs4mCzsaBXLccVDVyJ+Yjo6QcEiG9kIXJmWghCEvohLG7kdQvNtvdnX7P1Ul7tse9a5Tmqgb+4d/Eb4HmO/VejBWjBHVUr4Z2B8bxhzSMghew+A5Nkn9Nv0Z7Yr2eZbK7PsqZYr3tBu9HnfpqZ7h1e6R3eTyHJdBd7m+o+qg6kQ005rn30c2z93kssr3epvHS0EnHqc2fDl4K6R4r6DR1n7MMlgQx5Oi04mSCLqPVOiH1iv053JN08DwWr0sRU2Z8d3gttbvVZncfdjhc8/8IK4ba+tuFz20qrnHZbxLSsgZTUu5SO4cXH4lemiUUtUJJB1FqQ32hfxeR8FksT3Ugpnhrq2sj+2sV6i86F38lE6+0LDu1JkpXd1RE6M/mF9CQ1tJN2ZWfEpJaWjqmkSxQzA8d9oKqds4+MA0jwGGspqjWmmjl/C8KXeJXrN09Heylzyaiy0zXH24W9G75twuauPoaibl1hv9dR90VQBMweAzqiuQ17J9M89v3/dsvm39V6NTjEMY7mAfkuOv+wm2lHTlnqtPdYhjr07t15APunRb9Hfbe1zaarkloKgBrDHWMMbvmdD8CuL8xCXKilFei+v7TVB111U8MronB0ZwVEACAWEFp4EJcY1XkbOPOPho0qWnR0FYypYA7AePzV1q5CKZzHBzTghdRbqoVMAd7Q0K51tWeUEspUnNYm291ktNgf6nrXVZFNSt75H6Z+Ayfgqa6nZNQX5HTMW2N/0n24qbo/rW6yk0tJ3Pl9t/w4ZXb6AaDkszZq0xWGyU9BFr0bcvdzc89on4rRyr+VYpzyPpeEHcM26U5OJ4tHt7lZt9SKiEH2hoVO4Agg8FnGB9DUdLHkxuOoWProUzWQUDUZQeCqHJYDgrgmDorxeoPdrTJ/maCu7i4rjtoYPVNsXvAwyvpg8fjYcfoV7H4C550foz2oQcVK3gohxUreC9oY2TRlWInKs3ipmHBS6AsZSjgVHJKyNu9JIxjPefoFz9ZtrbWymmtzZ7rVD91Rx7/wA3cB8VVK2K9ssUTo895UU1THC0ulexjB7T3boWFHRbbXr7OCjsVOeD5frpvkNAVfpfRla3vE+0FTV3ubifWZDuZ8GDRY7OXFeEP0KNZtzZaeU01HNJdKsaer0EZmcPMjROin23u2lBZqaywHhNXyb8mPCNvP4rt7da7fbY2x26hhpmN4CNgariyz5T/Aepw7PR5LXkP2m2huNyB1MEb+giHkG6/mugs+zNoscPRWm3U1M3mWt1PiTxK2ELLZLv7GzCPo9E0t8FMkwsMqIv0MiHdTC1WsJjmhK+PEDM6UHKrkEFXp26lVZBqufZDq8MV0cejEIQqzOWIFo0/BZ0C0afgurwf1I21locAgoHAIXq4eiwirKhlJSTVEpwyFhkcfADK8+9H0T32R1ymz0t0qJKxxPHDnHd/LC2PSvXPptlJKKmOKm6SMoo8ceudT8BlJSRMo6GnpoBiOFgjbjuC0Vx0qseF8vATDIFA5+ibvFaOpn0lc9ML/FRkkoRSFJhJ4p7Ze9V0uSm6oik0WxJlKXqu0p2UrgOpk28jeUIKcClwsJWuT2uULSngpWiJku8l3lDvJd5TA6TBx708P71X30oeg4oHYshwShyr7ycHdyRxGUifKFEHoSYNp8/0svSwMk95oUF2pvWrdNENHY3mHuIS236qnlhPGGV8f5qzxSvwdWtdoiWSt9aoYZs9Zo3XjudzXRU9QJGhpOoXGU7vo67EHSnrNfwyf8AVdBTylpC0VvUY7oGyHJcqCGQSNyOPNTK4zC5SIQiExtpLUy5UxDerKzVjxxB71Fs7dZalrqC4dWup9CD+8HvBbjm5XNX+2SCVtbRHcq4NYyPa8CongToznmmkKnZLpFdqISsG5K3qyxnixyvEK2LFaGEdyVj3McCDghK",
            "QmkZT+xcLsczZxh3Vf396exuCs7UHRWYKjg1+h5FcH5DgKS7wXkXNOipDmEKZQ0X2A8lOvM9ev6jOCZUt3qZ48E9DtWOHgimtHR55cnm17UWu5DRrZDTyeLXcF6XKd5gcOBGVwG2tGaihq42dvG+3wcNV1uzFcLns7RVIOS6MZ80eZX9SpS/Y21PwWsIwn7qN1cU0DoZXRuGDotqhrA8AOPxWHhSRyFjstVcoJjJnTZaeCVpcOBWNT1xGN4q9HXMI4hZXW09j4H05j0rS/2JSt/+/Qf84ViXtuWR6S5elszCOVbAf+ILWf2yt6/2I/5f/gT8jRwUsBw8FRjgnMOHKsh0lJJ0kIPNSrMtcuHbp5rUXOuhjLU9QiEIVGBHDirsDuoqIVqnOi73wVmcnr+5VYvBjbcWd13tJfTDFXSnpoT4ji34rkaCpFXTMlAwTo4dxHEL0/kvNrjQGzbTVNINKas/aIPxe2P5r6NRPJ9TFNFqk0crj+IVOn0crjuS6xlkTSNFRTkHiFmOiwtOmOpHeoa+HdO+3gUvpiootL2HquKswXCohOjyoMIwrcUkMbVNfnjAkGVsUlxhqAN1wB7iuOwEoLmnLXEeSzz40Zegp4d0oK620Vwi6OupIahndIwO/Vc9Q3maAhs3Xb48Vv0dwhqW/VvGe4rBZRKJYmcvWeji2tcZLNV1NqlPKKQmP/KdFjVNi2stWT6tTXiIcDCeik/ynRemZBSlY51Rl+pF0Xp5GzaG3MqPV7gJrdPwLKmMs18+B+a3bdUGKojfHLmJ35hdvWUVJXR9HW00NQz3ZWBw/NcvWejaxl5kthqLVKfappC0f5eC513xtVnrwPrNoHqhw5rhHVjL7t5LU53qCwN6KLufUu7TvgNFq1Oy21dJSSQ0F/gqQW9UVUGHD4twsTZ/Z+/7N2mGhk2f9bkjc58k8FWMyOJyXYI4rBX8P9FylF+c8Ddjqn3ve7MSgku0x7Iws11RVs+22WuzPJ7HJvrcjv8A+nrz8Wt/qsb+HtD2L/0jUe+FZZcXzgREKhTurHfZ7M13/qSNH81fgpry7sWikpf99NvO+SZfD2snY3IwTG0+CUjRc7eqiqo5I6SatdUV032dLAMAfeceTQtS00TqGibHJKZZXdeR59pxXI5/Cr4jzdZbF6aUPFYPpCg6O30lzaOtQTte7/du6rv1W9ANUXujjuNqqKOYZZURPjPxC6/wiypzEsOMzqn5XJQXi5ljLJabRU3C4046CWR3Vjjc33neS3LZsBc7mRNtndnz519UpPq42+BI4r0kubCC8szOI2u2otVDN0HSuqqkadDSjpJM+Qyin/0xvf8A3bbY7PTHhPWu3pMeDG6D4ldtabJa7NEIrXRRU4HNrdT8Vf3xz1XOs+Rb/SFJL2cdRejikmlFRtFcam9SjXclduRDyYNF1lut9DbIRDQUkdLGNA2NuFMJO7CUyZWWXIcvY6aJcoyod5LvJO4exJvIyo95KCh3D2H5RlMylBTKRNHoQhOOCEIQ0UhqG6KhKFpP1GFn1AwVh5UdXZFNyXUrlA1KCnRjLlzl7MC8ssQN1C0oBhUacarRiGi7nx8NlpugsRIEqFXr6qOio5qqoduxQMMjj4AZK9PH0McDtTL9NekaiogcwWaAzyDl0smjR54Wwe5c/sTFNLSVN5qx+03ec1BzyYewPgFvrbUsRltkIhCFeUAjKEIEFSpEIkJmcAnJrOCclYyABOAylDU9rUpYhganYKlDEu4qhyFCeQkwiQahCEwo8J7SownApGMiRCQISDngdxZ6vfKmPg2dgmb58CnNOWhTbUs3Lnb6n396B3x1H6LJpjcJaur9Xp+mhgIDme3gjiEti8nSpniJbhTNroHQO0zwPce9OstwfNG6nqdKmnO6/wC93O+KZT3Gne7ce/onj2JBgqpdt+mnZcqYZfDo9o9tqENi/IbXGS8HU00xa4HOhWpG4ObkLn6WZk8LJYjlkgDmlX6WoLDh3Ba0zBJYzTQkY4OAISphQUFTEJGHv5KdBGVCHG1cU1lrvpSjYXMd/eIh+8b73mF1VFVxVtKyeneHxPG81wVevpst3gPPwWBRTO2euG5qbbUuyR/Cf/Qop4E6zGQmkKQYIBactIyCmuCtTFYxIQnYSJmk/DBhq2S46erznUcHHmFt4XGu0ORoVsWe6OdiCoOvBriuB8jwY45wKnE2sJ3snySjBCcvNNY8K2jndoYOu12NHKj6Nqg07rnZHnWnlMsY+47X9V0V1pempT7zNQuGhmfaNsrfWHSOpJo5fHPZ/NaI/fW4l9MseHo5GCkTnd6auDJY8NyBCEJQj0ZQhIMc9t//ANxM/wDMwf8AMFvO7XwWHt+3OzM7/wCE5j/k5bkZ342O95gP5K9Q/sp/ywJ6xAlanaNVWe408aWNbl6CaFNIWOBB4LdppRLGDzXFG7wjgFpWi+Rb4EhVdvGk16GizpyhNhmjnYHRuBBU7GZWGHFnOz6aXkZvCINKuUw0URZqrMLcBei+H4Mq+Q5T/BVOWoeuW9IMH9lwXBg+sopQ8ke4dHfkupdwVGtphW2+encMiSMt/Jeltt+lfHPyU5qOQhwSCOB1VkHKzLHI6W3MbIevETE7Pe04WkxemhLtFMwz9lhowMhTRuZK0sfxUTeyFWkcROHN5KNaINqITE8jlyKiwrE0pfxUSdeAjA3VODU4FOCfSERahj3xuDmOLT4LYpJaKTHSQLQNtoJRpGfgsllzi8cR0UbbeiMR1P8AmW7DKyVocxwcCsx9gpndhzmptJQ1dJUgsOYljscJeV4L0sNpLzymsJ9pPWccXAQhCQgIQsbaDaK2WCk6e5VbIfdZ7TvIcSg2l7IbC4varbLoKr6I2djZW3V/E56kHi4ju7lzF32j2g2wL4KBklktJ0Mrvt5fL3QrlgttJZ6YRUcYaOLnHtOPeTzXI5fyKrTjD2OkbuzllbbWSVNTIau4VJ3p6p3Fx7h4LcxoB3KlQT9JCBlXF4XkznObc3ppgWKcaqxL2VBTKeXsr13xdecJsqn7ORZL9G7YVdL2YrjCKmPu32dV4+W6VekrCT1Vk+kNnqtPb7u0deiqmh57opOo79QpIjJ0eX9pcy6TlBSRj5GpI0xVkBJ64e8rODnDipAdFnUpmPuy8Kxx704VLvFZRr4I/bykN1hHeVaoT/cDlJ+jXFS7vQKl3esgXeE+wpo7hTv46I9bP3BszWbUkcVK2qaVnsfG4dV4TvJTvOIyunE0RUA80vThZocnh5Q+vIt+vJmtE/eapFRpZFdByF0KrO0dNtcuyFQhCctEdwWbVdorSdwWbVdorPf+hme/9JXUkXFRqSHiub+TBD9RdphqtGPgqVM3grzeC9N8bXi06MfQ5cR6Uqx09PR7PUzvr7rKGy4PZgbq8/HQLtl5/s9E6+Xyv2lmB6KU+qUQPKJvF3+I6rupYRvDWjp2wxNjjbhjButCQxFaBiGfJIYlpjLDM4aZ3RkJN09yvmHwTTD4J1MV1FEgoyrboFGYcck3cT6bIUuFJuI3UVIHUGDAUjc5QwJ4R0ZIeAngAJgKMpJFiJshGQot5G8qxhzjqmlGUJhWMQhCYUc1PHFMCeOKVjoeEICEox4ztzTl1tqXMHXpndIPgVz9JWm33qkqwf2Wqb0Enx1aV321FK31+upHDLXlzceBXmtFF6zajSyduNxgP3S06fyQsX5NtPnUdzU26iuEeKqnjnB5karDqdkWgk0VZNCPccN9qXZW6OmpfV6k4ngO5KPEc10WeashjRXYurMOzbPOtlIYTUOl13hp2VZNG8dlaW9qhW4VbpRpmztOCrw4aoQiAEIQgQSRocNeBCxbnRtlY+Cdu9DKMELbKgq4ulhI5jUKBRgbOV8tFVizV7s5G9SynhIz3fMLpDwJHJczc6FtdT+rvcYpmO34pRxjeOBCvbPXV9YH0dcBHX0+krfeHvjwKeLIzYTeas00THnBOqsm3k8FYhWiaiNDUuDKxgEh",
            "9tX3bNUkrmujk07wsWSgMTd7XRT2+8VNK7dzvMHIoTh3Ab0NN6vF0Y13dEcEtNc6asGH9R6VxZyOV5bmcFwlsSqQ068V59tlTOqYpYI8h560bhycNQvQVyG00e7WBy5cH1egi8enQ7M3MXqw0Vb7b48PHc4aH81fxquH9GtX6ldrnZnnDHftdN+F3aHzXcrn8yvrPV6Zvrl2QiEIXPLByEIUCZ+01P67Yq2nxnehd+QyjZir9e2eoZzxfC0HzAwVfXP7HuNFW3Kxz9qlnMsA96J+v5FaqfurlD/uKvZoXmp6GIgHV2i5mWZ73albG0B6zR4LFWqiORGY5Pa9zeBIUacr2A17VdJqdwIkOnLK9BstaytpGvz1saheTtcWnIWvbLrLSuAYVT16y7x9g7aeoZyVO1cpabwZcdM5dHBO1zQQchaeHzfpWNW/n8kkt9E7zhpUETuslmlG6q8T8uR5/NjK6Dg/QqRwFtElJtJfrbJ+7qWzxfgkH9QtqPgodrKX1XbG3VzdG10LqV/iW9ZpKmjXt+HZ3qTMVqyRK86KEauT3nRRt4raUikapMJ5CTCcg3CUoIUkUe+p6CRgkcFbpK+WAjByO5QSRlh4JuEj6yWNBOqoq1k7Bg69ytZXIwTPheHNOF0Ntrm1DQ12jlzbqOv3R9F8ZfuXJnPbFmNm873VzE+2VXRzdFV7M3YffijEo/4V1egTc6rIWnI//EGl/wDk96//AAT/AOicdsa+f+4bMXSb70rBE3/iK6zeRvFQhyvRbYXQZlmpLNEfZi+ul+egXF7Seji622rderXUyXyduskVacyecZ4fDC9eylQcU/ZDxG37UOqHujMZbIwbr4ZOq9h8QVt0l2glAC3Nu9k7Ze2esg+q3KPVlVEMHyPevMXurrPWijvzRFJ+5qmfZzDwPeufyfjFJOcUMpHp1tqgMbpXQU7xIwLyqkuctO8Zcd3Heutsl9a8Ny5eV5XBcX6L4yO0g0Vg8FRpZQ9rXNOhVh8mi6fB5cKeM4y9gktZh7aUIuGzF2pCNZKWTd/EGkj8wFz9krvXbFQVfOeBjj54C7B0gc8xkcV5bs1VGLZuGjPGmnmgx3BsjgFz6cshJP8Acz8mOxOlnr4oBqd53gs2or5J84OAqepPHKcGn2tArFWkc9RHDXinhNATwrEsJg4KZiiCexFkJ2yvY7qkq/S3At0estmpUhOFW8Yp0UUjJmgtKlAwudhmewgtcR5Kz6/K7TeVEoAOigcArzHaLlrdM51UMldA0nvWilYaYWdS5vI3lWa5PDloNCu0lJVSoZnKsKOUZVdi2JJvsjPLdVJCNUrm6p8TddFzuvkzRh9xfpRoFbaoKcYAVgcV7HhVdKlvs1mBtjUSvpGWmidipuTjFkcWR+275aeZVmnpYqSCOlp2BkUDWsY0cgFQq7Vd6q61FcyriomnEcZDd94YOeugyVjCiMm1MFJR3Gtq5KB3TVsz5eoMjqx4GmTnPgAt68EZ124k3E/eRvIaEjLB3Jhj7lPojAUUmDCuYj3ZTDEOYVopMJlMjiU3QhM6E9yvFo7k3cCZTEcCp0Z7kbislncmOamUxXArlISpSxNMaftoMI95GVJ0aTcQ0mDUuUu6Um6U6YjQiEITAFBTgUxChCYOQowUJcG04va4h90bOBgTRMk+YyvN5ofVb9cYRo2YtqGfHQ/mu8fUfSGzNiuH8eiYHeYGD+i4zaiLorzQ1Y7EzXUzj48W/wA1JLYGqiWTMmpebfcmV7BiM/VzDubyPwXWUdY2SNvXDmO1Dlz1RG2WN0bxlrxuuHgobDVOge621DutHrE4+01UVyx4bLqtjqO1BTlQo6ndwyQ6cirwIK2pnOawVCEIhBCEIABCEKEMq4wlj98BZF1pZZujr7edy4U2rP8AaN5sK6eqiD4yMLIcNwpkEv2S6R3OhjqotHuGHtPFruYPktymrXN0fqFwVR0lnrTdaQEwPP7XCOf3x/NdXSVEdTCyaFwcxwyCE6YGzYq6kPhwCsvmpeSaR3J0LpA97mkEFWbdPNNVxs3yQoXtyrmz0W9XF3uhczmqUYtxK5LTpBo0eS5nauPUPXTu0Czr9TCe3uONQvHueTZUeZ19Q613eiu0egppAyXxjfofkV6tTStnhZKw5a8Agrze6UzZ6R8Mg0eCw/yK3fRrc3VVr9UqD9fSOMEvm3gfiE90Pq1/4NNMs8HZJEqFwpRx4a9BGUYQlDoLntq4pLbW0e0EDSfVD0VSB7cTuJ+B1XRgJs0TKiGSCZocx7S1wPMFW1ScJdiMwb8On6KeAh0MjQ5pHMHmsbC6ttsght0dFTtLY2DDd45wueraV9PMWuC2129myFVCELSAErTg6JEIMDNGhrHROGq6e13nGAXZC4pjlPBUOjcCCqp0qaCpHoc1zb0ecqG33AS1WMrk3XEmIDeUlqrSyrBys8uN18jadJ6Qmluzra0duhqI5wRxwHaquDqccOS1r7CLlstXwcelpnD8srmtnpTUWG3S8307CfPGP5L2vwl/erqZOQvOmghCF6IxioQhEIqAccEIUID3F3NIAhKEMGQjgrVvqTTyNPsZ1VZCSUdWDnYQyiVgc3XKkwsCzVm4/onn8K3g7eGQuTbW4Swvi9FQhCq0YMYSFKDjigyNU0hjXGle+Uuxosq42WG7wOo6yBktPJxY9uQurdg8U1scbXAgK76v24xMw8S2o2ZuOx0hkw+uspPUlxl9N4OHMeKit8wcGTUz8hwyCDpjvXuNRBFURuZK0Oa4YIIz+S8i2x2PqtnJ5LjY4+koHkvmpBxZ3uj/AJhYb+PG5FsWdRsfemSxGGoduyd5W/VVsccW8HBx5YXlNoqWTCKeOTehcAd4Lu7dE2opC5j+tjmvHczh9JMvTNG1SdNUvd8fzXm1kH1Vd/8A3Gr/APzSvRrGN2Z4PEf1XntkG9Tyv/iVVTJ85SU3CeRlH/BTd68l1rE8BLhGFow5zYoCe0JGhPAUFANT2hACeBhLoBoGqeAgBOASAEA1UjAkaFI0IClm36VIXRt4Bc5SDFQ1dGzsjyVlZZF6SNTxxUbVIFeXxHhI8aJUpRaNCRTkZkqxSRd6kbHvFWY2BoV3E+P7WfUs9A64K0YUjU1Ze0l7gsNv9ZqOvI93RwwN7c0h7LWjmSvRqOERT2yvcttigorawTXSucWU8Y4Nxxe77o4/JP2ds0FloBTxOL3OJfNM7tSvPFxWfsraqiOaou17kDrtXAdIOLIGezEz7o5951W6X8hwUGJSAgKLeStcgEkQgIUIKjCEKEEwjdCVCUgwtSFqkQoQiLB3JDGO5TIwEdYMK5i7kwsIVrASbqZTYOqKpamlqtlneEwxhWKYvQqliaY1bMWE0xlOpiuBV3EbqnLU0tTKQOpFhCeWoR0GHkmwFX696MKBpOTQzy0/lrkfqq21tIZ9m53s7dKRO3/Ccn8lm+h+r3rBfLcTrC+OrYPPQrrI42zxSQvGWysLSPMJ4eYtFy8SRxDJBNDHK3g9oKo3KN3Uqqb7WnO8PEcwnW1roWzUUnbpZXRn8OchWSMZCw2eGdiH3RL1trGVtKyVh4jUdxWpTVRjIa/ULkOndbKvpmAmmkP1jfdPeugglbNGJIzlp1C1VWdlhhvp6+TfY9rxlpylWNDO+M6FaNPVNk0OhWgyFlCEIkBMdJuJ6r1zfqkAE2crOuEWH5HApaWrLOpJq3v7lbmYJYiOPMIkMhpBy1wzyIPNVrXUP2frhC8k22oP1Z/gv93yVyWMtPcQmSRx1EL4Z25Y8YI7vFFMJ0uc6jmkK5vZuvkpKj6Gr3ZIH7LKeEre78QXSqwTBrhotTZmHfqn+SzVrbMHFaR3hSyKlXjEaNmSHCjro4xan76fcrhHB9Wz7Rc5fZJyzBfp3LzPK+Mz70VSRzle0Oe7HBZdrqjZtqopyd2C4NEMvcJB2T8eC1j4rNu1CyuopoHab2rT7p5FcuC6vAxfU9PY/fYHd4T1zWwd5ddrMPWDiqpz",
            "0E4++Ofx4ro2rk8mHSbN0Hq0U55JssrIhlxTaiYQxkrm6+vfNIWtOiSqrsWGvU3ljMhpVR18KxCMnLjlIQO5blSvyTTZN7dyKinufTN6zQfMLLwhN9NE0le8HgAmJAlUwgIQhMICEIUIOye9TU0m7OwgqunxnDgVJeRkel2mUVFpez/ZuH5Ll9j352do2/ww+P5PctbZyciIMz2m4WHsWf7Dc33KyoZ8pCul/p+X96USrkejcQjCF7YwDkIQiEEIQgQEoQhAIiEqFGMgaSDocEcF0tqqhPA3J6w0K5ySF8UivWuToqgZPa0Ky3dZx8FsfDOiRlIhc4vF4qldbXSXKPcqIzvt7MjXFj2+Thqro0SIEOaH03YXfWZvVCOYwKmMeXB/w1W1bblR3WlbUUEokjHaA7TT3EcirayLlYW1NQa6gmdQV/8AHjHb8Ht4OH5pWiGx5KKphZPGWSNyCsu2Xt7KgW+8sbTV2NHZ+rm8Wn+S2cZUXgB5htNsfLap57vZ4zJTvy6ro28++Rv3v1VrYaoEpAzvRP1jf7w/+uS9CczOdND+a4faSzT2GokutpBdRvO/UwtH2R5yN8O8LFzeNHkV+PY8ZYa10c23wT17exFE5zh5DK8/s0e7aqTPF0QefNxyul2hvENbsdO0SM6SpDKceO+QM/LKfX2pjYmCl4Ma1o/CAvL10yo1MquemMAnhqMYOE8BWdjE0MATgE8NSgKaKACcBolAUgbogAjATw1ODU4BKKI1qkAStCeBogAkphiQFb0Zy0eSwotCFuUp3om+SeteR4eWTtCkASNCe0LSkbYxABPAQAlViLkgyRwUzCo2tyVOBgLfxK7HPtJ+AsBxXHXfZW7Vd8N4F6hMsJLaSCWkD44WHjzB3j7w1wuyCpXW60FppDUXGojgjb738hxJ8AuyIcu522VJ9tQWquA/eRTuiPyIICm2dvgvlpjrGRvgOS0scd7DmnGh5jxWXXVd220HRBs1psDtTynrG9x9xp+eFt0kENHSx08EYijiaGtazg0KELrZHd6kbIqTX+Kka/xQwJeD/FPDlSEikbKhgS1vJd5VhME4TBTqQsAhKog8FOB7kGmiD0IQlICEIUICEqFCCIwlRhEg3CCE9CJCEtHMJpjBVjdSbqKbJhWMQQrJahHswYj5c9F9WKTaswPOIq+mkgI5ZABC9Loj+0NXilHVGirqGracGCZrj5ZwfyXsFDPvyNeDplaapecGmcptJT+obWcMMq2lp/G3/ooVuekmlzu1sA1ic2oaR3cHLCBDgHDgRkKjkROhxpeBksbXtLXDIOhCpxuqbXL0lPmSnJ60Xd+FXioZZRCN5+oWWE3B6bJQU1jNOhraeuZv07wTzaeI8wrW9unuKxLbs5V1LjcBL9H57Pe7zXR09vmMOJntc/3l04T7I41sOr8Dqeuc3R2oWhFMyUdU69yzjb5R4p8NJKOBI+KtKDSQ5oe0tITKeQu6j9Ht/NTIkMOZhjkc08ipIqksACnucWHB458VQ5oAJ5Zd4qInJKQlIEQkFfSNrINwuLHtO9HIOLHcitXZ27GuidTVgDK6DR7ffHvBUlTroJN9lXRncqodWn3h3FOgM69zVNSVD6aUSMOCFl2S5suVNvjSRuj29xWiWKxP8CM1qFvTnpZuu8qxVUonj3S0KhaZsT7hK2ufmknHVgkvBxdwoH00hGOqqLhrou8raRlRCWkDK5C40jqaUjGi85z+Kq/uRWYtDV/QG0UdYTu0ddiGo7mv9l38l6bu5AI4HVedVlLHVQPhmbvMeMOC3/R/fHyxPslyfmtpB9W4/vouR8xzXB5Ff1YePaNFUvwaN8fuxEZXOA5OV2VzpGyxHTOmi5GZhimcwjUFY6H1eM0kaEIW4YEiVCOgAIQgIEYqEIQACEIUAInNOoTUoUZDqrXL0bIzngFj+jes9atdSzvrKh//ABq5bX71NnuWb6KbfPFs/LPJ1emq5S38O8uj8JkORIS5/adkhCF7bsjCCEqEdICEIUIKhIlUCAQEBCRjo6GSjjqaSPk/d4rI3HwSlr+0OB71tWuTfpYzzGhTLrSb7OkYOsNVzVJwk0XFunf0kLHjmFIs+ySb8D2ni0rQPBUWfbpYgQkylVUZ9/Q2AhCArAEFxt1LcoDFVxNkbyPNp7weSyKasqrJUtpLq4y0rtIas8vB/j4roeShnijqInRTsD2O0IKGEJWkEBzTkFNewOaQQC0jBB4Fc/FJNs7OIatxmtrziKY6ug+67w7jyXRMe17A9hDmkZBHNAB5TfdnX2PbG21E0udn3zulAPCGU6Brvu66LpqqjqrZ+0WzNXQHWSl4uj73R55fdPwXTXSgguNHLTVUYkhlbuvYe5YOz9VJb6g2C5PL6iEZp5jxqIeRPeRwPwKxcqhWeRcMmeGnrIBVUDxLGe0R7J7iOR8FQxhdPeLBIZ3V1lc2nqz9pGfs5x3OHf4rCFTBcXPZ0Zpqyn+3pn8W+I7x4rj28VxWxKZw30VgE8BAGqkAWIziNangIATsICiJzQkAyU8BAUGjVSgJrQngJCDmDVbFDndCyo26rXouyE1T+4er9RcAUgTWhP5LcjpRQJQMlIE+Mc1bWu0iwkYNE9IOCVd+pZERnBxX7aG/xPktXqdrpukfH0r2mWbqnB00A4c8paDZijp6wVlwmmulb/Hq3b+Pwt4AeSLQfVtpr5QQdalbMKhpHZa9/bZ89VtE5+CtQo3AAwBgDQAJpTuSaVYAaRhCUowgQN4pweUxChB4lThIq6MlNgdLjJCOamZN3rPD8KVsnihgNNSOQFSjXgs2OTuVmOZVuIS0kTRIHBLlJgRUIQgQEIQoQVCQJUSAhCFCAhCFCHxqW77HN79QvQtirj09rp3yHLsdGfMaLzwHByui2GqdyarpCey4TR+XNXVy+4drUem3qAVlka8jO7mM+R0XnVFvU5mo39uncW/DkvSbPI2qpZ6Z50kbp5rgL/Tmiu8VSRhs2YpfxDgrrY6iyifVicsqCeBlQwtkU/JNPFc1o7C8opsgrqNm/QVr2j3XnIPwV2h2ldC8RXPME3DpBqw/0UU0ghj3nrRslhFdF63dIstf9nF7re/zWmnfwYuR1Xs2KeuLmg5yDqtCGZsgBBwVXZbaeCIRxtwwKSKnEfArevRym02WOeUrnBjS5x0CTkqdx6TdGOCJBamdr48ALNcHuccNKlZOQNQp4atgOrUSFXo3dyCwharH08nEYKe6kjf2cKEMXGqVo1Uj24kcO4pGjVOgMqyxzQ1ArKI4nj7TeTm9y6S118VwpWzRnGdHN5tPcsYKlL0ttqPXqLj+9h5SD+qIDtGncOQuipXCSBj+8LkLPcILpTNmhdkHiObT3FdVaHb1GB3aJiuSHV8wggLicE8Fx9ZMZ5SXE55LodpX4Y1q5sjVeU+Tvk7OiM7ZXdxWdX00odHVUD+iraY70Txz8D4LUe3VRlq5UX5DGR2Gy9+g2htgmA6Ooj6k8J4xv7lWv9vwemYPNcW8VNqrW3W1tzO37aH2Z29x8V6BZ7vR7Q24TU7ssOj2HtMd3FU3U4+8TbCxNHKuGNU1al3oHUsxIHUKzCMFCuerCzRqEIVgwIQhQAIQhEgIQhQghQgoRFNETSU9BuwDeqKkiGJne52n6ZXpFrsrKGxU1uH7iMNz3u5lcV6O6X6bvMl3kZ+y0mYqRp5u5uXppXe4nH+iu35YkvKOUqYHQSljxqPzVq108dT0jCtS70nT0280ddqqbOxEPkcuwrv7f8lPTShW0UlM/gS3ke5QYXXTwsmZuvGVz1wonU8hLR1SpTc/TC68KKEqFsT0rcREIQmJgJQMlHNPiGXAJWOjds391+K0TroVRtTNynIV0Fcq1/ey+JWhiEFS7A0kVh2gQdSD3IKql5Q5DnBUrTlVXnrKWMkrh8TkdbpVfyWNeCZCELvFQqRKhQg2SNkjCx7Q5p4grm5K5+y9ZFT1hJs8p3Yag/6u48Gu+73FdMq1wooLhRy0",
            "tVGJIpWlrgVCFgOyMg5B1BCxtqLU6upI6mjO5XUbulp3jjvDi3yI0WZYKmo2duUdhuzzLSzaW+sdwcP4LvvAcO8LqpgANErQDE2bvsV4pjL9nKDh8fNpGhHzSbS7PRXeNssLjS10WsNSzRzT3HvHgsC/Rmw3tlyphu09UdybubJyPxXT225RVUQw4b2Fz7v7U8fpiKRxFFLK6d9FXR9DX0/2jeTx7zfAq6RhdBtRY2XalE9I4Q3CDWGUf8p8FzFuqDVwHpG7k0Z3ZG9xC5/KoX64FNkN8oscEceCHjBU1PGHDVcwzEYCeAFcNFhJ6phI2KV2hStalEeCntaUjIKxuq0qLkqDQr9JyTV/qDX+ovtT0xqeugjqoUcFIxMCkatvHr2Q2jwuf2vutRTwxW626V9d1GHlE32nHyW/LKyCF8shwxgySuEskj7nX1F9qBpVHcpgfYhHA/Hiu1FYitmjQ0cdtpW09NkBum+eLieJKsJHHJ4oBViQBUIQmICEIUIJhNKekUIM3UhapcJCEwGQ4SqTdRuqCDonYU7HKABLkoNDousepA9UWuwpGyeKVxDpcEninh6ph6cHpeqIWg4Jw1VYSJweModRtLCMqMPKcHjml6gH5Qk0S4QxhBCEKEPjNivWqo9Su1HUnRpPQyeTlRaVYEXTQuZwLhoe48kIvGXo9a2Wm6O7xDPE4Wdt3QHeraZo1b9ZH8FQ2RuJmpqOoziSM7r/ADC63bOESiCsaOrK3BXRT7QKG+stPO46mLoGPc/tDKmGCARzVCkoi+8S0sw+phL3fA8FHJJNQufQH7UHdgPeDw+SxTr8nShyUljNa1UDrtccu1pqU5f953cu2YAxjRjUj8ll2eKO10MdOO3jLz7zlZdXYPDzWmuHVGG6x2S0uEjvQs51wI9lKy4jm1XlGGikIBGCFFDUMkGh1UygDMrKUsJfGOrzHcqnkt4gEYPBZVbTmF+83slEJgwbTW17ns9ZMb2HB3mrRpr3E7d6Krid5nCyZ2R2m9RVvRMfR1REVTlujTycuqdYLNUtzJb6ck+63H6KEKQqGyEnIOe4pW8SpHbHWY9mCWH/AHczmqudjoB/dblXwf8AqB36pkK2SpSA4YcMhQHZStb9nfqk/jjaUjdm7t/87P8A+HCYGmI81Wydw9eowZaB5+uiHs+K9R2RutPcYBNTP345ACAOS447MV727r7zvA8QYQQtPYbZY2C4GSCsfJC7O8zGG6oP0LL0bG0E3SV+7yCzHBXLi7pK157iqxXiOZJu5mRkBCY4KdwTCFnQEQKkG1NurfpG0O6Ob97D7E48e4+K0HMzwTCNdVapNFsZYdPZb3RbSUZbGOiqGaSQP7bD/RZlyonUsxa4dXkVg1dE8SNqaWc0tSzVkzefg7vC3bHtPTXIi2XljaeuA6r/AN3P4tPI+CpnT/ygaoWp+GUnNITVq3C3OgO8zrMPMLNezB0VcZfhlyGISpcJ9CNwjCdhLhQg3CTCckTIgiqPE9xr47RQ/aTfbv8A4cfP4lJdKz1WLEbOknf1Iohxc4rtNgdm3W6Ivqj0lZUu6Sd57/d8guxwOMpPvMrk8Ow2Wt0FstsMFOwNiY0Bo/mtganCZEwMYA0YA0Ui6snr8CaHghrQ3sgDyQhAdD+ShnibMwteMqVIggnLV1M6mlIPA8Cq66a40wqITp1hwXNHQkdxwt9E+3hlckIhCFqKxVatsXSVLFVW5ZIPqzIR4BU3S6xGitNFjQxoa1OQAlXL9s0JYgQhCjIU5dHFOjOEk/bKa0rx1k/p8qUi72i206JU2M5CcvV0z7wUiljkIQrgCIQhEhQvdqp7xb5KOqB3H6te3jG4cHDxBXMWTaSsobhLZdpyBPBuhlWOxKxx6rsd/LzC7bkud20sRutGyqpWMdX02XRh3Zmb7UbvA/kcJWBly62+O4UUtLJjdnbgHuPI/BcVaamopt+CTImp3bjs8yOBVqyX0WyKJs5c+1y6RyP7VKf4b/AcMq3tBQBlwiucOsVVhj8cM8isl2X1tL2jPYi1Q3rJDZ+qe9ZW1EDKCshvlK3MEuI6xo5Dk/4Lm9rrVfoav12hu00FA7+FBv8AR/i548VXpK/aSGhnZVClv9ulYWPkpNJWg97eePBcirGsbK46lh2Gj2gtIIIyD3p0Z3Vh7FVUlXYGGoa9j4D0fXG64gcDjyW61ZLoqMsRXJFymqPZedOSsPdhpVBjdU+epjpqd8lRIxkbO056z9W/QmEo1KesjZy9Q31lTLSxSimik6Nkrm4EhHHHktjdwq5pxeMADiFdpeIVMcVcpeIQr/UGv9RosT1GxSLrROqhRxT2pWhJIejbvnst4rr8WvPJDlfSHVvqGUlhpXES178SkexEO0f5fFDdyCGOGMYZG0NACw7RUm8Xm4bQP1jnd6vTf7lvP4nPyWs92SurCBVJk+/4o3/FV99G+reguloP8U4OVVrvFStclcQaWAUuVEHJwcp1Do/KXKblAKGB0ekKMoQwIqEIHFQA7dRuqbdRuoEId1GD3qfdCTcS6Ehy4JQ/vUhYmliPgmiiTxTg9RFvgkAI4FTAaXGP71KCqTH44qZj8JWh0y0D4pQ9QBydveKVxJpYDgUKAOQl6hPjlgVqHQKBgU7FTI0I2dmar1W7vgJxFVjfj/HzXqjpIqvZQiXV8RwvHZN91MJIxiWE9JGfEcl6psw5tz2Vnqm9kgOPnhbOPZ+CuyP5OfFGBUunA4rAuVTTR7SMllDpZaWPqtjZvOcT/Rde0eGiq0trgp6meoiH1k3aWh+StMx6a7V1XH0kFpkczvfLu6qX6QuLe3anj8MoKs1lBNSSmrt32h+1hPZf5KGlu9NUO6OQGCp5xS6FHCD4qp8v21LNEtmjog4A8QRzVJWY6sxAalFENJlM2Pkpd3CrU9c14AcVaa4OGWnKIAA702tpMxp60qB1JWxmDpGPlj7TQ4bw+CgpxVxoo6qCSmnbmOQYPgpdi7lJJA+2Vjv2ujdu6+0z2XfJa98tMtNOXRDMR4FcndKeejqIrtRA+sUvaaP3jOY/migbp3J1QAqFnusF3oI6umdo4dZudWnuV3KeLwVoeEoKYCnBOIO4rYtMO7E5zuwsqFhfI1o5ldJEwR07YwOWqSa8eCN+DBqo6AucRK/fKzpQwdkrVutvDczRjzWMQvH8+E4y1+ShjSEwqRNcFzExRuFVudRHRw9JL/k5u8lJcauOnY0ACSeTqxxM4vPd/wBU63bMVRxcLmwSz+xGOxF+Ed/in7xivuYNw5oSVlbK2WocY2A5ZB/VTy0PTM3JYt9vLwXRTW+OM56PGEwNaOSaPIiWRkkZdu2kulkxDVxvulANMH7eMeftBdFSz2+90vrVpnbIPaZwc09xHJZU9JHKDpgrJqLR0c/rEL5IJhwlgO6749/xVqddn+S+Nh0j4C3iFGWLNor9caQBlwpo7jEP3kPUkA8W8D8CtSjq7bdSfo+qBeO1C7qyN82nVJOv/wCJbGejOCUKy+lkZxYk6E8wqXsS5eSHd8FVutVBb6N1TUHdAGg97uA8SrVTPHQQPnqHBkUYy4n/AOuJ7lb2V2bmuU7b5fIy0A71HSu/dj33feK6HD4krpJy9CykkRbGbPzOqBdrs0+tzfYwn9wzu/EvU7RSCCIOI6xHDuVKzW4jEsg15eC3WtDRovSz6wioRKd3yOCEIVAUgQEKjbbjHWSzCP2HbqbB0aCEIShGkLlrjF0NZI3kTkLq1gX+LErJAOOiuplkgMy0IQugVk1JC6eZrR3rqoYxDC1g5LNsdJuM6Vw1PBavErByLNeIeKwRCXCMLMhxEKNztU/OiorvjY5R/YbCtN2lGpJOKYQvI8l9rZMtXonhOilCrwHXCsL0nxsu1RVL2OCEgSrpClYmRju9WBwCyb3cfo6hNWexG4b/AOAnBPwWsOCINFQhCBDjr9QMttyfK8f2fcnFsreUcp5+Tv1WY0T2KB9G7M9qJyzOrqbx8W/ou7uNFDca",
            "GWkqG5ZI3B8FzlnEj3VFtrXb1XSfVuz+9Zyf8VzeZXOP31srlHTWo3QzwRyMwQ5oIWbcNjbbXSGdnS0NRympZNwu8xwK0aOjipI2wwN3GALQYQBjOVz+Ljn9+FmLDipdldoKTJpLtTVjBwbVROa7/M3j8kjLXtSztUNrk+82qeP1au3LgFHLWxxjrLpzXH9sqaS9nItsm0z+JttH9/ffK74DAH5rG2gssUD4qWWqlul5qdYxKcRQt5yBg00HfzW9tZtlT2mgfLpI7stY06yO5NHiVmbM2+pgMtzu7hJdLh1pTyhb7MY8BzXOvurUfsWFU5Rj6NS0UENroY6Sn1jjbgE8XHvPnxVtNCUFcOcuz0yvBQrdKOCqq3S8VK/EiypazQYNFIwJrRlStC9Bx6uzR0hQuU9JNzfHb4bRRv3au6P6EEcWR+274BdavLbfVOv+1VxvkoPQwZo6QHk0Hru+JXdrh+EK2bENPFSU0VNA3djiaGtHgEhfkpXvyojpzW2KwzzeskBS5UQKcCnBpOzgpWcVEzgpWcUGgaShOCYE4FLg2i5RnxTUIDaP3j3o3im5RlDA6TB2UuVDnxShx71MIW4pORUypMdlTxSciq2glndRuJm/4pek8VW0EcWphCN/xTS/KOEGlNKUlMJTIUXKA5RFyTeRIWg9KHqqHlPa9DBkyzvoVffQhhNPlRzE+NikeE6MLJI2Is0vBel+iCL+zL1b/ZcDLGz3c8V5tTkDC67Ym7/Q94ZM8/VSDcePApYS6MZrsjSmbuyvb3OIUZkjb25GM83LsrnsoPUnXKN/VeN/dXCXix01xjYJQOnj+zf7v/Rb4T7GVrCWappo/tamEf8AqBc/c6211mYi314j2Io94/PkrVNFQ22UQ3S1U8L/AGagR7zH+eeC0454owTTMiEZ9zGPyVyYnowbfs9cXyieN9RQ0/KB8m+4jx7lv+py82kqeOuyAp21rDxRTCVGUcndhaNJGWDBTBVRO9oJzZmHg4JgN4WCsiK20km1EsdQx8RrYg+GeJxY5kjOIBHeOS1gcgKntNRvjjbUUv8AeaYtqI/EjiPiNFBWzRqodoaEYZJHdqce/wBWcD9CsGetoXO3KzpKKbm2pZu/nwXcWi4R3G3wVcJ6kzd/HcTxCs1EEVUzcqYo5m9z2h36qvRW8PLZ7VPQTSXXZyaOSQ6zU2+NyYeHc7xXQ2G8U16hPQZjqo9JKZ+kkR8Rz+C3KjZSyTnPqEcZ74iWY+SqO2Js/SNkibNDUR/ZzNmIe3yPcm0GkzqSZo1YfkocYOFs29lfCBFVVLaqMab5bh3x5FZu19rnqbVJJQyPimj6+I3Yc4DiE/fFoB1F/eWea6HOSuZ2XsjrraoKqhvVZC4DVheyQg/Fui3TYb03sbQn/wBSkjf+gC5FvyqhLq0I2WHtDmkEZBXLXCnNPUOZy4jyW8bHtI3s3qhf+Ki/o5U6zZnaOq1lutub+Gjd/wDrXP5POqujjK2jDSxRyVE3R0rN9/u/17gtSLYeqk/7xvkro+YpohD+epW9R0dHa6YU1vhbEwcSBq495PMrgWWRT8FbeGVabHFQSesT4qKyQdaXk37rfBa4bjuHkEoRurBOTkymRBNSQTD6xgPiFmVdia7Jgd8CtsBOASqbiRSaOMqbdNAesw+arOixoR813xa1ww5oPmq01rpZh1owD3haIcjPY6mcHJSRv4tVSrtcdV1aqGOoaOBdo9v4XDUfNdnV7PuGXQOz4LPmt08XbiOB4LXDkdvQ6mzBgguVLpbbrvtH+r3GPpW/CQYcPzVmp2gmt8X9p2F5Iw1stBO2ZhJ57pw4KerlZT7mWdNK77OJvbkPgP5roLBs2/pm3C9YfUjWOAash/qfFdvicWd33SXg0Rm8Kth2XqLhWx3W/RGMMO9TUZOkXc5/e79F39FSNcOGAPzVeLQY8MKa3XD1yST1f7Frtze8V31BVxyI/bS9JJHA3AUjTvAHvRugcE46BUvyMgzjhwUE9QGdjUpJpTjDVXDNck5TqIR08xdSF8mgaCXLlthpp/U6eql4Vb3P+Z0/ktDbCpNPs5WCM4lkaIWY47z3Bo/VWrRRNgYylaMNpwzdHwViWIiOgCEBB4LOWgqN4i6SJpA1bqrVNIJY99Mr/skY+yHNSw82jXuS0EBmqWtI0zqrz488QtG20bYIt9w+sd+S1Ss6oXC21oY0MaMAJwGEgCVYG9ejAmvOicoJiqr7VVByYV5I3HrKVruqq3NTNPVXnuFf/cn/ADpc0Ru4ppTikwsMk5zfUYWM4crQ1CqDirTD1V2/ipYnFlcgLsJwOVTqpd0p9NLvcV1KLPqyl/ArRnX2kFXQVlK4ZE0bm/MafmqWwl9bctn6NlSd2qjYYZM83MO6cfLK3K1uoPfovPrU1lHfb3bJNGipbVxDwkGuDy6wVvIm4V9kUt4el5Sg6rnbVdjDO2krHau+yl/ieB+9+q32u3tRzVFF8bY6hVLSVcxte11ukp7/AADWn6lUB7UJ5/4Tr5ZXShMliZLG+KVodHICCCtEl2WD6ZU1Sx1OyWJwc14DgRzCzZLu5h0VHZhr6Surtmakkmg69O4+3A7h8uHwVi900VvpJKuQP6GPtbrS4/ILzd/FcLGkJJMZNdZX8CVm3a8NoqN9XXzbkLO1/TzXOnbBlX9XYrbW17ne7AWR/FxVu07L1dxrW3DaeaOV8fWhpIdIo/E97kn041rZsokmR7L2yovVfHtBeIy2OMn1Glf7A/iHxP5Ls266pWhu6GtAAHAJywXWd349GaXl6KFIEwJ4VIBQr1I3UKk0arRpVIf7iNnH9l1nBSBMYNFIvZ8aGQTNbOU9Jt6ktWzrqaiP7dcXerQY4t3uLvgFgWekZbbbT0UXYibjPMnmfmqlyqjtHt5UVQO9RWhvq8PcZT2z8OC0l1K4lNksJHvURd4pj3ZKYXLWkZyZrlMwqoxynYUAlxvBSs4qJnZClZxSsJIEqaEqARUIQlGBCEKEBCEKE0UFSNk71EhDA6WxIMI31VDvFODylcQ6Wd/xSdIoOkSb6HUOkzpExz1GXFNRwUUvSFxKTCMJsIODynCRRoUwBOHgoUGUIdQ6fMvSLoNmdmLntJS1U9l6GaSjduyUrnYfgjII5Lk2yroNj9pavZa/091pSXxjDKmMe3Hz+I4rnm8bUQzW2cw3Klmopx7EzcA+R4K9EdOK+jo4rLtbaaeqdBBXUdQwSML2hwwQuI2h9EtommdJY6t9unOvR9qM/BK0RWYZez+2e5s420V7vrAdyN/6BVuOqxb1sXtFZWONXRmpgH76l62o5kKawXJ9wp3NnP10fVf49x+KvqTRXKSL80TJmFkrGvYeIcMrmKm0vo5zLbJTAecTtYz/AEXU4UVTAHtyBqtkSjTlBdXwHduUDqf/AGjNWH4rRgnbMwOie2Rve0qWeEFrmPbvMPEFYtLRRu2kxSRdGIYt5+5zJTB03mRmQq/TUxaNVPFShnJSkhqIrJaSIPc1virt5g3XwyeGFBa6iJshLuSuXGdlTSkt9lQBk7HzG3XKssrz9TIfWqXPsg9pvz1XWh3iuDvLJRHFXUv95ondK3HtD2m/FdjaauK4UENXAcslaHDw8ErAy4hGEYUFFCcmpyIrORE0mzW1jooPq6KuHSxs5CQdofFd1bL1TV7QN4Nm7iuU25iglsjpHzsp6mA9JAXe8O7zVS1UddVUMNwazoBKwP5g/JeY+XjXF6n5Fb8HfTul9gqkauoboVh0UlzhPWnJZ4rRZUPd2yvNOWlEtRZdO8t1UQJcU0vynwjJVWaUtk7WkJXBPdoE0apJLAMAE4IwhIAVKEiq3OtFPCejkZvp4Qc3iGitJqmoipmb0rh4BYNXdZ7sTR2eLp3e1Kfs2eZ5nwC469VN8rK49LWxGD+G1p3fj3qMT3R8Pq7rrLDAz93TNEY/Jd3iU005OS1l6hh39rprTYnOqKmtikqf3s8mPkO4eAVK4+kS2QZht7JrhKOU",
            "Qwz4uXCNt1O52+6N0zzxfK7OVfgindUCioYRPU+4zhH4u7l3Yc12tQqWF8EvyTXrae/3QMp+njoBUO3WwUurseLl6psXA+ltjafBDGAY1Xl+y9qLtoampkf0vqv1LcdnpPaI8BwXsFpLaehaXLqKuUK/Pks/JoHQbztAsW73ZrDuRHUKvd7w4gsiOAVhuJed8nJKvpo/5SCa9tqnz1X1rlslw5Lk4pDFIHt4hdJSzCaFrxzCa2CXlEMfah3TXKxUX8esEr2e8yMF364Wv6wBdRj3essCql6Tblz+It1u3/Jz3Y/9qv2Umav3pOJVSjqbCvZ1TDnBVK53GGjpJ5JH9hpKnqJPV4S9cPtJVesz01Nx9aqWt/wg5Kzxh2Tf7Fp29tj6OihHcEtccxYSxP3Yg3uGE2XrnCri17IV6aHpH7zh1Qr7dENYGMDRyQAjOWkHIQjKqII44CqSuy5TzOwFV4lcH5W/1XEsggynZ8UzKMrgxfVl47KlHBQAqZnBdT4/7pMWQhGqkBw1REps0vRxqyq+NMpNAa0wtpq71aLpPvNb8zha9M7hg6LjNq39Kygp+PT1zGH4HK65mg05Fdv4yP8Abcv3EkX6oZiB8l59eafo/SBTv5VlvLfixwI/Ir0HtU/wXH7UDodo9najvqJKf/PHp+a18iO0yX8GeZJG9r2vpaqPIPFrloWu5Pt0jaWudvQO0hqT/wAr/HuPNR11J0gyOq9vAqtE5lRC6mqW5BGCCvJcfkOuWIzfdF+Drw7e1BTlylquElnrI7ZcXF1PKd2kqD/yO8fFdSDlenotVkdL1LTkNvWG1Vtr2liGG0j/AFepxzgecE/A6rp4niXrcWu11SXagjulqqqGYZZMws/Jc96P6+Ws2fjgqz+10LzSzA8ct4H4jBWXnRaSmi+PknvezjpZnVtml9WquJZ+7lPiP5rKtlf63M6lqozTVsHbhdz8R3hdmw9ZZm0uz8V4hbLC801wh1gqWaOYf5jwSKMOXX/Ik4JmeRhLhZ9juMk801vuTBBcaT7RvAPHJ7fArVIXnuRQ6ZYzDOODG804Jo4lOCzlA6PitClBVKPitOjAwr+LV9a5RNdHgtt4Bc76Qb8dn9m5p4zmqnPQU7fekdoPkujC8u2jqv8ASbbbcjdvUFkBDO59QeJ+HBe2rhiw1N4JY7e212uKnzvSdqRx4ucdSVezolPFNdxXQrjiMspaxjio3FOcVG4q4QUO1UrJMKqHap4chhDUglyNVYaVlwyYV+GTeACVoYtA5CcExqkCrCCEEIQGQIKEFQIiEIRFBBKRCIQQhCgAyhIhAGioSJVA6CEITEBCEIBFQhCBNPlOJXYuCpRK7FwXNOnE9R9CG2Jsdz/0duEuKGtcX0jnHSKTmz48QvVtsqeV9OKmnO4R+a+YWt6RoaSQ4EFrhoQRwI8V9A+ina9u1lidbLi4G60QEcwPGRuOq/8AT4qQkm8KrI55RlRXi4QcKlx+JVeatbUdeenj3/fa3B+KsX6gdQV8kbhhuchZbuBC2RSZnY5wGeCa5UbxTPq7e+IPxoorHb62rt0c1urs7ukkE/sOHLKtFQtdBxc3hzWZsZF0sdZcXfv5nBvk3Rat2gvFJaquoqPVmMjjceq9OsNF0Nho6cdrow53i52pUCST1gDeqVWhfJO7iVtU9nYHYe3KtSW1lO3LGIgKtFStJG+cLap4qWNuC5YhD2k4OEwyPHFxRIMvMrKSow3nqsnZy8Os1zmonu/Yqs9JADwjfzb8UlbKZajPFUa2m9ZiMecOGrHdxQId19Kyfc+akbdZObWn4rktm7yauM0dXpWQ9Uj3xyK3N3wRQDXZdtOsw/BQ3G/RRBkdNC6orZurFAzi4/yHisG41hpmtZCwy1EnUijHFx5Afquh2S2b+jM11xIluM4zI4+x91q5vyHNVEXGPszWWKPsuWTZ0RPFyvTm1dwd7P7uEdzR/NbdNCZpd+Tsey1OjHrTt0dgcT3q/HEGNAA4LwvKtna9ZdTHv9zKdVQsk1YN0rKngdAcYXSEKKaFkgw4fFc7u0zTOmMlhzSsUg3pgrNXQGM7zdWptvi67ndy01y1nPsocB8+jsJGcEVGr0N4KWezNIVCEclWKUax1U7Ij0HeububKp7izOT3rdr7g4jo4tB3qgMuHW18Vrq8F0TnzaqqQ9Z+FZprJ771sbuVIxmOC0d5FmmTVQU9DSPkxmTsxMa3ec5x0AA5lXoKWbZDYqaWsDGVlSS8tb1pBnstc7mVobC0bbze6i6SjfpqF5hpSeD5Pbf/ACVb0pT+sXi1Wtp0keZpB91p0/Nep+N4301rNUI4V9l6M0dBSxu1e7rPJ5uOp/NdFWXQuZ0UfYWODugNHAJ69KopoYc9xeclOaVGsCv2pp2y+r2yB9xn/wBl2G+bk6WLCHSrNu21NssTQK6vZH91rsn5BYj7ffLnrdq8UkB/1el4/wCJyxds7RbLfR0dJb4G9NNMMynV5DdSclVXS6wbRMOr2TuX0pLdLpC15hqpWRtMvaLWt/qu42bZl7ndy4fYZvR7O0vSDBky8/E4XeWMdDb3Sqpv+1v7kXskvlb+6afNchF+1bYQR8Y6KHfP4nH+gWpcJulnJWDsfOaioq6x3+tVZ3T9xvVasXOmqKMXtl0Vp6c3sIPa+KQHq/FHNZK/9tDkwcntKgaVK0q0VoedU0nCc0qCpk3VTbbGqLlIiRHM/KrlyRz8phcvGX3O2bmzUoYSbyN5RgpQVn3RsJWHVTtOirMOqmBXU4c+kWJJATqs64T7x3ByVqpk3IyeaxZXl7yVmj99mEOT2mu0FBtVYmzgupoS6WY+4To1xXoEBDmB7SN3jgcDzXmMbRebneqmSMPhe71ZmfdaNcfHVdD6O7nNJRzWiucTU0BDMni+P2XfyXpuDfGEvpGOVnk7qnO9Fhctt9FuUdtn/wDD3Omd/wAW6uijOmiwfSC/+w4P/P0v/wCaF1rV9kiNdkW7t9LRVHSW6CGeL22PfuP+B4Ll9oLjd6ehnrmWRkDIWOe90s+nhgDXK790uSuS2tf9I3C3WRg/vEnrNT92Fh5+bsBeKsUY2PESUU0S218d4sjIq+IHp4gZGnixxH8lZsF2mt1c2yXibedxpKk8J29x+8FVroXUdVvN0B10Tqylhvdv6F7iyRp3opBxjeOBC08fkOuX8GPXFnbAri6AfRXpAr6XhFc4RVxjl0g6rv1C0tkrtJWU8lFXdWuoz0cw97uePAhVNsoegu9jurNPVqroZCPceMfqu+5Rur8GquWnRcCFZjdloCrP4ZHJPhcuFxr/AKVzT9F7WmFtnaZpY47tb2/t9HqAP3rPaYfNMpKqOto4qumOYpW5Hh4LqM5auDi/sDama1O0pLjvVNIeTXjts/n810efx1bX3iZrIb5Nf4JQE4tKexmV5jpLt1MfXzhJTQlxGq1oI91vBRUkO6AS1OuVbDbaGWqqHhscTSSvT/H8T6Ee0vbNlccRiekDaH/R6wSPputXVX1NLHzLzz+HFchs9bPoq3Mhed6Z3XmceL5D2lUbNNfrydo724wQtBbQ08mnRR+/5lSVG0NHDCXxNqJoffjYd1q7tccRJPTVLlE44SNdlI85WtGdjCSVG4p7lG5MIN5lOBTAnBQJPCdVfgdoFnRcVcidoEGMjSY7RStKqRO0UzXKposRMkTcpcpQipEIRAIhCFCAhCFAAhCESAhCFAAhCFAiIQhEgIQhQgqEIQAfKcQ1V6IcFWharsI1C5TOqixE3ULUtNwrbJdYLtan/tdOeznSRvNpVCMcFPHJ9fHDCx800nVjiZqXFJFYxn6PdKm4UG1lgp7vbsYeMSN5scOLT4g6LlpozG8tPJZuxeyG2FguTrhNSRUttrB9fTGTJ8HY5FdHeqdg67Vug2YpNaZJB8MLMe+Wx130lStLqd2lTEOY97zU9xuEVLuM6z5n9mJurnJKGyXG5y792k9Xpj+4jOp8yrkKaG3FbDV7CVdTBJvB",
            "8bcHzOqyrXeoqjcjtdNPWvjDWu6IdQad63JbRQUVpdbWUxfSScWlyrU9UyhiFPSQNgij4NYMIoBrxTXV0LM2hzfORMq74af6qrts7X/dOUU92LwASq94lFwjMfSSM+8ziPJMKZf09QVVX0TJXMk9x7d0qxK7DHHuBWRSzuZWmju7I/WAN6OblIB3ePgoLhfem6SktUHrczO3L+7j8zzPgFVO6Na2QRKyqp6WMyzyhjOWeJWRJcK6vyKGLoYf4j9HHyCSC1gy9PXSesz8RvdlvkFotaBrnX9PJcjkc1y8QDplfRE4q46sXGQzxc/5LqpL9FTUQfMTlo/zeSywcDTTx5qjQyet3oVJ61PRO3Wj+I/v+CzQvsXnSts9F2Is84P0zdWbtTOPqoT+6Z/Urpn1tLD9pKAvOazaK41TejMm63w0UFHJK85kmJWG6MrZNyKnUnLWerx3m3wDR4Kt013pansPA+K8sBkdgNJPxWnbaWpJB3yPisFlaRurSivB6dxGRwTHEDiVhNuVSIQzLeHFQvqqh3GXHkubOrWWm/I+JzQC8aLOmrKWnc4CQZKzi9xcGlxJKxq2Jzah29nTxWqni5HsZrnp0QqYHnIkBThPF77fmuU8iR8Uo3vePzQnWtOdJazrwQ4ZBys661gYDDEdT2j/ACWSyomH71/zTXEudknJKVVYL1HZJTxwUtFD0hViqojFFv5WqNL69kOkU1Vvks0FskFLrUzFtPAO97yGj9cq1yVW6RSTQxGlOJ4JWzsLuBc05wfNSvxNaMj0PZ61Q2Ox0tBT6Ngj3cn2jzJ8155enevekatfnLaGBkDfAu6x/kux2f2st93j9Xd+zVrNZKaTquB/mFwVnqG1V1vtaf31fI0HvDeqP0XtuFZCa+02LMNpurlSu93pLTD0lTJ1/Zib1nP8gs+9bQ+qSMt9sj9aucvYi9lvi48go7Ts+Y6g3G7S+uV7xrIR1Yx7rByXVU0TSB9JdtoDv3WQ22gPYpWaSOH3jy8lu0dJTUNOIKWFsbG8wOP9VIC1gw5/+ZZlftBQUvV6UTSe5F1iq5cmEV5ZDSnmZBC6SV4ZG3UklcJea0XSufcI25pKSFzYX/xHc3eSmrJa27v3q3MdMT1Kdh7X4j/JR3MYtE7Yhgu3IsfiIC4vI5rsl0gRtI7rZ6D1WzUMR/hN/RdVJKIbT0XNzVkVUAp2wMYNGtaPyUlbOSxo7l3kthGP7EiZN/rPVbPVzg9ZkTi3zOg/VM2Yg9Tit9KRncY3e8+f5rM2seZ3W+gb/rVSC78LOsfzwti1HeuMQ5B2F535i3ZqBprXg9CY4bqUO1UTTonAq6r9CISA6p7HKDKVr0wSy9243KoTSFzk+olLjgKs4rznynJcvsiX1Q/LFykym5RlcMuJAnBNHJOCKQGPZonk6KJhyo6ufooyBxKuhLF1EZUuFRvHdB0CwL3cBbbPVVR/dxkt8+SuzP33HXzXL7bx1V0kpLJbftjvVcn4I9QPiVs4lTnakhJejVsVnNLsxD0n25j6R57y7UrEmq32i6U95hBxEejqGj2ozz+C7WxV0d2slPVN1M0QB/FwIXM3SkET5oZB1XgtT7KrkN/k5c35O9gkbJG17DlrgCD4FYW331tpo4/fuNK3/wD2DKq+jmvc+2T2upOZ7fKYhnnGeyflore2XWbYo/eusXybl38l6v6qnS5/wX1y1GrfLXUVcLvUa91FP7D2tyPiOa5u07PbQ2apqauSakulXUn62eUuY7dHBoHAN8l2ncuYuF3qLlcH2iwyawn9rrPZh+63kX+C808lpJSMDaCs2krZxQW9lDHN+96Ml/RN73HgPJadu36eoiic7fcBqR3rbtltp7fB0cDes45c9xy5x7yearT0/RVzH49pYnNduqKZLSrtFBLSTQXmhaTWUYO8wfvYubfPuWhtJUwXbZWKtp9WPlilaf8AEtOppelg11XE15ls7J7b/qlwnaab/ZyF3Wb5c11abHQ1Gfpkr+1nejO4NeSGE54pWxnAR0ZBXKthZ27pfk2potsOWrm/SFZpLpY+loercaFwqqVw477eXxGi34tFPoRqMr0XCs+pV1kVzOT2eusd8s8FxpxutnGXM5seNHA+RW9RwHOoXG26M7MbcVtnPVorwTW0Xc2T97H/AO74ruYHrPGiFfI2X/Yz9Vuk/Bcdf9lrptDVtFXcmRUsT+rDG3PxPefNdilXYwt05Wl2KslBvVNaH1T2dd0lQ7Ib8BouZqa11/rekjj6C1wPxTxjqtmPvnw7loba3c3qrdZqJ5FHAf2uUHtu5RD+aosDWtG6MNaMNHcFqpj+5VN4PJxwTSUhKa4rYvBQ2ISmlBKREUaEqRKEcITRcVZjOFUYp2O0QY5djdopmvVNjlMxyqaHRZBTgVE0qQIYElQhCUIIQhEANGSrEcWVXYcFWGzYCgCGQYcQmpXnJKRQgIQhEgIQhQgiEIRACEIUCKhCEAHzHFF4K1FHhOjZha+yuzd22vuHqdli3IWfbVkn2cX/AOp3gFzMOnuFGgpK653GK22imdVVs3CNvBo95x5AL3PYfYm37E0TauvLa27vGXSkdg+6wcgtDZ7Z2z+j+0mKiG/UyjM1S8ZkkPieQ8FlXO89LKTvnXmrYQKZ2GjdLpJWSHpH7rOTQVzt3eHsLWuVeqrXSEiM4HesG93qO1dC+qZNIJnbv1bd7dWhRwzjKmirILmblbpoumLd3opW5B+PJatl2sgrJfVqyH1Ktj4wOOh8R3qlQ19LWDfp52SHmzsuHwUF7tLLlGHxnoKqHWKYcWnuKWNsJemNp1D6uKVZ9wpo3DpI+KzLTJVupGNuDeiqG8Q3UOHetDfyMZVqe+glJuh0JCnjJJ1KRzdVjXq6SxTepxU0k4kb1tx+7jOiE5qC1i4QXUDaSt9UjkDKWjdvSVDdMv8Adaf1K1WU0dPbzBTNDI26ac1xraDcxEyy1bXOORmt3cq5Fs7dXygwVHqHial0hHwXD5Ntdj3SaaBGCgp4idTtDJnb7mjBd3nvUec8Fi1fgQVZTbHGwnoJ6iLJzpJz+K1MZ0Va6zTU9C+Snja97feRgtAyu+rqbU7crwZaY6CZo1b+ILfooZHgSNPUWVa7TDcqZlRcql1Y2TrbjDuNb8Br810TQ0ARRnDGpbX1WA3DWtIhH2w1W9EBpuahcs0Fg4q/QVMoIw/IXO695FsZnRAYSu6uqiE7DiMn6xU7pU4xEqLIOLxl6ZpWEeu17nnssGik2spmRGMtCyNnrrHQTu6XgVZvVzbcZfqzljV0oTgqepRPyZRCcOKTmlA1XOlhllEehCEohoWtzWu6yu3KdrocNOVjs3mjLSjpHO0cVbG550GTHIQhVPRStc7fBXwgytxJFrHIw7rm+RGq88tN7mt9iFFbx01zqJZTg/u+ses7/wCtV6aFytbbYX18ktFCIzKT0m4O14rdxORKhtlsZYYdogqra574KlvTTfbTOj3nO+fJXzUV0vauM3+HAWrDZJTnLiqdZbZ6dx3Ii/xLt39VfPmuX5LFPDOnpopXb0xkld3vOVdoaAsh3mMZTw+089VqYylr3fYNijHc1hkP8grUWylRVuElznkmP+2fkDyaNAqnyO3tkc2V33ShYzorZB9I1HDpA7dij8zzWa2hlmvFtnr6rppJa2Noib1Y2jOTpzXVz2emoKRzy4ux2QNAufo/rtrLNDybI+U/AaLVw5drEkFLsepz7j2ggAALOqZc9UKNtW7dwSq75DvZK9x4jAsSMKpd61tXI7iygpg3/G92f0C6Cxt3rjF+LK5XZwmqhra93GsqXOBPujqtHyBXXbMNzXM8F4jmT+ryDbBYjuhwSFyTOijc5daH2wCSb6Rz9FCHEprnrDdy1CDf/wBB6iveoy4kprnZSBeXsl3ely8EgKVMBTlXgSQFPBUQKcDhEDJC4MYXFY9dUb7jqkra4ueWh3VCpseJXaK6MOvliMUDecB7xR6PqQXCvud8kHUkd6tB",
            "4MbxPxKy9oqp9PbnMp9amqeKaIfedp+mV31gtzLTZqagj7MDA0nvPM/Nd342nz3ZTY/GHH2JhtG095sbziPeFbSs+4/tD4HKXaWDD2SAaEKxt2z6P2msV3bo2SQ0Ux7w/s5+ICuXinE9CcaluoWf5Ovpapr8mCcfychZp/o3beikJxBcIzSv/GNWn9Quo2hPSX6xQ8Qx01QfDdZuj83Lir+HstnrMWklK9tQ0924cn8srtopY7hfoquL7OKgDmechyPyC11X5xZL+AweCXI1tVv0/XYx7N3ea/CzqDZH6HpAbBUyQTN1dHM4vikdz3s65PePkupbqpm6BefhbJPyP10xLLdxXSS01XGaOvp/tKZ/HzHePFXqyLeblQbQ2YXJrKqkf0FxpdaeYfmw97TzCSx3Rt3pC6RhiqIjuTQu4xu7vLuPctFlMZx+pAjiblG7padvksy9UvRkPfG17WnIyM4PeFo0fUACuSsZPGWPGQV1uLnKo6y9oLh48GLQ3VkgG/otRrg7BHNczfLfJSkyU4y0rJpdtBbMRXmkqIIxp0wYXs+beHxVEJSpn1l5K/qdXjO/AwnhZVlv9tu8Qkt1bT1Lf9nICR5ha4Oq7FKg1sR09OV9JFrlqrBHcbe3NwtEorafHtFvaZ5ObkLTsdbDdLfT19M7ehqI2yMPgRn+a2Dg5B1C5PY9jLRcbvs9qxtNL61TZ5wy66eDXhzceAT2VKTUmM0dU3j4c1zO3O0DrXTRUFvdm41nViA9hvN58AtPaS+0uz1rfWVWXBvVYwcZH8mrzqjiqZqmS63V2/X1epHKJnJg8lpigEtHTNpYGxNJdjVzjxe7mSpSU5IVsg1hnmhhQQn7qN1WlRFhIpC1NIViANQE7CExBWqVnFRN4qViUYnYVKwqBqlaq2hywwqVpVdhUrXIYEn39EwvTC9RlyXAlkPTgVWY5TNcphCVCBwQgQQoQUKCioQhEIIQhQgIQhQgIQhEgIQhAB86WAW+v2ghoL9cPou3fvah7T1vug8G57yvqbZ+lttvskMNhZD6k1n1JgILSORzz818rMAJORlbGzl9vWyk/S7P1oiYTl1FN1oX+Q9nzGFy1I6XXT1jaaorJa13rTHwlvBYMmXHU5XR7LekKwbZRigvVOLddgMGCU4Dz3xv5/qpr5sjPEDNb3dLDx3faH9VqrkiiUTlMYWLtbTSVFmkdAPrqciVnmP+i25WujcWvBa4aEFMcwSMe1wy1w1VxU0Y0NPRXmjgqZIGEyM1ezqn5jVN+jK2m/uF1ljA4MmHSN+fFV9mpTST1Vrf2aWUlnk7ULcIXmuTGdc24iSeGUa+7Uf95tsc7ffpX8f8JwnQbTW/e3Z3yU7+6eMt/Ph+a0uKhqKVs7d2ZrHj7wBQq5lsCdiWCrp6hodFMx4PunKx9o/2KSluLx9Q09FP4NPtfBU6uyUYOfVWsPvM6qKWjYxzmTVE00L27ro5ZC5uDxwty531F1kidtNNzRkROcDgbzXj2gpaaoLHCKb4OWLb6iSmdLaKp29PRH6px9uI8HfL9FpxOFSzddo4cCsFkEnqI3pbr4RKwvHEcf6qhSdGKhvS9jmrdJMQeik7Q4Z5hMrKXH1kYyOYWZPGKjZk2fp6uBk1JOGZ5LLqbDUtY9p6y0tnKrp4TSOOCOwpqieop3bpQdjTA9ON2aiqI6JwLH/VTOZw5ZW7R1LeBjOcrQbXSu7TR8lCRvHOEs59gYS5ytWyxZnBI0WOM5Gi6Oys3aZ0nPGAhUvu0sgvIkfXr3vPBhWi6OOUYeA4eIVKEfWOI5nVXoxoFi5MtsOhGHgiNspnexjyOENtMI4b3zV1gUoYsy7y/SWKrs8wzX2gey9wSfRD/wCIfkqt42zsto6lRVse/wB2PU/0C4m8+luqeXR2ilEDeAkl6zvlwWurh2z9miPx8pez0E2eUcHtWbcau32v/vG50kX3elBPyGq8cuu1F6uZPrdxqHtPsb2G/ILDe5zyS9xce8lbq+Al7bLf+m1r9R7FPt7s1TZAqpJyP4cbv54WdN6UbOz7Okqn+YH9V5LK9Rly6FfErj+DNKiiLzD1N3pZt3/yyp/zNTf/AItUP/yup/8A8jV5O9yi31d/TQ/YR10r8HsMXpZtR+1ttUz4tKt03pR2Yf2o62E+MId+hK8SLspDlH+nr/KEdNcvSPoOg272Zrpmxw3OJsj+ruyNLD+a3jGDglmQeC+W97ccHN0cOY4r1/0Xbd+uCOzXiT65nVglce2O4rJyfj4uPatejFbTno9GAA4ABLkppOuiMrhGXqZ20r8ULQuVtQ3tsaE+5DIf0XQbUyYYxmVgWX/7XQf+Vf8AqF2fjV/dRdD0dos3aauNHY6yVujxE5rfxkYA/NXg5cntNUev3uitsTswCcF+OZaN4/yC9fybFCryWxjrNO10/qdvp6UaGONrSuv2Rj+sdIRw0XLxnL8d5Xa7Ps6CmGRq7VeOrj2t7G1esNxzvHRVpJdcBJJIVAXapudy/wD24FigWBMQ1R9IScqMvHmq9VVthGVx7rJTSj+xZ1Lm8nNcsuknkqCXgkNWkw6LPhMJQU8HKjyFBVVzIEyjpCy+URcSsyqrnTOxGdFQqa+SpeQDhqy79eYLJSsk+2q5urBTt7Uh/p3laaauxXN4JtBXy9W3UY3q2p0z/CZzcfgtO3UrKKiZBGd4NGCTzPeua2KbPNJW3CvHSVc0nRl3ujmB4Lo7rXRWuglrag4jhjLjjmeQV7r+7qU9iOxUv03t00uG9TWNmXdxmfwHwC9JXmPowvUdlovU9o6Z9ura+U1Iml+znL+ADuWnIr00ODgHNOQV3+LKuMFGL8lLlrOb9J1N6zsZXOYOvT7tQzzaQU6nmFXQRyg5E0TX58wr21cYm2auUZ9qnePyXP7FSdLsjaX/AP3ZrflosPy6Uq1nspkyjJZ5KkTQnsODm/MYTvRxS10Fpe26R9DLG5tKGu47sY3QfiF1kDQCSpnRsPsheejZL6fUeEPyRgNB0TlC+NzdWlRSVJij3yOCrimXtIthc/tBAbRdYdoINKV2IrgzkW+zJ5t/RPO1Vugl3K4vpfvyN6n+bgPjhbhbS19vdHvMqIJmbri128HNPiu1xa9WP0ZO3nAheCGuYQWuGWkcwtCI9RcvskZKb1iy1biZrccMcfbiPYP8l1AGAtfD48qJt/gt3wYe0c2GCNp4rm94t0cMjuT9s9o7ZbqotqatnSjRtPF15XeTRr81gN/0ovB/s63Q2mnfwnrjvSfCMfzWXkrbOzeHPm/uL1Vs7ZLlN089D0NUOFRSO6GQfFn81cpI9r7Nj6Iucd/pW/6rcW9HMB3CUaE+Y+KqUfo/dUkOvW0V1qzzbA8U8fwDRn810FD6PdnaU78bK5z/AH3XGoz/AM618WKf6ZlsJaR2P0k2usqW0F4jlslwLtzoK1u41zu5knZd8CrW04FDtDYb0DhglNBMR7Uco6mfJ7W/Mq7JsnZqmmmp62lFbBLxjqCZB+eTnxzlcXtLsHf6K3Oo9kawVFA97SKCveSKdzXAtfFJx0x2TousvBemb9x2JbtFep67aKtlngifiipYJDGyEY7TiNS4/kiT0cW6P+53C60v4anfHydldfGXNjaHhu8AM4PNKXhsfSP4N4p0McJV7BR00L56zae5MgibvPd9WzTxO6uUslsjddX3OmqLjJRbu7AyqnLi8e+RyzyC6C+XZ211Z0cPVstM7Qf+MeOf4B+ZUwaAAMAAcAOAV8GyqSId0I3VLhGAtBSVi1JuKxuBBYrExWivuJN1WNxJuI9g4QtangYTt1GEdDg+MZKtww5VeEarQpzogEY6LCjcMK5INFTl4oEI3FNzkpHFKzilCSNCnjGqiYFPEFAkiEIISkEQlwjCgoIQhEIIQhQgIQhQgIQhEgIQhAB88tpyFM1pC05acAKpKzBXHOwZ9Narvebd65BbG1VKXFo3ZcOjeP0K9E9Gu0G3Nrq4LdcqRtZbXaB1RM3pIR4O",
            "HH4rldkL4zZzaI+tn+ybkRDUjlG/2ZP6r0m82uWikL4jmE9ZjhwI8For8mW3fwdLfLPbrwx0tO6NlSfFcNVU01DUOhnaQQU6OtnjOj3JtRUy1Em9McrXngz6cpdz9HbSUlUNIqpnQv8AMcFfqLgGRaMRtPQG42qaNg+tZ9ZGfELEs1b9JUIfJpIzqPHcQuXzK98oSS0lddpmcCntvdTzwqdVDgnTQqsCeB5Lm9QJGtJczMNVWEu/MsisM4nh6J+7vnd63ZUsU8tNJiqie0+83UJ8SDhqXWCSpjgq6QftdJ9mD+8bzZ8VZpKmOrp2VVIcNOjmni08wVWZUU7xlk0Z8n6qqY5aKqkr7cOkaf7xCzUSDvHiopb4YDeGJ25HVkCnp5+kbuu0c3iO9Z1HVxTdFWUzukhPEcwe4ru49lqSvpYLjRSEb/basd32+SHLxN6KcTR5BatarkZUU7ZdekPFdHRbL0MrR13acVm7RW2htzeiZI7edwWONncr1mC0qQFMaE9oyrC1FiniMrgMLpoGCGmaxuhWdaqXcZvvHktMAkZWV2Sb+06dHH7eRjY8HOFOHCIb8kjGMbxc7guW2h22oLT9XT/tU/utPV+JXnV92qul5eRUTFkPKJmjVdXxpTfaR2KeC5eZHo9+9I1st+9HQftlQNN5vVaPM8157tBtlebw4ioqXRwH91Gd1vz5/NYBef8AqVZprbV1usUfU9p3Jdarj4vCN/SilLSo/LtXHJPeoHP3eajuNR0Dui7tFlTSufzWqFbizPbes+00H1TBxcq8taPZCptGSmyaK5Iwzsn10dNUF3PCg9Yf3qNx1TFeo4cuyxt6SOmceJTC4nimoT4VOTZYhfnQ8VYxlUGnB0V6B++1VuJrosX6WdlsRstZtp6SSKSSphrYdXbjhuuHkQteX0SzQubJQXcCRnWaXsx+iwPR5cX0O1FMGnDJx0Z817YCXDipc3GhuPsp5Xh4iO1sqqa3RRV0vSzMZuuf7ynB1CYXaYTcryEnrOZpi7Sybz2juWNZf/tSz/yr/wBQtPaM/WMWTaju7T0596F7V2/jFk0y2Po6m51TKOgmn/ht/wAxPALkLMySW+F8vbpKdod/vZDvO/LRau1FSH1dFQcA4mom/Czh+ar7LsMlvfWOHWrJXS6+7nDV1fkbn6Rqrjp0FtaZaxgwu6hYYYgMclxVldi4R6c1280gMXwXD7qEGakiF8hPNN3j3qB7ifBRz1TIYlyW+8tZcTVVUyGMklYb5310+7k7o4BU6+ufPIcHqjgr9kiH2jlZ0JpvUcfRQtGFLNUsi4rLrroIvsljVNdLO4lzjhL9PSG1V3NxyIT8lnOe+U5kcVVjcq5urDK+Ol+uezte63zK0QpYjkl7J71eoLFTNJaZ6+c4gpmjV58e4LmugqonS3m6ydNcZButAHVjz2Ws8lPdJae3x1V3uD9+QDdc9x4dzW9y5z0fy1u020D6yodIaClJkYwnTPILoQriq3IyOTkz0+xUX0faoaU9pg3nHvJWXeY37Q7RUVgjP7PARVVjuRDey34rVvF0is9uluFUcNY0kfePILwqD0i36z3Sqq7bV9G6pfvygtDg7uB8klFDtbkGUcR9MTUlNVUnq89MySB3aY7UKpDSXeyOP0LM2opeIpKk5x+F/EDzyvKdnvTy/qw3+2teOc1O7B+RXqeze1Nj2kgDrRWslfjJiJw9v+FZrODfRLvCRQylebvtbfaKS20tijoPWAWS1U04e1rOZaAMkrcsFrZabPS29j3OZTxhgc7mroYRwUmFhv5Fs11mL10kh4KcKGAKy1uUlNErV9pdF4hAAVlbTV1JaKEz1QfJ0juiZFE3efI88A0LX3Coq+3QXKlMFXFvszvDvB5EeIXU4/Ha/t2RC2eZNi2quQxS2int8PN9ed5zv8LeBTaDYzau0Vnr9nvNFSP/AHlNHAWwy+bckDzAyuzpqyWguLbVdHb0jv7vPynaOR+8O7mugDYzxCjjZXZ1TxGfp504em2gd9P22Wqh9SuIIo66A9ztWOb7zc518Vvbe1F1baWU9nLI56qQRdO7hCDxd59ysXjZu1XmopJ6yH66jkEsb26H/wDbwWlW0sNbSvgqNY3d66UZPrnZD54ON2a2Vt9hDpomOqK+Q/XVc3WleefW/oth2Aoqi23ahJFvkiq4B2WTnDh5O/qFj1l4u9H9rs7MccXidm6uXfxZuW7pjlXrNvpXN4HCs000r9ASuSsNxvt/r2erW2GnpGO+tlkmLj5DHEr0OGiji4LZxeC45KQ8K2OgDsDKmQAAsy9X232SHpK6fd3vs4m9Z8h7mtGpXZjHC/MNCSVsUbnvcGMaMlzjgY788l5/frzLtU59LQ78Nmad2SYaOqzzDe5njzUVxqLntRL/AGmDRWtpy2jaetL/ALw/+1XWxhjQ1gDGtGABwA8FYkQjZFHDE2OJoaGjAA4AIYzKfjKcNFcitkZZqk3VJhGFaVke74I3fBSYRhQhCQmkKYhMITIg3CTCfhJhNoorNFagdhVUoJHAqELr5FXkdlR75SE5RCIeKexMxkqSMIEJmjRTsHVUTQpmpWMKG5KkDMp7GKZrFXoWiv0aXo1aESXokvcPQp9Ejolc6NHRqdydCkYkhjVsx+CQxqdydCpuFJuq0Y0nRpu4OrK26UYKtdGk6NHuDqythCsGNCnYmM8krGU8v2U8Mn4XBYtVABnC9ErNkdin1b6eptLKV/3HFqjj9Hmxr/semb+GcrzcuZ+6Lv6l/k8pq4GyMcyRu81wwR3r1f0Q3P8A0g2RktNwfvVtqkMGX8Xx8WlR1Ho32XZ2Kudn/r5UMGwOy9KXONzqml3aLJ3Nz54VkOYorRZXqQm0Ap7dVPjlnijwdOsFzNVtTaKb/WumP+yBf+i6SXZHYiM5lJkPe6QlN9V2NpBiCkyRwLVY/kHnhFDkck7a9sh/ZLdVSZ4FwDQsW3mqivU0jaPoaWc75Zvb265d3V1diZ/d6EnzKxpZInEljN1US5c5+0Ds2V5G7/JZlTGWP0WqSFWq4t9uRxCqUmxkzJq4+kgPJw1ae4rUtNYKygjk9oDEn4lQkG7nPJQW2Z1BdCHaU9T+Tk/ssOvpo6WohwY4/kp2NggOGCMLmjWywSFgKkgqnvJLnFL1ATXG2wMqDU26ToZT9qwDqSfBdTsFtJNSyGkmd9WFyzjvZ1TKWV1NVsmbyOCq5x7LGQ9Dum0L2TEUX1Y7isOqq6ipcZJ3OcTyzokle2ZjJ4+ONVZoHxVA6Ko0+8sEodH4ColVpyAVr2mjLj0j29UcFGbYWzdU5jUO1l9fYLdG6mj35Hu3Wnk1I9k1E3cOlWWYzVuV2orRTmWrlazHBudSvN9pttq66F0NMTDTdw4keKwbjXVdyqDPWSmR58dPgqzQXuDQDryW6rjJfjyetq40aojWkElxJc496npKWerk3KeMud+S1bPs9LVEGUbkXM966+30cFDGI4Who5nmV26OGn5kYuTzun2wMa17IiItkuDt48dwJdt7hDarL6tSARul00XTB4PAryXby5muuzo2nLItAtcoRrRy4zdsm2zm5ZXSPLnnJKMbxTcZKsMbhYpM11wcmRgYVeocrkowFnTHJRh5K+U+kcIiUiMJcLScd6xqVLhLhTSdWNXoHol2I/0urpjUP3KaDteK4DC9O9C23FDspLVU9yO7FU46/cgNHwTbebIt2J2nt76aXfhfKNxelwvDmNI4EZXmvpX2vp9p7vTvoBvQU56n3tV6Db379FA4c4x+im9qpx/gv5NbjWpFlzsFIHKNxQCvHNfccrDE2jdl7QsGGbo71b3d8zm/MFbW0H2zVzN4Do6YTQaSwuEg8wdV1eJPpJMsiLea1089fVtOsxFHB+hx8f0XUUcQpaeKBowGMDPy1XJ0MJdcbbRu1EA9Yl8SOH5rrA7LldybOz031ejRtziKpmO9db0zi1vkuVsjN6pyeS3a2sbTs8lybE28NaJqqpbC0ucV",
            "z1fXuncWtOGqCrrX1LzroqpdhGNSQSzG4DirTKssbhpIHgVmtcnjzVnUUuvm3+JKjlqWU0L5aiRkcbfadwWPX32Oml9WomPq6v8AhRcvM8ktu2eqbjK2p2hkEmDllKzsM8+8q+NWeWK3g1lTcNopCy271Jb84fUEdaTwYO5dVa7LT0VI1kMYZH7R5u8SVct1BHFgtYGtA0AGAFZrZBHTlvDw/qjY11xGSxNnmfpZt7qq2N6Cp6kDx9V/Ee7h8l02wlmZYNn4IA0CWUCWQ/eP9Fjvgde9qKek409GfWp/xcGtUfpP2ubY6B9DRSfts7d0f7Nvf5lNCMrIxrQIfb5OY9LG1v0pW/R1G/8AZ6U9bHtP5ledHVMkmc5xJOSTkk8ypYHZXWhX0WI0Ram8I93VT0dTPQzNlppXxSN4OY4gj4qTo8rrNjNiJNsKGt9RqGx1lN7D+Dgj20snx8Ws7X0e+meZskdDtTmVmjW1TR1m/iHNe30lRT11NHUUkrJopBlr2HIIXyFftmLts9UmK5UskJB0djLT5Fdp6LPSNVbNVTaK4PdPa3nBBP2XiFh5XDrti5JYypQT8I+kWDCHVIiUVJURVdOyeB4fG8bzXDmFFMMrzn38eXh+SmxZ4LjK6J3NTNqQeBWDJTb2ocucucG1sdU76KfROh9l07zn5Bbqfkpt5NmSTaOwv9NQ3SkdT1uADwd7TDyc08iuY2d2rfLdJLHM51dJD2a2FuWOHc7ucssbK3u7He2jvW7CeMFECwHwLuK7Gx26jtdM2moIGQxt90cfNC/lxn7ehTbNDpHBZVZdzTHD1uxxNcFwG0GzIgvZrL3NLXUNQ/6vMhDITyBaNCPFWQ4jcPqRl4JLsXjtqJZRT0FO6tm92I7w+LuAVy3WuuvDt+/VGIeIpYDhn+I+0m0tJFRxNZTRsij5NC27TLv9XuT8e2X1FFlEW+3k04IY4YmxQMDI2jAa0YAWZtHtLbLAIRcpXCSb7KNjS578ccALYauE9L1AfoOG/U4PrdolbUA8+j4PHy/Rehi9RqQyq2ov15YW2ihFrpj+/qdZCO8N4D4qjQWWClm9Yqnvra46molOXjy7vgtBjxLCyWI5jkY1zfwnVAGuVdFC9hyEIT4LoIKEJ0VsUKQcExqe1OAYQkIUhCaQiQjITSFIQmkIkGYSEJ+EmExBmEieR3JuEQAEqRKiQG8VKwqIJ7SgwlmMZKsxsyoIQr8LdFTIYfGxTtbhIxqfhUtlqQYQhCTRsEwjCVChAwjHglQpoRpaMcE0tCkCaUyEZHuo3U/CMI6DCPdQn4QppMONslU3a20FlWBDeKE9FVRn3hz8jxXOXhktvc5j3EEHRa21EU2zt4h2ptbSdzEdfE397F3+YV3a+hZerPFcLeRK0sD2Ee0FwORRj1FNkMR54aqZ0peZX58EOme7tOe74qCcGEnIx4KuavCpjEpSLu8fH5o1PIKkazxSGrPem6FmFzdPgEmAOLlQdVuKaalx5puo/U0C9jQq1RVDgFUdI481VqZixzY4+tK/stRwKQtVVMjOX+0U2KhqqyE9K7oIndbHtZVuhtQYemqjvy/k1aQAaMBMMUKyHqtd3BU4Jd8v6E7+72vBa9SN6P4JNjrbBXmaLpOgrYZHM3vZI+8OYKKBhUiqicZCsh28tK7WGajZ+200lMTwlZ1o3fHksptFUM6zDvt7/wDqo/I0UbNqqCQYnHyWtT0zi4Fc/RHdc145cV1tHI2SBrm8gs1lelhtW174YA/SRntd7Vy/pFg9cs0kkQz0Tw9bkEmGEd6W7UDTTPifrHM0hZeuS018ef05pnije5dPs3ZoXxCqm6/gVh1VM6knmheMOY4hdZszJv20DPBdfhyTmtPUcmUpcdSiamgAawBrBwAQOSRKvRR8Hlp63rI7lUClt1ROTjcYcLxWrlM1TJIdS5xXqe3E/Q2CXXVxwvJ+Kw8mfnDZxo+NFaxWGMKI2K3FHlYHLTt0UFSduIyskjLyt+vi3YMrGhj3iSrK3iMHyFW2RiiLcS9ErghUrYEztwojwmzOEZSiJaPq6UU4S/VLVwGZpiwmbuCtY0qq1MO6eCMbdKreFKC7YWKdpbAD3r3ezO/sujd/sW/ovHKGjD7SJMeyvYLMcWijH+zb+ivpeqX+A86vrx4fyXHHVNymk6oXlHH7zzxibQfatWMcZOVevM2/VO10asupk6KB8nhlbqlg8CXZ1nTV1bVnhvCJnw4/mtthwFQsEBp7TEHdt433eZV/Clr8nRqXg1bZUNgjdJnrqvWVj53EuOip5PeUZVSj2ZaSMclJyqlXWwUMJlqZWsaFlxS3W/5+i4nUdKf38vad5BaIU6CUsNGvu1Jb25qZh0h7MTNXuPkqsNLeb8Rv5tlEeH8Rw/ktWwbIR00wm6M1E54zyau+Hcuv9QEMYzje8VbKCrKnJsw7LYKS3w9HSRBue1IdXOPmt+npmxtAwmxsDVZbwColPSYTxDDcLntrrg2io3yOOjRjHeeQW8HYC86ulfJdNqWUdKz1gUfW+50vsl3gOPmqvYljLlvZPa4I7bTMbLf7iTI9ueyeOT4NC5X01Wm1We22+COQzXN7nSTSk9Z4Pf5clyu192uNv21rJKe4SeswuLHTNOpJ4geCwLvdK27VPrFwnfNKdN5xXYoqUUpFf/EogKSA4cmckMOq1NEi+rTNRurV6R//AA/1jINsnU0hw2ojI8yvOKfrMC630Vzerbc0D+9+FTH9WHbsh3qTR9O3bZ633iidTVsDJoXDg8ZXgnpJ9GM2zE5rbaXS26Q53QMmPz8F73TVUjDq7RWquCnudG+CoYHxvGHNPJaJV9onHjNwmeH+iPbOW3Tts1zkzTPOInuPZPcvaHgPbvNOV897a7N1GzV9lgwWwk70UgXp3o02n+lLZ6nVP/aqcBpzxcORXmufRh2ruLG+hcir/udeRqjB70xzlPUxOkpfqTquTTT9STTPPyre+UM6M9+VKyPdXNSXCtopiJTkdy0bbtDDLgTs3StP9NGLyRXqTOggc4JbjSMuFBNTSDR7cA9xRBIyRofE4FpVlpXX4kfpvE/A7eo4u0OfNSmnqOvUUp6KTPPHArctlLI2TpMYXF7ZVu0Nm2zaywSUbGXCHff6w09tummFBDtLt9T/AGkdnqvuhxaVuhxod+xS4Y9PVQqd4omXG11VJK3eZPC+Mg8wRhcPS+k71WQM2ns9Xa+XTsHSQnzI4LvKKsp7jQsqKKVk8Mg3mvYchwWvrg6PLdgZpH7J0UU5zLS71M4njlhLcLeXP7GDcjvEP8K7VDfmcrfWiBW/Y5CRKrBRUJEqgrFCkao05qZAHlNKcSmlEg08UhTikKJBpCROSIkGFIeKUpDxTEESJUgUAB4p8ajPFSR8UGFFyDTC0IXaLOh5K7E5UscuNcnZVcPCeHKposRLvJMpocjeQwYehR7yN5TAEqRN3kbymEHfFImbyN5TCD8+KM+Kj3kbymE0ehM3kKYTSlU07JonRStDmPGCDwIXB2eok2O2jOz9e4vs1Y7ft8h4NJ4xla5uG2tH/eLBS3GP3qOrAd/ld/VYm196hvNnkor5s3ere5vXjqHU2+IXjg4FuVzpThNZpW5prCPbawep1HrEeHQT6g9y4mqpnM0acgLtNgNootqrJJZbo8GupRuhx9ruIWJeLe+jqn08wOh0XNf9t4ZN6s58IVqalLdW6hV8K5eS9DDxQlcE3moNo2aRsUbnuOgCtW2hDM1VSMzP4A+yFUoujnqemnIbFEcs17TldqKtjmgNkCgxYfOMKs+fuKgLs+0oycnioQmNQ9OsVV6htC2UHDawY/xNVcqhcqyKPdfHJ9fC4Oa1uvDjwWiqpyeIKWnvNpujK+j3JTnv8VXrtl7PWkufTmJ59uF27+i4TY++uqaeOZjdODx7p7l39Dc+kwHlVWwdcsLEjnKz0fkZdQ3R7O5sjA78wpLdbp7e18c9T02Pu4W/XVkmoacNWXI8vOM5zxKy",
            "Sno6iN38YwnyzksAJymuaN1Rl3WwszNNcDiNtqXobt0gHVnbvJ2yc2BLEeRytjbOj9btRlYMyU5z8FyuzdX0dxaOUgwtfEnk0z0fHl9XjOH7HZJU9keQpoqOWT7NuV6tPskzzdn2SaOO9Ir8Wdje9y84hGTqvUPSnbaims1PLKzc6682px1gudyX9x1OFHskW6an6TC1aSh04J1ppt8ardpaTVYT0MEonP3+j6K272FzNLGF3+1dJiySP7nBcbQN1Tp4jLZGN16FZT5U7KZXGQ5UzYCs07DuVcKK9lMUyUUwV8QnuSiBx5H5Kj6jNy4tZn+raKhX0+At8xrNuDdOCsrm9MnN4sPpPDaoqJrdlw7vjJ+ZXoNqaW0FM3HCNv6BZVZaTT7KtbuAfVMHzIXbSWIU9Ax+9jdiB/JdWnxFv+DwvyluxjXH8GQ/jlU7lVCCmcR2joFaccHBXPXuUySYB6rV537fqNnBMyV5keSTx1KrVoMjoKdvGd4b/h5qdFqYKm7yyn7OmZuD8Z4j5LfBprwW1x1m2AWgNB4aIye9GVlTXfpZvV7TB67P73sN83KprWbVLDTfNHEwvmeGtbxc44AWe2rr7u8xWGlMjRoaqTRjf6p1Nsy+qlbPfao1DgciBukbf6rsLfEyGJrGYaxowABjCn1IRKpWHPW7Y2Fkram5yurqrjvv7I8guxs9DHHgboGE1qkikdG7IKMbixJtG84QwxaYCy55OkcSonzPk4nRNBKay7uFRZKFI06KFpTwVnbHweSsuioKW3NkFLCG9I8ueRoXOPNX5HKpNJ0cMj/caXfILJbJ74Mtj8nzff5jWX+uqDr0kzj+aqmn1WhTU5nmkk95xKtOo93kvQ/VUMidzi/GSsq74YboCo3xlq3fVdeCpVtPujgnjcpPBb/jZVxcsJKBpMS6XYBu7tnbj/tFj2iDfoy7uXRbBxZ2yt4/2ir7f3DpV0f+kUj6LBOBqpGyEcz81G7QBRk4XZzweSn+tnP+lCOkqtmpZq7V8OOjPPK4f0WxSHaIOZ2GRHeW96WqzNLS0bTq9284eCk9F1CILfLWyNxJUHTyXn+fOLl1PWcSDo+PlJ/8ju5HZ4K3Sy7rMKiHZT2v3QuGtrl2ieetgxL5b21EO+warkHsdDIQdCF3pkxTGQje3GnqN9peVXe+3qvrZDQ26gomHssqp3B7vhjAXWhT/UR1HPtgdhY7w+mlDJHExldnT1LJWB7DlpXiTbpf6X+92USjm6klEg+XFdPsjt1QSyCkkqRC8aGOUbrmnuwVbHj21+iqPg1PSZGWOs1wYNYKsRuP3XKBvFaPpEhNZsdVyQ6mDdnH+ErKppvWIoZRqHtB/JdWlePIZPR72Ne0te0OaeLXDIWFTx1+x1a64bPMfNbnneqrcDxHvR9x8Oa6ApFpxCaYOxPSyW+srZo3xur7hNUBj+q4AnTIXQJMpUV4IOCcE0cUoTAHBPaE0cVI0aKADCVLhCBBEJUihAIQlSYTpgaGkJpCeU0hMAYQmkJ5CQpiEaQJTxSBEAJRxSIUIWmO0CmZJ4qm12ika9I0MmX2yKVj1nskViN6rcR0y4HpwcqzXp4ckwbSbKXKiDk4FAmj8oymZS5QDouUZTcpCUQaKSjKZlJlTAD95CYhEh58zaG72OvfT1PX3PfyuhodvKacBtSzo88SNQsbdm2mt9ZT1jRHtBaTuVDf4zfZkb4H8iuQkaY3lrhgg4IXnZ1yreFEo4emiLZia4OudMIIq1zOtKwbu95rP2ztUVxpjWUL2STRDVo5jvXn0j5R2XkeShjuFVSy70czwPxJGuxUx8h3c73Hmq0jQ7gEx05e4knimukwnRdF+CKRu4oXDeViQ74UJG6mGIW0NIGY6BmnvKF1FSy8IsfhOFDPLUdN+0Me2D7nH4q1TzxSj6hwUGJGxBnDKceji+sl7KcXdFH0kvYVqw2J19qG1VRHiiZ9mz+K7vPgt/F431XpCtbLNW7Qzgscaah7+D5PJeg2PZCmpo2to6cMDeJx1iVuWWysEQL4wxo5Dh/0WzLNHSRgRnJHALsRhCtYiyJystqiostZCBg8hhVHzugOkZW/PI6dxJPNUpYWuODhcD5KqXb6kTVWitT3amqYt1x6N/cU8tBG8058QshzRTVBjkA3HFXmU7d3ep5XjwyuK7H+S9Vk7icYKqzn94PYTgJ4v3gcPEKKUHtNS6XQhgrHtmic1wyyUYcF5vcqV9ou0kRyDE/eH4V3ocYZBuDT2m9/ksrbGiFfQMuELcyQjBxzbzHwVtc+sjpcZuEv4Z2uzNmjr6CCtfJo9oO6usoqKKnbhjQMLg/RFePWbc+3yuy+mORn3eS9CacFem4tylDDlfI1OE9Rw/psovWdjzKBkwSgrwGkbvT4X1PtXQC5bO1tMRkviJb5hfMAiNLcXxO0LHlqq5C86avipdvtPSNkdmvWo2OlnZGzuyu+pdlrXHguna8rgNlInzxsawvLjyyvRLds257RJPUOjzyyssDp837fyyC/7L2ars1VG94Z1F4JQ0rWV8sDDvtY8tDvAEr6KNtjBkh3ulYQvC7rbTYdrqqmkGGtkJH4VLHiF4HX6q1luC3Aq3FbM8lqUtO08FpU1IDwXNn5PYTt6RMFtsB5JRa/BdZT24E6qwbawDgq8OdPms4aS06aBZtptv0htBSUONHTDe8gdV3F+Edvt0k7x91vmk9EVoNVV1F3mblsf1cZPfzK0UR2WDWcnrxJ2Tf8I6TbSgjjs0EUftzwxN/zBbFzdu0Eg7mgKntMOnuNkpBwfO6Y/ha3/qp72cUL/FdmX2Vs+d3y7PTk5MFxVWSna46gFWH6EphcvLSflmVGHdYIqGinq5ANyIbyxLJUubRsp7bTvraiT6x72dhpPe7h+q66rpqeqjMdVH0kZ9kqSMMijEcDGxsHANGFfVd1WYFSMOKx1dUd68VLXN/8PBoz/Eea2ooI4IxHFG2Ng4NaMBSJpOeKrlbKTG7McpoX4VYvQJMJBjYimzhWGkOGQsSOpI5q7BVh3E4VkWaa2aIKUFVmy55qRr0+mhImDlIHKAFOBRC0OkKzr3J0Vkrn+7TvP/CrTys3ak7uzlee+Et+azPzMwrZ2KKR47aqf6gHvKuuhS0bN2AKRb7J69PrnEojCmMc/BXdTeCzLnBodFuKjc2ZblSqb7Cc/iwdLxF7Zmh6SxPdji9a/o8ot7bOmyPsySrOxtHnZbf73OWt6L6Tpds5NOzGSta/3Y/ycVdI8KS/ZHq0j+thMlcOalmpnMdkrMvNayjoZpX6BjSV3J2dYNngaouy1R/dnmW2lY657SSRsOQwiJg8cr0iyUopLdBABjcYAvNNmKc3PaGOZ2rWuMpXqUD9T8l5e2XebZ7DnL6dUKF+EX41MId5V4jlS19xp7Tb5q+sk3YIWlznfy8ydAOJKuooU3jPP3NL2W5ZoLdRPmrZm08DBl0khwAuXuG18N2idHbLYLjTjT1isaGQH8IILnfAfFc6Iaq+PZcNoCZZHu34aI6w0zfZ6vtPxxJzjXgtZjQMb3LQeC71NEYLEcey3XhnRWmZlwbUMqmUsf8A4WmYei/4ifywrlytVFc2dFX0jJxyeR1h5O4hWU4PI0yr3EzN6YZr7ns1Zq211pNdZpoHMindrJAcab/e3xWls07esNvPdA0K45jJ4nRStDo3jBBU0MbIo2sjaGtaAAByCTrgyYpCMKQhJhMQaG96dgdydhGFACbqXCdhKiQVjVIAkaNE4IkF3SjdUwal3UAEG6k3CrG4k3FCEG6jClLUwhFEIyEhCeQkITJkIiE0hSkJhCKIRkJCE8hIQn0UjwjCcUmEACDinJvNOUCSMKnYVXaVKwqNB0sgpwdqoQ5PBSNBTJwU9qiadFI1I0No9CEIEBCEIBGoQhQgIQhQhg7XWqpjrKfaKxAG60Y3ZYuAqoecbvHmPJYV4t9Lf7Yy/wBhBkY/SaH2o3+00jvHcu0iqVyd6o6nZi5vv+z9",
            "P09NN/3hbx2Zu+Ro5O/VYrqey1DtasOJkZjQ/BVpoA7hxXeVttte0dubdtnphIx+pjHEHmCO9cjU07oXlj24I71yZJweMySjjMZ8WNOBQIxzV+SMHiFWkYWHXgmj5CvBVe0tOnBR8VYkGVEWpsGRGRnQjKWGlA4ABOAUlUJJ5YbZR/3qo7Tv4beZ+StrrcniHSG2m0u2huIjAP0fTuw938V3uhes2ayxRiNu6GtaMABZ+ztpp7fRQwRt6OOMY/6nxXTi40tNGA3DsDj4r0dVcaYdUMlpc6LciAa0EqnLRh0m9M4NCoV18lLMwjACxZrhWVku6HFCXksSOmNBG77J7S5Z9bQyRHULRt9I2hpRJOfrlXqqh0zySdFmurU4tMug8Zy15pi+LpANW6rPo68xO3XHRdTUQdK1zcaFchW0roql7QOa8xyeP9N6jbGSZ0EfRzsDhzUMkOmio0LqqFoBZlq0t/fOo4rmSljNUVpnVUW/GWYw9nWa5VB9WN48Hdse8taduuRxb+YWdL1Jezo/8lI2YboRwwWSTbL3+K4UefVHHUDhg8Wr2W0V8NxooqmBwcyRuR4eC80nijLejcA6N3FhT7FWVWzE+9GXVFBIfrI/aZ4hdHj8z6bWll/GV9bX5R60w5buu5r559KtkNm2nkkY3EU532r3a23Wnr6Zs9LIJGO5jiPArE9Imz0W0dkeGtHrEQLmHn5LvOcbobFnApU+Jbr9HmuxtW5rGOjOCML0iiraidoDpV5Fs5M6hqHU82jmuwQvRbPVZ3dVznJxlh6ycYXV94nb2+JpdknK4T02bNGamgvdMz62DqzYHab3ruLTKDulbFVTxV1HJDO0PY9pDweYVm9kebstnx7VNfg8G2WrWVVM2InL49PMciutpYQAuZ212Tqtkboa2hDnULjlrgOx90qeybTQTBrJ3Bj/AB4HyWWdbj7PYw5EObUp1Pz+V+TsqePAyrHUjj66w3Xyggj331LR8VzV62oqbvKLZao3u6bTLGdY+XcFUoN+jLLjyb2XhfyQ7U1cm0F6httvJcN4Nbj3ubl69s7aIbHZYKJmGiNmZHe87mVg+j7YiLZ+AVteA+5PGXOOvR+AXU3Stjt9HLVVHUiiaSf5DzJXS41PXzI43yfPjclTV+mP/wCmED65tnNJxjt1M2IfifqfywjaN+7TNb3lTbLUb47dJU1gxVV0pnm8M8G/AYVHad+ZWsV3KeVPDzs2c8U0hSuCaQvMSKSIppT3c0wpSATooy9Stj3k8UZciMmUyTlIXFaTbVIVK2zSFDuhvrQMgE9ymieQVqNsruakbZiEn1QrkRiVYpFYDirEdpdlW2Wo81ZC1GurlRfsoMd3qYPU01rkaerlVJIJo+IKtcy6VsMHk5WRtnL0ezNX4gBaYPes3a+Hp9nZoo9XuP8A1VMXs0Z+NNPkRa/c47Z+2eu0T/up9RYnt1YMra9F4ZVCqpzyw5drLZWHg0LoKDw97y/kZce3qn4xHj09FLEToVBFbKm6VsVFTDM0pwPAd69NuezrXZIZg+S4p0E1NtDFFb8tqGPaG+eVIR8m6jm/1VUo7+DvrNsfW2rZOGCpbmQN6+6j0U0W5tLXykfZjdBXoe++nsjek+se2Ib3njVc/wCjqDefcKkx7hfKQuo4rtE8RDl2/RtjJ+Gdg5jH9poK859KlRHTUIp49DO7LvJeiPO7GT4Lxfbyr+lNoXQtPVid0bfNTmXda8F+Go78lN/jyW9iKP1aidM8YdIer5Lq4ThZFAwRQxwD2WhX435ljhj1ee190LhLyztcqf1JuTNqk1wuKvFcNqr70LTvWW0y8uFVVD/2s/VbG1dxqaW0y0lmY+e41THMhZF2m+8/4Dh4rEsdfaqWihoKYeqGmjbGIqjqO+8TnmTrkcV3eGlFaea5jb9GrG3AyeJStCQSRu4SxO8pGn9ClD4WfaSxx/4x/VdeMlhyZVSbHp32X1kv1cbfacqwuVIXblNmtl/hwNLnf0C1aHZ2esc2t2gIhgj68dHGd4ech5pfqB+k0Y1BdpKq8mkFLuU7oelZK7i74ch3Laa1ZloHr9bW3YjAqZNyMd0bdGrWAUFY3CUBO3UoaiAaAlwngJcKEGBqUNTgE4BAIjQpWtTWhSNUISNCkATG8lIFCCmNNLFLlNLlCFWVuqbjRSy8U3GiIpGQm7qmLUm6mIQlqaWqctTS1TSEBamlqmLU0tTaDCAhN3VOWppajohGGpQ3wTw0J4COkGNYnhimaxODPBTQkQaVKxqeGJ7WpWFAAntCAE4JNHBCEIEBCVCARMJMJ2EihBqEIUIYcbzlWmOyMHUKCOPVWo4sJSw4282WvsVwlveyzCA85q6McJBzc0e9+qcJbftVbvW6PDapo+sj4HK7Q8Fw209gk+nG1Gy75I7rLrPHH9nu+84cisPJhFrSmSRgVNO+CQseCFWezIwQumudpq442mui3Jub/eWQ+EahcrcZVmMw5oy0qu8Fa9RDnlos+aMtKsUh0VzLHTwvkl4NW9sXQSRdNcq1v7RU6sB9hnILka6oZ9J09NKyR8I+skaz2+4LWmv12mb0dJTx0kXvEb7j5Bb+PONfmQ2noJqpN3CdB9bxkZ/mXHW2ibeIQ+S71k+52mB3R48wF01i2VoSXGJhcX83vccrsQtU1qLIms6AdD22f5klmfTw1AM+N/2Vb/0LiePs2s+JSw7GwQHM1RJu+7lFvQ6Xqx0jxvclSV3oWUkXRB++waBVH45KhjpjQqM9C2SoMpCvDtKXc0We+pWQ6mmEsMp8QaMAKCVuOr7avVA0cfdWf6wY3F0rOseyvLX8OdcjoV2LCOaPozjjMeA7woZYAIt52p/mrkIbkzS/af8AKEhaHHpXj6sdkd6xuGGyuwyjD1d4jVNiaWuy4LTEHSZeB1VDJCCcgIYa4XIgga+in9Ytsphk5s9l3mF2MF4MrQXE5I1XHFhCnilc3mra751v7WUXqNnkNrNkoLnM64WwhlVjL2e//wBVh0bLjb5AJYJhu6aDK6WOqkaR1irUda/gdVZLlTk/Ildkql1Q20X4RgdJHMP8Dv6LpqPaehDRvvlaf927+ixI6ggDGFdppJH6DHyT1X3OWRRi5DU/1GnUbQ2aeHoZt+Vsns+rvI/MLgr3sXs1WTunt8lfSuPEMp3FoPlhd1TxEEEhX4sjgu5RVbYtsMatdXmt4eSx7A0PS/W1d0qWe6ykDf1K7DZy2UNgi/sjZ2rfN/FmLQ/5krrsnKUErZ9CC9IWzmXTWTk2jL9avc/Zpaal/wB5IXu+QwEx9gdUTxT3apfWSM6zWkbsbD37vf4lbGD3owe9WKOGL6jIOjA04Y7li3iiZI4uxkrdPEqKaJsrcEJLId44BvTiJqYNzoqMrN0rra625yQFi1NA5p1blcTkcOUfKRDHc3mmkK1JFuOLSonNwubmeGISUcHSOC3Kajw0LIon9GQt2knDgqZiSkSNgCmbE0Ju/qnZKzS0yOQu41G60ckqFX5Bo9rQngJoUgIU8h7Mnbgjgq1RSsk4gKWNycSj3kWSsl48mVNa2nshZNdS5qKOmk/e1Ib/AMJXWhoWVe6Z0ccVazrPpJROGjmAcO/L9FZTNqa0u49rjNSPMdkZHbP7cSUch3W774cd+vVK9kijyCe5eWele2+rXCkv9vGIKgDLx7LxqD8Quy2O2khulrY8ndkaNyQdxXpIrVh7bkP+s48Loe14f/g0bwI4qSWWT2G735LzDYikN+27jkI3omEyuz+S3PSTtIBROoKVxdJKcPLeLWnkui9Duzv0ZZ33CoZiorMObniG8gnrr7S/wXRk+DwpTl4lLwjtbm3dt9Q0cA3Cy9h4uhspkI1lc56tbTVBhtj2g9eU7o+Ks26AUlqhhAwWsAK259y/g8upP6TX7sp7UXJtutM07jghpx5ryWxxOq6ySqm16xd8V0fpNuhqJo7bE7gcuws63Q9BTMjAw4jJXF59/afVfg9X8ZT9Djd37l//",
            "AA0mPAIIWhSObS07pJO27U+CoUcO+7fdwbwTqx8lR0UcR/vDt1v4B2j8eCx1y1pC3tM0LMOjc+qk61RUcD7jPZHx4rbbaqeZ2/VQwzOPHfZvKraoGxgBw3n8XO7u4fJa8c267cGhXoqIuKOJfjZRfs1Y39q10vwYAnx7N2WPsW+nH+BaYGTqESPYwLZHTH4GQ08EDQ2CJrAO4YWD6Q7w6h2dkjgOJ6twp4wORdxPyyteSpJJ3QuGM/8ApNtL0zTm3W95EfdJLzPwTpeSmcsNa10YorfTUodvdHGAfNXA1PaA0jATlcY37GbqN1PSoEI8Iwn6JRhQg0NShqfhLhQggCXCfgIwFCAEoKEihB+8jKahQgHVJhOS4UINDU4NTw1KAoQjLQmlqnIUbgiAgcAonDuUz1C9MAYU1OSEIoDQAKRo4JoCkARBhKxSNCazgpWBAcTdTg1P3UoaqtCNDUoapQ0JQENHwi3Eu4pMIwhorRFhGFJhGENDgzdSbo7lJhGFNGwj3QhSYQppMKTKZOdDuqvVX6kil9Xpt+uqv4dO3e+Z4BZ9ZSVNX9dtBN6nSnhSQnUj7zlVZaorSuU8QT1slxm9UsnXf+9qf3cP9SneuUGzVK6KHNRVP1kkf2nnx7h4LHuu0Ajg9UtUTaambphowSuakkdI4ueSSVybb5TZQ56ad3vc1zJMhIbyaOAWLI7ATyoyqCEBOVXqYQQe5WXDUppwRgpkFGQ+IZzgZUL2rRlYNVVkarRiq11RR1YrqE7s7e03lI33V2+z97juFPHV00uHO0ezmx3MLjVWiqKiz13r9CCWPOJoR7Q94eK18e5weMZM9notpZ4MCc9I3vWo2701eAN/o3HvXnNsukNwo2VVM4OY8aj3T/VX4369V2vyK7MGpeh9O3dQSObljmyN8FSnpjGeyQVjUVyqqbsSkjuJWgL9LLhssY80HEZMjc8Ryjf4KK43IxxgU41TKmQPlHcVI+OF0QwNUGi2LMZ9xncR0gwwcfFMInnf0p+DTyWoKGOqkaxsZGDqe9X/AFKGke0yDppB7I5LPOuM/ZcpmNRUNbWTasJhZxwtNtrmf2mtZH7LS5Wy+WqbhhETGey1Rmme/qDguTyOHvlI0wuwpy0M3YjLdwdo5URgcXYwOjCvzUbmtEcRdj2ineqFpGGndXOlw7X6Q/8AUGa+kB4BRGjPILc9TceSd6k7CC+PtYf6kw2UbuasxUh7srVjoiOKsMgDeS20/GfmwSXJf4KUFBoC5X6eIR4wMKZjVIGZK61dEK1kUZZ2yfskjGGqwwYCiYMkKcLSliM7loAJQEoS4UYjYmEJUKCEZbqjdUoCMJSwgcwHiFTqaRrhoFoublMLEGtBhzlZag/UDVZNRQFmdF2r488Qqc9Ix41Cw3cOE/KQGjj2wbqnhlMTvBbc1sBzhU5rc5p4LlW8Ga9CuAyKqB4lWWTgqjJSuamtD2nVYJ8acfaK3Uma7JA5PGCsxkrgdVYjnPeqvoP9iuVLXovBqeAqjZypWzFT+ll+wPpSLTRogcVE2VRVd1oKJzI66rihe/stc7Cr/pbG/CBKmf7F3VK3xVeCtpagZhnjf+F4Kn3Sq3xrYverAq5p6ZEFLTuZUWG6deiqs+rOPI84/Mclx1f6Nr9b7g42Sp3qY6t13T8RzXf1dFHVxGKZuc6+IPePFXaGqnpd2K5O0boypPAjud3Fd/gbYuth1+HzbqP0PDhtlPRlUvuDa/aOVrwx2W07TnePe4r1hkbII2xxtDWtGAANAFWjq4JdWTRyfEFZt1vUbPq6eVm/729oxdKThStZptuu5UtsekVX/aN+jjGsVKN534lHtPtBHaqOSRxGQMNHeVkfTlPQRdBbWSVtQ/mxmhd4uK5qrpKy41frF1eGtGvRDXdXOt5qS+w38TjQlYvqekUKZsldWPuFTlznnLQVrxxFxDR2zx8FLTUrWMBA6oGGeauwQdDGXuGZDyXFnJyes71ty/SvSEjic5vQB24A3ec7w/6pLNIK25V1aNYqU+q0/wCrj88BW+gz9X7T+tIU610AtzHRRdfMj5nO95zv5Dguh8fV9SzX6ORyLsNCFxGW/PzWlb6ckGabtlVaGlLngHlqT4rYazdbgL03VR8I5c5diGV0g7IVZzZXnUFaIwOITt0O4BQoOC2kptpriJqOipPVaTP1k+915G/d7lascdLTUbKSkb0TYhjcd2m+K7NZV7tDa39opz0dbHqx49vwKZMrktKJQFXpKkyl0MrejqGaSsPJXmwknAT6Z5RGADnopW0739gZU4YyPtjKDOR9kN1AXCMUUvcj1KUckrnyO7TipY5XsUBhWIxp3IaFdc2KoGvUf396ryxPidhw8j3okwZhLhKAnYQAMwkwpA1G6oQaAlwnAJwChCLdSgJ+EuFCCYSpcIwm0gO4KF/FTO4KF6iIQv4qF4U7+KjcEwCLCE/CQhEAgTwmgJwTgJmFTMKrsUrSlYxMFK1RNUrVSxkPATgErQn4SFowhNwpcJpahoBmEmFJuoLQhoCMhGE4hIpoRqEFCbSGHRNu9lgMcVspKmFvOm6j/iDxKrV12tNaejukdRRScCJWYHzXX80jmhww4Ag8iqnWpLyVuPg8/kstoqR+wXenPcHOwuaeOjqXxSDAaSze8RxC7Xamht1ZWMt0VLTseW9NVyiMAxx9wI4OcdFy9sbR1G0tXb5GblJcGb0TT7JGmFzrYwi8RX0woyxbpIULmq9UbO18Bkba3+uiLR1O92H/AAPNZkdS0ymGVr4Z28YpRuuHkOaowGDJjgcFnzPcCtaUA8lSljHcpgcM90pPNRvdlSTRjJUBTog08UiChMQpwTT2eqNVRguhcfr4OR8Qu2tF1huFO2enfvNd8we4rlUlPRy01aau2O3Jj9ow/ZyD+RWunkOHhjI9ChdveatwR75XLWTaGmqZ/VqwGlqRxjfz8u9dbRjRdOF8ZrwN6LHq8cfWPWcpG05kH1fxSO64H3VrWyHfYDy9op9HTImgUMDXgfWu0CgjYWSuHF8mpKtuiM0zydQDopWQANH5lVlpHFAGt0T4ocOT2sIJCmjbhKEj6LwR0RVhCmC9iAtOErGAqVw04JImElEHYr7pynBuVYkaAmsblKTsRtBPJStaccFIzAUmRhQDejIwFKEDcS9XGisKwStS40QAghWLhLhOAS4TAGYTg1OwnBqVjpkJCbhTFqaWoB0ic1RuYrBamkIMJX6PwSGIHi0Kzuo3UgSi6jY7iwfJNNvi/hj5LRDUu4lcYv2hl4MwWuD+GPknttkPuBaAaU8BD6cP2HKTaCD+GE8UUQ9j8lbDSniNTpH9g+CoKWP3AsvaXZGz7SUro7jTB0jexN7TD3hdBuJwYAj1X7E1HzDtvsLfdkpJJ4JJfUicxzxE8PvY4Fc7BtVtDSY9XvVY8DkH7368F9eVNLFUQuinjbJG4YcxwyCuFt3of2Zo7rJWObNPEXb7aZ56g8DzI8EekX7DiMn0PSbV3beuV5qN227v1bZY+tIe8eC9UMcboujc1hTqeGKCFrIY2MY0YaxowAn4yeGFX9NJ6hcRUdQUwbuimhIPgqclkoQd5tJCXH7oWs7jokLcjRCdcZ/axkzn6uhcwARsaxvcBhZc9t1a3HHtLsHszxGVSrKcbhwO0uTf8evcTbTyHE5ZtGHS8N6OM6Y5lTtj6Sbfxutj4571tfR25EABjkMcypo7WI4g3G8OJzzKxr46xyNEuXpm0NHr0knWKp2enqJLrdoJ5Hu6Cdrmfgc0EAfHK6mKnDQMj4LKgj6Ha+pbyqKNj/Msdj+a7HG430TFZa5s0qeERt0BUmE/KTmtzbZV2wZjwT2hOwEoCCBowDVPAS4TgEQaYe0NnNVisoSI66Lgf4je4ptHUxOgbgYlGj2ni09y3Vz1/tstLJ9KW5nXH95iH7xvf5posRolkcXFDQoaWojqoWyxHLXDKtNCcoY0NUm4SnNAUzWghQBXDCOClY4Pb0cvwKe5",
            "qjczPJQhA+MxP3XfAoAVrAmZ0bu0OBUAaWu3XDBCgBA1LuqQBKAoAi3E4MUoalDVCEW4m7isFqaQoQh3UYUhCaQoQYQo3BSuCYQiQruao3MVxzVGWIkK5Yk3VZLE0s8EyAQbqXCl3UmE2gGNapGhKAnAIMA9vBTs4KFqmbwVLLETN4J4TGJ4VZaKhCFCCYRhKhQgwhNIUmEmECERCFIQhQg5E0jIYXzSHDI2lzj4BKFgbd1O7amUTT0b6+dlOXHTDT2vyQlNJAMRkdXW2eouPR4kuUhlHhENGD5LlLvFU0gjrI492opHb7Md41IXZ3TbKGCUUNgopbl0AEeadmY2AcAXcFz11u+0lUHCS10sUZ9h8vW/Jc+cO8myro2/BrV9Ux9LR3u3n6iqAc4DkeanZNZNq4RT3ukidMOzIdHt8nLndhaqSoNysVazo94GopWnhn2wFUqA+nqeYe1yzWQcS5V4a129HlyoGmSx1wqYuIgq9HfB/wDVcTcairtcnRXeiqKB/vObvMPk4aL0GwbWVUAEFV9bHw6x1HxWvUzWu8wkCUROdxZI0EH5qpTkvYHBHj3TtnZvBzXN72nVQkrqNpNhaTpTPRwugedQ+kkxnzC5aey3SkJEVWycD2Z27p+atjZEr6CIk6kT3+6qc81wp/t7ZI4e9E7eCjF4hYcTRzwn70aujJAcDQhqoXt1fuH/AGrN3/8AdaI9Xl6kU0B8nBZ1o2otlE5jHSRz00j+tE/R0Xi3PEeC9BgbbquKOop46eQSdlzWj+i31Qrn7ROjRykVPFL1HUonf2W4bvb39F1Wz9mkpy2ecCJw7MIccM/PUrTpoI4B0g4rQbE6fdLFthVGH6SYRxDeJ+S2KA4pHj4Kk2kdGNfNadriLoXA+aZlkSBnVT95Pmj3SUxrUBhU5ruSbjCbFJHPFvxoYEmBTwVC0lSAoCjwnBMCcFAjX8UgQ7ilaoAACnBKAlAUAwQEITCEzHqQYJUDRhStUASoQhEAoCkA0SNCeAgEbjwRu+CfhGEpCMtUbmKwQm4Sh0g3PBG4e5T4RhQOkQae5G6e5TYSgJR0yEMKeGKTdS7qgdGtanhvgnBqcAoHSPd8EuE/CCFCaMwjdT8IwiFMbhGE5CANEwjCVChNGkJpYCpEmFApke6EYT8IwlGI1hXT6naOim9+CWP9Ct4hYl9/73tnlL/yojIsQullctCOMgapKaERtGmqnTPyBsZhBSlVZ5HAkBLgSyE8YWY2oeO9StqjzVnQUv4BSFvcoI6gHiVM14PNK4g05e+UUlmqnXOlaXUchzVQj2Pvj+auQSRzRNlhcHxuGQQtuUNkjcxwDmuGCDzXJQMfZrk+3vy6lly+md3d7PgihGjZapWlRtAUrQESvBUYQhQA1v2mUTDr5St4pZRwUIRBKlQoAc1PCY1PHBQYCmFOKaVADSmlKUigBrgmFSFNI1RII0ZUrYyeSIm5KuRsGFCFV0HgoHx44ha/RjCq1MY5KJkM0hMUsjd1yjKdEFCcEg4JwCjAK0KZvBMaE9qqY6JWcE8JjU8KssFQUIKhAQhCUgISpAgQDwQg8EKEOGtezf0nDv3C93qf7prC0fJoCuyejmw1cQjqDXSNacgOrJDg9/FCFyZthKN52No7LQSutdwulNu8GtqSW/IghcBbNp7pUXJ1DVTNnjacb72DfPxGEIUrbGRKKqWk2htFVAd2RtU2Md26TgjC6bbKFkVyk3BjJQhNYMYlOSCr7CccUIWZiseJHjg8j4qnUtDic6oQqkAoPiZroiKFnMZ8whCLAWRRUcu6JaKnfnvjCoXHNmuVN9GOdTRVUwZJCw4jx4DkhC00ye+yM7mFgMkbHZIdxythpMEraeHqM544/NCF3am2ipkzieGSVo2jsP8AJCFeMiOs0coGFCEBiRZdT+y3GBsPVZUdtvL4IQoEvtKkaUISiseCmySOZFlvHQfNCFAgDkBPaUIUATNSoQiIwHFOwhCIo4J7eKEIgJChqEKEJGqQIQlCKhCECAkKEJWQEIQlILhLhCER0OARhCEBh44JUIUCCEIUICEIUICEIUICEIUICEIUIIkQhAca5Y9eN/aOga7gIZXfHRCFBkbPJAAwhCYALPv07qW21E0TWb7G7wyM6oQjH2Q84pr9dbhIWvrZIG90IDf5JtbtDdqCQMjrXyDOPrAD/JCFcgF+g2puL8CToX572f0XX2uofVxMkf1XEexkIQgwFyKZ4kLN7I8VS2wY36FNVjE1O9r43dxyhCRismpTvMaTzCmbxQhQRjkIQgKIkehChBiEIUICMnvQhQguShCEoRCkKEJhWCYUIQISRdpW4iUIRITgnCrVBKEKIhnz8VCUITkHp4QhBkJGpwQhIxkStTwhCrLBUIQoQVCEJSAhCECCHghCFCH/2Q==",
        },
        i_browse = {
            "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFhUlEQVR42u2b36tUVRTHv/vMVQMTG83kPlqoaVEZKV2CskSEHqKXeizzL9DXCLoE/RNFhkEPRRI9RD/sB2UUaEEoad1KEvpJV69ZmnbPzKeH1rblZs9tbvecmbnXWXCYM3PO2Xuv716/1xlpSEMa0pCGdOVS6MUkwGXzhBBY0AAAhaRCEpIIIbQzgBQ2P5La/QIlVMx4I8cMsNwBohDCmW6fnRcA2OIv7TSwUdIWSXdLul7SRkkj7pGvJX0v6aCkjyV9FkJoxbHi+bwgYz6ebwfeBqaZHR0BdgGLowqldmMQGQ+m6wK2GeOeSgOiBFrJUbrrbffMUWBXDtxBY75w5+OOgchc284jACn5a233XKSXgJUDCYLb9RXAmwnjOKY8nQemgNPAmQwgZQIMwASwuW4QwmzF3k5XSHpD0mZJ05IWRXcmKS72qKT9kj6RdFzSH/Z7Q9JNkjZJul/SffYbbk2lGc0pSTtCCIeBInWnfTN4wAHbpb/s0+/4O2YMG12OeQvwXEYaoiT8Aqz2NqffzI93YH4a2J08MwI0olV3R8OuBXfvDuAHpwoehAM2RqPfzN9jDJeO+TZwCrjLubDGbGwKMGLno8ChDpLweN+MojN87yeGLrqzMbu+aA5zjDjj+q2ThOglTgEroxT1Y/fvTXYmfu6eK/MZEO4ELmZUYbznUmAiWgDvOcYj8x/4hVc0XwTh6UTa2sAksCqXYdYt+uuSqC3uzNaqdyRae1OFScd8BH1nlaAXXV4fM7/ctqMwP/+R+efKkhfLBkMI4bTFEUFSK6bWkrZGrHoBQJxkm/seg5GXQwhlF2PMpYjyogM81g/GgKvcOuoFwBZyg4vS4jOHq9yJhGJdIEaQfp2jkpaFEKjCDhQz7YCFnsslrU0A+F3SsbjYyuPzf5mbkvRVIn1LJW3ocgPnLAGR6dTFTUs6W3exxlTsbGbNlXmdbhFsZ0DpVVxedLGe2iWgyPw2Ujfn5oZzLrZROwBOD89KOpGgv1zS+qr0cAb7s8zpe7DjnNUUKzHA/xkHmB6eTAxRkHRbHZXlZF1rJDWTWsGUpMleARCZ+9BNGH970CSkziLFA6ZqPhD6NIRw3qrH9EIHBdzhQtKYBk8DG6ouVLhQeHGSFcaEaE/V+Uc3C1oCHMsUMPfVmAztTLLONnABWJcWZnuVDj+aKWC2gO1VgeAqR6uBnzKJ0L5+pMNRJJcAXzopiBnhz8B1cwXBV5JczdGDfQFY35faoFvYI0mBIoJwCFjh6oBhlgCPuO/PdCi8vNC3klic2HbplQ4gTMS6oLu/kQPDSZVvq426PkOZjP05cHWn8XqpCgFoAicSEEpXKX4qqkSG4SIVX1Otx1xF2HeIog2YAG7vqwRk3OLpDpIQa/nPWs9wVWaca4AtwJPA8Q4dolYy7q+uHFYZCOH/qEIIoWVtq9csPy9dfN5OYvXfJE3o8s7QRknXuntaruBRujwDVxFqWA1iRwhhqq+dImcUvd7i6oYxUGrN0BL397QT0T8CfNdBzQ4BzZ7GAjOBYOdPmNinrfG0HV4m7fIyeZfgIvA8sBS4FfixQ5NkYEC41KSw4GXc4oJcO7yV6LanC8Be4OZkfN8pmh5IEDLSsNqs+l7gC2uLp3QOOAnsB3YDNybuMzg1a9YJQqhSGix9biXANM3oecP4jaTJEMKfyb2XvVHmDG5T0lv6px0fjWT8HAzDmEZ23bgq1yUuunC9zXmhDh2Cp0ZyFLMMl+cvCDUEYUMQhiDMDoTGEIQrHIS1zk1fUSDE8PkUsKnvb5n1GIQyeZPt9QWrChkQDjvm43tGBxesV8ik6GtcsSbSwwtaAjIgbAJeBd4FHlrwu59JyrIqUms2OIA2If4fKcyrf6AMaUhD6in9DR/rpowh0Q8oAAAAAElFTkSuQmCC",
        },
        i_fav = {
            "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",
        },
        i_build = {
            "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",
        },
        i_sets = {
            "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAC2UlEQVR42u2asYvUQBTGvy/JeSAinKWVhaCizQkWNoqFjZWg/4F4vZ1YHAfWosVVu71/go2gIAiif4BYKZZXKMoh3G6yn8W+wRB2bze7k73Eex8Mm4TMZOf33rw3yQzgcrlcLpfL5Tqe4qwbJCXz3DfzQWTROTrW+VhtURI74wGSEpIjSRcAnAWgJTxhn+SncrudsLykp5IOFEevJJ2J7VlNdv6KpJH9+VxSsUTJrZ2PkjYkJW2BkBxy7b65/BBAWrqumoVWfwDgGoC+DYFWxIRZVqiO+8Q6U6eE+icA5ADuSepZVjhyCNmcQTKA+Argmx1rzmdcBXC69LwcwENJILklKZOkGu3VDvK1UrCkzH53bNwOrUjSkwViyu1SHAkxZWC/OyuKa1zUA6pat+AVLDlLKcnXkrYA9ACE9Ldmx9uSbgGIPUkKHvUbwC7JN5JIUssCkM0NRnPm8pGklGR/7OXoGbhyUL3RsAPclXSJ5JdJc5DGUxHJQtIayT6ARwZ9aB4gs35T5cDiwONpE79V5eJcUkbyBYC+ZYSkFFxjl5CBMnvG+dLQWGoILOoFsgkRLfJ/BvAAwOUVTfcHsYLgUhBCRCb5XNIugOtmqRhKze03ATyrWJtHDqDiDRnJIYB3DaS8P9PcvRUADEJuuTlmDAoecCrmTLDpIVFEtHzIOLVetdv7WtqSlyEH4AAcgANwAA7AATgAB+AAHIADcAAOwAH8f6r7RSixpbPMFjrapNQ+s6VNAtgnmWO+ZbFVKwcAST+bABCGyh1JJ+28bdtcwor1ucp5VAA3rXRB5bUALQqgWnHUQstP6nha6cP6ogCI8afrOhsijloqxajCOv92gldMvmDr/wJwEcB7ABsdz3TfMd6l8gP4t0Q3FUCAYPsANgFsY7za8gHxNzI06QUA8AvAS5J70zZITG+hhbs6F6ZxSF84o2JSGv9dnTUWtSzvcrlcLpfLdVz0F6kVE7rn+EISAAAAAElFTkSuQmCC",
        },
        i_cur = {
            "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAFjUlEQVR42u1bXYhUZRh+3jMzbhBRmi0UgUa0StqWhgkJFcRGRVcR212aJNFVXXTv3nexCN6ksNBdRFA3QSzRImG7LZoQ1a5FRZmQGZqE5DYz5+li308fvs6MszLnzJlpXjicnznn+773/+8bYAhDGMIQhvD/BSt6QpIGIMmYmwBSM+NAUpqkkax08F7ViTQ4EkAyMbPUrysAdgLYBmCTv/IngFMATpnZX+E9M2sOAucrfq6R3E/yK7aGMySnSI7qt4OA/A6SC4JoSrJBsi5HU34/S3IyqES/Ip/4eRfJC45YQDQmQEOe14UQB/qSCIL8eIQ8I07H0JB3wvXePNXBckDefNwqgC8APASg4fepu8A6gM8ALPhvDwDYA2BU3kl9yCsAxgH8CMCCMe0Hvd/bgvPHSW7L+G6U5NFIEsK37/SNUXR/P0LyW9fppiA/T/KmgIz7/KoiRvJQhjpcITmm6lV23d/hyOtxmeR9rYwaycSPCsmvBfkgBa/nYRC7Tc0w3k63A6kfBmDezL73AKfxH2O0qtuJBz/v+uNUwuSH5bprkJd72Zyx2AUxkG2EiAZgUQhK/2ZTHgTIS5+yFrnSkVtaTYZWOhyztAS4kOFqxx25doiYS8D2SAUA4GIerjvJifMnZPwgxo+RvNXFPGkVPziRnhdkw5gne5XCrzUIAsnbSP4mHiC4tBlxlTW3+Ffdof+2P4obwvnRvogFJBCaioKZQIRDJGstvn3FfX4zItycE63rKptXKAwAGwAsAdjoYpxImPsNgPcBzEso/CyACVElkxD6CTM71jc1ApGCF4T7zUgSsiCoDEn+4+fpvqwNCBEOCIJ1CY81DQ7XQewDkY5I2GzoN4gM26WIEHVBtiHEYcT5pC+Rz5CEMZIzbuTawSzJJ4tCvqii6FXjRXIrgKc9x9ei6JcA5szs84EqikbZXidlcSvS4PWiMaLRIWUdBoADxfV+ACuY+yb5h7XIJQptj1mBIp92WtB0QlWKUAnLGXFTBDwbHANwt3sBhV8A/ABgyczOx1KTFyHyygWSyO09567vQc8N2sElAN8BOAbgA3GLiZTOyh30+PX2FoFPVlusHuULcWA0kTVHWcPeuxzxlSj0bUiJvB0Bmi1C41mSu0sXHmueTnLSG5va6koFqZSdQSNKjppCyKnIzvTOBkgZKyV5EEBYXCNYcT9UbM8AWMZq5VfL4+MAtrqRrKhb9Psmru0seQ/Aa2Z2Qfce9ILzQeyPXCfvXyJ5kOQjJG9up0Yk7/cU+niGJKVSJ1gkuSE0VHqp89O+INX5QITTJF8mOZKRF1Sjo5IxxwTJTyIDqsWS+ZA7FGoTJMXdFy1I63hH3e9DihptjVewJzFCJN/IaLKG+7cL9Q7Sw7vX+31NEc+wuFcjsbYbJbQY2D2y1yAmwmRhRJAFzUa63oh3dXRLLEMVWXabNKPO8zmS612CrAjRf7EF8tO64C7PXcsotOr5cO5SIOJ/MsPqn5Amh+U0fyDC4Qzv8DfJO8U958b93RHi4fx43hwQI7me5HlBPtiCN9VD5eX23orCW5L8tCgjJOuYyljHQm5xgQ88QnI5YyfXPhf/daImeR1Vn2uL5AvhWPHqc3eJIJZ/s0+iHZw/SN7SozxkLsodSPKltRjiaid657H+RgAzANbh2rYXAKgB+LDg7Cy0ze/x+8DtFMAUyWUzW+wkT7AOuZ8A+AjAU56UlLVPF5qvv3vx5ZwXUXhDBHDuk+TtAH51ialE34WMrReQ9b+DukvlM2b28fUaLG1VwJE3AJcB/Axgi09Q6WV1OSI+o/uaM+QnedYVA7grKnaUFVYkHE86MSbo0BCS5B1Y3cxQxr+1hE0YZ83sdFhz111hP8Ba1mprHFg7O6XFv/Q7yocwhCGUBv4FWdgWpZsrseUAAAAASUVORK5CYII=",
        },
        i_id = {
            "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAEzUlEQVR42u2bz4scVRDHPzUz/ohukt0EDVEQ1ygGNEo86EEQIujFs+hV8KLXHLzof+DNkyheREEvntSTV6MejIKBoHHFH2xy0MXDJqvJTn89TD18aXt6Xvf0vE5wCprp2dfz7ep6Va+qvq8XlrKUpSzlfyy26BtIMmDoXwszK/rEySqudPlvg75wsnqAJDMzSdoLvAjsA94zs3NhLCdO9pmXNJB0QNKX+ld+l/RIGM+F04cBRv550hX+S9KOn3/sY8NcOHUyWrAtVoHCFy8DBOwNz9cDzn9k0e7zd3QPufJft7h3VzjZDBBm5baKsQs94GQPgaD4g1G2CRnndAPX7Qonnwd4zpakPcDhUrotgEs5cXoJAc/NNwF3lu51ETgbPUQWnNwGCLN0H7CnpOAWsFNV2S0QpzcDrAA3lOL0ZzPbnkzuzAquK5zeDHCsYpH6sUEJ3hVOd1nAqy6bsfoOJQm4o+K63xxjNLmkVubBsdSucdTg4QdmNk64dOzXP1QxS2ccIxuO613MZQDvugpJTwJPAD8Bv0RlaTmsimjm4tx9u6QTXtKOE8KzKU7Q52FgP/C+mf1Q1zVaitub2VjSC8A71xnh8wfwtBdNVuUJlkhErAAbwEHgStSUzFrEytcULRfVpjgFsAvcDHxiZs+EiWwcAk5GjDwXj0tNSVOl1dHDp6TQEEL76vQdJDz8EPgTeMsNNnIPqDsGU+41bHjMg3OjX/tGnbenrAEWGeNV4IRbczAFT8BdwJHI6gb8CpybsnB2iSM/CuBtM/twViZYBCP0gbM2u5Ku+PlLfeDMoszaFEJKSF2HKsLse1emSQqcByd47rgzA9SBeaiMgVuB9dIitgNsei1BnTt2hdNLL+DFxi3AWmkmLgObqQRGVzi5DRCw7vXZi2dnE7ic2L52hdNbN3jYcRXN0nkz22nYvnaFk40TtBJ/Fyt4pkUbPC9Odg8Iiq5VjG02ULwrnG48oLQrW5sCvX8/VlHGfuspdJCwkzMPTkh9u50YIGojUwBD/36oTEp47DblAVrjNNk0Hc0CiXZl9wKn3BjlMjR83wfcU5q5bWBd0lpCGdwGJ5zvdx5gw8zejUv4lAWnyu2NyZ7cp8Cj1xkP8CbwshugaGOAkZntSjoJvM5kb244pT1NWVjbVGxNcUIDZO7Zj5nZV9N4gNRFcDUCt5SFcIrS6ujhlfC7cUTiJOfcqg5KwP3A51NS0rUsp4CnvHdQ3Tpgs9hUSceB13xhqguBQEYeLHnMaSdUmtQTbXCC+28Ar5jZ1tyv0DStuSV9EfXvYz9/vMV958ZJ1X2UQIkNZqSvMLYKHC1xcttMNjEGUY9PBpxi7jogMkIxi3HxUFmJmpcgO8CWj9fGYlc4ffQCwdXu9mIp7t7OAhf94ZQJp7dm6EhFmrzUgrXpCie7B6xHigflv2lwn65wsvMBYWYeqEitmz3g9BYCBypm87sW/F1XOIs3QPQi0zQG93yK4l3h9OEBodJa5ep3+ZoyuF3hZDdA+P1zTDZPd0tx25QJnhentzUgkBRjJtvnAi60YHC7wskj/iq7SToqaUtXy/M+NsyF05sR/PO4pI8kfSbp2XgsJ05fRrjm/zWmMR/Q0hNCR2eJb5QtDGcpS1nKUpaSIP8AGTPgviHOrYAAAAAASUVORK5CYII=",
        },
        i_set = {
            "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",
        },
    }
    local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local MAP = {}
    for i = 1, 64 do MAP[ALPHABET:byte(i)] = i - 1 end
    local function b64decode(str)
        str = str:gsub("[^%w%+/=]", "")
        local out, n = {}, 0
        for i = 1, #str, 4 do
            local a, b, c, d = str:byte(i, i + 3)
            local v = (MAP[a] or 0) * 262144 + (MAP[b] or 0) * 4096 + (MAP[c] or 0) * 64 + (MAP[d] or 0)
            n += 1
            if n % 1200 == 0 then task.wait() end -- отдаём кадр, чтобы распаковка не фризила
            if c == 61 then out[n] = string.char(v // 65536)
            elseif d == 61 then out[n] = string.char(v // 65536, (v // 256) % 256)
            else out[n] = string.char(v // 65536, (v // 256) % 256, v % 256) end
        end
        return table.concat(out)
    end
    fetchMascot = function(name)
        if not CAN_FS or typeof(getcustomasset) ~= "function" or typeof(makefolder) ~= "function" or typeof(isfolder) ~= "function" then return nil end
        task.wait(0.5) -- сначала окно, потом картинки
        local file = MASCOT_FILES[name]
        local path = ASSET_DIR .. "/" .. file
        pcall(function() if not isfolder(ASSET_DIR) then makefolder(ASSET_DIR) end end)
        if not isfile(path) then
            local parts = PNG_B64[name]
            if not parts then return nil end
            local ok, body = pcall(b64decode, table.concat(parts))
            if not ok then return nil end
            pcall(writefile, path, body)
        end
        local ok, asset = pcall(getcustomasset, path)
        return ok and asset or nil
    end
end

local mascotState = {}
local function mascotAsset(name)
    local st = mascotState[name]
    if st then
        while st.busy do task.wait() end
        return st.asset
    end
    st = { busy = true }
    mascotState[name] = st
    st.asset = fetchMascot(name)
    st.busy = false
    return st.asset
end
-- картинки скрыты, пока файл не загружен; потом плавно появляются
local function setMascot(img, name, onLoad)
    task.spawn(function()
        local asset = mascotAsset(name)
        if asset and img.Parent then
            if (name == "head" or name == "chibi") and not img:FindFirstChildOfClass("UICorner") then
                new("UICorner", { CornerRadius = name == "head" and UDim.new(0.5, 0) or UDim.new(0, 20), Parent = img })
            end
            img.Image = asset
            img.ImageTransparency = 1; img.Visible = true
            tween(img, 0.4, { ImageTransparency = 0 })
            if onLoad then onLoad() end
        end
    end)
end

local function callTimeout(t, fn, ...)
    local args, n = { ... }, select("#", ...)
    local done, ok, res = false, false, nil
    task.spawn(function()
        ok, res = pcall(fn, table.unpack(args, 1, n))
        done = true
    end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < t do task.wait() end
    if done and ok then return res end
    return nil
end

local active = 0
-- foreground = клик пользователя (идёт сразу), bg = фоновая подгрузка (ждёт тишины и берёт один слот)
local function acquire(bg)
    if bg then
        while active > 0 or FX.fgWaiting > 0 do task.wait(0.15) end
    else
        FX.fgWaiting += 1
        while active >= CFG.FETCH_THREADS do task.wait() end
        FX.fgWaiting -= 1
    end
    active += 1
end
local function release() active = math.max(0, active - 1) end

local itemMem, itemBusy = {}, {}
-- Грузим ассет бандла и вытаскиваем ВСЕ Animation внутри (один запрос на предмет, дедупликация)
-- one GetObjects per item gives every animation inside it
local function loadItemAnims(assetId, bg)
    assetId = tonumber(assetId); if not assetId then return nil end
    if itemMem[assetId] then return itemMem[assetId] end
    local box = itemBusy[assetId]
    if box then
        local t0 = os.clock()
        while not box.done and os.clock() - t0 < 25 do task.wait() end
        return box.res
    end
    if bg then
        acquire(true)
        if itemMem[assetId] or itemBusy[assetId] then release(); return itemMem[assetId] end
        box = { done = false }; itemBusy[assetId] = box
    else
        box = { done = false }; itemBusy[assetId] = box
        acquire(false)
    end
    pcall(function()
        for attempt = 1, 2 do
            local objs = callTimeout(6, function() return game:GetObjects("rbxassetid://" .. assetId) end)
            if objs then
                local list = {}
                for _, root in ipairs(objs) do
                    if root:IsA("Animation") and root.AnimationId ~= "" then
                        list[#list + 1] = { Name = root.Name, AnimationId = root.AnimationId }
                    end
                    for _, d in ipairs(root:GetDescendants()) do
                        if d:IsA("Animation") and d.AnimationId ~= "" then
                            list[#list + 1] = { Name = d.Name, AnimationId = d.AnimationId }
                        end
                    end
                    pcall(function() root:Destroy() end)
                end
                if #list > 0 then box.res = list; break end
            end
            if attempt < 2 then task.wait(0.2) end
        end
    end)
    release()
    box.done = true; itemBusy[assetId] = nil
    if box.res then itemMem[assetId] = box.res end
    return box.res
end

local function pickFromList(list, slotKey)
    if not list or #list == 0 then return nil end
    local s = SLOT[slotKey]
    local sorted = table.clone(list)
    table.sort(sorted, function(a, b) return a.Name < b.Name end)
    if s.child then
        for _, a in ipairs(sorted) do if a.Name == s.child then return a end end
        return sorted[s.idx]
    elseif slotKey == "swimanimation" or slotKey == "swimidleanimation" then
        local wantIdle = (slotKey == "swimidleanimation")
        for _, a in ipairs(sorted) do
            if (a.Name:lower():find("idle") ~= nil) == wantIdle then return a end
        end
        return nil
    end
    return sorted[1]
end

-- Запасной путь: собираем R15-болванку из HumanoidDescription и читаем её Animate
local function extract(animate, folderName, wantIdle)
    local f = animate:FindFirstChild(folderName)
    if not f then return nil end
    for _, c in ipairs(f:GetChildren()) do
        if c:IsA("Animation") and c.AnimationId ~= "" then
            if not wantIdle or c.Name:lower():find("idle") then return { Name = c.Name, AnimationId = c.AnimationId } end
        end
    end
end
local function extractChild(animate, folderName, childName, idx)
    local f = animate:FindFirstChild(folderName)
    if not f then return nil end
    local c = f:FindFirstChild(childName)
    if c and c:IsA("Animation") and c.AnimationId ~= "" then return { Name = c.Name, AnimationId = c.AnimationId } end
    local list = {}
    for _, x in ipairs(f:GetChildren()) do if x:IsA("Animation") and x.AnimationId ~= "" then table.insert(list, x) end end
    table.sort(list, function(a, b) return a.Name < b.Name end)
    local x = list[idx]
    if x then return { Name = x.Name, AnimationId = x.AnimationId } end
end
-- fallback when GetObjects returns nothing
local function viaDescription(itemId, slotKey)
    local s = SLOT[slotKey]
    local result
    acquire()
    pcall(function()
        local desc = Instance.new("HumanoidDescription")
        desc[PROP[s.folder]] = tonumber(itemId)
        local dummy = callTimeout(8, function()
            return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
        end)
        if dummy then
            local animate = dummy:FindFirstChild("Animate")
            if animate then
                if s.child then result = extractChild(animate, s.folder, s.child, s.idx)
                elseif slotKey == "swimidleanimation" then result = extract(animate, "swimidle", false) or extract(animate, "swim", true)
                else result = extract(animate, s.folder, false) end
            end
            dummy:Destroy()
        end
    end)
    release()
    return result
end

-- Предзагрузка самой анимации в движок (чтобы при Wear не было паузы)
local preloaded = {}
local function preload(animId)
    if not animId or preloaded[animId] then return end
    preloaded[animId] = true
    task.spawn(function()
        local a = Instance.new("Animation"); a.AnimationId = animId
        pcall(function() ContentProvider:PreloadAsync({ a }) end)
        a:Destroy()
    end)
end

local function fetchAnim(item, slotKey, bg)
    local s = SLOT[slotKey]; if not s or not item then return nil end
    local ck = tostring(item.Id) .. "_" .. slotKey
    local hit = DB.cache[ck]
    if hit then preload(hit.AnimationId); return hit end
    local result = pickFromList(loadItemAnims(item.Id, bg), slotKey)
    -- тяжёлый запасной путь (CreateHumanoidModelFromDescription) только по прямому клику, не в фоне
    if not result and not bg then result = viaDescription(item.Id, slotKey) end
    if result then
        result = { Name = result.Name, AnimationId = result.AnimationId }
        DB.cache[ck] = result; save(); preload(result.AnimationId)
    end
    return result
end

-- engine 2
local function stopTracks(hum)
    local animator = hum:FindFirstChildOfClass("Animator")
    local ok, tracks = pcall(function() return (animator or hum):GetPlayingAnimationTracks() end)
    if ok and tracks then for _, t in ipairs(tracks) do pcall(function() t:Stop(0) end) end end
end

local function captureDefaults(animate, char)
    S.defaults = {}; S.defChar = char
    for _, s in ipairs(SLOTS) do
        local f = animate:FindFirstChild(s.folder)
        S.defaults[s.key] = {}
        if f then
            for _, c in ipairs(f:GetChildren()) do
                if c:IsA("Animation") and (not s.child or c.Name == s.child) then table.insert(S.defaults[s.key], c:Clone()) end
            end
        end
    end
end

-- changes[slotKey] = data (поставить)  |  false (вернуть дефолт). Animate перезапускается ОДИН раз на весь пакет.
-- changes[slot] = data, or false to go back to the default. Animate restarts once per batch
local function applyBatch(char, changes)
    local animate = char and char:FindFirstChild("Animate")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not animate or not hum then return 0 end
    if S.defChar ~= char or S.defAnimate ~= animate then captureDefaults(animate, char); S.defAnimate = animate end
    animate.Disabled = true
    stopTracks(hum)
    local n = 0
    for key, data in pairs(changes) do
        local s = SLOT[key]
        local folder = s and animate:FindFirstChild(s.folder)
        local defs = S.defaults[key]
        if folder and (data or (defs and #defs > 0)) then
            if s.child then
                local old = folder:FindFirstChild(s.child); if old then old:Destroy() end
            else
                for _, c in ipairs(folder:GetChildren()) do if c:IsA("Animation") then c:Destroy() end end
            end
            if data then
                local a = new("Animation", { Name = s.child or "Animation1", AnimationId = data.AnimationId })
                if s.child then new("NumberValue", { Name = "Weight", Value = s.weight or 1, Parent = a }) end
                a.Parent = folder
            else
                for _, d in ipairs(defs) do d:Clone().Parent = folder end
            end
            n += 1
        end
    end
    task.spawn(function() task.wait(); if animate.Parent then animate.Disabled = false end end)
    return n
end

local function applySlots(map)
    local clean = {}
    for key, d in pairs(map) do
        if SLOT[key] and d and d.AnimationId and d.AnimationId ~= "" then clean[key] = d; preload(d.AnimationId) end
    end
    if next(clean) == nil then return 0 end
    local n = applyBatch(LP.Character, clean)
    if n > 0 then
        for key, d in pairs(clean) do
            DB.equipped[key] = { Name = d.Name, AnimationId = d.AnimationId, Speed = d.Speed }; FX.speedDirty = true
        end
        save()
    end
    return n
end

local function resetSlots(keys)
    local ch = {}
    for _, k in ipairs(keys) do ch[k] = false; DB.equipped[k] = nil end
    FX.speedDirty = true
    applyBatch(LP.Character, ch); save()
end

-- Скорость анимаций: множитель на слот + режим "Fixed"
local speedSet = setmetatable({}, { __mode = "k" })
local function animNum(id) return tostring(id or ""):match("%d+") end
local function resetSpeedTracking()
    for tr in pairs(speedSet) do pcall(function() tr:AdjustSpeed(1) end) end
    speedSet = setmetatable({}, { __mode = "k" })
end
bind(RunService.Heartbeat, function()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    local lock = DB.settings and DB.settings.lockSpeed
    if FX.speedDirty then
        FX.speedDirty = false
        local m, a = {}, false
        for _, d in pairs(DB.equipped) do
            local sp = tonumber(d.Speed) or 1
            if sp ~= 1 or lock then
                local n = animNum(d.AnimationId)
                if n then m[n] = sp; a = true end
            end
        end
        FX.speedMap, FX.speedAny = m, a
    end
    if not FX.speedAny then return end
    local map = FX.speedMap
    local animator = hum:FindFirstChildOfClass("Animator")
    local ok, tracks = pcall(function() return (animator or hum):GetPlayingAnimationTracks() end)
    if not ok then return end
    for _, tr in ipairs(tracks) do
        local n = tr.Animation and animNum(tr.Animation.AnimationId)
        local mult = n and map[n]
        if mult then
            if lock then
                if math.abs(tr.Speed - mult) > 1e-3 then tr:AdjustSpeed(mult); speedSet[tr] = { set = mult, base = 1, mult = mult } end
            else
                local st = speedSet[tr]
                if not st or math.abs(tr.Speed - st.set) > 1e-3 then
                    st = { base = tr.Speed, mult = mult, set = tr.Speed * mult }
                    tr:AdjustSpeed(st.set); speedSet[tr] = st
                elseif st.mult ~= mult then
                    st.mult = mult; st.set = st.base * mult; tr:AdjustSpeed(st.set)
                end
            end
        end
    end
end, true)
-- фейк корблокс: правая нога убирается в тело
do
    local track, trackKey, loadedAt
    local posed = setmetatable({}, { __mode = "k" })
    local function side() return DB.settings.krbSide == "Left" and "Left" or "Right" end

    local function dropTrack()
        if track then pcall(function() track:Stop(0); track:Destroy() end) end
        track, trackKey, loadedAt = nil, nil, nil
    end

    local function restPose()
        for j in pairs(posed) do pcall(function() j.Transform = CFrame.identity end) end
        table.clear(posed)
    end

    -- высота подъёма: своя из настроек, иначе по длине бедра (R15) или всей ноги (R6)
    function FX.krbLift(char)
        local v = tonumber(DB.settings.krbLift)
        if v then return v end
        local upper = char and char:FindFirstChild(side() .. "UpperLeg")
        if upper then return upper.Size.Y + 0.2 end
        return 2
    end

    local function isLeg(name)
        local sd = side()
        return name == sd .. "UpperLeg" or name == sd .. "LowerLeg" or name == sd .. "Foot" or name == sd .. " Leg"
    end
    local hidden = setmetatable({}, { __mode = "k" })

    -- в hidden лежит исходная прозрачность, чтобы вернуть всё как было
    local function hide(part)
        if hidden[part] == nil then hidden[part] = part.Transparency end
        part.Transparency = 1
        part.LocalTransparencyModifier = 1
    end

    local function showLeg()
        for part, old in pairs(hidden) do pcall(function() part.Transparency = old; part.LocalTransparencyModifier = 0 end) end
        table.clear(hidden)
    end

    -- прячет ногу и аксессуары, приваренные к ней (обувь). RenderStepped идёт после камеры,
    -- которая сама переписывает LocalTransparencyModifier
    bind(RunService.RenderStepped, function()
        if not DB.settings.fakeKrb then return end
        local char = LP.Character
        if not char then return end
        for _, c in ipairs(char:GetChildren()) do
            if c:IsA("BasePart") and isLeg(c.Name) then
                hide(c)
            elseif c:IsA("Accessory") then
                local handle = c:FindFirstChild("Handle")
                local weld = handle and handle:FindFirstChild("AccessoryWeld")
                if weld and ((weld.Part0 and isLeg(weld.Part0.Name)) or (weld.Part1 and isLeg(weld.Part1.Name))) then
                    hide(handle)
                end
            end
        end
    end, true)

    function FX.krbReport()
        local n = 0
        for part in pairs(hidden) do if part.Parent then n += 1 end end
        return n
    end

    -- АВТО КРБ: ищем эмоцию, которая сама убирает ногу в торс, и замораживаем на этом кадре
    local autoTrack, autoHum, starting, nextTry = nil, nil, false, 0

    local function stopAuto()
        if autoTrack then pcall(function() autoTrack:Stop(0); autoTrack:Destroy() end) end
        autoTrack, autoHum = nil, nil
    end

    local function loadTrack(hum, animId)
        local animator = hum:FindFirstChildOfClass("Animator")
        if not animator then return nil end
        local a = Instance.new("Animation"); a.AnimationId = animId
        local ok, tr = pcall(animator.LoadAnimation, animator, a)
        if not ok then return nil end
        tr.Priority = Enum.AnimationPriority.Action4; tr.Looped = true
        local t0 = os.clock()
        while tr.Length <= 0 and os.clock() - t0 < 3 do task.wait() end
        if tr.Length <= 0 then tr:Destroy(); return nil end
        return tr
    end

    local function tucked(char, sd)
        local torso = char:FindFirstChild("LowerTorso")
        if not torso then return false end
        for _, part in ipairs({ "UpperLeg", "LowerLeg", "Foot" }) do
            local leg = char:FindFirstChild(sd .. part)
            if not leg then return false end
            local q = torso.CFrame:PointToObjectSpace(leg.Position)
            if math.abs(q.X) > torso.Size.X / 2 + 0.15 or math.abs(q.Z) > torso.Size.Z / 2 + 0.3
                or q.Y < -torso.Size.Y / 2 - 0.2 then return false end
        end
        -- вторая нога должна стоять, иначе это поза клубком
        local other = char:FindFirstChild((sd == "Right" and "Left" or "Right") .. "Foot")
        return other ~= nil and torso.CFrame:PointToObjectSpace(other.Position).Y < -1.4
    end

    local function probe(char, hum, animId)
        local tr = loadTrack(hum, animId)
        if not tr then return nil end
        tr:Play(0, 1, 1)
        local t0, hits, found = os.clock(), { Right = 0, Left = 0 }, nil
        while not found and char.Parent and os.clock() - t0 < math.min(tr.Length, 4) do
            task.wait()
            for _, sd in ipairs({ side(), side() == "Right" and "Left" or "Right" }) do
                hits[sd] = tucked(char, sd) and hits[sd] + 1 or 0
                if hits[sd] >= 3 then found = { t = tr.TimePosition, side = sd }; break end
            end
        end
        tr:Stop(0); tr:Destroy()
        return found
    end

    local function emoteIds()
        local ids, seen = { 122014797909254 }, { [122014797909254] = true } -- "Hide emote", не проверен
        for _, word in ipairs({ "korblox", "hide leg", "one leg", "no leg" }) do
            local page = callTimeout(8, function()
                local prm = CatalogSearchParams.new()
                prm.SearchKeyword = word; prm.AssetTypes = { Enum.AvatarAssetType.EmoteAnimation }
                prm.IncludeOffSale = true; prm.Limit = 30
                return AvatarEditor:SearchCatalog(prm):GetCurrentPage()
            end)
            for _, item in ipairs(page or {}) do
                if not seen[item.Id] then seen[item.Id] = true; ids[#ids + 1] = item.Id end
            end
        end
        return ids
    end

    function FX.krbFind(progress)
        local char = LP.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not hum or hum.RigType ~= Enum.HumanoidRigType.R15 then return false, "Нужен R15 персонаж" end
        DB.settings.fakeKrb = false; DB.settings.krbAuto = nil; FX.krbOff()
        progress("Ищу эмоции в каталоге...")
        local ids = emoteIds()
        for i, assetId in ipairs(ids) do
            if not char.Parent or hum.Health <= 0 then return false, "Персонаж пропал, запусти ещё раз" end
            progress(("Проверяю %d из %d, стой на месте"):format(i, #ids))
            local objs = callTimeout(6, function() return game:GetObjects("rbxassetid://" .. assetId) end)
            local anim
            for _, root in ipairs(objs or {}) do
                anim = root:IsA("Animation") and root or root:FindFirstChildWhichIsA("Animation", true)
                if anim then break end
            end
            if anim then
                local found = probe(char, hum, anim.AnimationId)
                if found then
                    DB.settings.krbAuto = { id = anim.AnimationId, t = found.t }
                    DB.settings.krbSide = found.side
                    save()
                    return true, (found.side == "Left" and "Нашёл: крб на левой" or "Нашёл: крб на правой")
                end
            end
        end
        save()
        return false, ("Из %d эмоций ни одна не убрала ногу"):format(#ids)
    end

    -- держит найденную позу после ресета и смены анимаций
    bind(RunService.Heartbeat, function()
        local rec = DB.settings.krbAuto
        if not rec or starting or os.clock() < nextTry then return end
        local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Health <= 0 or (autoHum == hum and autoTrack and autoTrack.IsPlaying) then return end
        starting = true
        task.spawn(function()
            pcall(function()
                stopAuto()
                local tr = loadTrack(hum, rec.id)
                if not tr or DB.settings.krbAuto ~= rec then return end
                autoTrack, autoHum = tr, hum
                tr:Play(0, 1, 1)
                if rec.live then return end
                -- заморозка через скорость: скорость реплицируется, TimePosition нет
                local t0 = os.clock()
                while tr.IsPlaying and tr.TimePosition < rec.t and os.clock() - t0 < 5 do task.wait() end
                tr:AdjustSpeed(0)
            end)
            starting, nextTry = false, os.clock() + 1
        end)
    end, true)

    function FX.krbOff()
        stopAuto(); dropTrack(); restPose(); showLeg()
    end

    -- true = анимация по ID загрузилась и играет (её видят и другие)
    local function playById(hum, id)
        local animator = hum:FindFirstChildOfClass("Animator")
        if not animator then return false end
        local key = tostring(animator:GetDebugId()) .. "_" .. id
        if key ~= trackKey then
            dropTrack()
            trackKey, loadedAt = key, os.clock()
            local a = Instance.new("Animation"); a.AnimationId = "rbxassetid://" .. id
            local ok, tr = pcall(animator.LoadAnimation, animator, a)
            if ok then track = tr; tr.Priority = Enum.AnimationPriority.Action4; tr.Looped = true end
        end
        if not track then return false end
        if not track.IsPlaying then track:Play(0.1) end
        if track.Length > 0 then return true end
        if os.clock() - loadedAt > 5 and not FX.krbWarned and FX.krbFail then
            FX.krbWarned = true
            FX.krbFail()
        end
        return false
    end

    -- Stepped идёт после Animator, поэтому наш Transform перекрывает ходьбу/idle
    bind(RunService.Stepped, function()
        if not DB.settings.fakeKrb then return end
        local char = LP.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Health <= 0 then return end

        local id = DB.settings.krbAnimId
        if id and id ~= "" then
            local ok, playing = pcall(playById, hum, id)
            if ok and playing then restPose(); return end
        end

        local height = FX.krbLift(char)
        local sd = side()
        for _, name in ipairs({ sd .. "Hip", sd .. " Hip", sd .. "Knee", sd .. "Ankle" }) do
            local j = char:FindFirstChild(name, true)
            if j and (j:IsA("Motor6D") or j:IsA("AnimationConstraint")) then
                if name == sd .. "Hip" or name == sd .. " Hip" then
                    local c0
                    if j:IsA("Motor6D") then c0 = j.C0 elseif j.Attachment0 then c0 = j.Attachment0.CFrame end
                    if c0 then
                        -- сдвиг вверх в осях торса, переведённый в оси сустава (R6 и R15)
                        j.Transform = c0.Rotation:Inverse() * CFrame.new(sd == "Right" and -0.1 or 0.1, height, 0) * c0.Rotation
                        posed[j] = true
                    end
                else
                    -- колено на 180°: голень складывается вверх вдоль бедра
                    j.Transform = name == sd .. "Knee" and CFrame.Angles(math.pi, 0, 0) or CFrame.identity
                    posed[j] = true
                end
            end
        end
    end, true)
end

local function countEquipped() local n = 0; for _ in pairs(DB.equipped) do n += 1 end; return n end

-- screen
local function getParent()
    if typeof(gethui) == "function" then
        local ok, h = pcall(gethui); if ok and h then return h end
    end
    local cg = game:GetService("CoreGui")
    if pcall(function() return cg:GetChildren() end) then return cg end
    return LP:WaitForChild("PlayerGui")
end
local PARENT = getParent()
for _, n in ipairs({ "FUA_Studio", "FUA37" }) do
    local old = PARENT:FindFirstChild(n); if old then old:Destroy() end
end
do local ob = Lighting:FindFirstChild("FUA_Blur"); if ob then ob:Destroy() end end

local Screen = new("ScreenGui", {
    Name = "FUA_Studio", ResetOnSpawn = false, IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999,
})
Screen.Parent = PARENT

local WIN_W, WIN_H = 880, 540
local Root = new("Frame", {
    Parent = Screen, Name = "Root", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(WIN_W, WIN_H), BackgroundTransparency = 1,
})
local UIScaleObj = new("UIScale", { Parent = Root })
local function calcScale()
    local v = Screen.AbsoluteSize
    return math.clamp(math.min(v.X / 920, v.Y / 580), 0.35, 1.3)
end
UIScaleObj.Scale = calcScale()
bind(Screen:GetPropertyChangedSignal("AbsoluteSize"), function() UIScaleObj.Scale = calcScale() end)


local Win = new("Frame", {
    Parent = Root, Name = "Win", Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.white,
    BackgroundTransparency = 0.2, BorderSizePixel = 0, ClipsDescendants = true, Active = true,
}, { corner(24) })
Win.BackgroundColor3 = T.ink
do
    local g = rim(Win, 0.3, 1.5):FindFirstChildOfClass("UIGradient")
    if g and CFG.ANIMATIONS then
        TweenService:Create(g, TweenInfo.new(7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = 135 }):Play()
    end
    local wall = new("ImageLabel", { Parent = Win, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Crop, ZIndex = 0, Visible = false }, { corner(24) })
    FX.wall = wall
    -- блик сверху, как на стекле
    new("Frame", { Parent = Win, Size = UDim2.new(1, 0, 0.5, 0), BackgroundColor3 = T.white, BorderSizePixel = 0, ZIndex = 0 }, {
        corner(24),
        new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.86), NumberSequenceKeypoint.new(1, 1) }) }),
    })
end

setMascot(FX.wall, "wall", function() tween(FX.wall, 0.6, { ImageTransparency = 0.68 }) end)

-- Top bar
local TopBar = new("Frame", { Parent = Win, Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1 })
new("Frame", { Parent = TopBar, Size = UDim2.new(1, -28, 0, 1), Position = UDim2.new(0, 14, 1, -1), BackgroundColor3 = T.white, BackgroundTransparency = 0.85, BorderSizePixel = 0 })
local Logo = new("ImageLabel", { Parent = TopBar, Size = UDim2.fromOffset(40, 40), Position = UDim2.fromOffset(10, 3), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Visible = false, ZIndex = 3 })
local TitleL = label(TopBar, "UGC Animations Studio", 15, T.text, UDim2.fromOffset(18, 6), UDim2.new(0, 300, 0, 20), Enum.Font.GothamBlack)
local VerL = label(TopBar, "v7.0  /  RightShift to hide", 10, T.dim, UDim2.fromOffset(18, 26), UDim2.new(0, 300, 0, 14), Enum.Font.Gotham)
setMascot(Logo, "head", function()
    tween(TitleL, 0.4, { Position = UDim2.fromOffset(56, 6) }); tween(VerL, 0.4, { Position = UDim2.fromOffset(56, 26) })
    FX.pop(Logo, 1.3)
end)
do
    -- клик по маскоту в шапке: подпрыгивает и что-нибудь говорит
    local hit = new("TextButton", { Parent = TopBar, BackgroundTransparency = 1, Text = "", Size = UDim2.fromOffset(44, 40), Position = UDim2.fromOffset(8, 3), ZIndex = 4 })
    hit.MouseButton1Click:Connect(function() FX.pop(Logo, 1.35); FX.say() end)
end

local BtnBlur  = button(TopBar, "◐", T.neutral, UDim2.fromOffset(28, 28), UDim2.new(1, -108, 0, 9), 14)
local BtnMin   = button(TopBar, "—", T.neutral, UDim2.fromOffset(28, 28), UDim2.new(1, -74, 0, 9), 14)
local BtnClose = button(TopBar, "✕", T.red, UDim2.fromOffset(28, 28), UDim2.new(1, -40, 0, 9), 13)

-- Размытие фона (создаёт эффект матового стекла над игрой)
local Blur = new("BlurEffect", { Name = "FUA_Blur", Size = 0, Parent = Lighting })
local function updateBlur()
    local on = Root.Visible and DB.settings.glassBlur ~= false and not CFG.LITE
    tween(Blur, 0.3, { Size = on and CFG.BLUR_SIZE or 0 })
    BtnBlur.TextColor3 = (DB.settings.glassBlur ~= false) and T.cyan or T.dim
end
BtnBlur.MouseButton1Click:Connect(function()
    DB.settings.glassBlur = not (DB.settings.glassBlur ~= false); save(); updateBlur()
end)

-- Маленькая кнопка UGC (когда окно свёрнуто)
local Pill = new("TextButton", {
    Parent = Screen, Size = UDim2.fromOffset(72, 30), Position = UDim2.new(0, 12, 1, -42), BackgroundColor3 = T.ink,
    BackgroundTransparency = 0.3, Text = "UGC", TextColor3 = T.white, Font = Enum.Font.GothamBold, TextSize = 11,
    AutoButtonColor = false, Visible = false, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Right,
}, { corner(15), pad(0, 0, 12, 0) })
rim(Pill, 0.25)
do
    local ph = new("ImageLabel", { Parent = Pill, BackgroundTransparency = 1, Size = UDim2.fromOffset(28, 28), Position = UDim2.fromOffset(6, 1), ScaleType = Enum.ScaleType.Fit, Visible = false })
    setMascot(ph, "head")
end
Pill.MouseEnter:Connect(function() tween(Pill, 0.12, { BackgroundTransparency = 0.1 }) end)
Pill.MouseLeave:Connect(function() tween(Pill, 0.15, { BackgroundTransparency = 0.3 }) end)

local uiClosed = false
local function setVisible(v)
    if uiClosed then return end
    Root.Visible = v; Pill.Visible = not v
    if v then
        local target = calcScale()
        UIScaleObj.Scale = target * 0.9
        TweenService:Create(UIScaleObj, TweenInfo.new(CFG.ANIMATIONS and 0.38 or 0.01, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = target }):Play()
    end
    updateBlur()
end
BtnMin.MouseButton1Click:Connect(function() setVisible(false) end)
Pill.MouseButton1Click:Connect(function() setVisible(true) end)
bind(UIS.InputBegan, function(i, gp)
    if not gp and i.KeyCode == CFG.TOGGLE_KEY then setVisible(not Root.Visible) end
end)
-- (перетаскивание окна убрано намеренно — меню зафиксировано по центру)

-- темы и эффекты
do
    FX.THEMES = {
        { id = "Glass",    name = "Liquid Glass", ink = rgb(26, 32, 48), accent = rgb(92, 150, 255),  sub = rgb(200, 208, 226), dim = rgb(140, 150, 176) },
        { id = "NewYear",  name = "New Year",     ink = rgb(46, 16, 26), accent = rgb(214, 48, 64),   sub = rgb(242, 214, 208), dim = rgb(182, 142, 142), fall = rgb(255, 255, 255), lights = true },
        { id = "Mint",     name = "Mint Dragon",  ink = rgb(20, 42, 30), accent = rgb(104, 168, 48),  sub = rgb(214, 234, 204), dim = rgb(144, 174, 138), fall = rgb(214, 255, 150) },
        { id = "Sakura",   name = "Sakura",       ink = rgb(50, 24, 42), accent = rgb(222, 88, 142),  sub = rgb(242, 208, 224), dim = rgb(182, 142, 162), fall = rgb(255, 180, 208) },
    }
    local props = { "BackgroundColor3", "TextColor3", "ImageColor3", "Color", "ScrollBarImageColor3", "PlaceholderColor3" }

    local layer = new("Frame", { Parent = Win, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 30 })
    local flakes = {}
    for i = 1, 26 do
        local s = math.random(3, 7)
        local f = new("Frame", { Parent = layer, Size = UDim2.fromOffset(s, s), BorderSizePixel = 0, BackgroundTransparency = 0.25, Visible = false }, { corner(4) })
        flakes[i] = { f = f, x = math.random(), y = math.random(), v = 0.03 + math.random() * 0.06, p = math.random() * 6 }
    end
    local bulbs, colors = {}, { rgb(255, 80, 80), rgb(255, 210, 80), rgb(80, 220, 130), rgb(90, 170, 255) }
    for i = 1, 30 do
        bulbs[i] = new("Frame", { Parent = layer, Size = UDim2.fromOffset(7, 9), Position = UDim2.fromOffset(12 + i * 27, (i % 2 == 0) and 3 or 0),
            BackgroundColor3 = colors[(i - 1) % 4 + 1], BorderSizePixel = 0, Visible = false }, { corner(4) })
    end

    function FX.current()
        for _, th in ipairs(FX.THEMES) do if th.id == DB.settings.theme then return th end end
        return FX.THEMES[1]
    end

    function FX.applyTheme()
        local th = FX.current()
        local map = {}
        for _, k in ipairs({ "ink", "accent", "sub", "dim" }) do map[T[k]:ToHex()] = th[k] end
        T.ink, T.accent, T.accent2, T.sub, T.dim = th.ink, th.accent, th.accent, th.sub, th.dim
        for _, n in ipairs(NAV) do n.color = th.accent end
        for _, o in ipairs(Screen:GetDescendants()) do
            for _, p in ipairs(props) do
                pcall(function()
                    local v = o[p]
                    if typeof(v) == "Color3" and map[v:ToHex()] then o[p] = map[v:ToHex()] end
                end)
            end
            for _, a in ipairs({ "col", "base" }) do
                local v = o:GetAttribute(a)
                if v and map[v:ToHex()] then o:SetAttribute(a, map[v:ToHex()]) end
            end
        end
        local fall = th.fall and DB.settings.particles ~= false and CFG.ANIMATIONS
        for _, p in ipairs(flakes) do p.f.Visible = fall and true or false; if th.fall then p.f.BackgroundColor3 = th.fall end end
        for _, b in ipairs(bulbs) do b.Visible = th.lights == true end
    end

    local clock = 0
    bind(RunService.Heartbeat, function(dt)
        if not Root.Visible then return end
        clock += dt
        if flakes[1].f.Visible then
            for _, p in ipairs(flakes) do
                p.y = (p.y + p.v * dt) % 1
                p.f.Position = UDim2.fromScale(p.x + math.sin(clock + p.p) * 0.015, p.y)
            end
        end
        if CFG.ANIMATIONS and bulbs[1].Visible then
            for i, b in ipairs(bulbs) do b.BackgroundTransparency = 0.3 + 0.3 * math.sin(clock * 3 + i * 1.7) end
        end
    end)
end

-- toasts
local ToastStack = new("Frame", { Parent = Screen, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16), Size = UDim2.fromOffset(280, 400), BackgroundTransparency = 1 }, {
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Bottom, HorizontalAlignment = Enum.HorizontalAlignment.Right }),
})
local toastN = 0
local function toast(text, color, dur)
    color = color or T.accent; dur = dur or 3; toastN += 1
    local f = new("CanvasGroup", { Parent = ToastStack, Size = UDim2.fromOffset(270, 44), BackgroundColor3 = T.ink, BackgroundTransparency = 0.25, BorderSizePixel = 0, LayoutOrder = toastN, GroupTransparency = 1 }, { corner(14) })
    rim(f, 0.35)
    new("Frame", { Parent = f, Size = UDim2.fromOffset(3, 24), Position = UDim2.new(0, 8, 0.5, -12), BackgroundColor3 = color, BorderSizePixel = 0 }, { corner(2) })
    local av = mascotState.head and mascotState.head.asset
    local l = label(f, text, 12, T.text, UDim2.fromOffset(av and 50 or 20, 0), UDim2.new(1, av and -58 or -28, 1, 0), Enum.Font.GothamMedium)
    l.TextWrapped = true; l.TextTruncate = Enum.TextTruncate.None
    if av then
        new("ImageLabel", { Parent = f, BackgroundTransparency = 1, Image = av, Size = UDim2.fromOffset(30, 30), Position = UDim2.new(0, 16, 0.5, -15), ScaleType = Enum.ScaleType.Fit }, { corner(15) })
    end
    if CFG.ANIMATIONS then
        local ts = new("UIScale", { Parent = f, Scale = 0.86 })
        TweenService:Create(ts, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
    end
    tween(f, 0.2, { GroupTransparency = 0 })
    FX.react(color)
    task.delay(dur, function()
        if f and f.Parent then
            tween(f, 0.25, { GroupTransparency = 1 }); task.wait(0.28); f:Destroy()
        end
    end)
end

-- sidebar
local Sidebar = glassFrame({ Parent = Win, Position = UDim2.fromOffset(10, 56), Size = UDim2.fromOffset(124, 474) }, 16, 0.9, 0.5)
local navBtns = {}
for i, n in ipairs(NAV) do
    local b = new("TextButton", {
        Parent = Sidebar, Position = UDim2.fromOffset(8, 10 + (i - 1) * 38), Size = UDim2.fromOffset(108, 34), ZIndex = 3,
        BackgroundColor3 = n.color, BackgroundTransparency = 1, Text = "          " .. n.label,
        TextColor3 = T.sub, Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
        AutoButtonColor = false, BorderSizePixel = 0,
    }, { corner(11) })
    local st = new("UIStroke", { Parent = b, Color = n.color, Thickness = 1, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    b.MouseEnter:Connect(function() if S.tab ~= n.id then tween(b, 0.1, { BackgroundTransparency = 0.86 }) end end)
    b.MouseLeave:Connect(function() if S.tab ~= n.id then tween(b, 0.1, { BackgroundTransparency = 1 }) end end)
    local ic = new("ImageLabel", { Parent = b, BackgroundTransparency = 1, Size = UDim2.fromOffset(16, 16), Position = UDim2.new(0, 10, 0.5, -8), Visible = false, ZIndex = 4 })
    setMascot(ic, ({ Browse = "i_browse", Favorites = "i_fav", Builder = "i_build", Sets = "i_sets", Current = "i_cur", ById = "i_id", Settings = "i_set" })[n.id])
    navBtns[n.id] = { btn = b, st = st, nav = n, i = i }
end
local StatsL = label(Sidebar, "", 10, T.dim, UDim2.new(0, 10, 1, -44), UDim2.new(1, -20, 0, 36), Enum.Font.Gotham)
StatsL.TextWrapped = true; StatsL.TextYAlignment = Enum.TextYAlignment.Bottom
-- бегунок активной вкладки (плавно переезжает)
FX.navBar = new("Frame", { Parent = Sidebar, Size = UDim2.fromOffset(108, 34), Position = UDim2.fromOffset(8, 10), BackgroundColor3 = T.accent, BackgroundTransparency = 0.35, BorderSizePixel = 0, ZIndex = 2 }, { corner(17) })
rim(FX.navBar)

local Chibi = new("ImageLabel", { Parent = Sidebar, Size = UDim2.fromOffset(104, 104), Position = UDim2.new(0.5, -52, 1, -172), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Visible = false, ZIndex = 3 })
FX.say = function() end
FX.react = function(color)
    if color == T.good then FX.pop(Chibi, 1.1) end
end
Chibi.ImageRectSize = Vector2.new(256, 256)
setMascot(Chibi, "chibi")
-- моргание: 12 кадров из видео
task.spawn(function()
    while Chibi.Parent do
        task.wait(3.5)
        for i = 0, 11 do
            Chibi.ImageRectOffset = Vector2.new((i % 4) * 256, (i // 4) * 256)
            task.wait(0.1)
        end
        Chibi.ImageRectOffset = Vector2.new(0, 0)
    end
end)

local function refreshStats() StatsL.Text = "Equipped slots: " .. countEquipped() .. "/" .. #SLOTS .. "\nFavorites: " .. #DB.favs end

-- content column
local Content = new("Frame", { Parent = Win, Position = UDim2.fromOffset(142, 56), Size = UDim2.fromOffset(366, 474), BackgroundTransparency = 1 })
local HeadT = label(Content, "", 16, T.text, UDim2.fromOffset(2, 0), UDim2.new(1, 0, 0, 22), Enum.Font.GothamBlack)
local HeadS = label(Content, "", 10, T.dim, UDim2.fromOffset(2, 22), UDim2.new(1, 0, 0, 14), Enum.Font.Gotham)

local SearchRow = new("Frame", { Parent = Content, Position = UDim2.fromOffset(0, 44), Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1 })
local SBox = glassInput({
    Parent = SearchRow, Size = UDim2.new(1, -70, 1, 0), TextColor3 = T.text,
    PlaceholderText = "Search bundles", PlaceholderColor3 = T.dim, Text = "", Font = Enum.Font.Gotham,
    TextSize = 12, ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left,
}, 12)
local SBtn = button(SearchRow, "Search", T.accent, UDim2.fromOffset(64, 32), UDim2.new(1, -64, 0, 0), 12)

local List = new("ScrollingFrame", {
    Parent = Content, Position = UDim2.fromOffset(0, 82), Size = UDim2.new(1, 0, 1, -120), BackgroundTransparency = 1,
    BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = T.accent2, CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
}, {
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }),
    pad(0, 2, 4, 6),
})

local LoadF = new("Frame", { Parent = Content, Position = UDim2.fromOffset(0, 82), Size = UDim2.new(1, 0, 1, -120), BackgroundColor3 = T.ink, BackgroundTransparency = 0.45, Visible = false, ZIndex = 5, BorderSizePixel = 0 }, { corner(12) })
do
    local lt = new("TextLabel", { Parent = LoadF, Size = UDim2.new(1, 0, 0, 24), Position = UDim2.new(0, 0, 0.5, 26), BackgroundTransparency = 1, Text = "Loading", TextColor3 = T.accent, Font = Enum.Font.GothamBold, TextSize = 15, ZIndex = 6 })
    local lh = new("ImageLabel", { Parent = LoadF, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0.5, 22), Size = UDim2.fromOffset(70, 70), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Visible = false, ZIndex = 6 })
    setMascot(lh, "head", function()
        if CFG.ANIMATIONS then
            TweenService:Create(lh, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, -1, true), { Position = UDim2.new(0.5, 0, 0.5, 10) }):Play()
        end
    end)
    task.spawn(function()
        local n = 0
        while not uiClosed do
            if LoadF.Visible then n = n % 3 + 1; lt.Text = "Loading" .. string.rep(".", n) end
            task.wait(0.35)
        end
    end)
end

local Pager = new("Frame", { Parent = Content, Position = UDim2.new(0, 0, 1, -32), Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1 })
local PrevBtn = button(Pager, "< Back", T.neutral, UDim2.fromOffset(84, 30), UDim2.fromOffset(0, 1), 11)
local NextBtn = button(Pager, "Next >", T.neutral, UDim2.fromOffset(84, 30), UDim2.new(1, -84, 0, 1), 11)
local PageLbl = label(Pager, "Page 1", 11, T.sub, UDim2.fromOffset(88, 0), UDim2.new(1, -176, 1, 0), Enum.Font.GothamMedium)
PageLbl.TextXAlignment = Enum.TextXAlignment.Center

-- right panel
local Right = new("Frame", { Parent = Win, Position = UDim2.fromOffset(516, 56), Size = UDim2.fromOffset(354, 474), BackgroundTransparency = 1 })

local VPOut = glassFrame({ Parent = Right, Size = UDim2.new(1, 0, 0, 196) }, 18, 0.9, 0.35)
local VF = new("ViewportFrame", {
    Parent = VPOut, Position = UDim2.fromOffset(4, 4), Size = UDim2.new(1, -8, 1, -8), BackgroundColor3 = rgb(6, 8, 16),
    BackgroundTransparency = 0.35, BorderSizePixel = 0, Ambient = rgb(170, 170, 185), LightColor = rgb(255, 255, 255),
}, { corner(14) })
local Badge = new("Frame", { Parent = VPOut, Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(78, 20), BackgroundColor3 = T.ink, BackgroundTransparency = 0.3, BorderSizePixel = 0, ZIndex = 3 }, { corner(8) })
new("TextLabel", { Parent = Badge, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "PREVIEW", TextColor3 = T.accent, Font = Enum.Font.GothamBold, TextSize = 9, ZIndex = 4 })

do
    -- маленький маскот в углу превью
    local pk = new("ImageLabel", { Parent = VPOut, BackgroundTransparency = 1, Size = UDim2.fromOffset(54, 54), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 6), ScaleType = Enum.ScaleType.Fit, Visible = false, ZIndex = 4 })
    setMascot(pk, "head", function()
    end)
end

local StatF = glassFrame({ Parent = Right, Position = UDim2.fromOffset(0, 202), Size = UDim2.new(1, 0, 0, 26) }, 10, 0.9, 0.55)
local StatL = label(StatF, "Select a bundle to preview", 11, T.sub, UDim2.fromOffset(10, 0), UDim2.new(1, -20, 1, 0), Enum.Font.GothamMedium)
local function setStatus(text, loading)
    StatL.Text = (loading and "... " or "") .. text
    StatL.TextColor3 = loading and T.accent or T.sub
end

local EqF = glassFrame({ Parent = Right, Position = UDim2.fromOffset(0, 234), Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = T.good }, 14, 0.88, 0.45)
local EqSlotL = label(EqF, "", 10, T.good, UDim2.fromOffset(12, 5), UDim2.new(1, -110, 0, 13), Enum.Font.GothamBold)
local EqNameL = label(EqF, "", 13, T.text, UDim2.fromOffset(12, 20), UDim2.new(1, -110, 0, 18), Enum.Font.GothamBold)
local RstBtn = button(EqF, "Default", T.orange, UDim2.fromOffset(84, 26), UDim2.new(1, -92, 0.5, -13), 11)

local SlotGrid = new("Frame", { Parent = Right, Position = UDim2.fromOffset(0, 286), Size = UDim2.new(1, 0, 0, 92), BackgroundTransparency = 1 }, {
    new("UIGridLayout", { CellSize = UDim2.fromOffset(66, 44), CellPadding = UDim2.fromOffset(6, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
})
local slotBtns, slotStroke = {}, {}
for i, s in ipairs(SLOTS) do
    local b = new("TextButton", {
        Parent = SlotGrid, LayoutOrder = i, BackgroundColor3 = T.white, BackgroundTransparency = 0.9, Text = s.label,
        TextColor3 = T.dim, Font = Enum.Font.GothamBold, TextSize = 11, AutoButtonColor = false, BorderSizePixel = 0,
    }, { corner(12) })
    slotStroke[s.key] = rim(b, 0.6, 1.5)
    new("Frame", { Parent = b, Name = "Dot", Size = UDim2.fromOffset(7, 7), Position = UDim2.new(1, -11, 0, 4), BackgroundColor3 = T.good, BackgroundTransparency = 1, BorderSizePixel = 0 }, { corner(4) })
    slotBtns[s.key] = b
end

local Act = new("Frame", { Parent = Right, Position = UDim2.fromOffset(0, 386), Size = UDim2.new(1, 0, 0, 76), BackgroundTransparency = 1 })
local WearSelBtn = button(Act, "Wear slot", T.accent, UDim2.fromOffset(174, 34), UDim2.fromOffset(0, 0), 12)
local WearAllBtn = button(Act, "Wear all", T.good, UDim2.fromOffset(174, 34), UDim2.fromOffset(180, 0), 12)
local FavBtn = button(Act, "Favorite", T.neutral, UDim2.fromOffset(174, 34), UDim2.fromOffset(0, 42), 12)
local AddBldBtn = button(Act, "Add to builder", T.warn, UDim2.fromOffset(174, 34), UDim2.fromOffset(180, 42), 12)

-- preview
local function stopPreview()
    if S.track then pcall(function() S.track:Stop(0.1) end); S.track = nil end
end

local function ensureRig()
    local char = LP.Character
    if not char then return nil end
    if S.rigChar == char and S.rigAnimator and S.rigAnimator.Parent then return S.rigAnimator end
    if S.vpConn then S.vpConn:Disconnect(); S.vpConn = nil end
    if S.wm then S.wm:Destroy(); S.wm = nil end
    if S.cam then S.cam:Destroy(); S.cam = nil end
    S.rigTracks = {}; S.rigAnimator = nil; S.rigChar = nil; S.track = nil
    char.Archivable = true
    local clone = char:Clone(); if not clone then return nil end
    for _, d in ipairs(clone:GetDescendants()) do
        -- в превью не нужно ничего лишнего: скрипты, звуки, эффекты, тени — всё это только грузит вьюпорт
        if d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam")
            or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") or d:IsA("ForceField") or d:IsA("BillboardGui") or d:IsA("Light") then
            d:Destroy()
        elseif d:IsA("BasePart") then
            d.CastShadow = false
        end
    end
    local hum = clone:FindFirstChildOfClass("Humanoid"); local root = clone:FindFirstChild("HumanoidRootPart")
    if not hum or not root then clone:Destroy(); return nil end
    root.Anchored = true
    S.wm = new("WorldModel", { Parent = VF }); clone.Parent = S.wm
    clone:PivotTo(CFrame.new(0, 0, 0))
    S.cam = new("Camera", { Parent = VF, FieldOfView = 35, CFrame = CFrame.lookAt(Vector3.new(0, 0.5, 10), Vector3.new(0, 0, 0)) })
    VF.CurrentCamera = S.cam
    local ang = math.pi
    local acc, step = 0, 1 / ((UIS.TouchEnabled and not UIS.MouseEnabled) and 20 or 30)
    S.vpConn = RunService.RenderStepped:Connect(function(dt)
        acc += dt; ang += dt * 0.55
        if acc < step then return end
        acc = 0
        if clone.Parent and Root.Visible then clone:PivotTo(CFrame.new(0, 0, 0) * CFrame.Angles(0, ang, 0)) end
    end)
    S.rigChar = char
    S.rigAnimator = hum:FindFirstChildOfClass("Animator") or new("Animator", { Parent = hum })
    return S.rigAnimator
end

local function playPreview(animId, gen)
    stopPreview()
    S.wantId = animId
    local animator = ensureRig(); if not animator then return false end
    local track = S.rigTracks[animId]
    if not track then
        local anim = new("Animation", { AnimationId = animId })
        local ok, tr = pcall(function() return animator:LoadAnimation(anim) end)
        if not ok or not tr then return false end
        track = tr; S.rigTracks[animId] = tr
    end
    track.Looped = true; track:Play(0.1)
    local t0 = os.clock()
    while track.Length == 0 and os.clock() - t0 < 5 do task.wait(0.03) end
    if gen ~= S.gen then
        if S.wantId ~= animId then pcall(function() track:Stop(0.1) end) end
        return false
    end
    if track.Length == 0 then pcall(function() track:Stop() end); S.rigTracks[animId] = nil; return false end
    S.track = track; return true
end

local function previewSlot(item, slotKey)
    S.gen += 1; local gen = S.gen
    stopPreview()
    local s = SLOT[slotKey]
    setStatus(trunc(S.bundleName, 18) .. " / " .. s.label, true)
    task.spawn(function()
        task.wait(0.08) -- если жмут быстро по карточкам, лишние загрузки даже не стартуют
        if gen ~= S.gen then return end
        local data = fetchAnim(item, slotKey)
        if gen ~= S.gen then return end
        if not data then setStatus("Could not resolve animation"); return end
        local ok = playPreview(data.AnimationId, gen)
        if gen == S.gen then setStatus(ok and (trunc(S.bundleName, 18) .. " / " .. s.label) or "Preview failed") end
    end)
end

local function previewId(id)
    S.gen += 1; local gen = S.gen
    stopPreview(); setStatus("Preview ID " .. id, true)
    task.spawn(function()
        local ok = playPreview("rbxassetid://" .. id, gen)
        if gen == S.gen then
            setStatus(ok and ("Previewing ID " .. id) or "Preview failed (invalid or private ID?)")
            if not ok then toast("Could not play ID " .. id, T.bad) end
        end
    end)
end

-- bundle logic
local function getBundle(id)
    if S.bundleCache[id] then return S.bundleCache[id] end
    FX.bundleBusy = FX.bundleBusy or {}
    local box = FX.bundleBusy[id]
    if box then -- такой же запрос уже идёт (например, от наведения) — ждём его, но не вечно
        local t0 = os.clock()
        while not box.done and os.clock() - t0 < 14 do task.wait() end
        return box.res or S.bundleCache[id]
    end
    box = { done = false }; FX.bundleBusy[id] = box
    for attempt = 1, 3 do
        -- GetBundleDetailsAsync иногда «зависает» без ответа (лимиты Roblox) — поэтому обрываем по таймауту
        local res = callTimeout(4, function() return AssetService:GetBundleDetailsAsync(id) end)
        if res and res.Items then S.bundleCache[id] = res; box.res = res; break end
        task.wait(0.3 * attempt)
    end
    box.done = true; FX.bundleBusy[id] = nil
    return box.res
end

local NAME_HINTS = {
    { "swim", "swimanimation" }, { "idle", "idleanimation" }, { "walk", "walkanimation" }, { "run", "runanimation" },
    { "jump", "jumpanimation" }, { "fall", "fallanimation" }, { "climb", "climbanimation" },
}
local function detectType(it)
    for _, k in ipairs({ "AssetType", "assetType", "Type", "type" }) do
        local v = it[k]
        if type(v) == "string" then
            local lt = v:lower()
            if lt == "swimanimation" or lt == "idleanimation" or SLOT[lt] then return lt end
        end
    end
    local nm = tostring(it.Name or ""):lower()
    for _, h in ipairs(NAME_HINTS) do if nm:find(h[1], 1, true) then return h[2] end end
end
local function mapItems(res)
    local m = {}
    for _, it in ipairs(res.Items or {}) do
        local lt = detectType(it)
        if lt == "swimanimation" then m.swimanimation = it; m.swimidleanimation = it
        elseif lt == "idleanimation" then m.idleanimation = it; m.idlealtanimation = it
        elseif lt and SLOT[lt] then m[lt] = it end
    end
    return m
end

-- крб-бандлы анимаций из поиска "korblox" во вкладке Browse
FX.krbPacks = {
    { 251063541758895, "R6 Korblox one Leg" }, { 542361297018171, "R6 Korblox" },
    { 180435141989552, "R6 Korblox #2" }, { 99492379536050, "Headless Korblox" },
}
-- true, если анимация двигает только правую ногу (тогда остальные твои анимки не перекрываются)
local function legOnly(animId)
    local ks = callTimeout(6, function()
        return game:GetService("KeyframeSequenceProvider"):GetKeyframeSequenceAsync(animId)
    end)
    if not ks then return false end
    local leg, other = false, false
    for _, d in ipairs(ks:GetDescendants()) do
        if d:IsA("Pose") and d.Weight > 0 and d.Name ~= "HumanoidRootPart" then
            if d.Name == "RightUpperLeg" or d.Name == "RightLowerLeg" or d.Name == "RightFoot" then leg = true
            else other = true end
        end
    end
    return leg and not other
end
-- берём из бандла анимку только с ногой, а если такой нет, то idle
function FX.krbFromPack(bundleId)
    local res = getBundle(bundleId)
    if not res then return nil end
    local items, fallback = mapItems(res), nil
    for _, key in ipairs({ "idleanimation", "walkanimation", "runanimation" }) do
        local anim = items[key] and fetchAnim(items[key], key)
        if anim then
            fallback = fallback or anim.AnimationId
            if legOnly(anim.AnimationId) then return anim.AnimationId, true end
        end
    end
    return fallback, false
end

-- Фоновая подгрузка. Раньше: на каждую карточку под курсором и при каждом клике запускалось до 9 GetObjects сразу — отсюда лаги.
-- Теперь: по клику грузится только нужный слот (для превью), остальное — по желанию (CFG.PREFETCH_OTHER_SLOTS), по одному и в фоне.
local function prefetch(items, id)
    if not CFG.PREFETCH_OTHER_SLOTS then return end
    task.spawn(function()
        task.wait(1)
        for _, s in ipairs(SLOTS) do
            if uiClosed or S.bundleId ~= id then return end
            local it = items[s.key]
            if it and s.key ~= S.slot then fetchAnim(it, s.key, true); task.wait(0.25) end
        end
    end)
end
-- при наведении тянем только лёгкие данные бандла (без GetObjects)
local function warmBundle(id)
    if S.warmed[id] then return end
    S.warmed[id] = true
    task.spawn(function() if not getBundle(id) then S.warmed[id] = nil end end)
end
local function hoverWarm(gui, id)
    if UIS.TouchEnabled and not UIS.MouseEnabled then return end
    local hov = false
    gui.MouseEnter:Connect(function()
        hov = true
        task.delay(0.4, function() if hov then warmBundle(id) end end)
    end)
    gui.MouseLeave:Connect(function() hov = false end)
end

-- Параллельно резолвим все слоты и применяем ОДНИМ пакетом
local function resolveAll(items)
    local out, pending = {}, 0
    for _, s in ipairs(SLOTS) do
        local it = items[s.key]
        if it then
            pending += 1
            task.spawn(function()
                local d = fetchAnim(it, s.key)
                if d then out[s.key] = d end
                pending -= 1
            end)
        end
    end
    while pending > 0 do task.wait() end
    return out
end
local function wearBundle(id)
    local res = getBundle(id); if not res then return 0 end
    return applySlots(resolveAll(mapItems(res)))
end

local render, refreshPanel
local RENDER = {}

local function afterChange()
    refreshPanel(); refreshStats()
    if S.tab == "Current" or S.tab == "Builder" then render(true) end
end

local function isFav(id) for _, f in ipairs(DB.favs) do if tostring(f.id) == tostring(id) then return true end end; return false end
local function addFav(id, name) if not isFav(id) then table.insert(DB.favs, { id = id, name = name, time = os.time() }); save() end end
local function remFav(id)
    for i, f in ipairs(DB.favs) do if tostring(f.id) == tostring(id) then table.remove(DB.favs, i); save(); return end end
end

local function highlightCards()
    for id, c in pairs(S.cardRefs) do
        if c.Parent then
            local st = c:FindFirstChildOfClass("UIStroke")
            if st then
                local sel = (id == S.bundleId)
                st.Color = sel and T.accent or T.white; st.Transparency = sel and 0 or 0.5
                st.Thickness = sel and 1.5 or 1
            end
        end
    end
end

local function inspect(id, name)
    S.bundleId = id; S.bundleName = name or "Bundle"; S.items = {}
    DB.ui.bundleId = id; DB.ui.bundleName = S.bundleName; save()
    setStatus(trunc(S.bundleName, 18) .. " / loading", true)
    refreshPanel(); highlightCards()
    task.spawn(function()
        local res = getBundle(id)
        if S.bundleId ~= id then return end
        if not res then setStatus("Failed to load bundle - tap it again"); toast("Failed to load bundle, try again", T.bad); return end
        S.items = mapItems(res)
        if not S.items[S.slot] then
            for _, s in ipairs(SLOTS) do if S.items[s.key] then S.slot = s.key; break end end
        end
        refreshPanel()
        if S.items[S.slot] then previewSlot(S.items[S.slot], S.slot)
        else setStatus(trunc(S.bundleName, 18) .. " / no preview") end
        prefetch(S.items, id)
    end)
end

-- panel refresh
refreshPanel = function()
    for _, s in ipairs(SLOTS) do
        local b, st = slotBtns[s.key], slotStroke[s.key]
        local has, sel = S.items[s.key] ~= nil, (s.key == S.slot)
        b.BackgroundColor3 = sel and s.color or T.white
        b.BackgroundTransparency = sel and 0.35 or 0.9
        b.TextColor3 = sel and T.white or (has and s.color or T.dim)
        st.Color = has and s.color or T.white
        st.Transparency = sel and 0.9 or (has and 0.3 or 0.65)
        b.Dot.BackgroundTransparency = DB.equipped[s.key] and 0 or 1
    end
    local cur = SLOT[S.slot]
    local eq = DB.equipped[S.slot]
    EqSlotL.Text = cur.label .. " slot"
    EqNameL.Text = eq and trunc(eq.Name, 24) or "Not equipped"
    EqNameL.TextColor3 = eq and T.good or T.dim
    do
        local ek = S.slot .. ":" .. (eq and tostring(eq.AnimationId) or "")
        if CFG.ANIMATIONS and FX.eqKey ~= nil and FX.eqKey ~= ek and eq then
            EqF.BackgroundTransparency = 0.6; tween(EqF, 0.7, { BackgroundTransparency = 0.88 })
        end
        FX.eqKey = ek
    end
    setEnabled(RstBtn, eq ~= nil)
    setEnabled(WearSelBtn, S.items[S.slot] ~= nil)
    setEnabled(WearAllBtn, next(S.items) ~= nil)
    setEnabled(AddBldBtn, S.items[S.slot] ~= nil)
    setEnabled(FavBtn, S.bundleId ~= nil)
    if S.bundleId and isFav(S.bundleId) then
        FavBtn.Text = "Favorited"; recolor(FavBtn, rgb(150, 118, 14)); FavBtn.TextColor3 = T.gold
    else
        FavBtn.Text = "Favorite"; recolor(FavBtn, T.neutral); FavBtn.TextColor3 = T.white
    end
    if S.slotHint and S.slotHint.Parent then
        S.slotHint.Text = "Target slot: " .. cur.label .. " (change on the right)"
    end
end

for _, s in ipairs(SLOTS) do
    slotBtns[s.key].MouseButton1Click:Connect(function()
        S.slot = s.key; DB.ui.slot = s.key; save(); refreshPanel(); FX.pop(slotBtns[s.key], 1.08)
        if S.items[s.key] then previewSlot(S.items[s.key], s.key) end
    end)
end

click(WearSelBtn, function()
    local item, key = S.items[S.slot], S.slot
    if not item then return end
    setEnabled(WearSelBtn, false); WearSelBtn.Text = "Fetching..."
    task.spawn(function()
        local d = fetchAnim(item, key)
        if d and applySlots({ [key] = d }) > 0 then toast(SLOT[key].label .. " applied", T.good)
        else toast("Could not apply " .. SLOT[key].label, T.bad) end
        WearSelBtn.Text = "Wear slot"; afterChange()
    end)
end)

click(WearAllBtn, function()
    local id = S.bundleId; if not id then return end
    setEnabled(WearAllBtn, false); WearAllBtn.Text = "Fetching..."
    task.spawn(function()
        local n = wearBundle(id)
        toast(n > 0 and ("Applied " .. n .. " animations") or "Nothing applied", n > 0 and T.good or T.bad)
        WearAllBtn.Text = "Wear all"; afterChange()
    end)
end)

click(FavBtn, function()
    if not S.bundleId then return end
    if isFav(S.bundleId) then remFav(S.bundleId); toast("Removed from Favorites", T.sub, 2)
    else addFav(S.bundleId, S.bundleName); toast("Added: " .. trunc(S.bundleName, 18), T.gold, 2) end
    refreshPanel(); refreshStats()
    if S.tab == "Favorites" or S.tab == "Browse" then render(true) end
end)

click(AddBldBtn, function()
    local item, key = S.items[S.slot], S.slot
    if not item then return end
    setEnabled(AddBldBtn, false); AddBldBtn.Text = "Fetching..."
    local bname, bid = S.bundleName, S.bundleId
    task.spawn(function()
        local d = fetchAnim(item, key)
        if d then
            DB.builder[key] = { Name = d.Name, AnimationId = d.AnimationId, Bundle = bname, BundleId = bid }; save()
            toast(SLOT[key].label .. " added to builder", T.warn, 2)
        else toast("Failed to fetch " .. SLOT[key].label, T.bad) end
        AddBldBtn.Text = "Add to builder"; refreshPanel()
        if S.tab == "Builder" then render(true) end
    end)
end)

click(RstBtn, function()
    resetSlots({ S.slot }); toast(SLOT[S.slot].label .. " reset", T.warn, 2); afterChange()
end)

-- modal
local Modal = new("Frame", { Parent = Win, Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.ink, BackgroundTransparency = 0.45, Visible = false, ZIndex = 50, Active = true, BorderSizePixel = 0 }, { corner(22) })
local MBox = glassFrame({ Parent = Modal, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(330, 150), BackgroundColor3 = rgb(40, 44, 90), ZIndex = 51 }, 18, 0.25, 0.2)
local MTitle = label(MBox, "Name your set", 14, T.text, UDim2.fromOffset(16, 14), UDim2.new(1, -32, 0, 20), Enum.Font.GothamBold)
MTitle.ZIndex = 52
local MInput = glassInput({
    Parent = MBox, Position = UDim2.fromOffset(16, 46), Size = UDim2.new(1, -32, 0, 34), TextColor3 = T.text,
    PlaceholderText = "Set name", PlaceholderColor3 = T.dim, Text = "", Font = Enum.Font.Gotham, TextSize = 13,
    ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 52,
}, 10)
local MOk = button(MBox, "Save", T.accent2, UDim2.fromOffset(142, 32), UDim2.fromOffset(16, 102), 12)
local MCancel = button(MBox, "Cancel", T.neutral, UDim2.fromOffset(142, 32), UDim2.new(1, -158, 0, 102), 12)
MOk.ZIndex = 52; MCancel.ZIndex = 52
local modalCB
local function prompt(title, default, cb)
    MTitle.Text = title; MInput.Text = default or ""; modalCB = cb; Modal.Visible = true
    task.defer(function() MInput:CaptureFocus() end)
end
MOk.MouseButton1Click:Connect(function()
    Modal.Visible = false
    local cb = modalCB; modalCB = nil
    if cb then cb(MInput.Text ~= "" and MInput.Text or ("My Set " .. (#DB.presets + 1))) end
end)
MCancel.MouseButton1Click:Connect(function() Modal.Visible = false; modalCB = nil end)

-- list helpers
local order = 0
local function clearList()
    for _, c in ipairs(List:GetChildren()) do
        if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then c:Destroy() end
    end
    order = 0; S.cardRefs = {}; S.slotHint = nil
end
local function card(h, tint)
    order += 1
    local f = glassFrame({ Parent = List, Size = UDim2.new(1, -2, 0, h), LayoutOrder = order }, 14, 0.9, 0.5)
    if tint then f.BackgroundColor3 = tint; f.BackgroundTransparency = 0.86 end
    if CFG.ANIMATIONS and FX.stagger and order <= 12 then
        local sc = new("UIScale", { Parent = f, Scale = 0.93 })
        task.delay((order - 1) * 0.03, function()
            if sc.Parent then TweenService:Create(sc, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play() end
        end)
    end
    return f
end
local function section(text)
    order += 1
    local l = label(List, text, 11, T.sub, nil, UDim2.new(1, 0, 0, 18), Enum.Font.GothamBold)
    l.LayoutOrder = order; return l
end
local function empty(text)
    local c = card(80)
    local l = label(c, text, 12, T.dim, UDim2.fromOffset(14, 0), UDim2.new(1, -28, 1, 0), Enum.Font.Gotham)
    l.TextWrapped = true; l.TextTruncate = Enum.TextTruncate.None; l.TextXAlignment = Enum.TextXAlignment.Center
    local m = new("ImageLabel", { Parent = c, Size = UDim2.fromOffset(64, 64), Position = UDim2.fromOffset(10, 8), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Visible = false })
    setMascot(m, "head", function()
        l.Position = UDim2.fromOffset(82, 0); l.Size = UDim2.new(1, -92, 1, 0); l.TextXAlignment = Enum.TextXAlignment.Left
        if CFG.ANIMATIONS and m.Parent then
            TweenService:Create(m, TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.fromOffset(10, 2) }):Play()
        end
    end)
end
local function thumb(parent, id, size, pos)
    return new("ImageLabel", { Parent = parent, Size = UDim2.fromOffset(size, size), Position = pos, BackgroundColor3 = T.white, BackgroundTransparency = 0.85, BorderSizePixel = 0, Image = "rbxthumb://type=BundleThumbnail&id=" .. tostring(id) .. "&w=150&h=150" }, { corner(10) })
end
local function chip(parent, slotKey, w, h, pos)
    local s = SLOT[slotKey]
    local f = new("Frame", { Parent = parent, Size = UDim2.fromOffset(w or 40, h or 18), Position = pos or UDim2.new(), BackgroundColor3 = s.color, BackgroundTransparency = 0.4, BorderSizePixel = 0 }, { corner(6) })
    new("TextLabel", { Parent = f, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = s.short or s.label, TextColor3 = T.white, Font = Enum.Font.GothamBold, TextSize = 9 })
    return f
end
local function iconBox(parent, slotKey, size, pos)
    local s = SLOT[slotKey]
    local f = new("Frame", { Parent = parent, Size = UDim2.fromOffset(size, size), Position = pos, BackgroundColor3 = s.color, BackgroundTransparency = 0.72, BorderSizePixel = 0 }, { corner(12) })
    rim(f, 0.4)
    new("TextLabel", { Parent = f, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = s.abbr, TextSize = size * 0.34, Font = Enum.Font.GothamBold })
    return f
end
local function copyText(txt)
    if typeof(setclipboard) == "function" then setclipboard(txt); toast("Copied: " .. txt, T.good, 2)
    else toast("Clipboard not supported", T.bad, 2) end
end

-- browse
local function updatePager()
    if S.tab ~= "Browse" then return end
    local total = math.max(1, math.ceil(#S.results / S.perPage))
    local more = S.pages and not S.pages.IsFinished
    PageLbl.Text = ("Page %d / %d%s"):format(S.page, total, more and "+" or "")
    setEnabled(PrevBtn, S.page > 1)
    setEnabled(NextBtn, S.page < total or (more and true or false))
end

local function wearButtonFlow(btn, id, name, restoreText)
    setEnabled(btn, false); btn.Text = "..."
    task.spawn(function()
        local n = wearBundle(id)
        toast(n > 0 and ("Wearing " .. trunc(name, 16) .. " (" .. n .. ")") or "Nothing applied", n > 0 and T.good or T.bad)
        if btn and btn.Parent then setEnabled(btn, true); btn.Text = restoreText end
        afterChange()
    end)
end

RENDER.Browse = function()
    if #S.results == 0 then empty(S.loading and "Loading..." or "No results.\nTry another search."); return end
    local s, e = (S.page - 1) * S.perPage + 1, math.min(S.page * S.perPage, #S.results)
    for i = s, e do
        local b = S.results[i]
        if b then
            local c = card(64); S.cardRefs[b.Id] = c
            thumb(c, b.Id, 48, UDim2.fromOffset(8, 8))
            label(c, b.Name or "?", 13, T.text, UDim2.fromOffset(64, 11), UDim2.new(1, -176, 0, 18), Enum.Font.GothamBold)
            label(c, "ID " .. tostring(b.Id), 10, T.dim, UDim2.fromOffset(64, 33), UDim2.new(1, -176, 0, 14), Enum.Font.Gotham)
            local hit = new("TextButton", { Parent = c, BackgroundTransparency = 1, Text = "", Size = UDim2.new(1, -116, 1, 0) })
            local star = new("TextButton", { Parent = c, Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -112, 0.5, -13), BackgroundTransparency = 1, Text = isFav(b.Id) and "★" or "☆", TextColor3 = isFav(b.Id) and T.gold or T.dim, Font = Enum.Font.GothamBlack, TextSize = 20, AutoButtonColor = false })
            local wear = button(c, "Wear", T.good, UDim2.fromOffset(72, 30), UDim2.new(1, -80, 0.5, -15), 11)
            hoverWarm(hit, b.Id); hoverWarm(wear, b.Id)
            hit.MouseButton1Click:Connect(function() inspect(b.Id, b.Name) end)
            star.MouseButton1Click:Connect(function()
                if isFav(b.Id) then remFav(b.Id); star.Text = "☆"; star.TextColor3 = T.dim
                else addFav(b.Id, b.Name); star.Text = "★"; star.TextColor3 = T.gold; toast("Added: " .. trunc(b.Name, 18), T.gold, 2) end
                refreshStats(); refreshPanel()
            end)
            click(wear, function() wearButtonFlow(wear, b.Id, b.Name, "Wear") end)
        end
    end
    highlightCards()
end

-- точный поиск: каталог отдаёт всё, где есть хоть одно слово, поэтому фильтруем по названию сами
function FX.norm(s)
    return (tostring(s or ""):lower():gsub("[%p%s]+", " "):gsub("^ ", ""):gsub(" $", ""))
end
-- 2 = вся фраза подряд, 1 = есть все слова, nil = не подходит
function FX.score(name, q)
    if q == "" then return 2 end
    local n = FX.norm(name)
    if n:find(q, 1, true) or n:gsub(" ", ""):find((q:gsub(" ", "")), 1, true) then return 2 end
    for w in q:gmatch("%S+") do
        if not n:find(w, 1, true) then return nil end
    end
    return 1
end

RENDER.Settings = function()
    section("Theme")
    for _, th in ipairs(FX.THEMES) do
        local c = card(48)
        new("Frame", { Parent = c, Size = UDim2.fromOffset(26, 26), Position = UDim2.fromOffset(12, 11), BackgroundColor3 = th.accent, BorderSizePixel = 0 }, { corner(13) })
        label(c, th.name, 13, T.text, UDim2.fromOffset(50, 15), UDim2.new(1, -140, 0, 18), Enum.Font.GothamBold)
        local on = FX.current().id == th.id
        local b = button(c, on and "Active" or "Use", on and T.good or T.neutral, UDim2.fromOffset(72, 30), UDim2.new(1, -82, 0.5, -15), 11)
        click(b, function() DB.settings.theme = th.id; save(); FX.applyTheme(); render() end)
    end
    section("Effects")
    for _, o in ipairs({ { "particles", "Snow / petals" }, { "glassBlur", "Background blur" } }) do
        local c = card(44)
        label(c, o[2], 12, T.text, UDim2.fromOffset(14, 13), UDim2.new(1, -110, 0, 18), Enum.Font.GothamBold)
        local on = DB.settings[o[1]] ~= false
        local b = button(c, on and "On" or "Off", on and T.good or T.neutral, UDim2.fromOffset(72, 28), UDim2.new(1, -82, 0.5, -14), 11)
        click(b, function() DB.settings[o[1]] = not on; save(); FX.applyTheme(); updateBlur(); render() end)
    end
end

local function doSearch(q)
    S.page = 1; S.results = {}; S.pages = nil
    S.searchId += 1; local sid = S.searchId
    S.loading = true; LoadF.Visible = (S.tab == "Browse")
    local query = FX.norm(q)
    S.query = query
    render()
    task.spawn(function()
        local ok, pages
        for attempt = 1, 3 do
            ok, pages = pcall(function()
                local p = CatalogSearchParams.new()
                p.SearchKeyword = q or ""; p.BundleTypes = { Enum.BundleType.Animations }; p.IncludeOffSale = true; p.Limit = 60
                pcall(function() p.SalesTypeFilter = Enum.SalesTypeFilter.All end)
                pcall(function() p.SortType = query == "" and Enum.CatalogSortType.RecentlyCreated or Enum.CatalogSortType.Relevance end)
                return AvatarEditor:SearchCatalog(p)
            end)
            if ok and pages then break end
            task.wait(0.4 * attempt)
            if sid ~= S.searchId then return end
        end
        if sid ~= S.searchId then return end
        local phrase, words, seen = {}, {}, {}
        if ok and pages then
            -- листаем до 8 страниц, пока не наберём достаточно точных совпадений
            for n = 1, 8 do
                for _, v in ipairs(pages:GetCurrentPage()) do
                    local sc = not seen[v.Id] and FX.score(v.Name, query)
                    if sc then
                        seen[v.Id] = true
                        table.insert(sc == 2 and phrase or words, v)
                    end
                end
                if #phrase >= (query == "" and 30 or 10) or pages.IsFinished or n == 8 then break end
                if not pcall(function() pages:AdvanceToNextPageAsync() end) then break end
                if sid ~= S.searchId then return end
            end
        end
        if sid ~= S.searchId then return end
        S.loading = false; LoadF.Visible = false
        if ok and pages then
            S.pages = pages
            S.minScore = (#phrase > 0) and 2 or 1
            S.results = (#phrase > 0) and phrase or words
            if query ~= "" and #phrase == 0 and #words > 0 then toast("No exact phrase. Showing names with all words", T.warn) end
        else toast("Search failed", T.bad) end
        if S.tab == "Browse" then render() end
    end)
end

SBtn.MouseButton1Click:Connect(function() doSearch(SBox.Text) end)
SBox.FocusLost:Connect(function(enter) if enter then doSearch(SBox.Text) end end)

click(PrevBtn, function() if S.page > 1 then S.page -= 1; render() end end)
click(NextBtn, function()
    if S.page * S.perPage < #S.results then S.page += 1; render()
    elseif S.pages and not S.pages.IsFinished and not S.loading then
        S.loading = true; LoadF.Visible = true
        local sid = S.searchId
        task.spawn(function()
            local added, ok = 0, true
            local seen = {}
            for _, v in ipairs(S.results) do seen[v.Id] = true end
            for _ = 1, 5 do
                if S.pages.IsFinished then break end
                ok = pcall(function() S.pages:AdvanceToNextPageAsync() end)
                if sid ~= S.searchId then return end
                if not ok then break end
                for _, v in ipairs(S.pages:GetCurrentPage()) do
                    local sc = not seen[v.Id] and FX.score(v.Name, S.query or "")
                    if sc and sc >= (S.minScore or 1) then seen[v.Id] = true; table.insert(S.results, v); added += 1 end
                end
                if added > 0 then break end
            end
            S.loading = false; LoadF.Visible = false
            if not ok then toast("Could not load more", T.bad)
            elseif added == 0 then toast("No more matches", T.warn)
            elseif S.page * S.perPage < #S.results then S.page += 1 end
            if S.tab == "Browse" then render() end
        end)
    end
end)

-- favorites
RENDER.Favorites = function()
    if #DB.favs == 0 then empty("No favorites yet.\nOpen a bundle and press Favorite"); return end
    local sorted = {}
    for _, f in ipairs(DB.favs) do table.insert(sorted, f) end
    table.sort(sorted, function(a, b) return (a.time or 0) > (b.time or 0) end)
    for _, fav in ipairs(sorted) do
        local c = card(60, T.gold); S.cardRefs[fav.id] = c
        thumb(c, fav.id, 44, UDim2.fromOffset(8, 8))
        label(c, fav.name or "?", 13, T.text, UDim2.fromOffset(60, 11), UDim2.new(1, -226, 0, 18), Enum.Font.GothamBold)
        label(c, "Bundle " .. tostring(fav.id), 10, T.dim, UDim2.fromOffset(60, 32), UDim2.new(1, -226, 0, 14), Enum.Font.Gotham)
        local open = button(c, "Open", T.accent, UDim2.fromOffset(54, 28), UDim2.new(1, -156, 0.5, -14), 11)
        local wear = button(c, "Wear", T.good, UDim2.fromOffset(62, 28), UDim2.new(1, -98, 0.5, -14), 11)
        local del = button(c, "✕", T.red, UDim2.fromOffset(28, 28), UDim2.new(1, -34, 0.5, -14), 12)
        hoverWarm(open, fav.id); hoverWarm(wear, fav.id)
        open.MouseButton1Click:Connect(function() inspect(fav.id, fav.name) end)
        click(wear, function() wearButtonFlow(wear, fav.id, fav.name, "Wear") end)
        del.MouseButton1Click:Connect(function()
            remFav(fav.id); refreshPanel(); refreshStats(); toast("Removed", T.sub, 2); render(true)
        end)
    end
    highlightCards()
end

-- builder
RENDER.Builder = function()
    local filled = 0
    for _, s in ipairs(SLOTS) do if DB.builder[s.key] then filled += 1 end end

    local h = card(48, T.warn)
    label(h, "Compose your own set", 13, T.text, UDim2.fromOffset(12, 7), UDim2.new(1, -90, 0, 18), Enum.Font.GothamBold)
    label(h, "Browse, pick a slot, press Add to builder", 10, T.dim, UDim2.fromOffset(12, 26), UDim2.new(1, -90, 0, 14), Enum.Font.Gotham)
    local cnt = label(h, filled .. "/" .. #SLOTS, 18, T.warn, UDim2.new(1, -66, 0, 0), UDim2.fromOffset(56, 48), Enum.Font.GothamBlack)
    cnt.TextXAlignment = Enum.TextXAlignment.Center

    local sc = card(44, T.cyan)
    label(sc, "Speed mode", 12, T.text, UDim2.fromOffset(12, 6), UDim2.new(1, -150, 0, 16), Enum.Font.GothamBold)
    local lock = DB.settings.lockSpeed
    label(sc, lock and "Fixed: walk speed doesn't change anim speed" or "Normal: multiplier on top of game speed", 10, T.dim, UDim2.fromOffset(12, 24), UDim2.new(1, -150, 0, 14), Enum.Font.Gotham)
    local lb = button(sc, lock and "Fixed" or "Normal", lock and T.cyan or T.neutral, UDim2.fromOffset(92, 28), UDim2.new(1, -100, 0.5, -14), 11)
    click(lb, function()
        DB.settings.lockSpeed = not DB.settings.lockSpeed; FX.speedDirty = true; save(); resetSpeedTracking()
        toast("Speed mode: " .. (DB.settings.lockSpeed and "Fixed" or "Normal"), T.cyan, 2); render(true)
    end)

    local krb = DB.settings.fakeKrb == true
    local kc = card(142, T.accent2)
    local box = button(kc, krb and "✓" or "", krb and T.good or T.neutral, UDim2.fromOffset(26, 26), UDim2.fromOffset(10, 10), 16)
    label(kc, "Сделать фейк крб", 12, T.text, UDim2.fromOffset(46, 8), UDim2.new(1, -54, 0, 16), Enum.Font.GothamBold)
    label(kc, "Нога убирается в тело", 10, T.dim, UDim2.fromOffset(46, 26), UDim2.new(1, -54, 0, 14), Enum.Font.Gotham)
    click(box, function()
        DB.settings.fakeKrb = not DB.settings.fakeKrb
        if DB.settings.fakeKrb then DB.settings.krbAuto = nil; FX.krbOff() end
        if not DB.settings.fakeKrb then FX.krbOff() end
        save(); render(true)
        if DB.settings.fakeKrb then
            task.delay(0.5, function()
                local n = FX.krbReport()
                toast(n > 0 and ("Крб включён, скрыто частей: " .. n) or "Крб: части ноги не найдены", n > 0 and T.good or T.bad, 4)
            end)
        end
    end)

    local mirrored = DB.settings.krbSide == "Left"
    local mb = button(kc, mirrored and "Зеркально: крб на левой" or "Отзеркалить (сейчас правая)", mirrored and T.cyan or T.neutral, UDim2.new(1, -24, 0, 26), UDim2.fromOffset(12, 108), 11)
    click(mb, function()
        FX.krbOff() -- сначала вернуть прежнюю ногу
        DB.settings.krbSide = mirrored and "Right" or "Left"
        save(); render(true)
    end)

    label(kc, "Высота", 11, T.sub, UDim2.fromOffset(12, 50), UDim2.fromOffset(60, 16), Enum.Font.GothamBold)
    local hMinus = button(kc, "-", T.neutral, UDim2.fromOffset(24, 22), UDim2.fromOffset(78, 47), 13)
    local hVal = label(kc, ("%.1f"):format(FX.krbLift(LP.Character)), 11, T.cyan, UDim2.fromOffset(106, 50), UDim2.fromOffset(34, 16), Enum.Font.GothamBold)
    hVal.TextXAlignment = Enum.TextXAlignment.Center
    local hPlus = button(kc, "+", T.neutral, UDim2.fromOffset(24, 22), UDim2.fromOffset(144, 47), 13)
    local function setHeight(delta)
        local v = math.clamp(FX.krbLift(LP.Character) + delta, 0.3, 4)
        DB.settings.krbLift = v; hVal.Text = ("%.1f"):format(v); save()
    end
    hMinus.MouseButton1Click:Connect(function() setHeight(-0.1) end)
    hPlus.MouseButton1Click:Connect(function() setHeight(0.1) end)

    local idBox = new("TextBox", {
        Parent = kc, Position = UDim2.fromOffset(12, 76), Size = UDim2.new(1, -24, 0, 26),
        BackgroundColor3 = T.white, BackgroundTransparency = 0.88, BorderSizePixel = 0,
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = T.text, PlaceholderColor3 = T.dim,
        PlaceholderText = "ID анимации позы (пусто = видно только тебе)",
        Text = DB.settings.krbAnimId or "", ClearTextOnFocus = false,
    }, { corner(8) })
    idBox.FocusLost:Connect(function()
        DB.settings.krbAnimId = idBox.Text:match("%d+") or ""
        idBox.Text = DB.settings.krbAnimId
        FX.krbOff(); FX.krbWarned = false; save()
    end)
    FX.krbFail = function() toast("Анимация крб не загрузилась, нога сдвинута только у тебя", T.bad, 4) end

    local pc = card(102, T.good)
    local pi = math.clamp(tonumber(DB.settings.krbPack) or 1, 1, #FX.krbPacks)
    label(pc, "Крб-анимка (аватар не меняется)", 12, T.text, UDim2.fromOffset(12, 6), UDim2.new(1, -24, 0, 16), Enum.Font.GothamBold)
    local pick = button(pc, "Бандл: " .. FX.krbPacks[pi][2], T.neutral, UDim2.new(1, -24, 0, 28), UDim2.fromOffset(12, 28), 11)
    click(pick, function()
        DB.settings.krbPack = pi % #FX.krbPacks + 1
        save(); render(true)
    end)
    local use = button(pc, "Включить эту крб-анимку", T.good, UDim2.new(1, -24, 0, 30), UDim2.fromOffset(12, 62), 11)
    click(use, function()
        if FX.krbBusy then return end
        FX.krbBusy = true; setEnabled(use, false)
        task.spawn(function()
            local ran, animId, onlyLeg = pcall(FX.krbFromPack, FX.krbPacks[pi][1])
            FX.krbBusy = false
            if ran and animId then
                DB.settings.fakeKrb = false; FX.krbOff()
                DB.settings.krbAuto = { id = animId, t = 0, live = true }
                save()
                toast(onlyLeg and "Крб включён, твои анимки остались" or "Включено. Эта анимка может перекрывать всё тело",
                    onlyLeg and T.good or T.neutral, 5)
            else
                if not ran then warn("[krb] " .. tostring(animId)) end
                toast("Бандл не загрузился, попробуй другой", T.bad, 4)
            end
            if S.tab == "Builder" then render(true) end
        end)
    end)

    local au = card(70, T.cyan)
    local on = DB.settings.krbAuto ~= nil
    local st = label(au, on and "Авто крб включён" or "Сам найдёт позу и ногу", 11, T.sub, UDim2.fromOffset(12, 6), UDim2.new(1, -24, 0, 16), Enum.Font.GothamBold)
    local go = button(au, on and "Выключить авто крб" or "Авто крб: найти и включить", on and T.neutral or T.good, UDim2.new(1, -24, 0, 34), UDim2.fromOffset(12, 28), 11)
    click(go, function()
        if DB.settings.krbAuto then
            DB.settings.krbAuto = nil; FX.krbOff(); save(); render(true); return
        end
        if FX.krbBusy then return end
        FX.krbBusy = true; setEnabled(go, false)
        task.spawn(function()
            local ran, ok, msg = pcall(FX.krbFind, function(text) if st.Parent then st.Text = text end end)
            FX.krbBusy = false
            if not ran then warn("[krb] " .. tostring(ok)); ok, msg = false, "Ошибка, смотри F9" end
            toast(msg, ok and T.good or T.bad, 5)
            if S.tab == "Builder" then render(true) end
        end)
    end)

    -- крб через аватар: ноги бандла + стандартный торс, сохраняется в аккаунт (видят все)
    local ac = card(134, T.good)
    label(ac, "Крб в аватар (видно всем)", 12, T.text, UDim2.fromOffset(12, 6), UDim2.new(1, -24, 0, 16), Enum.Font.GothamBold)
    label(ac, "Ноги бандла + стандартный торс", 10, T.dim, UDim2.fromOffset(12, 24), UDim2.new(1, -24, 0, 14), Enum.Font.Gotham)
    local bBox = new("TextBox", {
        Parent = ac, Position = UDim2.fromOffset(12, 42), Size = UDim2.new(1, -24, 0, 24),
        BackgroundColor3 = T.white, BackgroundTransparency = 0.88, BorderSizePixel = 0,
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = T.text, PlaceholderColor3 = T.dim,
        PlaceholderText = "ID или ссылка на бандл", Text = DB.settings.krbBundle or "", ClearTextOnFocus = false,
    }, { corner(8) })
    local function readBundle()
        DB.settings.krbBundle = bBox.Text:match("bundles/(%d+)") or bBox.Text:match("^%s*(%d+)%s*$") or ""
        bBox.Text = DB.settings.krbBundle; save()
        return tonumber(DB.settings.krbBundle)
    end
    bBox.FocusLost:Connect(readBundle)
    local lBox = new("TextBox", {
        Parent = ac, Position = UDim2.fromOffset(12, 72), Size = UDim2.new(1, -24, 0, 24),
        BackgroundColor3 = T.white, BackgroundTransparency = 0.88, BorderSizePixel = 0,
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = T.text, PlaceholderColor3 = T.dim,
        PlaceholderText = "Левая нога: ID (пусто = бандл, 0 = обычная)", Text = DB.settings.krbLeftLeg or "", ClearTextOnFocus = false,
    }, { corner(8) })
    local function readLeft()
        DB.settings.krbLeftLeg = lBox.Text:match("catalog/(%d+)") or lBox.Text:match("^%s*(%d+)%s*$") or ""
        lBox.Text = DB.settings.krbLeftLeg; save()
        return tonumber(DB.settings.krbLeftLeg)
    end
    lBox.FocusLost:Connect(readLeft)
    local wearAv = button(ac, "Надеть в аватар", T.good, UDim2.new(1, -24, 0, 26), UDim2.fromOffset(12, 101), 11)
    click(wearAv, function()
        local id = readBundle()
        local leftId = readLeft()
        local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
        if not id then toast("Вставь ID бандла", T.bad, 3); return end
        if not hum or hum.RigType ~= Enum.HumanoidRigType.R15 then toast("Нужен R15 персонаж", T.bad, 3); return end
        setEnabled(wearAv, false)
        task.spawn(function()
            local ok, err = pcall(function()
                local outfitId
                for _, item in ipairs(AssetService:GetBundleDetailsAsync(id).Items) do
                    if item.Type == "UserOutfit" then outfitId = item.Id; break end
                end
                assert(outfitId, "в бандле нет образа")
                local outfit = Players:GetHumanoidDescriptionFromOutfitId(outfitId)
                assert(outfit.LeftLeg ~= 0 and outfit.RightLeg ~= 0, "в бандле нет обеих ног")
                local desc = hum:GetAppliedDescription()
                desc.LeftLeg, desc.RightLeg, desc.Torso = leftId or outfit.LeftLeg, outfit.RightLeg, 0
                AvatarEditor.PromptSaveAvatarCompleted:Once(function(result)
                    if result == Enum.AvatarPromptResult.Success then
                        -- локальное скрытие ноги спрятало бы результат
                        DB.settings.fakeKrb = false; FX.krbOff(); save()
                        if S.tab == "Builder" then render(true) end
                        toast("Сохранено. Перезайди или сделай ресет", T.good, 5)
                    else
                        toast("Аватар не сохранён: " .. result.Name, T.bad, 4)
                    end
                end)
                AvatarEditor:PromptSaveAvatar(desc, hum.RigType)
            end)
            if not ok then warn("[krb] " .. tostring(err)); toast("Не вышло, ошибка в F9", T.bad, 4) end
            if wearAv.Parent then setEnabled(wearAv, true) end
        end)
    end)

    local function stepSpeed(cur, dir)
        cur = tonumber(cur) or 1
        local best = 4
        for i, v in ipairs(SPEED_STEPS) do if math.abs(v - cur) < 1e-3 then best = i end end
        return SPEED_STEPS[math.clamp(best + dir, 1, #SPEED_STEPS)]
    end

    for _, s in ipairs(SLOTS) do
        local d = DB.builder[s.key]
        local row = card(50, d and s.color or nil)
        iconBox(row, s.key, 34, UDim2.fromOffset(8, 8))
        if d then
            label(row, d.Name or "?", 12, T.text, UDim2.fromOffset(52, 7), UDim2.new(1, -184, 0, 16), Enum.Font.GothamBold)
            label(row, (d.Bundle or "?"), 10, s.color, UDim2.fromOffset(52, 26), UDim2.new(1, -184, 0, 14), Enum.Font.Gotham)
            local minus = button(row, "-", T.neutral, UDim2.fromOffset(24, 26), UDim2.new(1, -128, 0.5, -13), 13)
            local sl = label(row, fmtSpeed(d.Speed), 11, (tonumber(d.Speed) or 1) ~= 1 and T.cyan or T.sub, UDim2.new(1, -102, 0.5, -8), UDim2.fromOffset(40, 16), Enum.Font.GothamBold)
            sl.TextXAlignment = Enum.TextXAlignment.Center
            local plus = button(row, "+", T.neutral, UDim2.fromOffset(24, 26), UDim2.new(1, -62, 0.5, -13), 13)
            local function setSp(dir)
                local v = stepSpeed(d.Speed, dir)
                d.Speed = (v ~= 1) and v or nil
                local eq = DB.equipped[s.key]
                if eq and eq.AnimationId == d.AnimationId then eq.Speed = d.Speed end
                FX.speedDirty = true
                save()
                sl.Text = fmtSpeed(d.Speed); sl.TextColor3 = (tonumber(d.Speed) or 1) ~= 1 and T.cyan or T.sub
            end
            minus.MouseButton1Click:Connect(function() setSp(-1) end)
            plus.MouseButton1Click:Connect(function() setSp(1) end)
            local x = button(row, "✕", T.red, UDim2.fromOffset(26, 26), UDim2.new(1, -34, 0.5, -13), 12)
            x.MouseButton1Click:Connect(function() DB.builder[s.key] = nil; save(); render(true) end)
        else
            label(row, s.label .. ": empty", 11, T.dim, UDim2.fromOffset(52, 0), UDim2.new(1, -60, 1, 0), Enum.Font.Gotham)
        end
    end

    order += 1
    local bar = new("Frame", { Parent = List, Size = UDim2.new(1, -2, 0, 34), BackgroundTransparency = 1, LayoutOrder = order })
    local save_ = button(bar, "Save set", T.accent2, UDim2.fromOffset(112, 34), UDim2.fromOffset(0, 0), 11)
    local apply = button(bar, "Apply now", T.good, UDim2.fromOffset(112, 34), UDim2.fromOffset(118, 0), 11)
    local clear = button(bar, "Clear", T.neutral, UDim2.fromOffset(112, 34), UDim2.fromOffset(236, 0), 11)
    if filled == 0 then setEnabled(save_, false); setEnabled(apply, false); setEnabled(clear, false) end

    click(save_, function()
        prompt("Name your set", "My Set " .. (#DB.presets + 1), function(name)
            local snap = {}
            for _, s in ipairs(SLOTS) do
                local d = DB.builder[s.key]
                if d and d.AnimationId and d.AnimationId ~= "" then snap[s.key] = { Name = d.Name, AnimationId = d.AnimationId, Speed = d.Speed } end
            end
            table.insert(DB.presets, { name = name, slots = snap, time = os.time() }); save()
            toast("'" .. trunc(name, 16) .. "' saved", T.accent2, 3)
        end)
    end)
    click(apply, function()
        local n = applySlots(DB.builder)
        toast("Applied " .. n .. " slots", T.good, 2); afterChange()
    end)
    click(clear, function() DB.builder = {}; save(); render(true) end)
end

-- sets
RENDER.Sets = function()
    if #DB.presets == 0 then empty("No sets yet.\n\n1. Add slots to Builder\n2. Builder > Save set"); return end
    for idx, p in ipairs(DB.presets) do
        local list, n = {}, 0
        for _, s in ipairs(SLOTS) do
            local d = p.slots and p.slots[s.key]
            if d and d.AnimationId and d.AnimationId ~= "" then n += 1; table.insert(list, s.key) end
        end
        local c = card(104, T.accent2)
        label(c, p.name or "Set", 14, T.text, UDim2.fromOffset(12, 8), UDim2.new(1, -24, 0, 18), Enum.Font.GothamBlack)
        label(c, n .. " animations, " .. timeAgo(p.time), 10, T.accent2, UDim2.fromOffset(12, 28), UDim2.new(1, -24, 0, 14), Enum.Font.GothamBold)
        local chips = new("Frame", { Parent = c, Position = UDim2.fromOffset(12, 46), Size = UDim2.new(1, -24, 0, 18), BackgroundTransparency = 1 }, {
            new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 2) }),
        })
        for _, k in ipairs(list) do chip(chips, k, 34, 18) end
        local apply = button(c, "Apply", T.good, UDim2.fromOffset(104, 28), UDim2.fromOffset(12, 70), 11)
        local edit = button(c, "Edit", T.neutral, UDim2.fromOffset(104, 28), UDim2.fromOffset(122, 70), 11)
        local del = button(c, "Delete", T.red, UDim2.fromOffset(104, 28), UDim2.fromOffset(232, 70), 11)
        click(apply, function()
            local map = {}
            for _, s in ipairs(SLOTS) do
                local d = p.slots and p.slots[s.key]
                if d and d.AnimationId and d.AnimationId ~= "" then map[s.key] = d end
            end
            local k = applySlots(map)
            toast("'" .. trunc(p.name, 14) .. "' applied (" .. k .. ")", k > 0 and T.good or T.bad)
            afterChange()
        end)
        edit.MouseButton1Click:Connect(function()
            DB.builder = {}
            for _, s in ipairs(SLOTS) do
                local d = p.slots and p.slots[s.key]
                if d then DB.builder[s.key] = { Name = d.Name, AnimationId = d.AnimationId, Speed = d.Speed, Bundle = p.name, BundleId = 0 } end
            end
            save(); toast("Loaded into Builder", T.warn, 2); S.setTab("Builder")
        end)
        del.MouseButton1Click:Connect(function() table.remove(DB.presets, idx); save(); toast("Set deleted", T.bad, 2); render(true) end)
    end
end

-- current
RENDER.Current = function()
    local any = false
    for _, s in ipairs(SLOTS) do
        local d = DB.equipped[s.key]
        if d then
            any = true
            local c = card(56, s.color)
            iconBox(c, s.key, 40, UDim2.fromOffset(8, 8))
            label(c, d.Name or "?", 13, T.text, UDim2.fromOffset(56, 9), UDim2.new(1, -140, 0, 18), Enum.Font.GothamBold)
            local id = tostring(d.AnimationId or ""):match("%d+") or ""
            label(c, s.label .. (id ~= "" and (" / " .. id) or "") .. (((tonumber(d.Speed) or 1) ~= 1) and (" / " .. fmtSpeed(d.Speed)) or ""), 10, T.dim, UDim2.fromOffset(56, 30), UDim2.new(1, -140, 0, 14), Enum.Font.Gotham)
            local cp = button(c, "ID", T.neutral, UDim2.fromOffset(28, 28), UDim2.new(1, -96, 0.5, -14), 13)
            local rs = button(c, "Reset", T.orange, UDim2.fromOffset(58, 28), UDim2.new(1, -64, 0.5, -14), 10)
            cp.MouseButton1Click:Connect(function() if id ~= "" then copyText("rbxassetid://" .. id) end end)
            rs.MouseButton1Click:Connect(function() resetSlots({ s.key }); toast(s.label .. " reset", T.warn, 2); afterChange() end)
        end
    end
    if not any then empty("Nothing equipped yet.\nBrowse bundles → ▶ Wear"); return end
    order += 1
    local bar = new("Frame", { Parent = List, Size = UDim2.new(1, -2, 0, 34), BackgroundTransparency = 1, LayoutOrder = order })
    local all = button(bar, "Reset all to default", T.orange, UDim2.fromScale(1, 1), nil, 12)
    all.MouseButton1Click:Connect(function()
        local keys = {}
        for k in pairs(DB.equipped) do keys[#keys + 1] = k end
        resetSlots(keys); toast("All reset", T.warn); afterChange()
    end)
end

-- by id
local function addHistory(id, slot)
    for i = #DB.history, 1, -1 do
        if tostring(DB.history[i].id) == tostring(id) and DB.history[i].slot == slot then table.remove(DB.history, i) end
    end
    table.insert(DB.history, 1, { id = tostring(id), slot = slot, time = os.time() })
    while #DB.history > 8 do table.remove(DB.history) end
    save()
end

local function applyById(id, slot)
    local ok = applySlots({ [slot] = { Name = "Custom " .. id, AnimationId = "rbxassetid://" .. id } }) > 0
    if ok then addHistory(id, slot); toast(SLOT[slot].label .. " set from ID " .. id, T.cyan, 3)
    else toast("Failed to apply (no character?)", T.bad) end
    return ok
end

RENDER.ById = function()
    local c = card(160, T.cyan)
    label(c, "Animation asset ID or URL", 11, T.sub, UDim2.fromOffset(12, 8), UDim2.new(1, -24, 0, 14), Enum.Font.GothamBold)
    local box = glassInput({
        Parent = c, Position = UDim2.fromOffset(10, 28), Size = UDim2.new(1, -20, 0, 32), TextColor3 = T.text,
        PlaceholderText = "e.g. 656118852  or  rbxassetid://656118852", PlaceholderColor3 = T.dim,
        Text = S.idText, Font = Enum.Font.Gotham, TextSize = 12, ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, 10)
    box:GetPropertyChangedSignal("Text"):Connect(function() S.idText = box.Text end)
    S.slotHint = label(c, "", 11, T.cyan, UDim2.fromOffset(12, 68), UDim2.new(1, -24, 0, 14), Enum.Font.GothamMedium)
    local apply = button(c, "Apply", T.cyan, UDim2.fromOffset(150, 34), UDim2.fromOffset(10, 90), 12)
    local prev = button(c, "Preview", T.neutral, UDim2.fromOffset(92, 34), UDim2.fromOffset(166, 90), 11)
    local bld = button(c, "+ Builder", T.warn, UDim2.fromOffset(92, 34), UDim2.fromOffset(264, 90), 11)
    label(c, "Tip: use the Animation asset ID, not the bundle ID.", 10, T.dim, UDim2.fromOffset(12, 134), UDim2.new(1, -24, 0, 14), Enum.Font.Gotham)

    local function getId() return (box.Text:gsub("%s", "")):match("%d+") end
    click(apply, function()
        local id = getId(); if not id then toast("Enter a valid animation ID", T.bad); return end
        applyById(id, S.slot); afterChange(); render(true)
    end)
    click(prev, function()
        local id = getId(); if not id then toast("Enter a valid animation ID", T.bad); return end
        previewId(id)
    end)
    click(bld, function()
        local id = getId(); if not id then toast("Enter a valid animation ID", T.bad); return end
        DB.builder[S.slot] = { Name = "Custom " .. id, AnimationId = "rbxassetid://" .. id, Bundle = "By ID", BundleId = 0 }; save()
        toast(SLOT[S.slot].label .. " added to builder", T.warn, 2)
    end)

    if #DB.history > 0 then
        section("RECENT")
        for i, e in ipairs(DB.history) do
            local r = card(42)
            chip(r, e.slot, 44, 20, UDim2.fromOffset(8, 11))
            label(r, "ID " .. tostring(e.id), 12, T.text, UDim2.fromOffset(60, 0), UDim2.new(1, -176, 1, 0), Enum.Font.GothamMedium)
            local use = button(r, "Apply", T.accent, UDim2.fromOffset(66, 26), UDim2.new(1, -106, 0.5, -13), 10)
            local x = button(r, "✕", T.red, UDim2.fromOffset(26, 26), UDim2.new(1, -34, 0.5, -13), 11)
            local fill = new("TextButton", { Parent = r, BackgroundTransparency = 1, Text = "", Position = UDim2.fromOffset(56, 0), Size = UDim2.new(1, -170, 1, 0) })
            fill.MouseButton1Click:Connect(function() box.Text = tostring(e.id) end)
            use.MouseButton1Click:Connect(function()
                S.slot = e.slot; DB.ui.slot = e.slot
                applyById(e.id, e.slot); afterChange(); render(true)
            end)
            x.MouseButton1Click:Connect(function() table.remove(DB.history, i); save(); render(true) end)
        end
    end
    refreshPanel()
end

-- render
render = function(keep)
    local pos = List.CanvasPosition
    FX.stagger = not keep -- анимацию появления карточек играем только при смене вкладки/страницы, не при простом обновлении
    clearList()
    local fn = RENDER[S.tab]; if fn then fn() end
    if keep then task.defer(function() List.CanvasPosition = pos end) else List.CanvasPosition = Vector2.zero end
    updatePager()
end

local function setTab(id)
    S.tab = id; DB.ui.tab = id; save()
    for tid, o in pairs(navBtns) do
        local on = (tid == id)
        tween(o.btn, 0.15, { BackgroundTransparency = 1 })
        o.st.Transparency = 1
        o.btn.TextColor3 = on and T.text or T.sub
        if on then
            HeadT.Text = o.nav.title; HeadS.Text = o.nav.sub; HeadT.TextColor3 = o.nav.color
            if FX.navBar then
                FX.navBar.BackgroundColor3 = o.nav.color
                -- капля тянется и пружинит на новое место
                TweenService:Create(FX.navBar, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.fromOffset(8, 10 + (o.i - 1) * 38) }):Play()
                FX.pop(FX.navBar, 1.12)
            end
            if CFG.ANIMATIONS and FX.tabReady then
                HeadT.TextTransparency = 1; HeadS.TextTransparency = 1
                tween(HeadT, 0.3, { TextTransparency = 0 }); tween(HeadS, 0.3, { TextTransparency = 0 })
            end
        end
    end
    local browse = (id == "Browse")
    SearchRow.Visible = browse; Pager.Visible = browse
    List.Position = UDim2.fromOffset(0, browse and 82 or 46)
    List.Size = UDim2.new(1, 0, 1, browse and -120 or -46)
    LoadF.Position = List.Position; LoadF.Size = List.Size
    LoadF.Visible = browse and S.loading
    if CFG.ANIMATIONS and FX.tabReady then
        local y = browse and 82 or 46
        List.Position = UDim2.fromOffset(18, y)
        tween(List, 0.3, { Position = UDim2.fromOffset(0, y) })
    end
    if browse and #S.results == 0 and not S.loading then doSearch("") end
    render()
end
S.setTab = setTab
for tid, o in pairs(navBtns) do o.btn.MouseButton1Click:Connect(function() setTab(tid) end) end

-- закрытие
local coreStopped = false

-- Останавливает "ядро" (респавн-хук и скорость). restore=true — вернуть дефолтные анимации.
local function stopCore(restore)
    if coreStopped then return end
    coreStopped = true
    pcall(resetSpeedTracking)
    pcall(FX.krbOff)
    if restore then
        local keys = {}
        for k in pairs(DB.equipped) do keys[#keys + 1] = k end
        if #keys > 0 then
            local saved = table.clone(DB.equipped)
            pcall(resetSlots, keys)
            DB.equipped = saved -- выбор остаётся в файле для следующего запуска
            saveNow()
        end
    end
    for _, c in ipairs(coreConns) do pcall(function() c:Disconnect() end) end
end

local function closeUI()
    if uiClosed then return end
    uiClosed = true
    stopPreview()
    for _, c in ipairs(uiConns) do pcall(function() c:Disconnect() end) end
    if S.vpConn then pcall(function() S.vpConn:Disconnect() end) end
    pcall(function() Blur:Destroy() end)
    pcall(function() Screen:Destroy() end)
end

-- Вызывается новым запуском скрипта: сохраняем состояние, гасим UI, возвращаем дефолт
genv.FUA_Shutdown = function()
    saveNow(); closeUI(); stopCore(true)
end

local function userClose()
    if CFG.KEEP_ANIMS_ON_CLOSE then
        saveNow(); closeUI()
    else
        stopCore(true)
        DB.equipped = {}
        saveNow(); closeUI()
        if genv.FUA_Shutdown then genv.FUA_Shutdown = nil end
    end
end
BtnClose.MouseButton1Click:Connect(userClose)
Screen.Destroying:Connect(closeUI)

-- character handling
-- ставит только те слоты, где сейчас стоит не та анимация
function FX.ensure(char)
    local animate = char and char:FindFirstChild("Animate")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if coreStopped or not animate or not hum or hum.Health <= 0 then return end
    local map = {}
    for key, d in pairs(DB.equipped) do
        local s = SLOT[key]
        local folder = s and animate:FindFirstChild(s.folder)
        if folder and d.AnimationId then
            local found = false
            for _, c in ipairs(folder:GetChildren()) do
                if c:IsA("Animation") and c.AnimationId == d.AnimationId and (not s.child or c.Name == s.child) then found = true end
            end
            if not found then map[key] = d end
        end
    end
    if next(map) then
        applyBatch(char, map)
        FX.speedDirty = true
    end
end

local function onChar(char)
    FX.spawnAt = os.clock()
    task.spawn(function()
        local animate = char:WaitForChild("Animate", 30)
        local hum = char:WaitForChild("Humanoid", 30)
        if not animate or not hum or coreStopped then return end
        -- ждём, пока игра догрузит внешность: иначе она перетрёт наши анимации
        local t0 = os.clock()
        while not LP:HasAppearanceLoaded() and os.clock() - t0 < 8 do task.wait(0.1) end
        task.wait(0.2)
        if coreStopped or LP.Character ~= char then return end
        FX.ensure(char)
        if not uiClosed then refreshPanel(); refreshStats() end
    end)
end
if LP.Character then onChar(LP.Character) end
bind(LP.CharacterAdded, onChar, true)

-- сторож: раз в секунду проверяет, не сбросила ли игра анимации
do
    local acc = 0
    bind(RunService.Heartbeat, function(dt)
        acc += dt
        if acc < 1 then return end
        acc = 0
        if LP:HasAppearanceLoaded() or os.clock() - (FX.spawnAt or 0) > 8 then pcall(FX.ensure, LP.Character) end
    end, true)
end

-- boot
do
    local target = UIScaleObj.Scale
    if CFG.ANIMATIONS then
        UIScaleObj.Scale = target * 0.86
        TweenService:Create(UIScaleObj, TweenInfo.new(0.55, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = target }):Play()
        -- кнопки меню по очереди выезжают слева
        for idx, n in ipairs(NAV) do
            local b = navBtns[n.id].btn
            local home = b.Position
            b.Position = home + UDim2.fromOffset(-28, 0); b.TextTransparency = 1
            task.delay(0.12 + idx * 0.06, function()
                if b.Parent then tween(b, 0.4, { Position = home, TextTransparency = 0 }) end
            end)
        end
    end
    updateBlur()
end
FX.applyTheme()
refreshStats(); refreshPanel(); setTab(S.tab)
FX.tabReady = true
-- Тяжёлые вещи запускаем по очереди, а не все в первую секунду:
-- 1) окно и список  2) модель для превью (клон персонажа)  3) последний открытый бандл
task.delay(2.5, function()
    if uiClosed then return end
    pcall(ensureRig)
    task.wait(0.8)
    if not uiClosed and S.bundleId then inspect(S.bundleId, S.bundleName) end
end)
task.delay(0.6, function() if not uiClosed then toast("Loaded. RightShift hides the window", T.accent, 3) end end)
