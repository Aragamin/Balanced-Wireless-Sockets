local quote = require("bws_quote")
local card = require("bws_card")
local placement = {}

local builderClass = "/Game/UI/Game/HUD/DynamicLayers/Elements/BP_Builder_DL.BP_Builder_DL_C"
placement.classPath = builderClass
local builderTick = builderClass .. ":Tick"
local cacheDuration = 0.25
local maxPositionChange = 25
local refreshInterval = 0.1
local shortageColor = {SpecifiedColor = {R = 1, G = 0.12, B = 0.12, A = 1}, ColorUseRule = 0}
local cableStringTable = "/Game/LocalizationStringTables/ST_Cables.ST_Cables"
-- Preserve the available / required order in right-to-left text.
local quantityStart, quantityEnd = utf8.char(0x2066), utf8.char(0x2069)

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function displayText(text)
    local value = text and text:ToString()
    if type(value) == "string" and value:find("%S") and value ~= "<MISSING STRING TABLE ENTRY>" then
        return value
    end
end

local function cableDisplayName(entry, textLibrary)
    local cable = StaticFindObject(entry.cablePath)
    if valid(cable) then
        local ok, name = pcall(function() return displayText(cable.Name) end)
        if ok and name then
            return name
        end
    end
    local tables = StaticFindObject("/Script/Engine.Default__KismetStringTableLibrary")
    if valid(tables) and valid(textLibrary) then
        local ok, name = pcall(function()
            local id = FName(cableStringTable, EFindName.FNAME_Find)
            -- A registered entry can be read without loading assets in the HUD hook.
            if tables:IsRegisteredTableEntry(id, entry.cableTextKey) then
                return displayText(textLibrary:TextFromStringTable(id, entry.cableTextKey))
            end
        end)
        if ok and name then
            return name
        end
    end
    return entry.englishCableName
end

local function displayCount(amount, textLibrary)
    if valid(textLibrary) then
        local ok, localized = pcall(function()
            return displayText(textLibrary:Conv_IntToText(amount, false, false, 1, 10))
        end)
        if ok and localized then
            return localized
        end
    end
    return ("%d"):format(amount)
end

local function isUnpaired(socket)
    local link = socket.PairedModule
    if not link or valid(link:GetWeakPtr():Get()) then
        return false
    end
    return link:GetObjectID():GetAssetPathName():ToString() == "None"
end

function placement.findPlan(transform, surface, world, entry, socketType, range)
    local mathLibrary = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
    if not valid(mathLibrary) or not valid(world) or not valid(surface) then
        return nil
    end

    local position = transform.Translation
    local port = mathLibrary:TransformLocation(transform, {X = 0, Y = 0, Z = 12})
    local worldAddress = world:GetAddress()
    local plan
    for _, socket in ipairs(FindAllOf(entry.className) or {}) do
        if socketType(socket) == entry then
            local world = socket:GetWorld()
            if valid(world) and world:GetAddress() == worldAddress then
                local actorDistance = quote.distance(position, socket:K2_GetActorLocation())
                if actorDistance and actorDistance > 10 and actorDistance <= range and
                    not socket:IsActorBeingDestroyed() and
                    isUnpaired(socket) and socket:IsValidSurfacePairing(surface) then
                    local endpoint = socket.VoyageModuleSocketView
                    if plan or not valid(endpoint) then
                        return nil
                    end
                    local separation = quote.distance(port, endpoint:K2_GetComponentLocation())
                    if not separation then
                        return nil
                    end
                    plan = {partner = socket, count = quote.estimate(separation)}
                end
            end
        end
    end
    return plan
end

