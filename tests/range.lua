local classPrefix = "/Game/Blueprints/Modules/Utility/Wireless/BP_WallSocket_"
local sockets, defaults, notifications, hooks, callbacks = {}, {}, {}, {}, {}
local world = {IsValid = function() return true end, GetAddress = function() return 1 end}
local types = {"Electric", "Water", "Gas", "Fuel", "Data"}
local _, diagnostic = ...
local current, handler, paymentStatus, beforeMapLoad, afterMapLoad, rescan
local pawnReady = true
local function socket(kind, range, default, actorWorld)
    local name = "BP_WallSocket_" .. kind .. "_C"
    local asset = classPrefix .. kind
    local classPath = asset .. "." .. name
    local path = asset .. ".Default__" .. name
    local value = {Range = range, UnpairMargin = 100, IsValid = function() return true end}
    function value:GetClass()
        return {IsValid = function() return true end, GetFullName = function() return "BlueprintGeneratedClass " .. classPath end}
    end
    function value:GetFullName()
        return name .. " " .. (default and path or "/Game/World:PersistentLevel.Socket_" .. kind)
    end
    function value:GetWorld()
        if not default then return actorWorld or world end
    end
    function value:IsActorBeingDestroyed() return false end
    function value:GetAddress() return self end
    function value:K2_GetActorLocation() return {X = current == self and 10 or 500, Y = 0, Z = 0} end
    return value, path, classPath
end

for _, kind in ipairs(types) do
    local instance = socket(kind, kind == "Gas" and 2000 or 500)
    local default, path = socket(kind, 500, true)
    sockets["BP_WallSocket_" .. kind .. "_C"] = {instance, default}
    defaults[path] = default
end
local unknown = socket("Unknown", 700)
table.insert(sockets.BP_WallSocket_Electric_C, unknown)
local otherWorld = {IsValid = function() return true end, GetAddress = function() return 2 end}
local foreignSocket = socket("Electric", 500, false, otherWorld)
table.insert(sockets.BP_WallSocket_Electric_C, foreignSocket)

