local prefix = "[BalancedWirelessSockets] "
local socketTypes, socketTypesByClass, socketTypesByItem = {}, {}, {}
local cableTypes = {
    {"Electric", "Electricity", "Electric Cable"},
    {"Gas", "Gas", "Gas Cable"},
    {"Water", "Water", "Water Cable"},
    {"Fuel", "Fuel", "Fuel Cable"},
    {"Data"},
}
local function itemPath(name)
    return "/Game/Data/Assets/Cable/" .. name .. "." .. name
end
for _, config in ipairs(cableTypes) do
    local kind, cableItem, englishName = table.unpack(config)
    local name = "BP_WallSocket_" .. kind
    local asset = "/Game/Blueprints/Modules/Utility/Wireless/" .. name
    local entry = {
        kind = kind,
        className = name .. "_C",
        classPath = asset .. "." .. name .. "_C",
        defaultPath = asset .. ".Default__" .. name .. "_C",
    }
    if cableItem then
        entry.cablePath = itemPath("DA_Cable_" .. cableItem)
        entry.cableTextKey = "Cable_" .. kind .. "_Name"
        entry.englishCableName = englishName
    end
    socketTypesByItem["VoyageItem " .. itemPath("DA_Module_WallSocket_" .. kind)] = entry
    socketTypes[#socketTypes + 1] = entry
    socketTypesByClass["BlueprintGeneratedClass " .. entry.classPath] = entry
end
local native = require("bws_native")
local vanillaRange = 500
local version = "0.6.0"
local targetRange = 10000
local function getRange() return targetRange end
local reported = {}
local mapLoading = false
local worldGeneration = 0
local activeWorldAddress, queuedGeneration
local lifecycleReady = false
local controllerPath
local paths, previewPaths, pending = {}, {}, {}
local scheduleSweep, selectedItem
local retries, retryArmed = {}, false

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

local function objectPath(actor)
    return actor:GetFullName():match("^%S+ (.+)$")
end

local function localController()
    local controller = controllerPath and StaticFindObject(controllerPath)
    if not valid(controller) or not controller:IsLocalController() then
        controller = FindFirstOf("VoyagePlayerController")
        if not valid(controller) or not controller:IsLocalController() then return end
        controllerPath = objectPath(controller)
    end
    return controller
end

local function playerWorld()
    local controller = localController()
    if not controller then return end
    local pawn = controller.Pawn
    if valid(pawn) then
        local world = pawn:GetWorld()
        local controllerWorld = controller:GetWorld()
        if valid(world) and valid(controllerWorld) and world:GetAddress() == controllerWorld:GetAddress() then
            return world
        end
    end
    controllerPath = nil
end

local function socketType(socket)
    local class = valid(socket) and socket:GetClass()
    if class and valid(class) then
        return socketTypesByClass[class:GetFullName()]
    end
end

local function isDefault(socket, entry)
    return objectPath(socket) == entry.defaultPath
end

local function socketInstanceType(socket)
    local entry = socketType(socket)
    if entry and not isDefault(socket, entry) then
        return entry
    end
end

-- BeginPlay and EndPlay run for every actor. Resolve the native UClass
-- once on the game thread. IsA(path) would repeat the lookup per actor.
-- A positive match still needs the exact blueprint and CDO checks.
local wallClass
local function resolveWallClass()
    local base = StaticFindObject(native.class)
    if valid(base) and base:IsClass() then return base end
end

local function matchesWallClass(actor)
    return actor:IsA(wallClass)
end

local function lifecycleType(actor)
    if wallClass then
        if not valid(actor) then return end
        if valid(wallClass) then
            local ok, matches = pcall(matchesWallClass, actor)
            if ok and matches == false then return end
            if ok and matches == true then return socketInstanceType(actor) end
        end
        -- An incompatible binding must not skip the guard or a refund.
        wallClass = false
    end
    return socketInstanceType(actor)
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
    -- The blueprint for the preview may load after the world, even for Data.
    if entry ~= selectedItem then
        selectedItem = entry
        if entry then scheduleSweep(entry, "preview") end
    end
    return entry and entry.cablePath and entry or nil
end

local function beginSocket(context)
    if not IsInGameThread() then return end
    local actor = context:get()
    local entry = lifecycleType(actor)
    if entry then
        if not native.guard(actor, targetRange) then
            logOnce("guard", "Wall socket range fields unavailable")
        end
        -- A construction notification can precede both GetWorld and BeginPlay.
        scheduleSweep(entry, "begin")
    end
end

local placementLoaded, placement = pcall(require, "bws_placement")
local paymentLoaded, payment = pcall(require, "bws_paid_build")
local registerPayment, _, availableCable, trackSocket, resetPayment, scanSockets
if paymentLoaded then
    registerPayment, _, availableCable, trackSocket, resetPayment, scanSockets =
        payment.new(socketInstanceType, socketItemType, getRange, vanillaRange, log, activeWorld,
            function(entry, reason) scheduleSweep(entry, reason) end, localController, lifecycleType)
end
local registerPlacement, resetPlacement
if placementLoaded then
    registerPlacement, resetPlacement =
        placement.new(paidSocketType, paidItemType, getRange, log, availableCable, activeWorld,
            function(entry) return previewPaths[entry] end)
end

local function tryRegisterPayment()
    if registerPayment then
        local ok, reason = pcall(registerPayment)
        if ok and reason then registerPayment = nil end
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
    if ok and reason then registerPlacement = nil end
    if not ok then
        logOnce("placement unavailable", "Could not observe placement text: " .. tostring(reason))
    end
end

-- Only strings cross tick boundaries. A deferred pass must validate
-- the whole group again, including occupied one-way reservations.
local function refresh(entry, discover)
    local group, names = {}, {}
    local function collect(socket, name)
        if socketType(socket) ~= entry then return end
        name = name or objectPath(socket)
        if not name or name == entry.defaultPath or not isActiveWorld(socket:GetWorld())
            or socket:IsActorBeingDestroyed() then return end
        if not native.guard(socket, targetRange) then return end
        group[#group + 1] = socket
        names[#names + 1] = name
        if trackSocket and entry.cablePath then
            trackSocket(socket)
        end
    end
    if not discover then
        for _, name in ipairs(paths[entry]) do
            collect(StaticFindObject(name), name)
        end
        discover = #names ~= #paths[entry]
    end
    if discover then
        group, names = {}, {}
        local sockets = FindAllOf(entry.className)
        for _, socket in ipairs(sockets or {}) do collect(socket) end
    end
    paths[entry] = names
    local free = scanSockets and scanSockets(group)
    if not free then
        -- Hooks may not be ready during load. Keep the HUD fallback until
        -- we have a complete snapshot.
        previewPaths[entry] = nil
        return #group > 0
    end
    local candidates = {}
    for i, path in ipairs(names) do
        if free[i] then candidates[#candidates + 1] = path end
    end
    previewPaths[entry] = candidates
    return #candidates >= 2
end

-- One short retry chain for a whole burst of lifecycle events. No repeating
-- timer survives a settled world. Never let a delayed job enter another map.
local function retryLater(key, count)
    retries[key] = math.max(retries[key] or 0, count)
    if retryArmed then return end
    retryArmed = true
    local generation = worldGeneration
    ExecuteInGameThreadWithDelay(1000, function()
        if mapLoading or generation ~= worldGeneration then return end
        retryArmed = false
        local batch = retries
        retries = {}
        for target, remaining in pairs(batch) do
            if target ~= "player" or not activeWorldAddress then
                local entry = type(target) == "table" and target or nil
                scheduleSweep(entry, "retry")
                if remaining > 1 then retryLater(target, remaining - 1) end
            end
        end
    end)
end

local function sweep(work)
    if wallClass == nil then
        local ok, base = pcall(resolveWallClass)
        wallClass = ok and base or false
    end
    tryRegisterPlacement()
    tryRegisterPayment()
    local world = playerWorld()
    local previousWorld = activeWorldAddress
    activeWorldAddress = valid(world) and world:GetAddress() or nil
    if not activeWorldAddress or not lifecycleReady then
        if work.external or previousWorld then retryLater("player", 30) end
        return
    end
    local first = previousWorld ~= activeWorldAddress
    if (first or work.hooks) and (registerPayment or registerPlacement) then
        retryLater("hooks", 2)
    end
    for _, entry in ipairs(socketTypes) do
        local action = work[entry]
        local discover = first or work.all or not paths[entry] or action == "discover"
        if discover or (action == "refresh" and #paths[entry] > 0) then
            local unresolved = refresh(entry, discover)
            -- Persistent ids, partner references and mesh fields can be
            -- populated after BeginPlay. Retry only affected classes.
            if discover and (first or work.external) and unresolved then
                retryLater(entry, 2)
            elseif not unresolved then
                retries[entry] = nil
            end
        end
        -- Missing blueprint defaults are expensive to resolve. A first
        -- preview or construction notification can also arrive before
        -- there is a placed instance of this type.
        local needed = work.preview == entry or (discover and #paths[entry] > 0)
            or (work.settings and entry.configured)
        if needed or (work.spawned and work.spawned[entry]) then
            local default = StaticFindObject(entry.defaultPath)
            entry.configured = valid(default)
            if valid(default) and type(default.Range) == "number" and default.Range ~= targetRange then
                default.Range = targetRange
            end
        end
    end
end

scheduleSweep = function(entry, reason)
    if mapLoading then return end
    if reason ~= "retry" then pending.external = true end
    if reason == "rescan" then pending.all = true end
    if reason == "settings" then pending.settings = true end
    if reason == "hooks" then pending.hooks = true end
    if reason == "spawn" then
        pending.spawned = pending.spawned or {}
        pending.spawned[entry] = true
    end
    if reason == "preview" then
        pending.preview = entry
    elseif entry then
        local cached = reason == "retry"
        pending[entry] = cached and (pending[entry] or "refresh") or "discover"
    end
    if queuedGeneration == worldGeneration then return end
    local generation = worldGeneration
    queuedGeneration = generation
    local ok, reason = pcall(ExecuteInGameThread, function()
        if mapLoading or generation ~= worldGeneration then return end
        queuedGeneration = nil
        local work = pending
        pending = {}
        local ran, failure = pcall(sweep, work)
        if not ran then
            paths, previewPaths = {}, {}
            logOnce("sweep failed", "Could not initialize wall sockets: " .. tostring(failure))
            if work.external then retryLater("hooks", 2) end
        end
    end, EGameThreadMethod.EngineTick)
    if not ok then
        queuedGeneration = nil
        logOnce("sweep scheduling error", "Could not schedule wall socket initialization: " .. tostring(reason))
    end
end

if ModRef then
    local ok, err = pcall(function()
        local settings = require("bws_settings")
        local root = assert(debug.getinfo(1, "S").source:gsub("\\", "/"):match("^@(.*)/Scripts/[^/]+%.lua$"))
        local close = settings.start(root, version, function(meters)
            local previous = targetRange
            targetRange = meters * 100
            log(("New connection range: %d m"):format(meters))
            -- A menu edit must not retry an old purchase.
            if lifecycleReady and previous ~= targetRange then scheduleSweep(nil, "settings") end
        end, log)
        ModRef.OnUnload = function()
            if close then close() end
            if resetPlacement and IsInGameThread() then resetPlacement() end
        end
    end)
    if not ok then log("Settings unavailable: " .. tostring(err)) end
end

if not placementLoaded then log("Could not load placement estimate: " .. tostring(placement)) end
if not paymentLoaded then log("Could not load paid construction: " .. tostring(payment)) end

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
        wallClass = nil
        for _, entry in ipairs(socketTypes) do entry.configured = nil end
        worldGeneration = worldGeneration + 1
        activeWorldAddress, queuedGeneration = nil, nil
        controllerPath, paths, previewPaths, pending = nil, {}, {}, {}
        selectedItem, retries, retryArmed = nil, {}, false
        if resetPlacement then resetPlacement() end
        if resetPayment then
            resetPayment()
        end
    end)
    RegisterLoadMapPostHook(function()
        mapLoading = false
        scheduleSweep(nil, "map")
    end)

    -- Construction notifications may arrive before the actor has been initialized.
    for _, entry in ipairs(socketTypes) do
        NotifyOnNewObject(entry.classPath, function() scheduleSweep(entry, "spawn") end)
    end
    local function retry() scheduleSweep(nil, "hooks") end
    NotifyOnNewObject("/Script/Voyage.VoyageCharacter", retry)
    if placementLoaded then
        NotifyOnNewObject(placement.classPath, retry)
    end
    if paymentLoaded then
        NotifyOnNewObject(payment.siteClass, retry)
    end
    scheduleSweep(nil, "startup")
else
    log("Requires payment module and UE4SS EngineTick, BeginPlay, EndPlay and delayed game thread callbacks")
end
if type(RegisterConsoleCommandHandler) == "function" then
    local ok, reason = pcall(function()
        RegisterConsoleCommandHandler("bws_rescan", function(_, _, output)
            scheduleSweep(nil, "rescan")
            output:Log(activeWorld() and "Queued a wall socket rescan." or "Checking for a loaded world.")
            return true
        end)
    end)
    if not ok then
        log("Could not register bws_rescan: " .. tostring(reason))
    end
end
if lifecycleReady then log(version .. " initialized for native wall sockets") end
