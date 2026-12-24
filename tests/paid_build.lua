local paidBuild = require("bws_paid_build")
local placement = require("bws_placement")
local quote = require("bws_quote")

local socket = "/Game/Blueprints/Modules/Utility/Wireless/BP_WallSocket_Electric.BP_WallSocket_Electric_C:"
local site = "/Game/Blueprints/Fabrication/BP_Location_Fabricator.BP_Location_Fabricator_C:"
local place = "/Script/Voyage.VoyageLocationFabricatorPlacementComponent:PlaceItem"
local endPlay = "EndPlay"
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
local buildRange = 5000
local function actor(id, x, z, kind, savedTags)
    local value = object(tostring(id))
    value.socketType = types[kind or "Electric"]
    local component = object("Persistent ID")
    component.PersistentUniqueId = id
    function value:GetComponentByClass() return component end
    function value:GetWorld() return world end
    function value:IsActorBeingDestroyed() return false end
    function value:K2_GetActorLocation() return self.position end
    function value:GetDistanceTo(other) return quote.distance(self.position, other.position) end
    value.position = {X = x, Y = 0, Z = z}
    value.VoyageModuleSocketView = object("Socket view")
    function value.VoyageModuleSocketView:K2_GetComponentLocation() return value.position end
    value.PairedModule = {GetObjectID = function()
        return {GetAssetPathName = function()
            return {ToString = function() return (value.peer or value.savedPartner) and "/Game/World.Socket" or "None" end}
        end}
    end}
    value.SocketMesh, value.SocketView = object("Mesh"), value.VoyageModuleSocketView
    value.Range, value.UnpairMargin = 1, 5099
    function value:CanPair(other)
        assert(self.Range == buildRange or self.Range == 500 or self.Range == self.expectedRestore)
        return not self.peer and not other.peer and not self.invalidSurface and self:GetDistanceTo(other) <= self.Range
    end
    function value:PairModule(other)
        assert(self:CanPair(other))
        if self.fail then error("rejected") end
        if self.reject then return false end
        self.peer, other.peer = other, self
        return true
    end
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
function StaticFindObject(path)
    if path:find(socket, 1, true) then return nil end
    return objects[path] or object(path)
end
function RegisterEndPlayPreHook(hook) hooks[endPlay] = {hook} end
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
local availableCable, trackSocket, resetPayment, scan, connect
local events = {}
local function startMod()
    hooks = {}
    local register, status, available, track, reset, sweep, pair = paidBuild.new(
        function(value) return value and value.socketType end,
        function(item) return recipeTypes[item] end, function() return buildRange end, 500, log,
        function() return currentWorld and currentWorld:GetAddress() end,
        function(entry,reason) events[reason]=entry end)
    register()
    assert(status() == "active for electric, gas, water and fuel sockets")
    availableCable, trackSocket, resetPayment, scan, connect = available, track, reset, sweep, pair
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
    a.reject = not completes
    local result = connect(a,b)
    a.reject = nil
    assert(a.Range == 1 and b.Range == 1)
    return result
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
    hooks[endPlay][1](parameter(value), parameter(reason))
end

local old = actor(101, 0, 0)
assert(not doPair(old, actor(102, 1200, 1600), true))
assert(doPair(old, actor(103, 300, 400), true))
endSocket(old, 0)
assert(events["end"]==types.Electric)
assert(stock == 19)
assert(removeCalls == 0)
assert(placedItem() == nil and stock == 19)
cursor.SourceActor = first
assert(placedItem() == stockRecipe)
assert(events.move==types.Electric)
cursor.SourceActor = nil
stock = 20
assert(placedItem() == stockRecipe and stock == 20)
markBuilt(second)
assert(events.built==types.Electric)
stock = 19
assert(not doPair(second, first, false) and removeCalls == 0)
stock, removeLimit = 20, 7
assert(not doPair(second, first, true) and stock == 20 and addCalls == 1)
removeLimit = nil
assert(not doPair(second, first, false) and stock == 20 and addCalls == 2)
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
hooks[endPlay][1](unstable, parameter(0))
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

-- Native automatic calls bypass RegisterHook. Simulate BeginPlay, timer
-- searches, retries, save restoration and the native disconnect threshold.
local native = require("bws_native")
local function update(list)
    for _, v in ipairs(list) do
        assert(native.guard(v, 5000))
        assert(v.Range + v.UnpairMargin == 5100)
        if v.peer and v:GetDistanceTo(v.peer) > v.Range + v.UnpairMargin then
            error("engine would break this link")
        end
        trackSocket(v)
    end
    scan(list)
    for _, v in ipairs(list) do assert(v.Range == 1) end