EngineTickAvailable, EGameThreadMethod = true, {EngineTick = 1}
function ExecuteInGameThread(callback, method)
    assert(method == EGameThreadMethod.EngineTick)
    callbacks[#callbacks + 1] = callback
end
local restoreRange, timer, delay
function RegisterBeginPlayPreHook(callback) restoreRange = callback end
function RegisterEndPlayPreHook() end
function ExecuteInGameThreadWithDelay(ms, cb) delay, timer = ms, cb end
function NotifyOnNewObject(path, callback) notifications[path] = callback end
function RegisterLoadMapPostHook(callback) afterMapLoad = callback end
function RegisterLoadMapPreHook(callback) beforeMapLoad = callback end
function IsInGameThread() return true end
function RegisterHook(path, hook) assert(not hooks[path]); hooks[path] = hook end
function StaticFindObject(path)
    if path:find(":OnPersistentActorPostLoad", 1, true) or path:find(":ReceiveBeginPlay", 1, true) then
        return {IsValid = function() return true end}
    end
    return defaults[path]
end
function FindAllOf(class) return sockets[class] end
function RegisterConsoleCommandHandler(name, callback)
    if name == "bws_rescan" then rescan = callback end
    if name == "bws_quote" then handler = callback end
    if name == "bws_payment" then paymentStatus = callback end
end
function FindFirstOf(class)
    assert(class == "VoyagePlayerController")
    local pawn = pawnReady and {
        IsValid = function() return true end, GetWorld = function() return world end,
        K2_GetActorLocation = function() return {X = 0, Y = 0, Z = 0} end,
    } or nil
    return {IsValid = function() return true end, IsLocalController = function() return true end,
        GetFullName = function() return "VoyagePlayerController /Game/World:PersistentLevel.Controller" end,
        GetWorld = function() return world end, Pawn = pawn}
end

local function flush()
    while #callbacks > 0 do table.remove(callbacks, 1)() end
end

require("main")
flush()
assert(rescan)
if diagnostic then
    assert(paymentStatus("bws_payment", {}, {Log = function(_, line)
        assert(line:find("waiting for", 1, true))
    end}))
else
    assert(not handler and not paymentStatus)
end
for _, kind in ipairs(types) do
    local class = sockets["BP_WallSocket_" .. kind .. "_C"]
    assert(class[1].Range == 1 and class[1].UnpairMargin == 10099 and class[2].Range == 10000)
    if diagnostic then
        current = class[1]
        local status
        assert(handler("bws_quote status", {"status"}, {Log = function(_, line) status = line end}))
        assert(status:find("build range=10000 cm, disconnect beyond 10100 cm", 1, true))
        assert(status:find("Socket_" .. kind, 1, true))
    end
end
assert(unknown.Range == 700 and foreignSocket.Range == 500)
assert(not hooks[classPrefix .. "Electric.BP_WallSocket_Electric_C:ReceiveBeginPlay"])
assert(not hooks[classPrefix .. "Electric.BP_WallSocket_Electric_C:OnPersistentActorPostLoad"])
assert(restoreRange)
local lateGas, gasPath, gasClass = socket("Gas", 500, true)
defaults[gasPath] = lateGas
local lateInstance = socket("Gas", 500)
table.insert(sockets.BP_WallSocket_Gas_C, lateInstance)
local constructing = setmetatable({}, {__index = function() error("actor is still being initialized") end})
notifications[gasClass](constructing)
notifications[gasClass](constructing)
assert(#callbacks == 1 and lateInstance.Range == 500)
beforeMapLoad()
notifications[gasClass](constructing)
assert(#callbacks == 1)
assert(lateGas.Range == 500 and lateInstance.Range == 500)
for _, kind in ipairs(types) do
    local restored = socket(kind, 500)
    local partnerPath = "/Game/World.Socket_" .. kind
    local previousLink = {GetObjectID = function()
        return {GetAssetPathName = function()
            return {ToString = function() return partnerPath end}
        end}
    end}
    restored.PairedModule = previousLink
    restoreRange({get = function() return restored end})
    assert(restored.Range + restored.UnpairMargin == 10100 and restored.PairedModule == previousLink)
    partnerPath = "None"
    restored.Range = 500
    restoreRange({get = function() return restored end})
    assert(restored.Range == 1 and restored.Range + restored.UnpairMargin == 10100)
end
pawnReady = false
afterMapLoad()
assert(#callbacks == 2)
flush()
assert(lateGas.Range == 500 and lateInstance.Range == 500)
pawnReady = true
notifications["/Script/Voyage.VoyageCharacter"](constructing)
flush()
assert(lateGas.Range == 10000 and lateInstance.Range == 1 and foreignSocket.Range == 500)

-- Only bounded retries may remain once the world has settled.
local previousFind, previousAll = StaticFindObject, FindAllOf
local searches = 0
defaults["/Game/World:PersistentLevel.Controller"] = FindFirstOf("VoyagePlayerController")
for _,kind in ipairs(types) do
    defaults["/Game/World:PersistentLevel.Socket_" .. kind] = sockets["BP_WallSocket_" .. kind .. "_C"][1]
end
function FindAllOf(name) searches = searches + 1; return previousAll(name) end
for i=1,2 do
    local retry = timer
    assert(delay == 1000 and retry)
    timer = nil
    retry()
    flush()
end
assert(searches == 0 and not timer)
StaticFindObject, FindAllOf = previousFind, previousAll

if diagnostic then
    local quote = require("bws_quote")
    local gasSocket = sockets.BP_WallSocket_Gas_C[1]
    local otherGas = socket("Gas", 5000)
    local waterSocket = sockets.BP_WallSocket_Water_C[1]
    local function portAt(x)
        return {IsValid = function() return true end,
            K2_GetComponentLocation = function() return {X = x, Y = 0, Z = 0} end}
    end
    gasSocket.peer, otherGas.peer = otherGas, gasSocket
    gasSocket.VoyageModuleSocketView, otherGas.VoyageModuleSocketView = portAt(0), portAt(1200)
    quote.linkedSocket = function(endpoint) return endpoint.peer end
    current = gasSocket
    local quoted
    assert(handler("bws_quote", {}, {Log = function(_, line) quoted = line end}))
    assert(quoted:find("12 gas cable item(s)", 1, true))
    gasSocket.peer = waterSocket
    assert(handler("bws_quote", {}, {Log = function(_, line) quoted = line end}))
    assert(quoted:find("No loaded gas partner", 1, true))

    local fuelCable = {
        IsValid = function() return true end,
        GetWorld = function() return world end,
        GetClass = function() return {IsValid = function() return true end, GetFullName = function()
            return "BlueprintGeneratedClass /Game/Blueprints/Cables/BP_ModuleCable_Petrol.BP_ModuleCable_Petrol_C"
        end} end,
        IsConnected = function() return true end,
        GetCableLength = function() return 900 end,
        GetFullName = function() return "Test fuel cable" end,
        CachedSocketA = portAt(0), CachedSocketB = portAt(900), ItemsConsumed = 9,
    }
    sockets.BP_ModuleCable_Petrol_C = {fuelCable}
    assert(handler("bws_quote cable", {"cable"}, {Log = function(_, line) quoted = line end}))
    assert(quoted:find("ItemsConsumed=9", 1, true) and quoted:find("Test fuel cable", 1, true))
end

local placement = require("bws_placement")
local now, available, price, previewHook = 0, 10, 12, nil
local function previewObject(fields)
    fields.IsValid = function() return true end
    fields.GetAddress = function(self) return self end
    return fields
end
local normalColor = {SpecifiedColor = {R = 0.6, G = 0.7, B = 0.8, A = 1}, ColorUseRule = 2}
local label = previewObject({ColorAndOpacity = normalColor})
function label:SetColorAndOpacity(style) self.ColorAndOpacity = style end
function label:SetText(value) self.Text = value end
local surface = previewObject({})
local electric = {cablePath = "electric asset", cableTextKey = "Cable_Electric_Name", englishCableName = "Electric Cable"}
local gas = {cablePath = "gas asset", cableTextKey = "Cable_Gas_Name", englishCableName = "Gas Cable"}
local selected = electric
local function display(value) return {ToString = function() return value end} end
local assets = { [electric.cablePath] = previewObject({Name = display("電気ケーブル")}) }
local entries = {Cable_Electric_Name = "Cable from table", Cable_Gas_Name = "Câble de gaz"}
local digits = {}
local tablePath = "/Game/LocalizationStringTables/ST_Cables.ST_Cables"
EFindName = {FNAME_Find = 0}
function FName(value, mode) assert(mode == EFindName.FNAME_Find); return value end
local tables = previewObject({
    IsRegisteredTableEntry = function(_, id, key)
        assert(id == tablePath)
        return entries[key] ~= nil
    end,
})
local textLibrary = previewObject({
    Conv_IntToText = function(_, count, sign, grouping, minDigits, maxDigits)
        assert(not sign and not grouping and minDigits == 1 and maxDigits == 10)
        return display(digits[count] or tostring(count))
    end,
    TextFromStringTable = function(_, id, key)
        assert(id == tablePath and entries[key])
        return display(entries[key])
    end,
})
local cursor = previewObject({
    CurrentItem = previewObject({
        GetFullName = function()
            return "VoyageItem /Game/Data/Assets/Cable/DA_Module_WallSocket_Electric.DA_Module_WallSocket_Electric"
        end,
        Name = {ToString = function() return "Test socket" end},
    }),
    CanPlace = true,
    AttachToComponent = surface,
    GetWorld = function() return world end,
    K2_GetComponentToWorld = function() return {Translation = {X = 0, Y = 0, Z = 0}} end,
})
local widget = {ItemNameBox = label, ["As BP Fabrication Placement Component"] = cursor}
function RegisterHook(_, hook) previewHook = hook end
function StaticFindObject(path)
    if path == "/Script/Engine.Default__GameplayStatics" then
        return previewObject({GetRealTimeSeconds = function() return now end})
    end
    if path == "/Script/Engine.Default__KismetTextLibrary" then
        return textLibrary
    end
    if path == "/Script/Engine.Default__KismetStringTableLibrary" then
        return tables
    end
    if path:find(":Tick", 1, true) then
        return previewObject({})
    end
    return assets[path]
end
function FText(value) return value end
placement.findPlan = function(_, _, _, entry) assert(entry == selected); return price and {count = price} end
local registerPreview = placement.new(function() end,
    function(item) if item == cursor.CurrentItem then return selected end end, 5000, error,
    function(inWorld, entry) assert(inWorld == world and entry == selected); return available end,
    function() return pawnReady and world:GetAddress() or nil end)
registerPreview()
pawnReady = false
previewHook({get = function() error("HUD is unavailable during map travel") end})
pawnReady = true
local function tick()
    previewHook({get = function() return widget end})
end
local function expected(name, quantity)
    return "Test socket\n" .. name .. " " .. utf8.char(0x2066) .. quantity .. utf8.char(0x2069)
end
tick()
assert(label.Text == expected("電気ケーブル", "10 / ≈ 12"))
assert(label.ColorAndOpacity.ColorUseRule == 0 and label.ColorAndOpacity.SpecifiedColor.R == 1)
now, assets[electric.cablePath].Name = 0.15, display("الكابل الكهربائي")
digits[10], digits[12] = "١٠", "١٢"
tick()
assert(label.Text == expected("الكابل الكهربائي", "١٠ / ≈ ١٢"))
digits = {}
selected, available, price = gas, 8, 15
tick()
assert(label.Text == expected("Câble de gaz", "8 / ≈ 15"))
now, assets[gas.cablePath] = 0.30, previewObject({Name = display("<MISSING STRING TABLE ENTRY>")})
tick()
assert(label.Text == expected("Câble de gaz", "8 / ≈ 15"))
now, entries.Cable_Gas_Name = 0.45, nil
tick()
assert(label.Text == expected("Gas Cable", "8 / ≈ 15"))
selected, label.Text = nil, "Data Wall Socket"
tick()
assert(label.Text == "Data Wall Socket" and label.ColorAndOpacity.ColorUseRule == 2)
selected, price = electric, 12
available, now = 12, 0.60
tick()
assert(label.Text == expected("الكابل الكهربائي", "≈ 12"))
assert(label.ColorAndOpacity.ColorUseRule == 2 and label.ColorAndOpacity.SpecifiedColor.B == 0.8)
textLibrary.Conv_IntToText = function() error("numeric localization unavailable") end
available, now = 0, 0.75
tick()
assert(label.Text == expected("الكابل الكهربائي", "0 / ≈ 12"))
cursor.CanPlace = false
tick()
assert(label.ColorAndOpacity.ColorUseRule == 2)
print("Range and console checks passed")

-- The configured limit remains independent of the native preview search radius.
package.loaded.bws_placement = nil
local plan = require("bws_placement").findPlan
local mathLibrary = previewObject({})
function mathLibrary:TransformLocation(transform, localPoint)
    return {X = transform.Translation.X, Y = 0, Z = localPoint.Z}
end
function StaticFindObject(path)
    if path == "/Script/Engine.Default__KismetMathLibrary" then return mathLibrary end
end
local free, allowed = true, true
local candidate = socket("Electric", 1)
candidate.PairedModule = {
    GetWeakPtr = function() return {Get = function() end} end,
    GetObjectID = function() return {GetAssetPathName = function() return display(free and "None" or "World") end} end,
}
function candidate:IsValidSurfacePairing(primitive) assert(primitive == surface) return allowed end
function candidate:K2_GetActorLocation() return {X = 0, Y = 0, Z = 0} end
candidate.VoyageModuleSocketView = previewObject({
    K2_GetComponentLocation = function() return {X = 0, Y = 0, Z = 12} end,
})
local options = {candidate}
function FindAllOf() return options end
local function estimateAt(x)
    return plan({Translation = {X=x,Y=0,Z=0}},surface,world,electric,function() return electric end,5000)
end
electric.defaultPath = "electric class default"
assert(not estimateAt(500).lineTarget and estimateAt(501).lineTarget.X == 0)
assert(estimateAt(2001).count == 21 and estimateAt(5000).count == 50)
assert(not estimateAt(5001))
free = false
assert(not estimateAt(300))
free, allowed = true, false
assert(not estimateAt(300))
allowed = true
options[2] = candidate
assert(not estimateAt(300) and not estimateAt(2001))
print("Native build preview checks passed")

local mathLookups, globalQueries, reads = 0, 0, 0
function StaticFindObject(path)
    if path == "free" then return candidate end
    if path == "/Script/Engine.Default__KismetMathLibrary" then
        mathLookups = mathLookups+1
        return mathLibrary
    end
end
function FindAllOf()
    globalQueries = globalQueries+1
    return options
end
function candidate.VoyageModuleSocketView:K2_GetComponentLocation()
    reads = reads+1
    return {X=0,Y=0,Z=12}
end
local function cachedPlan(paths)
    return plan({Translation={X=2001,Y=0,Z=0}},surface,world,electric,
        function(value) return value and electric end,5000,paths)
end
assert(not cachedPlan({}) and not cachedPlan({"missing"}))
assert(mathLookups==0 and globalQueries==0)
assert(cachedPlan({"free"}).count==21 and globalQueries==0)
assert(not cachedPlan(nil) and globalQueries==1) -- second option arrived since the HUD snapshot
assert(reads==1 and mathLookups==1)
free=false
assert(not cachedPlan({"free"}) and reads==1)
print("HUD path lookup and independent confirmation checks passed")
