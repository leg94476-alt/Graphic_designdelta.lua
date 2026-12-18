-- РЕАЛИСТИЧНАЯ ГРАФИКА: НОЧЬ + ЗАКАТ + СНЕГ (BROOKHAVEN, DELTA)
-- v8: усиленный закат, сохранённый туман, снег и лёд на дорогах; функции Sliding/катка сохранены.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer
local Terrain = workspace.Terrain

-- ВЫКЛЮЧАЕМ ПРЕДЫДУЩИЕ ВЕРСИИ
if _G.WinterOff then pcall(_G.WinterOff) _G.WinterOff = nil end
if _G.NightOff then pcall(_G.NightOff) end

-- НАСТРОЙКИ
local RADIUS = 250
local MAX_GLOWS = 28
local MAX_LIGHTS = 50
local MAX_LAMPS = 60
local MAX_LINES = 80
local MAX_CARLIGHTS = 60
local MAX_DRIFTS = 600
local MAX_SNOWCAPS = 750
local SNOW_RATE = 700
local FIREFLIES = 80

-- НАСТРОЙКИ СКОЛЬЖЕНИЯ
local slideBonus = 40      -- прибавка к скорости бега (меняется ползунком 5-40)
local FACE_BACK = true       -- едем вперёд, смотрим назад (false = обычный поворот)
local slideTurn = 12         -- чувствительность поворота 1-20 (больше = легче входить в поворот)
local slideMeters = 14       -- на сколько метров проскальзываем после остановки (1-30)
local STUDS_PER_METER = 3.5  -- 1 метр = 3.5 стада
local rinkP, rinkOn, rinkRecording = nil, false, false
local animStartFn, animStopFn, rinkStopFn

local undo, created, tweens = {}, {}, {}
local smoothOriginal = {}
local sessionGeneration = 0
local activeSlider = nil
local glowList, flies = {}, {}
local sky, atmo, bloom, color, dof, rays
local folder, cloud, rim, conn
local holdUntil = 0
local mode = "night"
local snowOn, iceOn = true, true
local iceParts, candidates, roads = {}, {}, {}
local snowEmitters, snowCaps = {}, {}
local lamps, bigLamps, auroras, motes, prints, snowFloors = {}, {}, {}, {}, {}, {}
local lineLights = {}
local mine = {}
local carLights, extraConns, carModels = {}, {}, {}
local clouds, star, skyAnchor

local function rgb(r, g, b)
    return Color3.fromRGB(r, g, b)
end

local function set(obj, prop, value)
    local ok, old = pcall(function()
        return obj[prop]
    end)
    if ok and pcall(function()
        obj[prop] = value
    end) then
        table.insert(undo, function()
            obj[prop] = old
        end)
    end
end

local function add(class, parent, props)
    local o = Instance.new(class)
    for k, v in pairs(props) do
        o[k] = v
    end
    o.Parent = parent
    table.insert(created, o)
    mine[o] = true
    return o
end

local function smooth(obj, props)
    if not obj then return end
    local saved = smoothOriginal[obj]
    if not saved then
        saved = {}
        smoothOriginal[obj] = saved
    end
    for prop in pairs(props) do
        if saved[prop] == nil then
            local ok, old = pcall(function() return obj[prop] end)
            if ok then saved[prop] = old end
        end
    end
    local ok, t = pcall(function()
        return TweenService:Create(
            obj,
            TweenInfo.new(3, Enum.EasingStyle.Sine),
            props
        )
    end)
    if ok and t then
        table.insert(tweens, t)
        t:Play()
    end
end

local function ghost(size, cf, props)
    local p = add("Part", folder, {
        Size = size,
        CFrame = cf,
        Anchored = true,
        CanCollide = false,
        CanTouch = false,
        CanQuery = false,
        CastShadow = false
    })
    for k, v in pairs(props) do
        p[k] = v
    end
    return p
end

local function pickMaterial(c)
    local h, s, v = c:ToHSV()
    if s < 0.15 then
        if v > 0.8 then return Enum.Material.Marble end
        if v > 0.35 then return Enum.Material.Concrete end
        return Enum.Material.Slate
    end
    if h > 0.22 and h < 0.45 then
        return Enum.Material.Grass
    end
    if h > 0.02 and h < 0.13 then
        if v < 0.65 then return Enum.Material.WoodPlanks end
        return Enum.Material.Sand
    end
    if h < 0.02 or h > 0.95 then
        return Enum.Material.Brick
    end
    return Enum.Material.Metal
end

-- ТЁПЛЫЙ ОТТЕНОК СНЕГА НА ЗАКАТЕ
local function tintSnow()
    local night = mode == "night"
    for _, c in ipairs(snowCaps) do
        if c.Parent then
            if not c:GetAttribute("OrigColor") then
                c:SetAttribute("OrigColor", c.Color)
            end
            local orig = c:GetAttribute("OrigColor")
            c.Color = night and orig or orig:Lerp(rgb(255, 190, 170), 0.45)
        end
    end
end

-- НОЧЬ И ЗАКАТ
local function applyMode()
    for _, tw in ipairs(tweens) do
        pcall(function() tw:Cancel() end)
    end
    table.clear(tweens)

    local night = mode == "night"
    holdUntil = os.clock() + 3.2

    local function pick(a, b)
        if night then return a else return b end
    end

    smooth(Lighting, {
        ClockTime = pick(0, 17.65),
        GeographicLatitude = pick(35, 10),
        Brightness = pick(1.1, 4.15),
        ExposureCompensation = pick(-0.2, 0.18),
        Ambient = pick(rgb(14, 15, 26), rgb(125, 75, 80)),
        OutdoorAmbient = pick(rgb(30, 34, 58), rgb(160, 100, 95)),
        ColorShift_Top = pick(rgb(150, 175, 255), rgb(255, 150, 70)),
        ColorShift_Bottom = pick(rgb(20, 25, 60), rgb(150, 65, 95)),
    })

    -- ТУМАН: ТЁПЛЫЙ ОРАНЖЕВО-РОЗОВЫЙ НА ЗАКАТЕ
    smooth(atmo, {
        Density = pick(0.28, 0.24),
        Offset = pick(0.1, 0.25),
        Haze = pick(2.0, 1.45),
        Glare = pick(0, 7.5),
        Color = pick(rgb(100, 118, 165), rgb(255, 165, 105)),
        Decay = pick(rgb(18, 22, 55), rgb(220, 85, 60)),
    })

    -- НЕ ПЕРЕСВЕЧИВАЕМ ВСЮ КАРТИНКУ BLOOM
    smooth(bloom, {
        Intensity = pick(1.5, 1.35),
        Threshold = pick(1.05, 1.3),
        Size = 32
    })

    smooth(color, {
        Saturation = pick(0.1, 0.28),
        Contrast = pick(0.28, 0.27),
        Brightness = pick(-0.06, -0.03),
        TintColor = pick(rgb(232, 236, 250), rgb(255, 214, 190)),
    })

    -- СОЛНЦЕ И СОЛНЕЧНЫЕ ЛУЧИ
    smooth(rays, {
        Intensity = pick(0.04, 1.22),
        Spread = pick(0.62, 1)
    })

    smooth(clouds, {
        Cover = pick(0.62, 0.5),
        Density = pick(0.4, 0.5),
        Color = pick(rgb(90, 105, 150), rgb(255, 150, 120)),
    })

    smooth(Terrain, {
        WaterColor = pick(rgb(8, 25, 50), rgb(170, 90, 80))
    })

    sky.MoonAngularSize = pick(20, 8)
    sky.SunAngularSize = pick(8, 55)

    -- МЯГКАЯ ПОДСВЕТКА ОБЪЕКТОВ
    for _, h in ipairs(glowList) do
        h.FillColor = pick(rgb(170, 200, 255), rgb(255, 180, 125))
        h.FillTransparency = pick(0.91, 0.94)
    end

    -- ОБЫЧНЫЕ ФОНАРИ
    for _, l in ipairs(lamps) do
        l.Color = pick(rgb(255, 195, 125), rgb(255, 140, 80))
        l.Brightness = pick(1.5, 0.9)
        l.Range = 18
    end

    -- УЛИЧНЫЕ ФОНАРИ НА СТОЛБАХ
    for _, l in ipairs(bigLamps) do
        local kind = l:GetAttribute("LampKind")
        if kind == "point" then
            l.Color = pick(rgb(255, 205, 140), rgb(255, 155, 95))
            l.Brightness = pick(8, 5.5)
            l.Range = pick(58, 48)
        else
            l.Color = pick(rgb(255, 215, 160), rgb(255, 165, 110))
            l.Brightness = pick(6, 4.5)
            l.Range = pick(38, 32)
        end
    end

    -- СВЕТЯЩАЯСЯ РАЗМЕТКА: СИЛЬНО ОСЛАБЛЕНА
    for _, l in ipairs(lineLights) do
        l.Brightness = pick(0.55, 0.35)
        l.Range = 5
    end

    -- ФАРЫ МАШИН
    for _, l in ipairs(carLights) do
        local k = l:GetAttribute("Kind")
        if k == "head" then
            l.Brightness = pick(12, 6)
        elseif k == "tail" then
            l.Brightness = pick(2, 1)
        else
            l.Brightness = pick(2, 1.2)
        end
    end

    for _, f in ipairs(flies) do
        f.Transparency = pick(0, 1)
        local light = f:FindFirstChildOfClass("PointLight")
        if light then
            light.Enabled = night and f:GetAttribute("Lit") == true
        end
    end

    for _, beam in ipairs(auroras) do
        beam.Enabled = night
    end

    for _, m in ipairs(motes) do
        m.Enabled = not night
    end

    -- ТЁПЛЫЙ СНЕГ НА ЗАКАТЕ
    tintSnow()

    rim.Color = pick(rgb(225, 235, 255), rgb(255, 180, 120))
end

local function applySnow()
    for _, ice in ipairs(iceParts) do
        ice.Transparency = iceOn and 0.55 or 1
    end

    if not snowOn then
        for _, m in ipairs(prints) do
            m.Transparency = 1
        end
    end

    for _, e in ipairs(snowEmitters) do
        e.Enabled = snowOn
    end

    for _, c in ipairs(snowCaps) do
        c.Transparency = snowOn and 0 or 1
    end
