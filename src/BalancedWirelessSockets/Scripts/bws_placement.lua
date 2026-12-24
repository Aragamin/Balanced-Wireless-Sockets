local quote = require("bws_quote")
local card = require("bws_card")
local locale = require("bws_locale")
local preview = require("bws_preview")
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
    local value = type(text) == "string" and text or text and text:ToString()
    if type(value) == "string" and value:find("%S") and value ~= "<MISSING STRING TABLE ENTRY>" then
        return value
    end
end

local function cableDisplayName(entry, textLibrary, cable, strings)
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
    return strings[entry.kind] or entry.englishCableName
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

function placement.findPlan(transform, surface, world, entry, socketType, range, paths)
    if not valid(world) or not valid(surface) then return end
    local position = transform.Translation
    local worldAddress = world:GetAddress()
    local partner, lineTarget
    -- The HUD gets only candidate paths from the last lifecycle event.
    -- Confirmation omits paths and checks the full, current group.
    for _, candidate in ipairs(paths or FindAllOf(entry.className) or {}) do
        local socket = candidate
        if paths then socket = StaticFindObject(candidate) end
        if socketType(socket) == entry then
            local world = socket:GetWorld()
            if valid(world) and world:GetAddress() == worldAddress then
                local origin = socket:K2_GetActorLocation()
                local actorDistance = quote.distance(position, origin)
                if actorDistance and actorDistance > 10 and actorDistance <= range and
                    not socket:IsActorBeingDestroyed() and
                    isUnpaired(socket) and socket:IsValidSurfacePairing(surface) then
                    if partner then return end
                    partner = socket
                    if actorDistance > 500 and entry.defaultPath and entry.cablePath then
                        lineTarget = {X = origin.X, Y = origin.Y, Z = origin.Z}
                    end
                end
            end
        end
    end
    if not partner then return end
    local endpoint = partner.VoyageModuleSocketView
    if not valid(endpoint) then return end
    local mathLibrary = StaticFindObject("/Script/Engine.Default__KismetMathLibrary")
    if not valid(mathLibrary) then return end
    local port = mathLibrary:TransformLocation(transform, {X = 0, Y = 0, Z = 12})
    local separation = quote.distance(port, endpoint:K2_GetComponentLocation())
    if separation then return {partner = partner, count = quote.estimate(separation), lineTarget = lineTarget} end
end

function placement.new(socketType, socketItemType, range, log, availableCable, activeWorld, previewPaths)
    local getRange = type(range) == "function" and range or function() return range end
    local registered, disabled = false, false
    local show, hide, resetCard = card.new(log)
    local cached, colorUnavailable
    local originalColors = {}

    local function paintShortage(label, shortage)
        if colorUnavailable or (not shortage and not next(originalColors)) then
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
        preview.clear()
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
        local paths = previewPaths and previewPaths(entry)
        if paths and #paths == 0 then return clear(label) end
        local world, surface = component:GetWorld(), component.AttachToComponent
        if not valid(world) or world:GetAddress() ~= activeWorld() or not valid(surface) then
            return clear(label)
        end

        local clock = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        if not valid(clock) then return clear(label) end
        local now = clock:GetRealTimeSeconds(component)
        local transform
        local worldAddress = world:GetAddress()
        local surfaceAddress = surface:GetAddress()
        local componentAddress = component:GetAddress()
        local limit = getRange()
        if cached and cached.range == limit and cached.paths == paths and cached.entry == entry and cached.world == worldAddress and cached.surface == surfaceAddress and
            cached.component == componentAddress and now >= cached.checked then
            local elapsed = now - cached.time
            if elapsed >= cacheDuration then
                cached = nil
            elseif now - cached.checked >= refreshInterval then
                -- Sample motion independently of the lifetime of the quote.
                -- Always measure from the quoted position so small moves add up.
                cached.checked = now
                transform = component:K2_GetComponentToWorld()
                local moved = quote.distance(cached.position, transform.Translation)
                if not moved or moved > maxPositionChange then cached = nil end
            end
        else
            cached = nil
        end
        if not cached then
            transform = transform or component:K2_GetComponentToWorld()
            local position = transform.Translation
            local plan = placement.findPlan(transform, surface, world, entry, socketType, limit, paths)
            cached = {
                range = limit,
                paths = paths,
                entry = entry,
                world = worldAddress,
                surface = surfaceAddress,
                component = componentAddress,
                time = now,
                checked = now,
                position = {X = position.X, Y = position.Y, Z = position.Z},
                count = plan and plan.count,
                lineTarget = plan and plan.lineTarget,
            }
        end
        preview.show(component, entry, cached, log)
        if cached.count then
            local cable, textLibrary
            if not cached.textTime or now - cached.textTime >= refreshInterval then
                cable = StaticFindObject(entry.cablePath)
                local ok, stock = false, nil
                if availableCable then
                    ok, stock = pcall(availableCable, world, entry, cable)
                end
                if not ok or type(stock) ~= "number" then stock = nil end
                cached.shortage = stock ~= nil and stock < cached.count
                textLibrary = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
                local strings = locale.current()
                cached.name = cableDisplayName(entry, textLibrary, cable, strings)
                cached.price = "≈ " .. displayCount(cached.count, textLibrary)
                cached.stock = card.stock(stock, cached.count, function(n) return displayCount(n, textLibrary) end, strings)
                cached.available, cached.line, cached.textTime = stock, nil, now
            end
            if show(widget, entry.cablePath, cached.textTime, cached.name, cached.price, cached.stock, cached.shortage, cable) then
                paintShortage(label, false)
                return
            end
            -- Only the compact fallback needs the stock item name and combined line.
            hide()
            local original = displayText(item.Name)
            if original then
                if not cached.line then
                    local price = cached.price
                    if cached.shortage then
                        textLibrary = textLibrary or StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
                        price = displayCount(cached.available, textLibrary) .. " / " .. price
                    end
                    cached.line = cached.name .. " " .. quantityStart .. price .. quantityEnd
                end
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
        preview.reset()
        cached, originalColors = nil, {}
        resetCard()
    end

    return function()
        if registered or disabled then return true end
        if not valid(StaticFindObject(builderTick)) then return end
        RegisterHook(builderTick, function(context)
            if not disabled and IsInGameThread() and activeWorld() then
                local ok, reason = pcall(appendEstimate, context:get())
                if not ok then
                    preview.clear()
                    pcall(hide)
                    disabled = true
                    log("Placement estimate unavailable: " .. tostring(reason))
                end
            end
        end)
        registered = true
        return true
    end, reset
end

return placement
