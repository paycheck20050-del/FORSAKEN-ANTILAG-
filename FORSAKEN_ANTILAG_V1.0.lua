--==================================================
-- FORSAKEN ANTILAG V1.2
-- AUTO MATCH + REMOVE FOG + REMOVE SKY + HITBOX
--==================================================

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer

local Config = {
    BatchSize = 150,
    QueueBatch = 60,
    QueueDelay = 0.12,
    BatchDelay = 0.015,

    FloorColor = Color3.fromRGB(82, 107, 128),
    WallColor = Color3.fromRGB(113, 135, 123),
    CharacterColor = Color3.fromRGB(128, 128, 128),

    CameraReturnDelay = 2,
    MapDetectionThreshold = 80,
    MapDetectionDelay = 3,
}

local LowEnabled = false
local ExtremeEnabled = false
local VegetationEnabled = false
local HitboxEnabled = false

local RemoveFogEnabled = true
local RemoveSkyEnabled = true
local AutoMatchEnabled = true

local Originals = {}
local TerrainOriginals = {}
local DetachedOriginals = {}
local Processed = {}

local HitboxOriginals = {}
local HitboxConnection = nil

local Queue = {}
local QueueHead = 1
local QueueTail = 0
local QueueConnection = nil
local QueueRunning = false
local ScanRunning = false

local MatchActive = false
local CameraWasAway = false
local PendingMapObjects = 0
local LastMapChange = 0
local MatchNumber = 0

local function saveProperty(object, property)
    if not Originals[object] then
        Originals[object] = {}
    end

    if Originals[object][property] == nil then
        local success, value = pcall(function()
            return object[property]
        end)

        if success and value ~= nil then
            Originals[object][property] = value
        end
    end
end

local function changeProperty(object, property, value)
    saveProperty(object, property)

    pcall(function()
        object[property] = value
    end)
end

local function restoreProperty(object, property)
    local properties = Originals[object]

    if not properties or properties[property] == nil then
        return
    end

    pcall(function()
        object[property] = properties[property]
    end)
end

local function detachObject(object)
    if DetachedOriginals[object] then
        return
    end

    local success, parent = pcall(function()
        return object.Parent
    end)

    if success and parent then
        DetachedOriginals[object] = parent

        pcall(function()
            object.Parent = nil
        end)
    end
end

local function restoreChanges()
    for object, properties in pairs(Originals) do
        for property, value in pairs(properties) do
            pcall(function()
                object[property] = value
            end)
        end
    end

    for object, parent in pairs(DetachedOriginals) do
        pcall(function()
            if object and parent then
                object.Parent = parent
            end
        end)
    end

    for material, color in pairs(TerrainOriginals) do
        pcall(function()
            Workspace.Terrain:SetMaterialColor(material, color)
        end)
    end

    table.clear(Originals)
    table.clear(DetachedOriginals)
    table.clear(TerrainOriginals)
    table.clear(Processed)
end

--==================================================
-- DETECCION DE OBJETOS
--==================================================

