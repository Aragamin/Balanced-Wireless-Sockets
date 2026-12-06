local paidBuild = require("bws_paid_build")
local placement = require("bws_placement")
local quote = require("bws_quote")

local socket = "/Game/Blueprints/Modules/Utility/Wireless/BP_WallSocket_Electric.BP_WallSocket_Electric_C:"
local site = "/Game/Blueprints/Fabrication/BP_Location_Fabricator.BP_Location_Fabricator_C:"
local place = "/Script/Voyage.VoyageLocationFabricatorPlacementComponent:PlaceItem"
local endPlay = socket .. "CustomEvent"
local inventoryLibrary = "/Script/Voyage.Default__VoyageBlueprintLibrary"
local hooks, objects, loadedActors = {}, {}, {}
local function parameter(value)
    return {get = function() return value end, set = function(_, new) value = new end}
end

local function object(name)
    return {IsValid = function() return true end, GetFullName = function() return name end,
        GetAddress = function(self) return self end}
end

local types, recipes, recipeTypes = {}, {}, {}
for _, kind in ipairs({"Electric", "Gas", "Water", "Fuel"}) do
    local cableName = "DA_Cable_" .. (kind == "Electric" and "Electricity" or kind)
    local asset = "/Game/Data/Assets/Cable/" .. cableName .. "." .. cableName
    local recipe = "DA_Module_WallSocket_" .. kind
    recipe = object("VoyageItem /Game/Data/Assets/Cable/" .. recipe .. "." .. recipe)
    local entry = {kind = kind, className = "BP_WallSocket_" .. kind .. "_C", cablePath = asset}
    types[kind], recipes[kind], recipeTypes[recipe], objects[asset] = entry, recipe, entry, object(asset)
end
local dataRecipe = object("VoyageItem /Game/Data/Assets/Cable/DA_Module_WallSocket_Data.DA_Module_WallSocket_Data")
types.Data = {kind = "Data", className = "BP_WallSocket_Data_C"}
recipeTypes[dataRecipe] = types.Data
local cablePath = types.Electric.cablePath

local world = object("Test world")
local currentWorld = world
EFindName = {FNAME_Add = 1}
function FName(name, mode)
    assert(mode == EFindName.FNAME_Add)
    return {ToString = function() return name:lower() end}