end

local function enable()
    sessionGeneration += 1
    -- УБИРАЕМ СТАРЫЕ ЭФФЕКТЫ ОСВЕЩЕНИЯ С ВОЗМОЖНОСТЬЮ ВОССТАНОВЛЕНИЯ
    for _, v in ipairs(Lighting:GetChildren()) do
        if v:IsA("PostEffect") or v:IsA("Atmosphere") or v:IsA("Sky") then
            set(v, "Parent", nil)
        end
    end

    set(Lighting, "GeographicLatitude", 35)
    set(Lighting, "GlobalShadows", true)
    set(Lighting, "ShadowSoftness", 0.18)
    set(Lighting, "EnvironmentDiffuseScale", 0.8)
    set(Lighting, "EnvironmentSpecularScale", 0.75)

    pcall(function()
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level21
    end)

    pcall(function()
        game:GetService("MaterialService").Use2022Materials = true
    end)

    sky = add("Sky", Lighting, {
        StarCount = 5000,
        MoonAngularSize = 18,
        SunAngularSize = 20
    })

    atmo = add("Atmosphere", Lighting, {Offset = 0.2})
    bloom = add("BloomEffect", Lighting, {Size = 40})
    color = add("ColorCorrectionEffect", Lighting, {})

    dof = add("DepthOfFieldEffect", Lighting, {
        FarIntensity = 0,
        NearIntensity = 0,
        FocusDistance = 500,
        InFocusRadius = 500,
        Enabled = false
    })

    rays = add("SunRaysEffect", Lighting, {})

    -- ОБЛАКА
    clouds = Terrain:FindFirstChildOfClass("Clouds") or add("Clouds", Terrain, {})
    set(clouds, "Enabled", true)

    -- ВОДА
    set(Terrain, "WaterReflectance", 1)
    set(Terrain, "WaterTransparency", 0.6)
    set(Terrain, "WaterWaveSize", 0.15)
    set(Terrain, "WaterWaveSpeed", 8)
    set(Terrain, "WaterColor", rgb(20, 55, 80))

    -- СНЕГ НА ЛАНДШАФТЕ
    for material, c in pairs({
        [Enum.Material.Grass] = rgb(225, 234, 246),
        [Enum.Material.LeafyGrass] = rgb(210, 222, 238),
        [Enum.Material.Ground] = rgb(185, 195, 212),
        [Enum.Material.Mud] = rgb(150, 160, 180),
        [Enum.Material.Sand] = rgb(215, 220, 232),
        [Enum.Material.Rock] = rgb(120, 128, 148),
    }) do
        local old = Terrain:GetMaterialColor(material)
        Terrain:SetMaterialColor(material, c)
        table.insert(undo, function()
            Terrain:SetMaterialColor(material, old)
        end)
    end

    folder = add("Folder", workspace, {Name = "RealisticFX"})

    local char = player.Character or player.CharacterAdded:Wait()
    local root = char:WaitForChild("HumanoidRootPart")
    local center = root.Position

    -- ТЕНИ ПЕРСОНАЖА
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            set(part, "CastShadow", true)
        end
    end

    local glows, lights, lampCount, lineCount, boosted, n = 0, 0, 0, 0, 0, 0

    -- МАШИНЫ
    local function isDriveSeat(d)
        return d:IsA("VehicleSeat") or
            (d:IsA("Seat") and d.Name == "DriveSeat")
    end

    local function faceToward(part, dir)
        local v = part.CFrame:VectorToObjectSpace(dir)
        local ax, ay, az = math.abs(v.X), math.abs(v.Y), math.abs(v.Z)

        if ax >= ay and ax >= az then
            return v.X > 0 and Enum.NormalId.Right or Enum.NormalId.Left
        elseif ay >= az then
            return v.Y > 0 and Enum.NormalId.Top or Enum.NormalId.Bottom
        end

        return v.Z > 0 and Enum.NormalId.Back or Enum.NormalId.Front
    end

    local function setupCar(seat)
        local model = seat and seat:FindFirstAncestorOfClass("Model")
        if not model or model:GetAttribute("FXCar") then return end

        model:SetAttribute("FXCar", true)
        table.insert(carModels, model)

        local fwd = seat.CFrame.LookVector
        local heads, tails = 0, 0

        for _, q in ipairs(model:GetDescendants()) do
            if #carLights >= MAX_CARLIGHTS * 3 then break end

            if q:IsA("BasePart") and not mine[q] and q.Size.Magnitude < 8 then
                local nm = q.Name:lower()
                local front = (q.Position - seat.Position):Dot(fwd) > 0
                local lit = q.Material == Enum.Material.Neon or
                    nm:find("light") or nm:find("lamp")

                local isHead = nm:find("head") or nm:find("fara") or
                    nm:find("front") or (lit and front)

                local isTail = nm:find("tail") or nm:find("brake") or
                    nm:find("rear") or (lit and not front)

                if isHead and heads < 4 then
                    heads += 1

                    local sp = add("SpotLight", q, {
                        Face = faceToward(q, fwd),
                        Angle = 80,
                        Range = 100,
                        Brightness = 12,
                        Shadows = false,
                        Color = rgb(255, 246, 220)
                    })

                    sp:SetAttribute("Kind", "head")
                    table.insert(carLights, sp)

                    local pl = add("PointLight", q, {
                        Range = 12,
                        Brightness = 2,
                        Color = rgb(255, 240, 210)
                    })

                    pl:SetAttribute("Kind", "glow")
                    table.insert(carLights, pl)

                elseif isTail and tails < 4 then
                    tails += 1

                    local pl = add("PointLight", q, {
                        Range = 10,
                        Brightness = 2,
                        Color = rgb(255, 40, 30)
                    })

                    pl:SetAttribute("Kind", "tail")
                    table.insert(carLights, pl)
                end
            end
        end

        if mode ~= "night" then
            for _, l in ipairs(carLights) do
                local k = l:GetAttribute("Kind")
                l.Brightness = k == "head" and 6 or
                    (k == "tail" and 1 or 1.2)
            end
        end
    end

    table.insert(extraConns, workspace.DescendantAdded:Connect(function(d)
        if isDriveSeat(d) then
            local generation = sessionGeneration
            task.delay(1.5, function()
                if on and generation == sessionGeneration and folder and folder.Parent then
                    pcall(setupCar, d)
                end
            end)
        end
    end))

    -- СКАНИРОВАНИЕ ОБЪЕКТОВ
    for _, p in ipairs(workspace:GetDescendants()) do
        n += 1
        if n % 1500 == 0 then task.wait() end

        if isDriveSeat(p) and (p.Position - center).Magnitude < RADIUS * 1.5 then
            pcall(setupCar, p)
        end

        -- УМЕРЕННО УСИЛИВАЕМ УЖЕ СУЩЕСТВУЮЩИЕ ФОНАРИ
        if (p:IsA("PointLight") or p:IsA("SpotLight") or p:IsA("SurfaceLight"))
            and not mine[p] and boosted < 80
            and p.Parent and p.Parent:IsA("BasePart") then

            local m = p:FindFirstAncestorOfClass("Model")
            local isC = m and m:FindFirstChildOfClass("Humanoid")
            local parent = p.Parent
            local flatFloor = parent.Size.Y < 1.2 and
                math.max(parent.Size.X, parent.Size.Z) > 5

            if not isC and not flatFloor and
                (parent.Position - center).Magnitude < RADIUS then

                boosted += 1
                set(p, "Enabled", true)
                set(p, "Brightness", math.max(p.Brightness * 1.2, 1.2))
                set(p, "Range", math.max(p.Range * 1.15, 12))

                if p:IsA("PointLight") then
                    set(p, "Shadows", boosted <= 5)
                end
            end
        end

        local model = p:FindFirstAncestorOfClass("Model")
        local isChar = model and model:FindFirstChildOfClass("Humanoid")

        if p:IsA("BasePart") and p ~= Terrain and not isChar and
            not mine[p] and p.Transparency < 0.5 and
            (p.Position - center).Magnitude < RADIUS then

            local s = p.Size
            local mat = p.Material
            local h0, sat0, val0 = p.Color:ToHSV()
            local lname = p.Name:lower()

            if model then
                lname = lname .. " " .. model.Name:lower()
            end

            if mat == Enum.Material.Plastic or
                mat == Enum.Material.SmoothPlastic then
                set(p, "Material", pickMaterial(p.Color))
                mat = p.Material
            end

            -- РАЗМЕТКА
            local isLine = s.Y <= 0.6 and
                math.max(s.X, s.Z) >= 3 and
                math.min(s.X, s.Z) <= 2.5 and
                ((sat0 < 0.2 and val0 > 0.7) or
                (h0 > 0.1 and h0 < 0.17 and sat0 > 0.5 and val0 > 0.6))

            if isLine then
                set(p, "Material", Enum.Material.Neon)
                set(p, "Reflectance", 0)

                if lineCount < MAX_LINES then
                    lineCount += 1
                    local sl = add("SurfaceLight", p, {
                        Face = Enum.NormalId.Top,
                        Range = 5,
                        Brightness = 0.45,
                        Angle = 120,
                        Color = p.Color
                    })
                    table.insert(lineLights, sl)
                end

                mat = Enum.Material.Neon

            elseif mat == Enum.Material.Grass then
                set(p, "Material", Enum.Material.Snow)
                set(p, "Color", rgb(200, 210, 228))
                mat = Enum.Material.Snow

            elseif s.Y <= 2 and math.min(s.X, s.Z) <= 2.5
                and math.max(s.X, s.Z) >= 6 then

                set(p, "Material", Enum.Material.Concrete)
                set(p, "Color", rgb(145, 145, 150))
                mat = Enum.Material.Concrete

            elseif mat == Enum.Material.Metal then
                set(p, "Reflectance", 0.1)

            elseif mat == Enum.Material.Marble or mat == Enum.Material.Glass then
                set(p, "Reflectance", 0.07)
            end

            -- РАСПОЗНАВАНИЕ ДОРОГ И СНЕГ НА ПОВЕРХНОСТЯХ
            -- Дороги распознаются как по названию, так и по геометрии/цвету.
            local roadName =
                lname:find("road") or lname:find("street") or
                lname:find("asphalt") or lname:find("pavement") or
                lname:find("sidewalk") or lname:find("driveway") or
                lname:find("highway") or lname:find("path")

            local flatLarge = s.Y <= 6 and s.X * s.Z > 80 and
                math.max(s.X, s.Z) >= 8
            local darkAsphalt = val0 < 0.58 and sat0 < 0.34
            local roadCandidate = not isLine and p.Anchored and
                p.CFrame.UpVector.Y > 0.92 and flatLarge and
                (roadName or darkAsphalt)

            if roadCandidate then
                roads[p] = true
            end

            if not isLine and #snowCaps < MAX_SNOWCAPS and
                p:IsA("Part") and p.Anchored and
                p.Shape == Enum.PartType.Block and
                p.CFrame.UpVector.Y > 0.95 and s.X > 3 and s.Z > 3 then

                local top = p.CFrame * CFrame.new(0, s.Y / 2, 0)
                local blockedAbove = workspace:Raycast(
                    top.Position + Vector3.new(0, 0.5, 0),
                    Vector3.new(0, 80, 0)
                ) ~= nil

                if not blockedAbove then
                    if roadCandidate then
                        -- Дорогу не закрываем сплошным снегом: оставляем
                        -- асфальт видимым и добавляем отдельные снежные островки.
                        snowFloors[p] = true
                    else
                        snowFloors[p] = true
                        table.insert(snowCaps, ghost(
                            Vector3.new(s.X, 0.15, s.Z),
                            top * CFrame.new(0, 0.08, 0),
                            {
                                Material = Enum.Material.Snow,
                                Color = rgb(198, 208, 226)
                            }
                        ))
                    end
                end
            end

            local size = s.Magnitude
            local glow = mat == Enum.Material.Neon

            if size > 5 and size < 80 and not isLine then
                glows += 1
                local target = p

                if model and model ~= workspace then
                    local ok, ext = pcall(function()
                        return model:GetExtentsSize()
                    end)
                    if ok and ext.Magnitude < 60 then
                        target = model
                    end
                end

                candidates[target] = p
            end

            -- ФОНАРИ: ТОЛЬКО ПО НАЗВАНИЯМ ФОНАРЕЙ/СТОЛБОВ.
            -- НЕ СОЗДАЁМ МОЩНЫЙ СВЕТ НА КАЖДОЙ НЕОНОВОЙ ДЕТАЛИ.
            local looksLamp =
                lname:find("streetlamp") or
                lname:find("street lamp") or
                lname:find("lamp") or
                lname:find("lantern") or
                lname:find("fonar") or
                lname:find("streetlight") or
                lname:find("street light")

            if lampCount < MAX_LAMPS and size < 30 and looksLamp then
                lampCount += 1

                local a = add("Attachment", p, {})

                local big = add("PointLight", a, {
                    Range = 48,
                    Brightness = 8,
                    Shadows = lampCount <= 6,
                    Color = rgb(255, 205, 140)
                })

                big:SetAttribute("LampKind", "point")
                table.insert(bigLamps, big)

                local cone = add("SpotLight", p, {
                    Face = Enum.NormalId.Bottom,
                    Angle = 105,
                    Range = 32,
                    Brightness = 6,
                    Color = rgb(255, 215, 160)
                })

                cone:SetAttribute("LampKind", "spot")
                table.insert(bigLamps, cone)

                add("ParticleEmitter", p, {
                    Texture = "rbxasset://textures/particles/sparkles_main.dds",
                    Color = ColorSequence.new(rgb(255, 205, 140)),
                    Size = NumberSequence.new(4),
                    Rate = 1.5,
                    Lifetime = NumberRange.new(1.2),
                    Speed = NumberRange.new(0),
                    Transparency = NumberSequence.new(0.8),
                    LightEmission = 0.6,
                    LightInfluence = 0
                })

            elseif lights < MAX_LIGHTS and glow and not isLine then
                -- СЛАБАЯ ПОДСВЕТКА НЕОНОВЫХ ОБЪЕКТОВ
                lights += 1
                local a = add("Attachment", p, {})

                local lamp = add("PointLight", a, {
                    Range = 14,
                    Brightness = 0.8,
                    Shadows = false,
                    Color = p.Color
                })

                table.insert(lamps, lamp)
            end
        end
    end

    -- СУГРОБЫ НА ЗЕМЛЕ
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {char, folder}

    local rng, drifts = Random.new(), 0

    for _ = 1, MAX_DRIFTS * 3 do
        if drifts >= MAX_DRIFTS then break end

        local from = center + Vector3.new(
            rng:NextNumber(-90, 90),
            60,
            rng:NextNumber(-90, 90)
        )

        local hit = workspace:Raycast(
            from,
            Vector3.new(0, -150, 0),
            params
        )

        if hit and hit.Normal.Y > 0.95 and
            hit.Position.Y < center.Y and
            (snowFloors[hit.Instance] or hit.Material == Enum.Material.Snow) then

            drifts += 1
            local base = hit.Position + Vector3.new(0, -0.08, 0)

            for _ = 1, 3 do
                local w = rng:NextNumber(1, 3.2)
                local shade = rng:NextInteger(196, 216)

                local d = ghost(
                    Vector3.new(
                        w,
                        w * rng:NextNumber(0.14, 0.24),
                        w * rng:NextNumber(0.7, 1.3)
                    ),
                    CFrame.new(base + Vector3.new(
                        rng:NextNumber(-1.2, 1.2),
                        0,
                        rng:NextNumber(-1.2, 1.2)
                    )) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
                    {
                        Material = Enum.Material.Snow,
                        Color = rgb(shade, shade + 9, shade + 27)
                    }
                )

                add("SpecialMesh", d, {MeshType = Enum.MeshType.Sphere})
                table.insert(snowCaps, d)
            end
        end
    end

    -- СНЕГ И ЛЁД НА ДОРОГАХ (РАБОТАЕТ ПРИ ЛЮБОМ РЕЖИМЕ ОСВЕЩЕНИЯ)
    local roadSnowCount = 0
    for road in pairs(roads) do
        if road and road.Parent then
            local top = road.CFrame * CFrame.new(0, road.Size.Y / 2, 0)
            local roadArea = road.Size.X * road.Size.Z
            local nearPlayer = (road.Position - center).Magnitude < 175

            if nearPlayer then
                -- Небольшие снежные полосы/островки по краям и местами по дороге.
                local snowN = math.clamp(math.floor(roadArea / 180), 3, 14)
                for _ = 1, snowN do
                    if roadSnowCount >= 300 or #snowCaps >= MAX_SNOWCAPS then break end
                    local x = rng:NextNumber(-0.46, 0.46) * road.Size.X
                    local z = rng:NextNumber(-0.46, 0.46) * road.Size.Z
                    local w = rng:NextNumber(2.5, 6.5)
                    local d = rng:NextNumber(1.4, 4.2)
                    local patch = ghost(
                        Vector3.new(w, 0.10, d),
                        top * CFrame.new(x, 0.12, z) *
                            CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
                        {
                            Material = Enum.Material.Snow,
                            Color = rgb(
                                rng:NextInteger(190, 211),
                                rng:NextInteger(202, 220),
                                rng:NextInteger(220, 238)
                            ),
                            Transparency = 0.12
                        }
                    )
                    add("SpecialMesh", patch, {MeshType = Enum.MeshType.Sphere})
                    table.insert(snowCaps, patch)
                    roadSnowCount += 1
                end

                -- Ледяные пятна заметнее и чаще, но асфальт остаётся виден.
                local iceN = math.clamp(math.floor(roadArea / 100), 8, 24)
                for _ = 1, iceN do
                    if #iceParts >= 240 then break end
                    local x = rng:NextNumber(-0.47, 0.47) * road.Size.X
                    local z = rng:NextNumber(-0.47, 0.47) * road.Size.Z
                    local spot = top * CFrame.new(x, 0.035, z)
                    local ice = ghost(
                        Vector3.new(
                            rng:NextNumber(3.5, 9),
                            0.075,
                            rng:NextNumber(2.5, 7)
                        ),
                        spot * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
                        {
                            Material = Enum.Material.Glass,
                            Color = rgb(165, 205, 235),
                            Transparency = 0.38,
                            Reflectance = 0.22
                        }
                    )
                    add("SpecialMesh", ice, {MeshType = Enum.MeshType.Sphere})
                    table.insert(iceParts, ice)
                end
            end
        end
    end

    -- СЛЕДЫ НА СНЕГУ
    for i = 1, 40 do
        local mark = ghost(
            Vector3.new(0.7, 0.08, 1.1),
            CFrame.new(center),
            {
                Material = Enum.Material.Snow,
                Color = rgb(150, 165, 195),
                Transparency = 1
            }
        )

        add("SpecialMesh", mark, {MeshType = Enum.MeshType.Sphere})
        prints[i] = mark
    end

    -- СЕВЕРНОЕ СИЯНИЕ
    skyAnchor = ghost(
        Vector3.new(1, 1, 1),
        CFrame.new(center),
        {Transparency = 1}
    )

    for i, c in ipairs({
        rgb(80, 255, 170),
        rgb(90, 200, 255),
        rgb(190, 120, 255)
    }) do
        local z = -170 - i * 25

        local a0 = add("Attachment", skyAnchor, {
            Position = Vector3.new(-220, 170 + i * 22, z)
        })

        local a1 = add("Attachment", skyAnchor, {
            Position = Vector3.new(220, 195 + i * 22, z)
        })

        table.insert(auroras, add("Beam", skyAnchor, {
            Attachment0 = a0,
            Attachment1 = a1,
            Color = ColorSequence.new(c),
            Width0 = 14,
            Width1 = 22,
            Segments = 30,
            CurveSize0 = 90,
            CurveSize1 = -90,
            FaceCamera = true,
            LightEmission = 1,
            LightInfluence = 0,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 1),
                NumberSequenceKeypoint.new(0.5, 0.82),
                NumberSequenceKeypoint.new(1, 1)
            })
        }))
    end

    -- ПАДАЮЩАЯ ЗВЕЗДА
    star = ghost(
        Vector3.new(0.6, 0.6, 0.6),
        CFrame.new(center),
        {
            Material = Enum.Material.Neon,
            Color = rgb(255, 255, 255),
            Transparency = 1
        }
    )

    local s0 = add("Attachment", star, {
        Position = Vector3.new(0, 0.4, 0)
    })

    local s1 = add("Attachment", star, {
        Position = Vector3.new(0, -0.4, 0)
    })

    local trail = add("Trail", star, {
        Attachment0 = s0,
        Attachment1 = s1,
        Lifetime = 0.5,
        LightEmission = 1,
        Transparency = NumberSequence.new(0, 1),
        Enabled = false
    })

    -- МЯГКАЯ ПОДСВЕТКА ОБЪЕКТОВ
    for i = 1, MAX_GLOWS do
        glowList[i] = add("Highlight", folder, {
            FillColor = rgb(170, 200, 255),
            FillTransparency = 0.91,
            OutlineTransparency = 1,
            DepthMode = Enum.HighlightDepthMode.Occluded
        })
    end

    -- СВЕТ НА ПЕРСОНАЖЕ: СЛАБЫЙ, ЧТОБЫ НЕ ПЕРЕСВЕЧИВАЛО
    rim = add("PointLight", root, {
        Color = rgb(170, 200, 255),
        Range = 9,
        Brightness = 0.25,
        Shadows = true
    })

    -- СНЕГ
    cloud = ghost(
        Vector3.new(190, 1, 190),
        CFrame.new(center),
        {Transparency = 1}
    )

    for _, cfg in ipairs({
        {0.35, SNOW_RATE * 0.3, 7},
        {0.2, SNOW_RATE * 0.5, 6},
        {0.12, SNOW_RATE, 5}
    }) do
        table.insert(snowEmitters, add("ParticleEmitter", cloud, {
            Texture = "rbxasset://textures/particles/smoke_main.dds",
            Size = NumberSequence.new(cfg[1]),
            Rate = cfg[2],
            Speed = NumberRange.new(cfg[3]),
            Lifetime = NumberRange.new(8, 11),
            Acceleration = Vector3.new(0.6, 0, 0.3),
            Transparency = NumberSequence.new(0.15),
            RotSpeed = NumberRange.new(-60, 60),
            SpreadAngle = Vector2.new(20, 20),
            EmissionDirection = Enum.NormalId.Bottom,
            LightEmission = 0.4,
            LightInfluence = 0.4
        }))
    end

    table.insert(motes, add("ParticleEmitter", cloud, {
        Texture = "rbxasset://textures/particles/sparkles_main.dds",
        Color = ColorSequence.new(rgb(255, 190, 90)),
        Size = NumberSequence.new(0.22),
        Rate = 110,
        Speed = NumberRange.new(4),
        Lifetime = NumberRange.new(7, 9),
        EmissionDirection = Enum.NormalId.Bottom,
        SpreadAngle = Vector2.new(40, 40),
        LightEmission = 1
    }))

    -- СВЕТЛЯЧКИ
    for i = 1, FIREFLIES do
        local f = ghost(
            Vector3.new(0.2, 0.2, 0.2),
            CFrame.new(center),
            {
                Shape = Enum.PartType.Ball,
                Material = Enum.Material.Neon,
                Color = rgb(255, 225, 120)
            }
        )

        add("PointLight", f, {
            Color = f.Color,
            Range = 8,
            Brightness = 1.4,
            Enabled = i % 3 == 0
        })

        f:SetAttribute("Lit", i % 3 == 0)
        flies[i] = f
    end

    local nextPrint, lastPos, side = 1, center, 1
    local starStart = os.clock() + 4
    local nextScan = 0

    conn = RunService.RenderStepped:Connect(function()
        local c = player.Character
        local r = c and c:FindFirstChild("HumanoidRootPart")
        if not r then return end

        local t, pos = os.clock(), r.Position

        cloud.Position = pos + Vector3.new(0, 35, 0)
        skyAnchor.Position = pos

        -- ВОЗВРАЩАЕМ ТЕКУЩЕЕ ВРЕМЯ РЕЖИМА
        if t > holdUntil then
            Lighting.ClockTime = mode == "night" and 0 or 17.65
        end

        -- ПЕРИОДИЧЕСКИ ОБНОВЛЯЕМ ПОДСВЕТКУ
        if t > nextScan then
            nextScan = t + 1
            local near = {}

            for target, part in pairs(candidates) do
                if target.Parent and part.Parent then
                    local d = (part.Position - pos).Magnitude
                    if d < 120 then
                        table.insert(near, {target, d})
                    end
                end
            end

            table.sort(near, function(x, y)
                return x[2] < y[2]
            end)

            for i, h in ipairs(glowList) do
                h.Adornee = near[i] and near[i][1] or nil
            end
        end

        -- АНИМАЦИЯ СЕВЕРНОГО СИЯНИЯ
        for i, beam in ipairs(auroras) do
            beam.CurveSize0 = 90 + math.sin(t * 0.4 + i) * 50
            beam.CurveSize1 = -90 + math.cos(t * 0.3 + i * 2) * 50
        end

        -- ПАДАЮЩАЯ ЗВЕЗДА
        local k = t - starStart

        if mode == "night" and k >= 0 and k < 1.2 then
            star.Position = pos + Vector3.new(
                -120 + k * 180,
                130 - k * 50,
                -140
            )
            star.Transparency = 0
            trail.Enabled = k > 0.05
        else
            star.Transparency = 1
            trail.Enabled = false

            if k >= 1.2 then
                starStart = t + math.random(5, 12)
            end
        end

        -- СЛЕДЫ
        if snowOn and (pos - lastPos).Magnitude > 2.2 then
            lastPos = pos

            local rp = RaycastParams.new()
            rp.FilterType = Enum.RaycastFilterType.Exclude
            rp.FilterDescendantsInstances = {c, folder}

            local hit = workspace:Raycast(
                pos,
                Vector3.new(0, -6, 0),
                rp
            )

            if hit and (
                snowFloors[hit.Instance] or
                hit.Material == Enum.Material.Snow or
                hit.Material == Enum.Material.Grass
            ) then
                side = -side
                local look = r.CFrame.LookVector
                local flat = Vector3.new(look.X, 0, look.Z)

                if flat.Magnitude > 0.1 then
                    local spot = hit.Position +
                        r.CFrame.RightVector * 0.45 * side +
                        Vector3.new(0, 0.17, 0)

                    local mark = prints[nextPrint]
                    mark.CFrame = CFrame.lookAt(spot, spot + flat)
                    mark.Transparency = 0.15
                    nextPrint = nextPrint % #prints + 1
                end
            end
        end

        -- СВЕТЛЯЧКИ
        for i, f in ipairs(flies) do
            f.Position = pos + Vector3.new(
                math.sin(t * 0.3 + i) * (5 + i % 30),
                2 + math.sin(t + i * 2) * 2,
                math.cos(t * 0.25 + i * 1.7) * (5 + (i * 7) % 30)
            )

            local pulse = 0.55 + 0.45 * math.sin(t * 2.2 + i * 1.3)
            local light = f:FindFirstChildOfClass("PointLight")

            if light then
                light.Brightness = 0.6 + pulse * 1.6
            end
        end
    end)

    applyMode()
    applySnow()