end
restart()
local savedA = actor(1, 0, 0, "Electric", firstTags)
local savedB = actor(2, 4900, 0, "Electric", secondTags)
local intruder = actor(89, 100, 0)
stock = 50
local prior = removeCalls
markBuilt(intruder)
update({savedA, intruder})
assert(not savedA.peer and not intruder.peer)
update({intruder, savedA, savedB})
assert(savedA.peer == savedB and savedB.peer == savedA and not intruder.peer)
update({savedA, savedB, intruder})
assert(removeCalls == prior and receipt(savedA) == "BWS3:paired:2:20")
endSocket(savedA, 0)
assert(stock == 70 and receipt(savedB) == "BWS3:settled")
endSocket(savedB, 0)
assert(stock == 70)

restart()
local unpaidA, unpaidB = actor(61, 0, 0), actor(62, 4999, 0)
local alternate = actor(63, 4900, 0)
unpaidA.peer, unpaidB.peer = unpaidB, unpaidA
markBuilt(alternate)
update({unpaidA, unpaidB, alternate})
assert(unpaidA.peer == unpaidB and unpaidB.peer == unpaidA and not alternate.peer)
unpaidB.peer = nil
update({unpaidA, unpaidB, alternate})
assert(unpaidA.peer == unpaidB and not alternate.peer)
unpaidA.savedPartner, unpaidA.peer = true, nil
update({unpaidA, alternate})
assert(not alternate.peer and removeCalls == prior)

restart()
local aa = actor(1, 0, 0, "Electric", firstTags)
local ab = actor(2, 400, 0, "Electric", {"BalancedWirelessSockets:BWS3:paired:1:19"})
update({aa, ab})
assert(not aa.peer and not ab.peer and removeCalls == prior)
restart()
local x, y = actor(71, 0, 0), actor(72, 501, 0)
update({x,y})
assert(not x.peer)
y.position.X = 500
update({x,y})
assert(x.peer == y and removeCalls == prior)
restart()
local near, far = actor(80, 0, 0), actor(81, 5001, 0)
markBuilt(far)
update({near,far})
assert(not near.peer and removeCalls == prior)
far.position.X = 5000
far.invalidSurface = true
update({near,far})
assert(not near.peer and removeCalls == prior)
far.invalidSurface = false
stock = 49
update({near,far})
assert(not near.peer and removeCalls == prior)
stock = 50
far.fail = true
update({near,far})
assert(stock == 50 and not near.peer and removeCalls == prior+1)
far.fail = nil
update({near,far})
update({near,far})
assert(stock == 0 and near.peer == far and removeCalls == prior+2)
assert(receipt(near) == "BWS3:paired:81:50")
endSocket(far, 2)
assert(stock == 0)
update({near,far})
endSocket(far, 0)
assert(stock == 50)
restart()
local d1, d2 = actor(91, 0, 0, "Data"), actor(92, 5000, 0, "Data")
frame.FabricationItemOrPattern = dataRecipe
markBuilt(d1)
update({d1,d2})
assert(d1.peer == d2 and stock == 50 and removeCalls == prior+2)
print("Native socket lifecycle checks passed")

-- The site can be streamed later. Load and refund must still work before
-- the construction hooks become available.
local find = StaticFindObject
local siteLoaded = false
function StaticFindObject(path)
    if path == site .. "AttachSpawnedActor" and not siteLoaded then return nil end
    return find(path)
end
hooks, loadedActors = {}, {}
local ready, report, _, observe, _, process = paidBuild.new(
    function(value) return value and value.socketType end,
    function(item) return recipeTypes[item] end, 5000, 500, log, function() return world:GetAddress() end)
ready()
assert(report() == "waiting for " .. site .. "AttachSpawnedActor" and hooks[endPlay])
local left = actor(1, 0, 0, "Electric", firstTags)
local right = actor(2, 4500, 0, "Electric", secondTags)
observe(left)
observe(right)
process({left, right})
assert(left.peer == right and stock == 50)
endSocket(right,0)
assert(stock == 70)
siteLoaded = true
ready()
assert(hooks[place] and hooks[site .. "AttachSpawnedActor"])
assert(not hooks[socket .. "CanPair"] and not hooks[socket .. "PairModule"] and not hooks[socket .. "CustomEvent"])
print("Late fabricator checks passed")

