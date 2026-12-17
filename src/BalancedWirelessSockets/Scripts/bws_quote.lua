local economy = require("bws_economy")
local quote = {}

local unitsPerCable = 100
local inspectionRadius = 250

local function valid(object)
    return object ~= nil and object:IsValid()
end

function quote.distance(left, right)
    local dx, dy, dz = left.X - right.X, left.Y - right.Y, left.Z - right.Z
    local value = math.sqrt(dx * dx + dy * dy + dz * dz)
    if value == value and value < math.huge then
        return value
    end
end

quote.estimate = economy.cableCount

function quote.hasPartnerReference(socket)
    local link = socket.PairedModule
    if link then
        local asset = link:GetObjectID():GetAssetPathName():ToString()
        return asset ~= "" and asset ~= "None"
    end
end

local function inWorld(object, worldAddress)
    local world = object:GetWorld()
    return valid(world) and world:GetAddress() == worldAddress
end

function quote.linkedSocket(socket)
    local soft = socket.PairedModule
    if not soft then
        return nil
    end
    local component = soft:GetWeakPtr():Get()
    if not valid(component) then
        local id = soft:GetObjectID()
        local asset = id:GetAssetPathName():ToString()
        local subPath = id:GetSubPathString():ToString()
        if asset == "" or asset == "None" or subPath == "" then
            return nil
        end
        component = StaticFindObject(asset .. ":" .. subPath)
    end
    if valid(component) then
        return component:GetOwner()
    end
end

local function nearestSocket(pawn, worldAddress, types, socketType)
    local position = pawn:K2_GetActorLocation()
    local nearest, nearestDistance = nil, inspectionRadius
    for _, entry in ipairs(types) do
        for _, socket in ipairs(FindAllOf(entry.className) or {}) do
            if socketType(socket) == entry and not socket:GetFullName():find(".Default__", 1, true) and
                inWorld(socket, worldAddress) then
                local separation = quote.distance(position, socket:K2_GetActorLocation())
                if separation and separation < nearestDistance then
                    nearest, nearestDistance = socket, separation
                end
            end
        end
    end
    return nearest
end

local function wirelessQuote(nearest, entry, worldAddress, socketType)
    local partner = quote.linkedSocket(nearest)
    if socketType(partner) ~= entry or not inWorld(partner, worldAddress) then
        return "No loaded " .. entry.kind:lower() .. " partner for " .. nearest:GetFullName()
    end
    local backlink = quote.linkedSocket(partner)
    if not valid(backlink) or backlink:GetAddress() ~= nearest:GetAddress() then
        return "The selected sockets do not have reciprocal pair references."
    end

    local source, target = nearest.VoyageModuleSocketView, partner.VoyageModuleSocketView
    if not valid(source) or not valid(target) then
        return "A socket view component is unavailable."
    end
    local separation = quote.distance(source:K2_GetComponentLocation(), target:K2_GetComponentLocation())
    if not separation then
        return "The two socket positions could not be measured."
    end
    return ("Estimate: %d %s cable item(s); socket-view separation %.3f world units (%.3f m at UE scale). " ..
        "Basis: 1 item per metre. Pair: %s <-> %s"):format(
        quote.estimate(separation), entry.kind:lower(), separation, separation / unitsPerCable,
        nearest:GetFullName(), partner:GetFullName())
end

local function socketStatus(socket, entry, worldAddress, socketType)
    local default = StaticFindObject(entry.defaultPath)
    local defaultRange = valid(default) and tostring(default.Range) or "unavailable"
    local partner = quote.linkedSocket(socket)
    local pairStatus = "no loaded " .. entry.kind:lower() .. " partner"
    if socketType(partner) == entry and inWorld(partner, worldAddress) then
        local backlink = quote.linkedSocket(partner)
        if valid(backlink) and backlink:GetAddress() == socket:GetAddress() then
            pairStatus = "paired with " .. partner:GetFullName()
        else
            pairStatus = "partner has no reciprocal reference"
        end
    end
    if not valid(partner) and quote.hasPartnerReference(socket) then
        pairStatus = "saved partner not loaded"
    end
    return ("Socket status: build range=%s cm, disconnect beyond %s cm, %s. Socket: %s"):format(
        defaultRange, tostring(socket.Range + socket.UnpairMargin), pairStatus, socket:GetFullName())
end

