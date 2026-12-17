local prefix = "[BalancedWirelessSockets] "
local quote = require("bws_quote")
local socketTypes, socketTypesByClass, socketTypesByItem = {}, {}, {}
local cableTypes = {
    {"Electric", "Electricity", "Electric", "Electric Cable"},
    {"Gas", "Gas", "Oxygen", "Gas Cable"},
    {"Water", "Water", "Water", "Water Cable"},
    {"Fuel", "Fuel", "Petrol", "Fuel Cable"},
    {"Data"},
}
local function itemPath(name)
    return "/Game/Data/Assets/Cable/" .. name .. "." .. name
end
for _, config in ipairs(cableTypes) do
    local kind, cableItem, cableBlueprint, englishName = table.unpack(config)
    local name = "BP_WallSocket_" .. kind
    local asset = "/Game/Blueprints/Modules/Utility/Wireless/" .. name
    local entry = {
        kind = kind,
        className = name .. "_C",
        classPath = asset .. "." .. name .. "_C",
        defaultPath = asset .. ".Default__" .. name .. "_C",
    }
    if cableItem then
        local cableName = "BP_ModuleCable_" .. cableBlueprint
        entry.cablePath = itemPath("DA_Cable_" .. cableItem)
        entry.cableClassName = cableName .. "_C"
        entry.cableClassFullName = "BlueprintGeneratedClass /Game/Blueprints/Cables/" .. cableName .. "." .. cableName .. "_C"
        entry.cableTextKey = "Cable_" .. kind .. "_Name"
        entry.englishCableName = englishName
    end
    socketTypesByItem["VoyageItem " .. itemPath("DA_Module_WallSocket_" .. kind)] = entry
    socketTypes[#socketTypes + 1] = entry
    socketTypesByClass["BlueprintGeneratedClass " .. entry.classPath] = entry
end
local native = require("bws_native")
local vanillaRange = 500
local targetRange = vanillaRange * 10
local reported = {}
local mapLoading = false
local worldGeneration = 0
local activeWorldAddress, queuedGeneration
local lifecycleReady = false

local function log(message)
    print(prefix .. message .. "\n")
end

local function logOnce(key, message)
    if not reported[key] then
        reported[key] = true
        log(message)
    end
end

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function activeWorld()
    return not mapLoading and activeWorldAddress or nil
end

local function isActiveWorld(world)
    return activeWorld() ~= nil and valid(world) and world:GetAddress() == activeWorldAddress
end

local function playerWorld()
    local controller = FindFirstOf("VoyagePlayerController")
    if valid(controller) and controller:IsLocalController() then
        local pawn = controller.Pawn
        if valid(pawn) then
            local world = pawn:GetWorld()
            local controllerWorld = controller:GetWorld()
            if valid(world) and valid(controllerWorld) and world:GetAddress() == controllerWorld:GetAddress() then
                return world
            end
        end
    end
end

local function socketType(socket)
    local class = valid(socket) and socket:GetClass()
    if class and valid(class) then
        return socketTypesByClass[class:GetFullName()]
    end
end

local function isDefault(socket, entry)
    return socket:GetFullName():match("^%S+ (.+)$") == entry.defaultPath
end

local function socketInstanceType(socket)
    local entry = socketType(socket)
    if entry and not isDefault(socket, entry) then
        return entry
    end
end

local function socketItemType(item)
    return valid(item) and socketTypesByItem[item:GetFullName()] or nil
end

local function paidSocketType(socket)
    local entry = socketInstanceType(socket)
    return entry and entry.cablePath and entry or nil
end

local function paidItemType(item)
    local entry = socketItemType(item)
    return entry and entry.cablePath and entry or nil
end

local function beginSocket(context)
    if not IsInGameThread() then return end
    local actor = context:get()
    if socketInstanceType(actor) then
        if not native.guard(actor, targetRange) then
            logOnce("guard", "Wall socket range fields unavailable")
        end
    end
end

local placementLoaded, placement = pcall(require, "bws_placement")
local paymentLoaded, payment = pcall(require, "bws_paid_build")
local registerPayment, paymentStatus, availableCable, trackSocket, resetPayment, scanSockets
if paymentLoaded then
    registerPayment, paymentStatus, availableCable, trackSocket, resetPayment, scanSockets =
        payment.new(socketInstanceType, socketItemType, targetRange, vanillaRange, log, activeWorld)
end
local registerPlacement, resetPlacement
if placementLoaded then
    registerPlacement, resetPlacement =
        placement.new(paidSocketType, paidItemType, targetRange, log, availableCable, activeWorld)
end

local function tryRegisterPayment()
    if registerPayment then
        local ok, reason = pcall(registerPayment)
        if not ok then
            logOnce("payment unavailable", "Could not initialize payment: " .. tostring(reason))
        end
    end
end

local function tryRegisterPlacement()
    if not registerPlacement then
        return
    end
    local ok, reason = pcall(registerPlacement)
    if not ok then
        logOnce("placement unavailable", "Could not observe placement text: " .. tostring(reason))
    end
end

local function sweep()
    tryRegisterPlacement()
    tryRegisterPayment()
    local world = playerWorld()
    activeWorldAddress = valid(world) and world:GetAddress() or nil
    if not activeWorldAddress or not lifecycleReady then return end

    for _, entry in ipairs(socketTypes) do
        -- GenerateLocation reads the class default for both preview checks.
        local default = StaticFindObject(entry.defaultPath)
        if valid(default) and type(default.Range) == "number" and default.Range ~= targetRange then
            default.Range = targetRange
        end
        local group = {}
        for _, socket in ipairs(FindAllOf(entry.className) or {}) do
            if socketInstanceType(socket) == entry and isActiveWorld(socket:GetWorld())
                and not socket:IsActorBeingDestroyed() and native.guard(socket, targetRange) then
                group[#group + 1] = socket
                if trackSocket and entry.cablePath then trackSocket(socket) end
            end
        end
        if scanSockets and #group > 1 then scanSockets(group) end
    end
end

local function scheduleSweep()
    if mapLoading or queuedGeneration == worldGeneration then
        return
    end
    local generation = worldGeneration
    queuedGeneration = generation
    local ok, reason = pcall(ExecuteInGameThread, function()
        if mapLoading or generation ~= worldGeneration then
            return
        end
        queuedGeneration = nil
        local ran, failure = pcall(sweep)
        if not ran then
            logOnce("sweep failed", "Could not initialize wall sockets: " .. tostring(failure))
        end
    end, EGameThreadMethod.EngineTick)
    if not ok then
        queuedGeneration = nil
        logOnce("sweep scheduling error", "Could not schedule wall socket initialization: " .. tostring(reason))
    end
end

if not placementLoaded then
    log("Could not load placement estimate: " .. tostring(placement))
end
if not paymentLoaded then
    log("Could not load paid construction: " .. tostring(payment))
end

local function poll()
    if not mapLoading then scheduleSweep() end
    ExecuteInGameThreadWithDelay(1000, poll)
end

if EngineTickAvailable and EGameThreadMethod and EGameThreadMethod.EngineTick and paymentLoaded and
    type(RegisterBeginPlayPreHook) == "function" and type(RegisterEndPlayPreHook) == "function"
    and type(ExecuteInGameThreadWithDelay) == "function" then
    RegisterBeginPlayPreHook(function(context)
        local ok, err = pcall(beginSocket, context)
        if not ok then logOnce("begin", "BeginPlay failed: " .. tostring(err)) end
    end)
    lifecycleReady = true
    RegisterLoadMapPreHook(function()
        mapLoading = true
        worldGeneration = worldGeneration + 1
        activeWorldAddress, queuedGeneration = nil, nil
        if resetPlacement then resetPlacement() end
        if resetPayment then
            resetPayment()
        end
    end)
    RegisterLoadMapPostHook(function()
        mapLoading = false
        scheduleSweep()
    end)

    -- Construction notifications may arrive before the actor has been initialized.
    for _, entry in ipairs(socketTypes) do
        NotifyOnNewObject(entry.classPath, scheduleSweep)
    end
    NotifyOnNewObject("/Script/Voyage.VoyageCharacter", scheduleSweep)
    if placementLoaded then
        NotifyOnNewObject(placement.classPath, scheduleSweep)
    end
    if paymentLoaded then
        NotifyOnNewObject(payment.siteClass, scheduleSweep)
    end
    poll()
else
    log("Requires payment module and UE4SS EngineTick, BeginPlay, EndPlay and delayed game thread callbacks")
end
if type(RegisterConsoleCommandHandler) == "function" then
    local ok, reason = pcall(function()
        quote.register(socketTypes, socketInstanceType, log)
        RegisterConsoleCommandHandler("bws_payment", function(_, _, output)
            local message = "Paid construction: " .. (paymentStatus and paymentStatus() or "unavailable")
            log(message)
            output:Log(message)
            return true
        end)
    end)
    if not ok then
        log("Could not register bws_quote: " .. tostring(reason))
    end
end
if lifecycleReady then log("0.5.0 initialized for native wall sockets") end