end

local function disable()
    sessionGeneration += 1
    if conn then
        conn:Disconnect()
        conn = nil
    end

    for _, c in ipairs(extraConns) do
        pcall(function() c:Disconnect() end)
    end

    for _, m in ipairs(carModels) do
        pcall(function()
            m:SetAttribute("FXCar", nil)
        end)
    end

    for _, t in ipairs(tweens) do
        pcall(function() t:Cancel() end)
    end
    table.clear(tweens)

    -- Возвращаем свойства, которые менялись Tween'ами (Lighting, Clouds, Terrain и т.д.).
    for obj, props in pairs(smoothOriginal) do
        for prop, old in pairs(props) do
            pcall(function() obj[prop] = old end)
        end
    end
    table.clear(smoothOriginal)

    for _, o in ipairs(created) do
        pcall(function() o:Destroy() end)
    end

    for i = #undo, 1, -1 do
        pcall(undo[i])
    end

    for _, list in ipairs({
        undo, created, tweens, glowList, flies, snowEmitters,
        snowCaps, lamps, bigLamps, lineLights, carLights,
        extraConns, carModels, auroras, motes, prints,
        snowFloors, iceParts, candidates, roads, mine
    }) do
        table.clear(list)
    end
    folder, sky, atmo, bloom, color, dof, rays = nil, nil, nil, nil, nil, nil, nil
    cloud, rim, conn, clouds, star, skyAnchor = nil, nil, nil, nil, nil, nil
    activeSlider = nil