end
local function actor(id, x, z, kind, savedTags)
    local value = object(tostring(id))
    value.socketType = types[kind or "Electric"]
    local component = object("Persistent ID")
    component.PersistentUniqueId = id
    function value:GetComponentByClass() return component end
    function value:GetWorld() return world end
    function value:IsActorBeingDestroyed() return false end
    function value:GetDistanceTo(other) return quote.distance(self.position, other.position) end
    value.position = {X = x, Y = 0, Z = z}
    value.VoyageModuleSocketView = object("Socket view")
    function value.VoyageModuleSocketView:K2_GetComponentLocation() return value.position end
    value.PairedModule = {GetObjectID = function()
        return {GetAssetPathName = function()
            return {ToString = function() return (value.peer or value.savedPartner) and "/Game/World.Socket" or "None" end}
        end}
    end}
    value.Tags = {}
    for _, tag in ipairs(savedTags or {"fixture.original"}) do
        value.Tags[#value.Tags + 1] = FName(tag, EFindName.FNAME_Add)
    end
    function value.Tags:GetArrayNum() return #self end
    loadedActors[#loadedActors + 1] = value
    return value
end

local stockRecipe = recipes.Electric
local frame, cursor = object("Site"), object("Builder")
frame.FabricationItemOrPattern = stockRecipe
function cursor:GetWorld() return world end

local backpack = object("Player inventory")
local stock, removeLimit, addLimit = 19, nil, nil
local otherStock = {}
local removeCalls, addCalls, duringRemove = 0, 0, nil
function backpack:GetNumItems(item)
    if item == objects[cablePath] then
        return stock
    end
    return assert(otherStock[item], "unexpected inventory item")
end
local function setStock(item, amount)
    if item == objects[cablePath] then
        stock = amount
    else
        otherStock[item] = amount
    end
end
function backpack:RemoveItem(item, amount, slot, notify)
    assert(slot == -1 and notify)
    local before = self:GetNumItems(item)
    local removed = math.min(before, amount, removeLimit or amount)
    setStock(item, before - removed)
    removeCalls = removeCalls + 1
    if duringRemove then duringRemove() end
    return removed
end
function backpack:CanAddItems() error("Refund must not be gated on inventory capacity") end
function backpack:AddItem(item, data, stacking, notify)
    assert(data.ItemCount > 0 and stacking and notify)
    setStock(item, self:GetNumItems(item) + math.min(addLimit or data.ItemCount, data.ItemCount))
    addCalls = addCalls + 1
    return 0
end

local controller = object("Local controller")
controller.Pawn = object("Pawn")
function controller:IsLocalController() return true end
function controller:GetWorld() return world end
function controller.Pawn:GetWorld() return world end
objects[inventoryLibrary] = object(inventoryLibrary)
objects[inventoryLibrary].GetPlayerInventoryFromPawn = function() return backpack end
function StaticFindObject(path) return objects[path] or object(path) end
function RegisterHook(path, pre, post) hooks[path] = {pre, post}; return 1, 2 end
function IsInGameThread() return true end
function FindFirstOf(name) assert(name == "VoyagePlayerController"); return controller end
function FindAllOf()
    return loadedActors
end
local function log(message) assert(not message:find("callback failed", 1, true), message) end

quote.linkedSocket = function(endpoint) return endpoint.peer end
local first, second = actor(1, 0, 0), actor(2, 1200, 1600)
local quoted = 20
placement.findPlan = function() return {partner = first, count = quoted} end
local availableCable, trackSocket, resetPayment
local function startMod()
    hooks = {}
    local register, status, available, track, reset = paidBuild.new(socket:sub(1, -2),
        function(value) return value and value.socketType end,
        function(item) return recipeTypes[item] end, 5000, 500, log,
        function() return currentWorld and currentWorld:GetAddress() end)
    register()
    assert(status() == "active for electric, gas, water and fuel sockets")
    availableCable, trackSocket, resetPayment = available, track, reset
end
startMod()
assert(availableCable(world, types.Electric) == 19)
assert(not hooks["/Script/Voyage.PersistentInterface:OnCustomDataLoad"])
assert(not hooks["/Script/Voyage.VoyageDestructibleInterface:GetDismantleItems"])
assert(not hooks[socket .. "OnPersistentActorPostLoad"])

local function placedItem(recipe)
    local item = parameter(recipe or stockRecipe)
    hooks[place][1](parameter(cursor), item, parameter({}), parameter({}))
    return item:get()
end

local function markBuilt(value)
    hooks[site .. "AttachSpawnedActor"][1](parameter(frame), parameter(value))
end

local function doPair(a, b, completes)
    local accepted = parameter(true)
    hooks[socket .. "CanPair"][1](parameter(a), parameter(b), accepted)
    if accepted:get() and completes then
        a.peer, b.peer = b, a
    end
    local success = accepted:get() and completes
    hooks[socket .. "PairModule"][1](parameter(a), parameter(b), parameter(success))
    return accepted:get()
end

local function receipt(value)
    for index = 1, value.Tags:GetArrayNum() do
        local payload = value.Tags[index]:ToString():match("^balancedwirelesssockets:bws3:(.+)$")
        if payload then
            return "BWS3:" .. payload
        end
    end
end

local function savedTags(value)
    local tags = {}
    for index = 1, value.Tags:GetArrayNum() do
        tags[index] = value.Tags[index]:ToString()
    end
    return tags
end

local function restart()
    loadedActors = {}
    startMod()
end

local function endSocket(value, reason)
    if reason == 0 and value.peer then
        value.peer.peer, value.peer = nil, nil
    end
    hooks[endPlay][1](parameter(value), parameter(value), parameter(reason))
end

local old = actor(101, 0, 0)
assert(not doPair(old, actor(102, 1200, 1600), true))
assert(doPair(old, actor(103, 300, 400), true))
endSocket(old, 0)
assert(stock == 19)
assert(removeCalls == 0)
assert(placedItem() == nil and stock == 19)
cursor.SourceActor = first
assert(placedItem() == stockRecipe)
cursor.SourceActor = nil
stock = 20
assert(placedItem() == stockRecipe and stock == 20)
markBuilt(second)
stock = 19
assert(not doPair(second, first, false) and removeCalls == 0)
stock, removeLimit = 20, 7
assert(not doPair(second, first, true) and stock == 20 and addCalls == 1)
removeLimit = nil
assert(doPair(second, first, false) and stock == 20 and addCalls == 2)
duringRemove = function() assert(not doPair(second, first, true)) end
assert(doPair(second, first, true) and stock == 0 and removeCalls == 3)
duringRemove = nil
assert(not doPair(second, first, true) and removeCalls == 3 and second.peer == first)

assert(receipt(first) == "BWS3:paired:2:20")
assert(receipt(second) == "BWS3:paired:1:20")
assert(first.Tags[1]:ToString() == "fixture.original")
local firstTags, secondTags = savedTags(first), savedTags(second)
currentWorld = nil
resetPayment()
local unstable = {get = function() error("actor is unavailable during map travel") end}
hooks[endPlay][1](unstable, unstable, parameter(0))
assert(not doPair(actor(112, 0, 0), actor(113, 1200, 1600), true))
assert(availableCable(world, types.Electric) == nil and stock == 0)
currentWorld = world
restart()
first, second = actor(1, 0, 0, "Electric", firstTags), actor(2, 1200, 1600, "Electric", secondTags)
trackSocket(first)
trackSocket(second)
first.peer, second.peer = second, first
assert(not doPair(first, actor(114, 100, 100), true) and first.peer == second and stock == 0)
first.savedPartner = true
first.peer = nil
assert(not doPair(first, actor(115, 100, 100), true) and stock == 0)
first.savedPartner, first.peer = nil, second
for _, reason in ipairs({1, 2, 3, 4}) do
    endSocket(second, reason)
    assert(stock == 0)
    trackSocket(second)
end
addLimit = 12
endSocket(second, 0)
assert(stock == 12)
assert(receipt(first) == "BWS3:pending:2:8")
endSocket(second, 0)
assert(stock == 12)
addLimit = nil
endSocket(first, 0)
assert(stock == 20)
endSocket(first, 0)
assert(stock == 20 and availableCable(world, types.Electric) == 20)

for index, kind in ipairs({"Gas", "Water", "Fuel"}) do
    local entry, recipe = types[kind], recipes[kind]
    local item = objects[entry.cablePath]
    local firstId, secondId = index * 10 + 1, index * 10 + 2
    local a, b = actor(firstId, 0, 0, kind), actor(secondId, 600, 800, kind)
    quoted = 10
    otherStock[item] = 9
    assert(availableCable(world, entry) == 9)
    assert(placedItem(recipe) == nil and stock == 20)
    local before = removeCalls
    frame.FabricationItemOrPattern = stockRecipe
    markBuilt(b)
    assert(not doPair(b, a, false) and removeCalls == before)
    frame.FabricationItemOrPattern = recipe
    markBuilt(b)
    assert(not doPair(b, a, true) and removeCalls == before)
    assert(not doPair(b, actor(100 + index, 0, 0), false) and removeCalls == before)
    otherStock[item] = 10
    assert(placedItem(recipe) == recipe)
    assert(doPair(b, a, true) and otherStock[item] == 0 and stock == 20)
    assert(receipt(a) == ("BWS3:paired:%d:10"):format(secondId))
    local aTags, bTags = savedTags(a), savedTags(b)
    restart()
    a, b = actor(firstId, 0, 0, kind, aTags), actor(secondId, 600, 800, kind, bTags)
    trackSocket(a)
    endSocket(b, 3)
    assert(otherStock[item] == 0)
    endSocket(b, 0)
    assert(otherStock[item] == 10 and stock == 20)
    assert(receipt(a) == "BWS3:settled")
    aTags = savedTags(a)
    restart()
    a = actor(firstId, 0, 0, kind, aTags)
    trackSocket(a)
    otherStock[item] = 20
    local c = actor(secondId + 1, 1200, 1600, kind)
    markBuilt(c)
    assert(doPair(c, a, true) and otherStock[item] == 0)
    assert(receipt(a) == ("BWS3:paired:%d:20"):format(secondId + 1))
    endSocket(a, 0)
    assert(otherStock[item] == 20 and stock == 20)
    endSocket(c, 0)
    assert(otherStock[item] == 20 and stock == 20)
end

local dataFirst, dataSecond = actor(41, 0, 0, "Data"), actor(42, 600, 800, "Data")
local debits, refunds = removeCalls, addCalls
frame.FabricationItemOrPattern = dataRecipe
assert(placedItem(dataRecipe) == dataRecipe)
assert(not doPair(dataSecond, dataFirst, true))
markBuilt(dataFirst)
markBuilt(dataSecond)
assert(doPair(dataSecond, dataFirst, true))
assert(not receipt(dataFirst) and not receipt(dataSecond))
endSocket(dataSecond, 0)
assert(removeCalls == debits and addCalls == refunds)

local cannotSave, newSocket = actor(51, 0, 0), actor(52, 1200, 1600)
frame.FabricationItemOrPattern = stockRecipe
markBuilt(newSocket)
setmetatable(cannotSave.Tags, {__newindex = function() error("actor tag write unavailable") end})
assert(not doPair(newSocket, cannotSave, true))
assert(stock == 20 and newSocket.peer == nil)

print("Paid build integration checks passed")