local function getObjectNames(object)
    local names = {}
    local current = object

    for _ = 1, 6 do
        if not current or current == Workspace then
            break
        end

        names[#names + 1] = string.lower(current.Name)
        current = current.Parent
    end

    return table.concat(names, " ")
end

local FloorWords = {
    "floor", "ground", "terrain", "road",
    "path", "sidewalk", "pavement", "carpet",
    "tile", "tiles", "street", "bridge",
    "platform", "walkway", "parking",
}

local function isFloor(object)
    local names = getObjectNames(object)

    for _, word in ipairs(FloorWords) do
        if string.find(names, word, 1, true) then
            return true
        end
    end

    if object:IsA("BasePart") then
        local size = object.Size

        if size.Y <= 1.5
            and size.X >= 6
            and size.Z >= 6 then
            return true
        end
    end

    return false
end

local VegetationWords = {
    "tree", "trees", "trunk", "branch",
    "branches", "leaf", "leaves", "foliage",
    "bush", "bushes", "shrub", "shrubs",
    "grass", "flower", "flowers", "plant",
    "plants", "vegetation", "fern", "ferns",
    "vine", "vines", "root", "roots",
    "weed", "weeds", "hedge", "mushroom",
    "mushrooms", "cactus", "palm", "bamboo",
    "ivy", "moss", "flowerbed", "flowerpot",
    "planter", "grasspatch", "grasspart",
    "leavespart", "treepart",

    "arbol", "arboles", "tronco", "rama",
    "ramas", "hoja", "hojas", "arbusto",
    "arbustos", "hierba", "pasto", "cesped",
    "césped", "flor", "flores", "planta",
    "plantas", "helecho", "helechos",
    "enredadera", "raiz", "raices",
    "raíces", "maleza", "hongos", "hongo",
    "musgo",
}

local function isVegetation(object)
    local names = getObjectNames(object)

    for _, word in ipairs(VegetationWords) do
        if string.find(names, word, 1, true) then
            return true
        end
    end

    return false
end

--==================================================
-- PERSONAJES
--==================================================

local function getCharacterModel(object)
    local current = object

    while current and current ~= Workspace do
        if current:IsA("Model")
            and current:FindFirstChildOfClass("Humanoid") then
            return current
        end

        current = current.Parent
    end

    return nil
end

local GrayVector = Vector3.new(
    128 / 255,
    128 / 255,
    128 / 255
)

local function applyCharacterObject(object)
    if object:IsA("BasePart") then
        changeProperty(object, "Color", Config.CharacterColor)
        changeProperty(object, "CastShadow", false)

        if object:IsA("MeshPart") then
            changeProperty(object, "TextureID", "")
        end

    elseif object:IsA("SpecialMesh") then
        changeProperty(object, "VertexColor", GrayVector)

    elseif object:IsA("BodyColors") then
        changeProperty(object, "HeadColor3", Config.CharacterColor)
        changeProperty(object, "TorsoColor3", Config.CharacterColor)
        changeProperty(object, "LeftArmColor3", Config.CharacterColor)
        changeProperty(object, "RightArmColor3", Config.CharacterColor)
        changeProperty(object, "LeftLegColor3", Config.CharacterColor)
        changeProperty(object, "RightLegColor3", Config.CharacterColor)

    elseif object:IsA("Shirt") then
        changeProperty(object, "ShirtTemplate", "")

    elseif object:IsA("Pants") then
        changeProperty(object, "PantsTemplate", "")

    elseif object:IsA("ShirtGraphic") then
        changeProperty(object, "Graphic", "")

    elseif object:IsA("Decal") or object:IsA("Texture") then
        changeProperty(object, "Transparency", 1)

    elseif object:IsA("SurfaceAppearance") then
        detachObject(object)
    end
end

local function applyCharacter(character)
    if not character or not character.Parent then
        return
    end

    for _, object in ipairs(character:GetDescendants()) do
        if ExtremeEnabled then
            applyCharacterObject(object)
        end
    end
end

--==================================================
-- VEGETACION
--==================================================

local function hideVegetation(object)
    if object:IsA("BasePart") then
        changeProperty(object, "LocalTransparencyModifier", 1)

    elseif object:IsA("Decal") or object:IsA("Texture") then
        changeProperty(object, "Transparency", 1)

    elseif object:IsA("ParticleEmitter")
        or object:IsA("Trail")
        or object:IsA("Beam")
        or object:IsA("Smoke")
        or object:IsA("Fire")
        or object:IsA("Sparkles") then

        changeProperty(object, "Enabled", false)
    end
end

local function restoreVegetationOnly()
    for object, properties in pairs(Originals) do
        if object and isVegetation(object) then
            if properties.LocalTransparencyModifier ~= nil then
                restoreProperty(object, "LocalTransparencyModifier")
            end

            if not LowEnabled and not ExtremeEnabled then
                if properties.Transparency ~= nil then
                    restoreProperty(object, "Transparency")
                end
            end

            if not ExtremeEnabled and properties.Enabled ~= nil then
                restoreProperty(object, "Enabled")
            end
        end
    end
end

--==================================================
-- LOW GRAPHICS
--==================================================

local function applyLowGraphics(object)
    if object:IsA("BasePart") then
        changeProperty(object, "Material", Enum.Material.SmoothPlastic)

        pcall(function()
            changeProperty(object, "MaterialVariant", "")
        end)
    end

    if object:IsA("MeshPart") then
        changeProperty(object, "TextureID", "")
    end

    if object:IsA("SpecialMesh") then
        changeProperty(object, "TextureId", "")
    end

    if object:IsA("Decal") or object:IsA("Texture") then
        changeProperty(object, "Transparency", 1)
    end

    if object:IsA("SurfaceAppearance") then
        detachObject(object)
    end
end--==================================================
-- EXTREMELY LOW GRAPHICS
--==================================================

local function isVisualEffect(object)
    return object:IsA("ParticleEmitter")
        or object:IsA("Trail")
        or object:IsA("Beam")
        or object:IsA("Smoke")
        or object:IsA("Fire")
        or object:IsA("Sparkles")
        or object:IsA("PointLight")
        or object:IsA("SpotLight")
        or object:IsA("SurfaceLight")
        or object:IsA("BloomEffect")
        or object:IsA("BlurEffect")
        or object:IsA("ColorCorrectionEffect")
        or object:IsA("SunRaysEffect")
        or object:IsA("DepthOfFieldEffect")
        or object:IsA("Atmosphere")
        or object:IsA("Clouds")
end

local function applyExtremeEffect(object)
    if not isVisualEffect(object) then
        return
    end

    if object:IsA("Atmosphere") then
        changeProperty(object, "Density", 0)
        changeProperty(object, "Haze", 0)
        changeProperty(object, "Glare", 0)
    else
        pcall(function()
            changeProperty(object, "Enabled", false)
        end)
    end
end

local function applyExtremePart(object)
    if not object:IsA("BasePart") then
        return
    end

    changeProperty(object, "CastShadow", false)

    if isFloor(object) then
        changeProperty(object, "Color", Config.FloorColor)
    else
        changeProperty(object, "Color", Config.WallColor)
    end
end

--==================================================
-- TERRENO
--==================================================

local function setTerrainMaterial(material, color)
    local terrain = Workspace.Terrain

    if TerrainOriginals[material] == nil then
        local success, original = pcall(function()
            return terrain:GetMaterialColor(material)
        end)

        if success then
            TerrainOriginals[material] = original
        end
    end

    pcall(function()
        terrain:SetMaterialColor(material, color)
    end)
end

local function applyTerrainColors()
    local floorMaterials = {
        Enum.Material.Ground,
        Enum.Material.Grass,
        Enum.Material.LeafyGrass,
        Enum.Material.Concrete,
        Enum.Material.Asphalt,
        Enum.Material.Pavement,
        Enum.Material.Cobblestone,
        Enum.Material.Sand,
    }

    local allMaterials = {
        Enum.Material.Grass,
        Enum.Material.LeafyGrass,
        Enum.Material.Ground,
        Enum.Material.Mud,
        Enum.Material.Rock,
        Enum.Material.Slate,
        Enum.Material.Sand,
        Enum.Material.Snow,
        Enum.Material.Ice,
        Enum.Material.Asphalt,
        Enum.Material.Concrete,
        Enum.Material.Brick,
        Enum.Material.Cobblestone,
        Enum.Material.Basalt,
        Enum.Material.CrackedLava,
        Enum.Material.Glacier,
        Enum.Material.Limestone,
        Enum.Material.Pavement,
        Enum.Material.Salt,
        Enum.Material.Sandstone,
    }

    local floorSet = {}

    for _, material in ipairs(floorMaterials) do
        floorSet[material] = true
    end

    for _, material in ipairs(allMaterials) do
        if floorSet[material] then
            setTerrainMaterial(material, Config.FloorColor)
        else
            setTerrainMaterial(material, Config.WallColor)
        end
    end

    changeProperty(Workspace.Terrain, "Decoration", false)
end

local function applyExtremeLighting()
    changeProperty(Lighting, "GlobalShadows", false)

    for _, object in ipairs(Lighting:GetDescendants()) do
        applyExtremeEffect(object)
    end

    applyTerrainColors()
end

--==================================================
-- REMOVE FOG
--==================================================

local function applyRemoveFog()
    changeProperty(Lighting, "FogStart", 0)
    changeProperty(Lighting, "FogEnd", 1000000)

    for _, object in ipairs(Lighting:GetDescendants()) do
        if object:IsA("Atmosphere") then
            changeProperty(object, "Density", 0)
            changeProperty(object, "Haze", 0)
            changeProperty(object, "Glare", 0)
        end
    end
end

--==================================================
-- REMOVE SKY
--==================================================

local function applyRemoveSky()
    for _, object in ipairs(Lighting:GetChildren()) do
        if object:IsA("Sky") then
            detachObject(object)
        end
    end
end

--==================================================
-- OPTIMIZAR HITBOX
--==================================================

local function hasHumanoidAncestor(object)
    local current = object

    while current and current ~= Workspace do
        if current:IsA("Model")
            and current:FindFirstChildOfClass("Humanoid") then
            return true
        end

        current = current.Parent
    end

    return false
end

local function isTargetHitbox(object)
    if not object:IsA("BasePart") then
        return false
    end

    if hasHumanoidAncestor(object) then
        return false
    end

    local objectName = string.lower(object.Name)
    local namedHitbox = string.find(objectName, "hitbox", 1, true) ~= nil

    local color = object.Color
    local transparentRed =
        object.Transparency > 0.1
        and object.Transparency < 0.95
        and color.R > 0.7
        and color.G < 0.3

    return namedHitbox or transparentRed
end

local function saveHitboxOriginal(object)
    if HitboxOriginals[object] then
        return
    end

    local success, properties = pcall(function()
        return {
            Transparency = object.Transparency,
            CastShadow = object.CastShadow,
            Material = object.Material,
        }
    end)

    if success then
        HitboxOriginals[object] = properties
    end
end

local function processHitbox(object)
    if not HitboxEnabled then
        return
    end

    if not object or not object.Parent then
        return
    end

    if not isTargetHitbox(object) then
        return
    end

    if not HitboxOriginals[object] then
        saveHitboxOriginal(object)
    end

    local success = pcall(function()
        object.Transparency = 1
        object.CastShadow = false
        object.Material = Enum.Material.SmoothPlastic

        if not object:FindFirstChild("HitboxLigera") then
            local box = Instance.new("SelectionBox")
            box.Name = "HitboxLigera"
            box.Adornee = object
            box.Color3 = Color3.fromRGB(255, 0, 0)
            box.LineThickness = 0.03
            box.SurfaceTransparency = 1
            box.Parent = object
        end
    end)

    if not success then
        HitboxOriginals[object] = nil
    end
end

local function restoreHitboxes()
    if HitboxConnection then
        HitboxConnection:Disconnect()
        HitboxConnection = nil
    end

    for object, properties in pairs(HitboxOriginals) do
        pcall(function()
            if object and object.Parent then
                object.Transparency = properties.Transparency
                object.CastShadow = properties.CastShadow
                object.Material = properties.Material

                local box = object:FindFirstChild("HitboxLigera")

                if box then
                    box:Destroy()
                end
            end
        end)
    end

    table.clear(HitboxOriginals)
end

local function setHitboxOptimization(value)
    HitboxEnabled = value

    if not value then
        restoreHitboxes()
        return
    end

    if not HitboxConnection then
        HitboxConnection = Workspace.DescendantAdded:Connect(function(object)
            task.defer(function()
                task.wait()

                if HitboxEnabled then
                    processHitbox(object)
                end
            end)
        end)
    end

    task.spawn(function()
        local descendants = Workspace:GetDescendants()

        for index, object in ipairs(descendants) do
            if not HitboxEnabled then
                break
            end

            processHitbox(object)

            if index % Config.BatchSize == 0 then
                task.wait(Config.BatchDelay)
            end
        end
    end)
end

--==================================================
-- PROCESAR OBJETOS
--==================================================

local function processObject(object)
    if not object or not object.Parent then
        return
    end

    if Processed[object] then
        return
    end

    Processed[object] = true

    if ExtremeEnabled and isVisualEffect(object) then
        applyExtremeEffect(object)
    end

    local character = getCharacterModel(object)

    if character then
        if ExtremeEnabled then
            applyCharacterObject(object)
        end

        return
    end

    if VegetationEnabled and isVegetation(object) then
        hideVegetation(object)
    end

    if LowEnabled or ExtremeEnabled then
        applyLowGraphics(object)
    end

    if ExtremeEnabled then
        applyExtremePart(object)
    end
end

--==================================================
-- ESCANEO
--==================================================

local function scanWorkspace()
    if ScanRunning then
        return
    end

    ScanRunning = true

    local descendants = Workspace:GetDescendants()

    for index, object in ipairs(descendants) do
        if not LowEnabled
            and not ExtremeEnabled
            and not VegetationEnabled then
            break
        end

        processObject(object)

        if index % Config.BatchSize == 0 then
            task.wait(Config.BatchDelay)
        end
    end

    ScanRunning = false
end

--==================================================
-- COLA DE OBJETOS NUEVOS
--==================================================

local function stopQueue()
    if QueueConnection then
        QueueConnection:Disconnect()
        QueueConnection = nil
    end

    QueueRunning = false

    table.clear(Queue)
    QueueHead = 1
    QueueTail = 0
end

local function startQueue()
    if not QueueConnection then
        QueueConnection = Workspace.DescendantAdded:Connect(function(object)
            if LowEnabled or ExtremeEnabled or VegetationEnabled then
                QueueTail += 1
                Queue[QueueTail] = object
            end

            PendingMapObjects += 1
            LastMapChange = os.clock()
        end)
    end

    if QueueRunning then
        return
    end

    QueueRunning = true

    task.spawn(function()
        while QueueRunning do
            local amount = 0

            while QueueHead <= QueueTail
                and amount < Config.QueueBatch do

                local object = Queue[QueueHead]
                Queue[QueueHead] = nil
                QueueHead += 1

                if object then
                    processObject(object)
                end

                amount += 1
            end

            if QueueHead > QueueTail then
                table.clear(Queue)
                QueueHead = 1
                QueueTail = 0
            end

            task.wait(Config.QueueDelay)
        end
    end)
    end--==================================================
-- APLICAR CONFIGURACION
--==================================================

local function applyCurrentSettings()
    if RemoveFogEnabled then
        applyRemoveFog()
    end

    if RemoveSkyEnabled then
        applyRemoveSky()
    end

    if ExtremeEnabled then
        applyExtremeLighting()
    end

    if LowEnabled or ExtremeEnabled or VegetationEnabled then
        startQueue()
        task.spawn(scanWorkspace)
    end

    if ExtremeEnabled then
        for _, player in ipairs(Players:GetPlayers()) do
            if player.Character then
                task.spawn(applyCharacter, player.Character)
            end
        end
    end

    if HitboxEnabled then
        setHitboxOptimization(true)
    end
end

local function rebuildGraphics()
    stopQueue()
    restoreChanges()

    applyCurrentSettings()
end

local function setLowGraphics(value)
    LowEnabled = value
    rebuildGraphics()
end

local function setExtremeGraphics(value)
    ExtremeEnabled = value
    rebuildGraphics()
end

local function setVegetation(value)
    VegetationEnabled = value

    if value then
        table.clear(Processed)
        startQueue()
        task.spawn(scanWorkspace)
    else
        restoreVegetationOnly()
        table.clear(Processed)

        if LowEnabled or ExtremeEnabled then
            task.spawn(scanWorkspace)
        else
            stopQueue()
            restoreChanges()
        end
    end
end

local function setRemoveFog(value)
    RemoveFogEnabled = value

    if value then
        applyRemoveFog()
    else
        restoreProperty(Lighting, "FogStart")
        restoreProperty(Lighting, "FogEnd")

        for object, properties in pairs(Originals) do
            if object and object:IsA("Atmosphere") then
                if properties.Density ~= nil then
                    restoreProperty(object, "Density")
                end

                if properties.Haze ~= nil then
                    restoreProperty(object, "Haze")
                end

                if properties.Glare ~= nil then
                    restoreProperty(object, "Glare")
                end
            end
        end
    end
end

local function setRemoveSky(value)
    RemoveSkyEnabled = value

    if value then
        applyRemoveSky()
    else
        for object, parent in pairs(DetachedOriginals) do
            if object and object:IsA("Sky") and parent then
                pcall(function()
                    object.Parent = parent
                end)

                DetachedOriginals[object] = nil
            end
        end
    end
end

--==================================================
-- DETECCION DE CAMARA
--==================================================

local function getOwnHumanoid()
    local character = LocalPlayer.Character

    if not character then
        return nil
    end

    return character:FindFirstChildOfClass("Humanoid")
end

local function cameraIsBack()
    local camera = Workspace.CurrentCamera
    local humanoid = getOwnHumanoid()

    if not camera or not humanoid then
        return false
    end

    return camera.CameraSubject == humanoid
        and camera.CameraType == Enum.CameraType.Custom
end

--==================================================
-- INICIO Y FIN DE PARTIDA
--==================================================

local function optimizeNewMatch()
    if not AutoMatchEnabled or MatchActive then
        return
    end

    MatchActive = true
    MatchNumber += 1
    PendingMapObjects = 0

    table.clear(Processed)

    applyCurrentSettings()

    if ExtremeEnabled and LocalPlayer.Character then
        task.spawn(applyCharacter, LocalPlayer.Character)
    end

    print("FORSAKEN ANTILAG: partida detectada #" .. MatchNumber)
end

local function finishMatch()
    if not MatchActive then
        return
    end

    MatchActive = false

    print("FORSAKEN ANTILAG: regreso al lobby detectado.")
end

--==================================================
-- MONITOR AUTOMATICO
--==================================================

local function startAutoDetection()
    task.spawn(function()
        while AutoMatchEnabled do
            local humanoid = getOwnHumanoid()

            if humanoid then
                local cameraBack = cameraIsBack()

                if not cameraBack then
                    CameraWasAway = true

                elseif CameraWasAway then
                    task.wait(Config.CameraReturnDelay)

                    if AutoMatchEnabled and cameraIsBack() then
                        CameraWasAway = false

                        if MatchActive then
                            finishMatch()
                        else
                            optimizeNewMatch()
                        end
                    end
                end
            end

            if PendingMapObjects >= Config.MapDetectionThreshold
                and os.clock() - LastMapChange >= Config.MapDetectionDelay
                and cameraIsBack() then

                if not MatchActive then
                    optimizeNewMatch()
                end

                PendingMapObjects = 0
            end

            task.wait(0.4)
        end
    end)
end

--==================================================
-- PERSONAJES NUEVOS
--==================================================

LocalPlayer.CharacterAdded:Connect(function(character)
    task.wait(0.7)

    if ExtremeEnabled then
        applyCharacter(character)
    end
end)

--==================================================
-- RESTAURAR TODO
--==================================================

local function restoreAll()
    LowEnabled = false
    ExtremeEnabled = false
    VegetationEnabled = false

    RemoveFogEnabled = false
    RemoveSkyEnabled = false

    setHitboxOptimization(false)

    stopQueue()
    restoreChanges()

    MatchActive = false
    CameraWasAway = false
end

--==================================================
-- OBSIDIAN UI
--==================================================

local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/main/"

local success, Library = pcall(function()
    return loadstring(game:HttpGet(repo .. "Library.lua"))()
end)

if not success or not Library then
    restoreAll()
    warn("FORSAKEN ANTILAG: No se pudo cargar Obsidian.")
    return
end

local ThemeManager
local SaveManager

pcall(function()
    ThemeManager = loadstring(
        game:HttpGet(repo .. "addons/ThemeManager.lua")
    )()
end)

pcall(function()
    SaveManager = loadstring(
        game:HttpGet(repo .. "addons/SaveManager.lua")
    )()
end)

Library.ShowToggleFrameInKeybinds = true
Library.ShowCustomCursor = true
Library.NotifySide = "Right"

--==================================================
-- VENTANA
--==================================================

local Window = Library:CreateWindow({
    Title = "FORSAKEN ANTILAG",
    Footer = "V1.2 | AUTO MATCH EDITION",
    Center = true,
    AutoShow = true,
    Resizable = true,
    NotifySide = "Right",
})

local MainTab = Window:AddTab("Home", "home")
local Performance = MainTab:AddLeftGroupbox("Performance")

--==================================================
-- LOW GRAPHICS
--==================================================

Performance:AddToggle("LowGraphics", {
    Text = "Low Graphics",
    Tooltip = "Reduce texturas y detalles conservando los colores originales.",
    Default = false,

    Callback = function(Value)
        setLowGraphics(Value)
    end,
})

--==================================================
-- EXTREMELY LOW GRAPHICS
--==================================================

Performance:AddToggle("ExtremeGraphics", {
    Text = "Extremely Low Graphics",
    Tooltip = "Reduce efectos, cambia colores y pone personajes en gris.",
    Default = false,

    Callback = function(Value)
        setExtremeGraphics(Value)
    end,
})

--==================================================
-- REMOVER
--==================================================

Performance:AddDivider()
Performance:AddLabel("Remover")

Performance:AddToggle("RemoveVegetation", {
    Text = "Remover Vegetación",
    Tooltip = "Oculta vegetación y objetos relacionados.",
    Default = false,

    Callback = function(Value)
        setVegetation(Value)
    end,
})

Performance:AddToggle("RemoveFog", {
    Text = "Remove Fog",
    Tooltip = "Elimina la niebla del lobby y de los mapas.",
    Default = true,

    Callback = function(Value)
        setRemoveFog(Value)
    end,
})

Performance:AddToggle("RemoveSky", {
    Text = "Remove Sky",
    Tooltip = "Retira el cielo personalizado.",
    Default = true,

    Callback = function(Value)
        setRemoveSky(Value)
    end,
})

--==================================================
-- OPTIMIZAR HITBOX
--==================================================

Performance:AddDivider()
Performance:AddLabel("Hitbox")

Performance:AddToggle("OptimizeHitbox", {
    Text = "Optimizar Hitbox",
    Tooltip = "Procesa hitboxes detectadas y restaura sus propiedades al desactivarse.",
    Default = false,

    Callback = function(Value)
        setHitboxOptimization(Value)
    end,
})

--==================================================
-- SISTEMA AUTOMATICO
--==================================================

Performance:AddDivider()
Performance:AddLabel("Automatic System")

Performance:AddToggle("AutoMatch", {
    Text = "Auto Detect Match",
    Tooltip = "Detecta transiciones de cámara y cambios grandes de mapa.",
    Default = true,

    Callback = function(Value)
        AutoMatchEnabled = Value

        if Value then
            startAutoDetection()
        else
            MatchActive = false
            CameraWasAway = false
        end
    end,
})

--==================================================
-- RESTAURAR
--==================================================

Performance:AddDivider()

Performance:AddButton({
    Text = "Restore Graphics",

    Func = function()
        restoreAll()

        Library:Notify({
            Title = "FORSAKEN ANTILAG",
            Description = "Los cambios visuales fueron restaurados.",
            Time = 4,
        })
    end,
})

--==================================================
-- INFORMACION
--==================================================

Performance:AddDivider()

Performance:AddLabel("Floor: #526B80")
Performance:AddLabel("Wall: #71877B")
Performance:AddLabel("Characters: Gray")
Performance:AddLabel("Auto Match Detection")
Performance:AddLabel("Remove Fog + Sky")--==================================================
-- UPDATES
--==================================================

local UpdatesTab = Window:AddTab("Updates", "list")
local UpdatesGroup = UpdatesTab:AddLeftGroupbox("Update History")

UpdatesGroup:AddLabel(
    "FORSAKEN ANTILAG"
)

UpdatesGroup:AddDivider()

UpdatesGroup:AddLabel(
    "PROJECT START\n" ..
    "• Inicio del sistema de optimización.\n" ..
    "• Primeras funciones de reducción gráfica.\n" ..
    "• Sistema de restauración de propiedades."
)

UpdatesGroup:AddDivider()

UpdatesGroup:AddLabel(
    "OPTIMIZATION UPDATES\n" ..
    "• Low Graphics.\n" ..
    "• Reducción de texturas y materiales.\n" ..
    "• Escaneo de objetos por lotes.\n" ..
    "• Cola para procesar objetos nuevos.\n" ..
    "• Restauración de cambios visuales."
)

UpdatesGroup:AddDivider()

UpdatesGroup:AddLabel(
    "V1.1 — AUTO MATCH EDITION\n" ..
    "• Extremely Low Graphics.\n" ..
    "• Remover Vegetación.\n" ..
    "• Remove Fog.\n" ..
    "• Remove Sky.\n" ..
    "• Detección automática de partidas.\n" ..
    "• Optimización de personajes.\n" ..
    "• Detección de cambios en el mapa."
)

UpdatesGroup:AddDivider()

UpdatesGroup:AddLabel(
    "V1.2 — HITBOX + OBSIDIAN UI\n" ..
    "• Optimizar Hitbox.\n" ..
    "• Procesamiento de hitboxes nuevas.\n" ..
    "• Restauración de hitboxes.\n" ..
    "• UI Settings oficial de Obsidian.\n" ..
    "• Theme Manager.\n" ..
    "• Save Manager.\n" ..
    "• Historial de actualizaciones."
)

UpdatesGroup:AddDivider()

UpdatesGroup:AddLabel(
    "CURRENT VERSION: V1.2"
)

--==================================================
-- UI SETTINGS OFICIAL DE OBSIDIAN
--==================================================

local UISettingsTab = Window:AddTab("UI Settings", "settings")

local MenuGroup = UISettingsTab:AddGroupbox({
    Side = "Left",
    Name = "Menu",
    IconName = "wrench"
})

MenuGroup:AddToggle("KeybindMenuOpen", {
    Default = Library.KeybindFrame.Visible,
    Text = "Open Keybind Menu",

    Callback = function(Value)
        Library.KeybindFrame.Visible = Value
    end,
})

MenuGroup:AddToggle("KeybindMenuVisibilityControl", {
    Default = false,
    Text = "Keybind Menu Visibility",

    Callback = function(Value)
        Library.KeybindMenu:SetVisibilityControl(Value)
    end,
})

MenuGroup:AddToggle("ShowCustomCursor", {
    Text = "Custom Cursor",
    Default = Library.ShowCustomCursor,

    Callback = function(Value)
        Library.ShowCustomCursor = Value
    end,
})

MenuGroup:AddToggle("AlwaysOnTop", {
    Text = "Always On Top",
    Default = Window.AlwaysOnTop,

    Callback = function(Value)
        Window:SetAlwaysOnTop(Value)
    end,
})

MenuGroup:AddDropdown("NotificationSide", {
    Values = {"Left", "Right"},
    Default = "Right",
    Text = "Notification Side",

    Callback = function(Value)
        Library:SetNotifySide(Value)
    end,
})

MenuGroup:AddDropdown("DPIDropdown", {
    Values = {
        "50%", "75%", "100%", "125%",
        "150%", "175%", "200%"
    },

    Default = "100%",
    Text = "DPI Scale",

    Callback = function(Value)
        Value = Value:gsub("%%", "")
        local DPI = tonumber(Value)

        if DPI then
            Library:SetDPIScale(DPI)
        end
    end,
})

MenuGroup:AddSlider("UICornerSlider", {
    Text = "Corner Radius",
    Default = Library.CornerRadius,
    Min = 0,
    Max = 20,
    Rounding = 0,

    Callback = function(Value)
        Window:SetCornerRadius(Value)
    end,
})

MenuGroup:AddDivider()

MenuGroup:AddLabel("Menu bind")
    :AddKeyPicker("MenuKeybind", {
        Default = "RightShift",
        NoUI = true,
        Text = "Menu keybind",
    })

MenuGroup:AddButton("Unload", function()
    restoreAll()
    Library:Unload()
end)

Library.ToggleKeybind = Library.Options.MenuKeybind

--==================================================
-- THEMEMANAGER Y SAVEMANAGER OFICIALES
--==================================================

if ThemeManager and SaveManager then
    pcall(function()
        ThemeManager:SetLibrary(Library)
        SaveManager:SetLibrary(Library)

        SaveManager:IgnoreThemeSettings()
        SaveManager:SetIgnoreIndexes({"MenuKeybind"})

        ThemeManager:SetFolder("ForsakenAntilag")
        SaveManager:SetFolder("ForsakenAntilag")
        SaveManager:SetSubFolder("Forsaken")

        SaveManager:BuildConfigSection(UISettingsTab)
        ThemeManager:ApplyToTab(UISettingsTab)

        SaveManager:LoadAutoloadConfig()
    end)
else
    Library:Notify({
        Title = "FORSAKEN ANTILAG",
        Description = "No se pudieron cargar los complementos de UI Settings.",
        Time = 5,
    })
end

--==================================================
-- INICIO
--==================================================

if RemoveFogEnabled then
    applyRemoveFog()
end

if RemoveSkyEnabled then
    applyRemoveSky()
end

startAutoDetection()

print("FORSAKEN ANTILAG V1.2 cargado correctamente.")

Library:Notify({
    Title = "FORSAKEN ANTILAG",
    Description = "V1.2 cargado correctamente.",
    Time = 5,
})