end

-- SLIDING: БЕГ + СКОЛЬЖЕНИЕ КАК НА ЛЬДУ, ЕДЕМ ВПЕРЁД, СМОТРИМ НАЗАД
local slideOn = false
local slideConn, slideCharConn
local slideBase, slideVel = nil, Vector3.zero
local slideOriginalAutoRotate = nil
local slideMoving = false
local slideDecel = 0
local slideDir = Vector3.new(0, 0, -1)
local slideRP = RaycastParams.new()

local function slideApply(char)
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not hum or not root then return end

    slideBase = hum.WalkSpeed > 0 and hum.WalkSpeed or 16
    if slideOriginalAutoRotate == nil then
        slideOriginalAutoRotate = hum.AutoRotate
    end
    slideMoving = false

    local v = root.AssemblyLinearVelocity
    slideVel = Vector3.new(v.X, 0, v.Z)

    slideRP.FilterType = Enum.RaycastFilterType.Exclude
    slideRP.FilterDescendantsInstances = {char}
    slideRP.RespectCanCollide = true

    -- Движением управляем сами. Отключаем AutoRotate, чтобы Roblox не спорил
    -- с нашим направлением скольжения и не разворачивал персонажа вбок.
    hum.AutoRotate = false
    hum.WalkSpeed = 0

    if animStartFn then animStartFn() end