function placement.new(socketType, socketItemType, range, log, availableCable, activeWorld)
    local registered, disabled = false, false
    local show, hide, resetCard = card.new(log)
    local cached, colorUnavailable
    local originalColors = {}

    local function paintShortage(label, shortage)
        if colorUnavailable then
            return
        end
        local address = label:GetAddress()
        local original = originalColors[address]
        if shortage == (original ~= nil) then
            return
        end
        local ok, err = pcall(function()
            if shortage then
                local style = label.ColorAndOpacity
                local color = style.SpecifiedColor
                local initial = {
                    SpecifiedColor = {R = color.R, G = color.G, B = color.B, A = color.A},
                    ColorUseRule = style.ColorUseRule,
                }
                label:SetColorAndOpacity(shortageColor)
                originalColors[address] = initial
            else
                label:SetColorAndOpacity(original)
                originalColors[address] = nil
            end
        end)
        if not ok then
            colorUnavailable = true
            log("Cable shortage color unavailable: " .. tostring(err))
        end
    end

    local function clear(label)
        cached = nil
        hide()
        if valid(label) then paintShortage(label, false) end
    end

    local function appendEstimate(widget)
        local label = widget.ItemNameBox
        if not valid(label) then return clear() end
        local component = widget["As BP Fabrication Placement Component"]
        if not valid(component) then return clear(label) end
        local item = component.CurrentItem
        local entry = socketItemType(item)
        if not entry or not component.CanPlace or valid(component.SourceActor) then
            return clear(label)
        end
        local world, surface = component:GetWorld(), component.AttachToComponent
        if not valid(world) or world:GetAddress() ~= activeWorld() or not valid(surface) then
            return clear(label)
        end

        local clock = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        if not valid(clock) then return clear(label) end
        local now = clock:GetRealTimeSeconds(component)
        local transform = component:K2_GetComponentToWorld()
        local position = transform.Translation
        local worldAddress = world:GetAddress()
        local surfaceAddress = surface:GetAddress()
        local componentAddress = component:GetAddress()
        if cached and cached.entry == entry and cached.world == worldAddress and cached.surface == surfaceAddress and
            cached.component == componentAddress and now >= cached.time then
            local elapsed = now - cached.time
            local moved = quote.distance(cached.position, position)
            if elapsed >= cacheDuration or (elapsed >= refreshInterval and (not moved or moved > maxPositionChange)) then
                cached = nil
            end
        else
            cached = nil
        end
        if not cached then
            local plan = placement.findPlan(transform, surface, world, entry, socketType, range)
            cached = {
                entry = entry,
                world = worldAddress,
                surface = surfaceAddress,
                component = componentAddress,
                time = now,
                position = {X = position.X, Y = position.Y, Z = position.Z},
                count = plan and plan.count,
            }
        end
        if cached.count then
            local original = displayText(item.Name)
            if original then
                if not cached.textTime or now - cached.textTime >= refreshInterval then
                    local ok, stock = false, nil
                    if availableCable then
                        ok, stock = pcall(availableCable, world, entry)
                    end
                    if not ok or type(stock) ~= "number" then stock = nil end
                    cached.shortage = stock ~= nil and stock < cached.count
                    local textLibrary = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
                    local name = cableDisplayName(entry, textLibrary)
                    local price = "≈ " .. displayCount(cached.count, textLibrary)
                    cached.name, cached.price = name, price
                    cached.stock = card.stock(stock, cached.count, function(n) return displayCount(n, textLibrary) end)
                    if cached.shortage then
                        price = displayCount(stock, textLibrary) .. " / " .. price
                    end
                    cached.line = name .. " " .. quantityStart .. price .. quantityEnd
                    cached.textTime = now
                end
                if show(widget, entry.cablePath, cached.textTime, cached.name, cached.price, cached.stock, cached.shortage) then
                    paintShortage(label, false)
                    return
                end
                -- Retain the tested text-only preview on older HUD layouts.
                hide()
                local labelText = original .. "\n" .. cached.line
                if cached.labelText ~= labelText then
                    cached.labelText = labelText
                    cached.label = FText(labelText)
                end
                label:SetText(cached.label)
                paintShortage(label, cached.shortage)
                return
            end
        end
        hide()
        paintShortage(label, false)
    end

    local function reset()
        cached, originalColors = nil, {}
        resetCard()
    end

    return function()
        if registered or disabled or not valid(StaticFindObject(builderTick)) then
            return
        end
        RegisterHook(builderTick, function(context)
            if not disabled and IsInGameThread() and activeWorld() then
                local ok, reason = pcall(appendEstimate, context:get())
                if not ok then
                    pcall(hide)
                    disabled = true
                    log("Placement estimate unavailable: " .. tostring(reason))
                end
            end
        end)
        registered = true
    end, reset
end

return placement