restart()
local saved = actor(1, 0, 0, "Electric", firstTags)
local partial = actor(2, 2000, 0)
local new = actor(3, 2100, 0)
frame.FabricationItemOrPattern = stockRecipe
markBuilt(new)
update({partial, new, saved})
assert(not partial.peer and not new.peer and not saved.peer and stock == 70)
saved.position.X = -9000
update({partial, new, saved})
assert(not partial.peer and not new.peer and not saved.peer and stock == 70)
restart()
local oldA, oldB = actor(700,0,0), actor(701,502,0)
local lookups = 0
local get = oldA.GetComponentByClass
function oldA:GetComponentByClass(...)
    lookups = lookups + 1
    return get(self,...)
end
update({oldA, oldB})
assert(lookups==0 and not oldA.peer)
markBuilt(oldB)
update({oldA, oldB})
assert(lookups>0 and oldA.peer==oldB and stock==64)
endSocket(oldB,0)
assert(stock==70)
restart()
local alpha, beta = actor(20,0,0), actor(21,1000,0)
local waiting, single, vacant = actor(22,0,0), actor(23,0,0), actor(24,0,0)
alpha.peer, beta.peer, waiting.savedPartner, single.peer = beta, alpha, true, vacant
local freeSlots = native.scan({alpha,beta,waiting,single,vacant}, function() error("no viable pair") end,
    function() error("no fresh partner") end, function() return 500 end)
assert(freeSlots[5])
for i=1,4 do assert(not freeSlots[i]) end
assert(stock == 70 and alpha.peer == beta and beta.peer == alpha and not vacant.peer)
print("Partner reservation and free socket checks passed")

-- Price comes from both ports once, even if a later dismantle happens at
-- another distance. A live, verified link requires no class enumeration.
restart()
local payer, mate = actor(811,0,0), actor(812,2050,0)
local portReads, enumerations = 0, 0
for _, endpoint in ipairs({payer, mate}) do
    function endpoint.VoyageModuleSocketView:K2_GetComponentLocation()
        portReads = portReads + 1
        return endpoint.position
    end
end
local findAll = FindAllOf
function FindAllOf(key)
    enumerations = enumerations + 1
    return findAll(key)
end
markBuilt(payer)
local free = scan({payer, mate})
assert(not next(free) and stock==49 and portReads==2)
mate.position.X = 4099
for _=1,3 do assert(not next(scan({payer, mate}))) end
hooks[endPlay][1](parameter(payer), parameter(0))
assert(stock==70 and receipt(mate)=="BWS3:settled" and enumerations==0 and portReads==2)
endSocket(mate,0)
assert(stock==70 and portReads==2)
-- The link can point at an unrelated actor by teardown time.
restart()
local a1, a2, wrong = actor(821,0,0), actor(822,1500,0), actor(823,2000,0)
markBuilt(a1)
scan({a1,a2})
assert(stock==55)
a1.peer=wrong
hooks[endPlay][1](parameter(a1), parameter(0))
assert(stock==70 and enumerations==1 and receipt(a2)=="BWS3:settled" and not receipt(wrong))
FindAllOf = findAll
print("Single charge and direct refund checks passed")

-- A settings edit changes new connections. The old price still belongs to
-- exactly one matching pair even when both actors have to be reloaded.
frame.FabricationItemOrPattern = stockRecipe
-- Include pre-release ranges above 200 m to exercise old receipts.
for _,meters in ipairs({5,50,100,160,200,250,500}) do
    restart()
    buildRange,stock=meters*100,meters
    local left,right=actor(901,0,0),actor(902,buildRange+1,0)
    markBuilt(left)
    scan({left,right})
    assert(not left.peer and stock==meters)
    right.position.X=buildRange
    scan({left,right})
    assert(left.peer==right and stock==0 and right.UnpairMargin==buildRange+99)
    local tags1,tags2=savedTags(left),savedTags(right)
    local count=removeCalls
    restart()
    buildRange=500
    left,right=actor(901,0,0,"Electric",tags1),actor(902,meters*100,0,"Electric",tags2)
    native.guard(left,buildRange)
    native.guard(right,buildRange)
    left.expectedRestore=math.min(50000,meters*100+24)
    right.expectedRestore=left.expectedRestore
    trackSocket(left)
    trackSocket(right)
    scan({left,right})
    assert(left.peer==right and removeCalls==count and left.UnpairMargin>=meters*100)
    native.guard(left,buildRange)
    assert(left.UnpairMargin>=meters*100)
    endSocket(right,0)
    endSocket(left,0)
    assert(stock==meters)
end
print("Configurable range, paid restoration and refund checks passed")