end

local function slideRestore(char)
    if animStopFn then animStopFn() end
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        if slideOriginalAutoRotate ~= nil then
            hum.AutoRotate = slideOriginalAutoRotate
        end
        if slideBase then
            hum.WalkSpeed = slideBase
        end
    end

    slideBase = nil
    slideVel = Vector3.zero
    slideOriginalAutoRotate = nil
end

local function slideStart()
    if slideOn then return end
    slideOn = true

    local char = player.Character
    if char then slideApply(char) end

    slideCharConn = player.CharacterAdded:Connect(function(newChar)
        newChar:WaitForChild("Humanoid")
        newChar:WaitForChild("HumanoidRootPart")
        task.wait(0.5)
        if slideOn then slideApply(newChar) end
    end)

    slideConn = RunService.Heartbeat:Connect(function(dt)
        local c = player.Character
        local hum = c and c:FindFirstChildOfClass("Humanoid")
        local root = c and c:FindFirstChild("HumanoidRootPart")
        if not hum or not root or not slideBase then return end
        if hum.Health <= 0 then return end

        -- если игра вернула скорость, запоминаем её как базу
        if hum.WalkSpeed ~= 0 then
            slideBase = hum.WalkSpeed
            hum.WalkSpeed = 0
        end

        if hum.Sit then
            slideVel = Vector3.zero
            return
        end

        local move = hum.MoveDirection
        local flatMove = Vector3.new(move.X, 0, move.Z)
        local maxSpeed = rinkP and rinkP.maxSpeed or (slideBase + slideBonus)
        local grounded = hum.FloorMaterial ~= Enum.Material.Air
        local speed = slideVel.Magnitude

        if flatMove.Magnitude > 0.1 then
            -- едем: направление меняется не сразу (тяжёлый поворот)
            slideMoving = true

            local want = flatMove.Unit
            -- Быстрый, предсказуемый вход в поворот при сохранении инерции.
            -- Минимум grip не даёт записанному катку делать повороты слишком ватными.
            local grip = rinkP and rinkP.grip or (slideTurn * 0.28)
            grip = math.clamp(grip, 2.2, 9)
            if not grounded then grip = grip * 0.45 end

            local cur = speed > 0.5 and slideVel.Unit or want
            local nd = cur:Lerp(want, math.clamp(dt * grip, 0, 1))
            if nd.Magnitude < 0.05 then nd = want else nd = nd.Unit end

            local ns = speed + (maxSpeed - speed) * math.clamp(dt * (rinkP and rinkP.accel or 3), 0, 1)
            slideVel = nd * ns
        else
            -- остановился: рывок вперёд по ходу и долгое скольжение
            if slideMoving then
                slideMoving = false
                if speed > 2 then
                    -- тормозим ровно на заданную дистанцию: a = v^2 / (2 * S)
                    if rinkP then
                        -- как на катке: тормозим за 2*r секунд, проезжаем r * скорость
                        slideDecel = speed / (2 * math.max(rinkP.r, 0.02))
                    else
                        slideDecel = speed * speed / (2 * slideMeters * STUDS_PER_METER)
                    end
                end
            end

            local sp = slideVel.Magnitude
            if sp > 0 then
                local ns = sp - slideDecel * dt
                if ns < 0.5 then
                    slideVel = Vector3.zero
                else
                    slideVel = slideVel.Unit * ns
                end
            end
        end

        -- AutoRotate остаётся выключенным: направление задаём по фактическому
        -- вектору скольжения ниже, без конфликтующего автоповорота Humanoid.
        hum.AutoRotate = false

        if slideVel.Magnitude > 0 then
            local pos = root.Position
            local step = slideVel * dt
            local dist = step.Magnitude

            -- стены: не пролетаем сквозь и скользим вдоль них
            if dist > 0 then
                local hit = workspace:Raycast(pos, step.Unit * (dist + 1.6), slideRP)
                if hit and hit.Normal.Y < 0.7 then
                    local allowed = math.max(0, hit.Distance - 1.6)
                    step = step.Unit * math.min(dist, allowed)

                    local rem = slideVel - hit.Normal * slideVel:Dot(hit.Normal)
                    slideVel = Vector3.new(rem.X, 0, rem.Z)
                end
            end

            local newPos = pos + step

            if slideVel.Magnitude > 1.5 then
                slideDir = slideVel.Unit
                if FACE_BACK then
                    -- Едем по инерции вперёд, персонаж смотрит назад.
                    root.CFrame = CFrame.lookAt(newPos, newPos - slideDir)
                else
                    -- Без FACE_BACK персонаж точно смотрит по направлению скольжения.
                    root.CFrame = CFrame.lookAt(newPos, newPos + slideDir)
                end
            else
                root.CFrame = CFrame.new(newPos) * root.CFrame.Rotation
            end
        end
    end)
end

local function slideStop()
    if not slideOn then return end
    slideOn = false

    if slideConn then slideConn:Disconnect() slideConn = nil end
    if slideCharConn then slideCharConn:Disconnect() slideCharConn = nil end

    slideRestore(player.Character)
end

-- МЕНЮ
local gui = Instance.new("ScreenGui")
gui.Name = "RealisticGraphicsMenu"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local main = Instance.new("ScrollingFrame")
main.Name = "Menu"
main.Size = UDim2.fromOffset(190, 340)
main.CanvasSize = UDim2.fromOffset(0, 474)
main.ScrollBarThickness = 3
main.ScrollingDirection = Enum.ScrollingDirection.Y
main.Position = UDim2.new(0, 12, 0.3, 0)
main.BackgroundColor3 = rgb(13, 18, 32)
main.BackgroundTransparency = 0.08
main.BorderSizePixel = 0
main.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = main

local stroke = Instance.new("UIStroke")
stroke.Color = rgb(75, 135, 205)
stroke.Transparency = 0.35
stroke.Thickness = 1.2
stroke.Parent = main

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -12, 0, 30)
title.Position = UDim2.fromOffset(8, 3)
title.BackgroundTransparency = 1
title.Text = "REALISTIC GRAPHICS"
title.TextColor3 = rgb(190, 220, 255)
title.Font = Enum.Font.GothamBold
title.TextSize = 12
title.Parent = main

local function button(parent, y, text)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, -16, 0, 34)
    b.Position = UDim2.fromOffset(8, y)
    b.BackgroundColor3 = rgb(28, 38, 62)
    b.BackgroundTransparency = 0.05
    b.TextColor3 = rgb(220, 235, 255)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.Text = text
    b.AutoButtonColor = true
    b.BorderSizePixel = 0
    b.Parent = parent

    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 8)
    c.Parent = b

    return b
end

local powerBtn = button(main, 38, "Графика: ВЫКЛ")
local modeBtn = button(main, 77, "Сделать закат")
local snowBtn = button(main, 116, "Снег: ВКЛ")
local iceBtn = button(main, 155, "Лёд: ВКЛ")
local slideBtn = button(main, 194, "Sliding: ВЫКЛ")

local rinkBtn = button(main, 233, "Каток: ЗАПИСЬ")
rinkBtn.Size = UDim2.new(0.62, -10, 0, 34)
rinkBtn.Position = UDim2.fromOffset(8, 233)

local stopBtn = button(main, 233, "Stop")
stopBtn.Size = UDim2.new(0.38, -10, 0, 34)
stopBtn.Position = UDim2.new(0.62, 2, 0, 233)
stopBtn.BackgroundColor3 = rgb(70, 36, 46)

local rinkStatus = Instance.new("TextLabel")
rinkStatus.Size = UDim2.new(1, -16, 0, 56)
rinkStatus.Position = UDim2.fromOffset(8, 272)
rinkStatus.BackgroundTransparency = 1
rinkStatus.TextColor3 = rgb(160, 190, 225)
rinkStatus.Font = Enum.Font.Gotham
rinkStatus.TextSize = 10
rinkStatus.TextWrapped = true
rinkStatus.TextXAlignment = Enum.TextXAlignment.Left
rinkStatus.TextYAlignment = Enum.TextYAlignment.Top
rinkStatus.Text = "Встань на каток, нажми «Каток» и 10 секунд бегай, поворачивай, останавливайся и прыгай. Я запишу скольжение, анимации и прыжок и включу их на любом полу."
rinkStatus.Parent = main

local openBtn = Instance.new("TextButton")
openBtn.Size = UDim2.fromOffset(44, 44)
openBtn.Position = UDim2.new(0, 12, 0.3, 0)
openBtn.BackgroundColor3 = rgb(20, 32, 55)
openBtn.TextColor3 = rgb(210, 230, 255)
openBtn.Text = "☰"
openBtn.Font = Enum.Font.GothamBold
openBtn.TextSize = 22
openBtn.Visible = false
openBtn.BorderSizePixel = 0
openBtn.Parent = gui

local openCorner = Instance.new("UICorner")
openCorner.CornerRadius = UDim.new(0, 10)
openCorner.Parent = openBtn

openBtn.Activated:Connect(function()
    main.Visible = true
    openBtn.Visible = false
end)

local on, busy = false, false

local function toggle()
    if busy then return end
    busy = true

    on = not on
    powerBtn.Text = "Загрузка..."

    if on then
        local ok, err = pcall(enable)
        if not ok then
            warn("Graphics enable error:", err)
            on = false
            pcall(disable)
        end
    else
        disable()
    end

    powerBtn.Text = on and "Графика: ВКЛ" or "Графика: ВЫКЛ"
    busy = false
end

powerBtn.Activated:Connect(toggle)

modeBtn.Activated:Connect(function()
    if busy or not on then return end

    mode = mode == "night" and "sunset" or "night"
    modeBtn.Text = mode == "night" and "Сделать закат" or "Сделать ночь"
    applyMode()
end)

snowBtn.Activated:Connect(function()
    if busy or not on then return end

    snowOn = not snowOn
    snowBtn.Text = snowOn and "Снег: ВКЛ" or "Снег: ВЫКЛ"
    applySnow()
end)

iceBtn.Activated:Connect(function()
    if busy or not on then return end

    iceOn = not iceOn
    iceBtn.Text = iceOn and "Лёд: ВКЛ" or "Лёд: ВЫКЛ"
    applySnow()
end)