local function ordinaryCableQuote(pawn, worldAddress, types)
    local position = pawn:K2_GetActorLocation()
    local nearest, nearestDistance, endpointDistance = nil, inspectionRadius, nil
    for _, entry in ipairs(types) do
        for _, cable in ipairs(FindAllOf(entry.cableClassName) or {}) do
            if valid(cable) and inWorld(cable, worldAddress) then
                local class = cable:GetClass()
                local left, right = cable.CachedSocketA, cable.CachedSocketB
                if valid(class) and class:GetFullName() == entry.cableClassFullName and
                    valid(left) and valid(right) and cable:IsConnected() then
                    local a, b = left:K2_GetComponentLocation(), right:K2_GetComponentLocation()
                    local leftDistance, rightDistance = quote.distance(position, a), quote.distance(position, b)
                    if leftDistance and rightDistance and math.min(leftDistance, rightDistance) < nearestDistance then
                        nearest, nearestDistance = cable, math.min(leftDistance, rightDistance)
                        endpointDistance = quote.distance(a, b)
                    end
                end
            end
        end
    end
    if not nearest or not endpointDistance then
        return "Stand next to either end of a connected ordinary cable."
    end
    local item = nearest.CableItem
    return ("Cable observation: ItemsConsumed=%s, GetCableLength=%s, endpoint separation=%.3f world units, " ..
        "straight estimate=%d item(s), asset=%s. Cable: %s"):format(
        tostring(nearest.ItemsConsumed), tostring(nearest:GetCableLength()), endpointDistance,
        quote.estimate(endpointDistance), valid(item) and item:GetFullName() or "<unavailable>",
        nearest:GetFullName())
end

-- An explicit, read-only survey. Never infer a broken link from a soft
-- reference whose component is still streamed out.
function quote.audit(types, socketType, worldAddress)
    local links, total, waiting, free, paired, oneWay = {}, 0, 0, 0, 0, 0
    for _, entry in ipairs(types) do
        for _, actor in ipairs(FindAllOf(entry.className) or {}) do
            if socketType(actor) == entry and inWorld(actor, worldAddress) and not actor:IsActorBeingDestroyed() then
                total = total + 1
                if quote.hasPartnerReference(actor) == false then
                    free = free + 1
                else
                    local peer = quote.linkedSocket(actor)
                    if socketType(peer) == entry and inWorld(peer, worldAddress) then
                        links[actor:GetAddress()] = peer:GetAddress()
                    else
                        waiting = waiting + 1
                    end
                end
            end
        end
    end
    for a, b in pairs(links) do
        if a ~= b and links[b] == a then paired = paired + 1 else oneWay = oneWay + 1 end
    end
    return ("Loaded sockets=%d, reciprocal pairs=%d, unresolved=%d, one-way=%d, free=%d"):format(
        total, paired // 2, waiting, oneWay, free)
end

function quote.register(types, socketType, log)
    local paidTypes = {}
    for _, entry in ipairs(types) do
        if entry.cablePath then
            paidTypes[#paidTypes + 1] = entry
        end
    end
    RegisterConsoleCommandHandler("bws_quote", function(_, parameters, output)
        local message
        local mode = parameters[1]
        if #parameters > 1 or (mode and mode ~= "cable" and mode ~= "status" and mode ~= "links") then
            message = "Usage: bws_quote [status|cable|links]"
        elseif not IsInGameThread() then
            message = "Run bws_quote from the in-game console."
        else
            local ok, result = pcall(function()
                local controller = FindFirstOf("VoyagePlayerController")
                local pawn = valid(controller) and controller.Pawn or nil
                local world = valid(pawn) and pawn:GetWorld() or nil
                if not valid(world) then
                    return "Load the test world first."
                end
                local worldAddress = world:GetAddress()
                if mode == "links" then return quote.audit(types, socketType, worldAddress) end
                if mode == "cable" then
                    return ordinaryCableQuote(pawn, worldAddress, paidTypes)
                end
                local socket = nearestSocket(pawn, worldAddress, mode == "status" and types or paidTypes, socketType)
                if not socket then
                    return "Stand next to a wall socket (within 250 world units)."
                end
                local entry = socketType(socket)
                if mode == "status" then
                    return socketStatus(socket, entry, worldAddress, socketType)
                end
                return wirelessQuote(socket, entry, worldAddress, socketType)
            end)
            message = ok and result or "Could not read cable measurements: " .. tostring(result)
        end
        log(message)
        output:Log(message)
        return true
    end)
end

return quote