slideBtn.Activated:Connect(function()
    if rinkRecording then return end
    if rinkOn and rinkStopFn then
        rinkStopFn()
        return
    end
    if slideOn then
        slideStop()
    else
        slideStart()
    end
    slideBtn.Text = slideOn and "Sliding: ВКЛ" or "Sliding: ВЫКЛ"
end)

-- ПОЛЗУНКИ SLIDING
local UIS = game:GetService("UserInputService")

local function isPointer(input)
    return input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch
end

local function makeSlider(y, minV, maxV, startV, fmt, onChange)
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -16, 0, 16)
    label.Position = UDim2.fromOffset(8, y)
    label.BackgroundTransparency = 1
    label.TextColor3 = rgb(190, 220, 255)
    label.Font = Enum.Font.GothamBold
    label.TextSize = 12
    label.Parent = main

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -32, 0, 10)
    track.Position = UDim2.fromOffset(16, y + 28)
    track.BackgroundColor3 = rgb(28, 38, 62)
    track.BorderSizePixel = 0
    track.Active = true
    track.Parent = main

    local tc = Instance.new("UICorner")
    tc.CornerRadius = UDim.new(1, 0)
    tc.Parent = track

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = rgb(75, 135, 205)
    fill.BorderSizePixel = 0
    fill.Parent = track

    local fc = Instance.new("UICorner")
    fc.CornerRadius = UDim.new(1, 0)
    fc.Parent = fill

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(20, 20)
    knob.AnchorPoint = Vector2.new(0.5, 0.5)
    knob.BackgroundColor3 = rgb(210, 230, 255)
    knob.BorderSizePixel = 0
    knob.Parent = track

    local kc = Instance.new("UICorner")
    kc.CornerRadius = UDim.new(1, 0)
    kc.Parent = knob

    local function setFrac(frac)
        frac = math.clamp(frac, 0, 1)
        local v = math.floor(minV + (maxV - minV) * frac + 0.5)
        fill.Size = UDim2.new(frac, 0, 1, 0)
        knob.Position = UDim2.new(frac, 0, 0.5, 0)
        label.Text = string.format(fmt, v)
        onChange(v)
    end

    track.InputBegan:Connect(function(input)
        if isPointer(input) then
            activeSlider = {track = track, set = setFrac}
            setFrac((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X)
        end
    end)

    setFrac((startV - minV) / (maxV - minV))
end

UIS.InputChanged:Connect(function(input)
    if activeSlider and (input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch) then
        local t = activeSlider.track
        activeSlider.set((input.Position.X - t.AbsolutePosition.X) / t.AbsoluteSize.X)
    end
end)

UIS.InputEnded:Connect(function(input)
    if isPointer(input) then activeSlider = nil end
end)

makeSlider(334, 5, 40, slideBonus, "Скорость: +%d", function(v) slideBonus = v end)
makeSlider(380, 1, 20, slideTurn, "Поворот: %d/20", function(v) slideTurn = v end)
makeSlider(426, 1, 30, slideMeters, "Проскальзывание: %d м", function(v) slideMeters = v end)

-- ПЕРЕТАСКИВАНИЕ МЕНЮ ЗА ЗАГОЛОВОК
title.Active = true
local dragMenu, dragStart, startPos = false, nil, nil

title.InputBegan:Connect(function(input)
    if isPointer(input) then
        dragMenu = true
        dragStart = input.Position
        startPos = main.Position
    end
end)

UIS.InputChanged:Connect(function(input)
    if dragMenu and (input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch) then
        local d = input.Position - dragStart
        main.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + d.X,
            startPos.Y.Scale, startPos.Y.Offset + d.Y
        )
    end
end)

UIS.InputEnded:Connect(function(input)
    if isPointer(input) then dragMenu = false end
end)

-- СКРЫТИЕ/ОТКРЫТИЕ МЕНЮ
local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(26, 26)
closeBtn.Position = UDim2.new(1, -31, 0, 4)
closeBtn.BackgroundColor3 = rgb(55, 35, 48)
closeBtn.TextColor3 = rgb(255, 220, 220)
closeBtn.Text = "×"
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 18
closeBtn.BorderSizePixel = 0
closeBtn.Parent = main

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 7)
closeCorner.Parent = closeBtn

closeBtn.Activated:Connect(function()
    main.Visible = false
    openBtn.Position = main.Position
    openBtn.Visible = true
end)

-- КАТОК: ЗАПИСЬ ПАРАМЕТРОВ СО ЛЬДА И ПОВТОР НА ЛЮБОМ ПОЛУ
local REC_TIME = 10
local rinkOrig
local recConn, rinkConn, rinkCharConn, animConn
local animTracks, animObjects, animCurrent = {}, {}, nil
local CATS = {"idle", "run", "slide", "jump", "fall"}
local HUM_PROPS = {
    "WalkSpeed", "JumpPower", "JumpHeight", "UseJumpPower",
    "HipHeight", "MaxSlopeAngle", "AutoRotate", "AutoJumpEnabled"
}
local SKIP_PROPS = {WalkSpeed = true, AutoRotate = true}
local BAD_STATES = {
    [Enum.HumanoidStateType.Climbing] = true,
    [Enum.HumanoidStateType.Swimming] = true,
    [Enum.HumanoidStateType.Seated] = true,
    [Enum.HumanoidStateType.Dead] = true,
    [Enum.HumanoidStateType.PlatformStanding] = true,
    [Enum.HumanoidStateType.Ragdoll] = true,
    [Enum.HumanoidStateType.FallingDown] = true,
}

local function rinkSay(text)
    rinkStatus.Text = text
end

local function animKey(a)
    return a.Parent.Name .. "." .. a.Name
end

-- Категория определяется сначала по состоянию Humanoid, затем по реальному движению.
-- Это важно: Jumping часто длится всего несколько кадров, а Freefall начинается позже.
local function moveCategory(hum, root, flat)
    local st = hum:GetState()
    if BAD_STATES[st] then return nil end

    if st == Enum.HumanoidStateType.Jumping then return "jump" end
    if st == Enum.HumanoidStateType.Freefall then return "fall" end

    local vy = root.AssemblyLinearVelocity.Y
    if hum.FloorMaterial == Enum.Material.Air then
        if vy > 1.5 then return "jump" end
        return "fall"
    end

    local move = hum.MoveDirection
    local moving = move and move.Magnitude > 0.1
    if moving then return "run" end
    if flat > 2.5 then return "slide" end
    return "idle"
end

local function animateId(char, folderName)
    local a = char:FindFirstChild("Animate")
    local f = a and a:FindFirstChild(folderName)
    local anim = f and f:FindFirstChildWhichIsA("Animation")
    return anim and anim.AnimationId
end

local function fallbackList(char, cat)
    local id
    if cat == "run" then id = animateId(char, "run")
    elseif cat == "jump" then id = animateId(char, "jump")
    elseif cat == "fall" then id = animateId(char, "fall") end
    if not id or id == "" then return {} end
    return {{id = id, looped = cat ~= "jump", speed = 1, weight = 1}}
end

local function animStop()
    if animConn then animConn:Disconnect() animConn = nil end
    for _, tr in pairs(animTracks) do
        pcall(function() tr:Stop(0.08) end)
    end
    for _, obj in ipairs(animObjects) do
        pcall(function() obj:Destroy() end)
    end
    table.clear(animTracks)
    table.clear(animObjects)
    animCurrent = nil
end

-- Воспроизводим записанную анимацию текущего состояния и её записанную скорость.
local function animStart()
    animStop()

    animConn = RunService.Heartbeat:Connect(function()
        local c = player.Character
        local hum = c and c:FindFirstChildOfClass("Humanoid")
        local root = c and c:FindFirstChild("HumanoidRootPart")
        local animator = hum and hum:FindFirstChildOfClass("Animator")
        if not animator or not root then return end

        local cat = moveCategory(hum, root, slideVel.Magnitude)
        if cat ~= animCurrent then
            for _, tr in pairs(animTracks) do
                if tr.IsPlaying then pcall(function() tr:Stop(0.08) end) end
            end
            animCurrent = cat

            if cat then
                local list = rinkP and rinkP.anims and rinkP.anims[cat]
                if not list or #list == 0 then list = fallbackList(c, cat) end

                for _, item in ipairs(list) do
                    local tr = animTracks[item.id]
                    if not tr then
                        local a = Instance.new("Animation")
                        a.AnimationId = item.id
                        table.insert(animObjects, a)
                        local ok, loaded = pcall(function() return animator:LoadAnimation(a) end)
                        if ok and loaded then
                            loaded.Priority = Enum.AnimationPriority.Action4
                            loaded.Looped = item.looped ~= false
                            animTracks[item.id] = loaded
                            tr = loaded
                        end
                    end
                    if tr then
                        local speed = math.clamp(tonumber(item.speed) or 1, 0.1, 3.5)
                        pcall(function() tr:Play(0.08, math.clamp(tonumber(item.weight) or 1, 0.1, 1), speed) end)
                    end
                end
            end
        end

        -- Скорость обновляется постоянно, а не только в момент запуска трека.
        if cat and rinkP and rinkP.anims and rinkP.anims[cat] then
            for _, item in ipairs(rinkP.anims[cat]) do
                local tr = animTracks[item.id]
                if tr and tr.IsPlaying then
                    local target = math.clamp(tonumber(item.speed) or 1, 0.1, 3.5)
                    if math.abs(tr.Speed - target) > 0.04 then
                        pcall(function() tr:AdjustSpeed(target) end)
                    end
                end
            end
        end
    end)
end

animStartFn = animStart
animStopFn = animStop

local function rinkApply(char)
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or not rinkP then return end

    rinkOrig = {hum = {}, anims = {}}

    for k, v in pairs(rinkP.hum) do
        if not SKIP_PROPS[k] then
            local ok, old = pcall(function() return hum[k] end)
            if ok then rinkOrig.hum[k] = old end
            pcall(function() hum[k] = v end)
        end
    end

    local animate = char:FindFirstChild("Animate")
    if animate then
        for _, a in ipairs(animate:GetDescendants()) do
            if a:IsA("Animation") then
                local id = rinkP.animIds[animKey(a)]
                if id and id ~= a.AnimationId then
                    rinkOrig.anims[a] = a.AnimationId
                    a.AnimationId = id
                end
            end
        end
    end
end

local function rinkRestore(char)
    if not rinkOrig then return end

    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        for k, v in pairs(rinkOrig.hum) do
            pcall(function() hum[k] = v end)
        end
    end

    for a, id in pairs(rinkOrig.anims) do
        pcall(function() a.AnimationId = id end)
    end

    rinkOrig = nil
end

local function rinkStop()
    if rinkRecording then
        rinkRecording = false
        if recConn then recConn:Disconnect() recConn = nil end
    end

    rinkOn = false
    rinkP = nil

    if rinkConn then rinkConn:Disconnect() rinkConn = nil end
    if rinkCharConn then rinkCharConn:Disconnect() rinkCharConn = nil end

    if slideOn then slideStop() end
    -- Останавливаем только записанные Action-треки: штатный Animate снова управляет персонажем.
    animStop()
    rinkRestore(player.Character)

    slideBtn.Text = "Sliding: ВЫКЛ"
    rinkBtn.Text = "Каток: ЗАПИСЬ"
end

rinkStopFn = rinkStop

-- подведение итогов записи и включение режима
local function rinkFinish(rec, char)
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then
        rinkBtn.Text = "Каток: ЗАПИСЬ"
        rinkSay("Нет персонажа.")
        return
    end

    local P = {hum = {}, animIds = {}, anims = {}}
    local notes = {}

    for _, k in ipairs(HUM_PROPS) do
        local ok, v = pcall(function() return hum[k] end)
        if ok then P.hum[k] = v end
    end

    local animate = char:FindFirstChild("Animate")
    if animate then
        for _, a in ipairs(animate:GetDescendants()) do
            if a:IsA("Animation") then
                P.animIds[animKey(a)] = a.AnimationId
            end
        end
    end

    -- максимальная скорость
    if rec.maxSpeed > 8 then
        P.maxSpeed = math.max(rec.maxSpeed * 1.15, (P.hum.WalkSpeed or 16) + slideBonus * 0.45)
    else
        P.maxSpeed = math.max(P.hum.WalkSpeed or 16, 16)
        table.insert(notes, "не поймал бег")
    end

    -- проскальзывание после остановки: r = дистанция / начальная скорость
    if #rec.stops > 0 then
        local sum = 0
        for _, r in ipairs(rec.stops) do
            sum = sum + math.clamp(r, 0.02, 8)
        end
        -- Увеличиваем сохранённую дистанцию инерционного скольжения.
        P.r = math.clamp((sum / #rec.stops) * 1.6, 0.25, 6)
    else
        P.r = ((slideMeters * STUDS_PER_METER) / P.maxSpeed) * 1.6
        table.insert(notes, "не поймал остановку (побегай и резко остановись)")
    end

    -- поворот
    if #rec.grips >= 5 then
        local sum = 0
        for _, g in ipairs(rec.grips) do sum = sum + g end
        P.grip = math.clamp((sum / #rec.grips) * 1.25, 2.2, 9)
    else
        P.grip = math.clamp(slideTurn * 0.28, 2.2, 9)
        table.insert(notes, "не поймал повороты — применена плавная настройка")
    end

    -- разгон
    local acc, n = 0, 0
    for _, s in ipairs(rec.samples) do
        local sp, prev, dtt = s[1], s[2], s[3]
        local gap = P.maxSpeed - prev
        if gap > 3 and prev < P.maxSpeed * 0.85 and dtt > 0 then
            local ratio = ((sp - prev) / dtt) / gap
            if ratio > 0 and ratio < 40 then
                acc = acc + ratio
                n = n + 1
            end
        end
    end
    P.accel = n >= 5 and math.clamp(acc / n, 0.5, 30) or 3

    -- Анимации: сохраняем наиболее часто игравший трек каждой категории,
    -- включая короткий Jump, и усредняем скорость по всем кадрам записи.
    local animCount = 0
    for _, cat in ipairs(CATS) do
        local list = {}
        local seen = rec.catTracks[cat] or {}
        local bestId, best = nil, nil
        for id, e in pairs(seen) do
            if e.n > 0 and (not best or e.n > best.n) then
                bestId, best = id, e
            end
        end
        if bestId and best then
            table.insert(list, {
                id = bestId,
                looped = cat ~= "jump" and best.looped ~= false,
                speed = math.clamp((best.speedSum or best.n) / math.max(best.n, 1), 0.1, 3.5),
                weight = math.clamp((best.weightSum or best.n) / math.max(best.n, 1), 0.1, 1)
            })
        end
        -- Если запись не поймала короткую категорию, используем штатную анимацию.
        P.anims[cat] = list
        animCount = animCount + #list
    end

    print("[Каток] скорость:", P.maxSpeed, "r:", P.r, "поворот:", P.grip, "разгон:", P.accel)
    for _, cat in ipairs(CATS) do
        for _, item in ipairs(P.anims[cat]) do
            print("[Каток] анимация", cat, item.id)
        end
    end
    for k, v in pairs(P.hum) do print("[Каток] humanoid", k, v) end

    rinkP = P
    rinkOn = true
    rinkApply(char)

    local nextCheck = 0
    rinkConn = RunService.Heartbeat:Connect(function()
        local t = os.clock()
        if t < nextCheck then return end
        nextCheck = t + 0.3

        local c = player.Character
        local h = c and c:FindFirstChildOfClass("Humanoid")
        if not h or not rinkP then return end

        -- игра может сбросить параметры, возвращаем
        for k, v in pairs(rinkP.hum) do
            if not SKIP_PROPS[k] then
                local ok, cur = pcall(function() return h[k] end)
                if ok and cur ~= v then
                    pcall(function() h[k] = v end)
                end
            end
        end
    end)

    rinkCharConn = player.CharacterAdded:Connect(function(newChar)
        newChar:WaitForChild("Humanoid")
        newChar:WaitForChild("HumanoidRootPart")
        task.wait(0.6)
        if rinkOn then
            rinkOrig = nil
            rinkApply(newChar)
        end
    end)

    if not slideOn then slideStart() end

    slideBtn.Text = "Sliding: ВКЛ (каток)"
    rinkBtn.Text = "Каток: ВКЛ!"

    local text = string.format(
        "Включено! Скорость %d • после остановки ≈ %.1f м • поворот %.1f • анимаций записано: %d",
        P.maxSpeed, P.r * P.maxSpeed / STUDS_PER_METER, P.grip, animCount
    )
    if #notes > 0 then
        text = text .. " (" .. table.concat(notes, ", ") .. ")"
    end
    rinkSay(text)
end

local function rinkStart()
    if rinkRecording then return end

    -- перед записью возвращаем всё как было, чтобы не мешать игре
    if rinkOn or slideOn then rinkStop() end

    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not hum or not root then
        rinkSay("Нет персонажа.")
        return
    end

    rinkRecording = true
    rinkBtn.Text = "Запись..."

    local rec = {
        t0 = os.clock(), maxSpeed = 0,
        prevMoving = false, prevFlat = 0,
        stopEv = nil, stops = {}, grips = {}, samples = {},
        catFrames = {}, catTracks = {},
        prevAng = nil, prevDir = nil, lastShown = -1
    }

    recConn = RunService.Heartbeat:Connect(function(dt)
        local c = player.Character
        local h = c and c:FindFirstChildOfClass("Humanoid")
        local r = c and c:FindFirstChild("HumanoidRootPart")
        if not h or not r or dt <= 0 then return end

        local elapsed = os.clock() - rec.t0
        local left = math.ceil(REC_TIME - elapsed)
        if left ~= rec.lastShown then
            rec.lastShown = left
            rinkSay(string.format(
                "Запись %d с: бегай, поворачивай, резко останавливайся, прыгай!",
                math.max(left, 0)
            ))
        end

        local v = r.AssemblyLinearVelocity
        local flat = Vector3.new(v.X, 0, v.Z)
        local sp = flat.Magnitude
        local mv = Vector3.new(h.MoveDirection.X, 0, h.MoveDirection.Z)
        local moving = mv.Magnitude > 0.1
        local grounded = h.FloorMaterial ~= Enum.Material.Air

        if moving and grounded then
            if sp > rec.maxSpeed then rec.maxSpeed = sp end
            if #rec.samples < 800 then
                table.insert(rec.samples, {sp, rec.prevFlat, dt})
            end
        end

        -- поворот: как быстро скорость выравнивается по нажатому направлению
        if moving and grounded and sp > 6 then
            local ang = math.acos(math.clamp(flat.Unit:Dot(mv.Unit), -1, 1))
            if rec.prevAng and rec.prevDir and ang > 0.4 and ang < 2.8
                and rec.prevAng > ang and mv.Unit:Dot(rec.prevDir) > 0.98 then
                local ratio = (rec.prevAng - ang) / dt / ang
                if ratio > 0 and ratio < 30 then
                    table.insert(rec.grips, ratio)
                end
            end
            rec.prevAng = ang
            rec.prevDir = mv.Unit
        else
            rec.prevAng = nil
            rec.prevDir = nil
        end

        -- остановка: сколько проезжаем после отпускания кнопок
        if rec.prevMoving and not moving and rec.prevFlat > 6 and grounded then
            rec.stopEv = {v0 = rec.prevFlat, dist = 0, t = 0}
        end

        if rec.stopEv then
            if moving then
                rec.stopEv = nil
            else
                local e = rec.stopEv
                e.dist = e.dist + sp * dt
                e.t = e.t + dt

                if sp < 1 or e.t > 6 or not grounded then
                    if sp < 1 or e.t > 6 then
                        table.insert(rec.stops, e.dist / e.v0)
                    end
                    rec.stopEv = nil
                end
            end
        end

        -- Записываем фактически проигрываемый трек, его скорость и вес.
        -- Jump записывается даже за 1 кадр, поэтому короткий прыжок не теряется.
        local animator = h:FindFirstChildOfClass("Animator")
        local cat = moveCategory(h, r, sp)
        if cat and animator then
            rec.catFrames[cat] = (rec.catFrames[cat] or 0) + 1
            local seen = rec.catTracks[cat]
            if not seen then
                seen = {}
                rec.catTracks[cat] = seen
            end

            for _, tr in ipairs(animator:GetPlayingAnimationTracks()) do
                local a = tr.Animation
                local id = a and a.AnimationId
                local weight = tr.WeightCurrent or 0
                if id and id ~= "" and weight > 0.03 then
                    local e = seen[id]
                    if not e then
                        e = {n = 0, looped = tr.Looped, speedSum = 0, weightSum = 0}
                        seen[id] = e
                    end
                    e.n = e.n + 1
                    e.speedSum = e.speedSum + math.clamp(tonumber(tr.Speed) or 1, 0.1, 3.5)
                    e.weightSum = e.weightSum + math.clamp(weight, 0, 1)
                    e.looped = tr.Looped
                end
            end
        end

        rec.prevFlat = sp
        rec.prevMoving = moving

        if elapsed >= REC_TIME then
            recConn:Disconnect()
            recConn = nil
            rinkRecording = false
            rinkFinish(rec, c)
        end
    end)
end

rinkBtn.Activated:Connect(rinkStart)

stopBtn.Activated:Connect(function()
    rinkStop()
    rinkSay("Остановлено. Всё вернулось как было.")
end)

_G.NightOff = function()
    on = false
    pcall(slideStop)
    pcall(rinkStop)
    disable()
    activeSlider = nil
    pcall(function() gui:Destroy() end)
end

toggle()

-- ФИКС ПЕРЕСВЕТА
do
    local done = {}

    local function fix()
        if not on or not folder or not folder.Parent then return end

        -- общее свечение
        if bloom and bloom.Parent then
            if mode == "night" then
                bloom.Intensity = 0.35
                bloom.Threshold = 1.8
                bloom.Size = 18
            else
                bloom.Intensity = 0.7
                bloom.Threshold = 1.3
                bloom.Size = 30
            end
        end
        if color and color.Parent then
            color.Brightness = -0.04
            color.Contrast = 0.15
        end

        for _, h in ipairs(glowList) do h.FillTransparency = 1 end
        for _, l in ipairs(bigLamps) do
            local point = l:GetAttribute("LampKind") == "point"
            l.Brightness = point and 1.2 or 1
            l.Range = point and 18 or 16
        end
        for _, l in ipairs(lamps) do l.Brightness = 0.3; l.Range = 8 end
        for _, l in ipairs(lineLights) do l.Brightness = 0.1 end
        if rim and rim.Parent then rim.Brightness = 0.1 end

        for _, v in ipairs(workspace:GetDescendants()) do
            if not on or not folder or not folder.Parent then return end
            if mine[v] then
                -- убираем большие искры у фонарей
                if v:IsA("ParticleEmitter") and v.Size.Keypoints[1].Value == 4 then
                    v.Enabled = false
                end
            elseif not done[v] then
                if v:IsA("BasePart") and v.Material == Enum.Material.Neon
                    and v.Size.Magnitude > 4 then
                    done[v] = true
                    local c = v.Color
                    set(v, "Color", Color3.new(c.R * 0.6, c.G * 0.6, c.B * 0.6))
                elseif v:IsA("Light") then
                    done[v] = true
                    set(v, "Brightness", math.min(v.Brightness, 1))
                    set(v, "Range", math.min(v.Range, 16))
                end
            end
        end
    end

    local function later()
        local generation = sessionGeneration
        task.delay(3.5, function()
            while busy and on and generation == sessionGeneration do task.wait(0.5) end
            if on and generation == sessionGeneration then pcall(fix) end
        end)
    end

    powerBtn.Activated:Connect(function()
        table.clear(done)
        later()
    end)
    modeBtn.Activated:Connect(later)
    later()
end

-- РЕАЛИСТИЧНЫЙ СНЕГ
do
    local function upgrade()
        if not on or not folder or not folder.Parent or not cloud or not cloud.Parent
            or folder:GetAttribute("Snow2") then return end
        folder:SetAttribute("Snow2", true)

        -- хлопья: матовые, разного размера, кружатся
        for _, e in ipairs(snowEmitters) do
            local s = e.Size.Keypoints[1].Value
            e.Size = NumberSequence.new({NumberSequenceKeypoint.new(0, s, s * 0.6),
                NumberSequenceKeypoint.new(1, s, s * 0.6)})
            e.LightEmission = 0.1
            e.LightInfluence = 0.85
            e.Drag = 0.15
            e.Rotation = NumberRange.new(0, 360)
            e.SpreadAngle = Vector2.new(35, 35)
        end

        -- крупные хлопья рядом с игроком
        local near = ghost(Vector3.new(50, 1, 50), cloud.CFrame, {Transparency = 1})
        table.insert(snowEmitters, add("ParticleEmitter", near, {
            Texture = "rbxasset://textures/particles/smoke_main.dds",
            Size = NumberSequence.new(0.22, 0.18),
            Transparency = NumberSequence.new(0.1),
            Rate = 60,
            Speed = NumberRange.new(3, 5),
            Lifetime = NumberRange.new(5, 7),
            RotSpeed = NumberRange.new(-120, 120),
            SpreadAngle = Vector2.new(45, 45),
            EmissionDirection = Enum.NormalId.Bottom,
            LightEmission = 0.15,
            LightInfluence = 0.8
        }))

        -- округлые края и бугорки на крышах и полу
        local rng, parts = Random.new(), 0
        local flat = {}
        for _, c in ipairs(snowCaps) do
            if math.abs(c.Size.Y - 0.15) < 0.01 then table.insert(flat, c) end
        end

        local function lump(size, cf, ball)
            local shade = rng:NextInteger(200, 220)
            local p = ghost(size, cf, {
                Material = Enum.Material.Snow,
                Color = rgb(shade, shade + 7, shade + 20),
                Transparency = snowOn and 0 or 1
            })
            if ball then add("SpecialMesh", p, {MeshType = Enum.MeshType.Sphere}) end
            table.insert(snowCaps, p)
            parts += 1
        end

        for _, c in ipairs(flat) do
            if parts >= 700 then break end
            if (c.Position - cloud.Position).Magnitude < 130 then
                local x, z = c.Size.X / 2, c.Size.Z / 2
                for _, side in ipairs({-1, 1}) do
                    lump(Vector3.new(c.Size.X, 0.45, 0.45), c.CFrame * CFrame.new(0, 0, z * side))
                    snowCaps[#snowCaps].Shape = Enum.PartType.Cylinder
                    lump(Vector3.new(c.Size.Z, 0.45, 0.45),
                        c.CFrame * CFrame.new(x * side, 0, 0) * CFrame.Angles(0, math.pi / 2, 0))
                    snowCaps[#snowCaps].Shape = Enum.PartType.Cylinder
                end
                for _ = 1, 3 do
                    local w = rng:NextNumber(1, math.max(1.1, math.min(x, z, 4)))
                    lump(Vector3.new(w, w * 0.2, w * rng:NextNumber(0.7, 1.3)),
                        c.CFrame * CFrame.new(rng:NextNumber(-0.7, 0.7) * x, 0.05,
                            rng:NextNumber(-0.7, 0.7) * z), true)
                end
            end
        end

        -- новые бугорки тоже получают тёплый оттенок, если сейчас закат
        tintSnow()

        -- искры на снегу
        for i = 1, math.min(#flat, 60) do
            table.insert(snowEmitters, add("ParticleEmitter", flat[i], {
                Texture = "rbxasset://textures/particles/sparkles_main.dds",
                Size = NumberSequence.new(0.12),
                Rate = 1.5,
                Speed = NumberRange.new(0.05),
                Lifetime = NumberRange.new(0.4, 0.8),
                EmissionDirection = Enum.NormalId.Top,
                LightEmission = 0.7,
                Enabled = snowOn
            }))
        end

        -- снежная пыль из-под ног
        local feet = ghost(Vector3.new(1, 0.2, 1), cloud.CFrame, {Transparency = 1})
        local puff = add("ParticleEmitter", feet, {
            Texture = "rbxasset://textures/particles/smoke_main.dds",
            Size = NumberSequence.new(0.3, 0.9),
            Transparency = NumberSequence.new(0.5, 1),
            Speed = NumberRange.new(1, 3),
            Lifetime = NumberRange.new(0.4, 0.7),
            SpreadAngle = Vector2.new(60, 60),
            Acceleration = Vector3.new(0, -8, 0),
            LightInfluence = 1,
            Enabled = false
        })

        -- порывы ветра
        local nextPuff = 0
        table.insert(extraConns, RunService.Heartbeat:Connect(function()
            local char = player.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if not root or not hum then return end

            local t = os.clock()
            local wind = Vector3.new(math.sin(t * 0.3) * 1.5, -0.3, math.cos(t * 0.21))
            for _, e in ipairs(snowEmitters) do
                if e.Parent == cloud or e.Parent == near then e.Acceleration = wind end
            end

            near.Position = root.Position + Vector3.new(0, 18, 0)
            feet.Position = root.Position - Vector3.new(0, 2.7, 0)

            local rayParams = RaycastParams.new()
            rayParams.FilterType = Enum.RaycastFilterType.Exclude
            rayParams.FilterDescendantsInstances = {char, folder}
            rayParams.RespectCanCollide = true
            local floorHit = workspace:Raycast(root.Position, Vector3.new(0, -5, 0), rayParams)
            local onSnow = floorHit and snowFloors[floorHit.Instance] == true
            if snowOn and t > nextPuff and hum.MoveDirection.Magnitude > 0.1
                and (hum.FloorMaterial == Enum.Material.Snow or onSnow) then
                nextPuff = t + 0.28
                puff:Emit(5)
            end
        end))
    end

    local function later()
        local generation = sessionGeneration
        task.delay(4, function()
            while busy and on and generation == sessionGeneration do task.wait(0.5) end
            if not on or generation ~= sessionGeneration then return end
            local ok, err = pcall(upgrade)
            if not ok then warn("Snow error:", err) end
        end)
    end

    powerBtn.Activated:Connect(later)
    later()
end
