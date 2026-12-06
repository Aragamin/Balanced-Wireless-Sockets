local economy = require("bws_economy")
local placement = require("bws_placement")
local quote = require("bws_quote")

local paidBuild = {}
local site = "/Game/Blueprints/Fabrication/BP_Location_Fabricator.BP_Location_Fabricator_C"
local placeItem = "/Script/Voyage.VoyageLocationFabricatorPlacementComponent:PlaceItem"
local destroyedReason = 0
local inventoryClass = "/Script/Voyage.VoyageBaseInventoryComponent:"
local inventoryLibrary = "/Script/Voyage.Default__VoyageBlueprintLibrary"
local componentClass = "/Script/Voyage.VoyagePersistentActorComponent"
local clearedReceipt = "BWS3:settled"
local receiptTagPrefix = "BalancedWirelessSockets:"
paidBuild.siteClass = site

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function inventoryFor(controller, world)
    if not valid(controller) or not controller:IsLocalController() then
        return nil
    end
    local pawn = controller.Pawn
    local library = StaticFindObject(inventoryLibrary)
    if valid(pawn) and same(pawn:GetWorld(), world) and valid(library) then
        local inventory = library:GetPlayerInventoryFromPawn(pawn)
        if valid(inventory) then
            return inventory
        end
    end
end

local function socketComponent(actor)
    local class = StaticFindObject(componentClass)
    if valid(class) then
        return actor:GetComponentByClass(class)
    end
end

local function persistentId(component)
    local id = valid(component) and component.PersistentUniqueId
    if math.type(id) == "integer" and id ~= 0 then
        return tostring(id)
    end
end

local function tagReceipt(tag)
    local name = tag:ToString()
    if name:sub(1, #receiptTagPrefix):lower() == receiptTagPrefix:lower() then
        local payload = name:sub(#receiptTagPrefix + 1)
        if payload:sub(1, 5):upper() == "BWS3:" then
            return "BWS3:" .. payload:sub(6):lower()
        end
    end
end

local function readReceipt(actor)
    local tags = actor.Tags
    local payload, indices = nil, {}
    for index = 1, tags:GetArrayNum() do
        local value = tagReceipt(tags[index])
        if value then
            if payload and payload ~= value then
                return nil, nil
            end
            payload = value
            indices[#indices + 1] = index
        end
    end
    return payload, indices
end

local function writeReceipt(actor, payload)
    if not valid(actor) or not payload then
        return false
    end
    local ok, written = pcall(function()
        local _, indices = readReceipt(actor)
        if not indices then
            return false
        end
        local name = FName(receiptTagPrefix .. payload, EFindName.FNAME_Add)
        local tags = actor.Tags
        if #indices == 0 then
            tags[tags:GetArrayNum() + 1] = name
        else
            for _, index in ipairs(indices) do
                tags[index] = name
            end
        end
        return readReceipt(actor) == payload
    end)
    return ok and written or false
end

local function giveCable(inventory, item, count)
    if count <= 0 or not valid(inventory) or not valid(item) then
        return 0
    end
    local before = inventory:GetNumItems(item)
    -- Inventory callbacks can run synchronously. Measure the accepted quantity
    -- independently of the return convention of AddItem.
    pcall(function()
        inventory:AddItem(item, {ItemCount = count, Timestamp = 0, Flags = 0}, true, true)
    end)
    return math.max(0, math.min(count, inventory:GetNumItems(item) - before))
end

function paidBuild.new(baseSocketPath, socketType, socketItemType, range, vanillaRange, log, activeWorld)
    local socket = baseSocketPath .. ":"
    local ledger = economy.newLedger()
    local fresh, read, attempts, paidActors = {}, {}, {}, {}
    local registered = false
    local status = "waiting for wall socket functions"

    local function socketId(actor)
        if socketType(actor) then
            return persistentId(socketComponent(actor))
        end
    end

    local function rememberPaidActor(actor, id, entry)
        if ledger:hasRecord(id) then
            local world = actor:GetWorld()
            if valid(world) then
                paidActors[actor:GetAddress()] = {id = id, world = world:GetAddress(), type = entry}
            end
        end
    end

    local function restore(actor, savedPayload)
        local entry = socketType(actor)
        if not entry or not entry.cablePath then
            return nil
        end
        local component = socketComponent(actor)
        local id = persistentId(component)
        if not id then
            return nil, false
        end
        if not read[id] then
            local payload = savedPayload
            if not payload then
                local ok, stored, indices = pcall(readReceipt, actor)
                if not ok or not indices then
                    return id, false
                end
                payload = stored
            end
            if payload then
                if payload ~= clearedReceipt and not ledger:restore(id, payload) then
                    return id, false
                end
                read[id] = true
            end
        end
        rememberPaidActor(actor, id, entry)
        return id, true
    end

    local function trackSocket(actor)
        -- Only resolve a persistence component for a socket that has a receipt.
        if not paidActors[actor:GetAddress()] then
            local ok, payload = pcall(readReceipt, actor)
            if ok and payload and payload ~= clearedReceipt then
                restore(actor, payload)
            end
        end
    end

    local function inActiveWorld(object)
        local world = valid(object) and object:GetWorld()
        return valid(world or nil) and world:GetAddress() == activeWorld()
    end

    local function compensate(tx, owner, amount)
        local outstanding = amount - giveCable(tx.inventory, tx.cable, amount)
        if outstanding > 0 and ledger:recordBuild(tx.owner, tx.partner, outstanding) then
            if not writeReceipt(owner, ledger:save(tx.owner)) then
                log("Could not save an outstanding socket cable refund")
            end
            read[tx.owner] = true
            rememberPaidActor(owner, tx.owner, tx.type)
        end
    end

    local function checkPlacement(context, item, transform, surface)
        local entry = socketItemType(item:get())
        if not entry or not entry.cablePath then
            return
        end
        local cursor = context:get()
        if not inActiveWorld(cursor) or valid(cursor.SourceActor) then
            return
        end
        local world = cursor:GetWorld()
        local plan = placement.findPlan(transform:get(), surface:get(), world, entry, socketType, range)
        if not plan or not plan.count or plan.count < 1 then
            return
        end
        local inventory = inventoryFor(FindFirstOf("VoyagePlayerController"), world)
        local cable = StaticFindObject(entry.cablePath)
        if valid(inventory) and (not valid(cable) or inventory:GetNumItems(cable) < plan.count) then
            -- The native implementation exits before the factory call when Item is null.
            item:set(nil)
            log(("%s socket needs %d cable(s) in the player inventory"):format(entry.kind, plan.count))
        end
    end

    local function markBuilt(context, child)
        local actor = child:get()
        local entry = socketType(actor)
        if not entry or not inActiveWorld(actor) then
            return
        end
        local frame = context:get()
        local recipe = valid(frame) and frame.FabricationItemOrPattern
        if valid(recipe or nil) and socketItemType(recipe) == entry then
            local id = socketId(actor)
            fresh[actor:GetAddress()] = id or false
            if id then
                read[id] = true
            end
        end
    end

    local function checkPair(context, other, ok)
        if ok:get() ~= true then
            return
        end
        local first, second = context:get(), other:get()
        local entry = socketType(first)
        if not entry or not valid(second) then
            return
        end
        local distance = first:GetDistanceTo(second)
        if type(distance) ~= "number" or distance > range or quote.hasPartnerReference(first) == true then
            ok:set(false)
            return
        end
        local firstAddress, secondAddress = first:GetAddress(), second:GetAddress()
        if socketType(second) ~= entry or not activeWorld() or
            (fresh[firstAddress] == nil and fresh[secondAddress] == nil) or
            not inActiveWorld(first) or not inActiveWorld(second) then
            if distance > vanillaRange then
                ok:set(false)
            end
            return
        end
        local firstId, secondId = socketId(first), socketId(second)
        local firstNew = fresh[firstAddress] ~= nil and (fresh[firstAddress] == firstId or fresh[firstAddress] == false)
        local secondNew = fresh[secondAddress] ~= nil and (fresh[secondAddress] == secondId or fresh[secondAddress] == false)
        if not (firstNew or secondNew) then
            if distance > vanillaRange then
                ok:set(false)
            end
            return
        end
        if not entry.cablePath then
            return
        end
        -- The caller reads this out parameter immediately before setting either PairedModule.
        ok:set(false)
        if not firstId or not secondId or firstId == secondId or attempts[firstId] or attempts[secondId] then
            return
        end
        local _, firstReadable = restore(first)
        local _, secondReadable = restore(second)
        local firstPort, secondPort = first.VoyageModuleSocketView, second.VoyageModuleSocketView
        local world = first:GetWorld()
        if not firstReadable or not secondReadable or ledger:hasRecord(firstId)
            or ledger:hasRecord(secondId) or not same(world, second:GetWorld())
            or not valid(firstPort) or not valid(secondPort) then
            return
        end
        local length = quote.distance(firstPort:K2_GetComponentLocation(), secondPort:K2_GetComponentLocation())
        local count = economy.cableCount(length)
        local inventory = inventoryFor(FindFirstOf("VoyagePlayerController"), world)
        local cable = StaticFindObject(entry.cablePath)
        if not count or count < 1 or not valid(inventory) or not valid(cable) then
            return
        end
        local before = inventory:GetNumItems(cable)
        if before < count then
            log(("%s socket needs %d cable(s); player has %d"):format(entry.kind, count, before))
            return
        end

        local ownerId, partnerId = firstId, secondId
        if not firstNew then
            ownerId, partnerId = secondId, firstId
        end
        local tx = {first = firstId, second = secondId, owner = ownerId, partner = partnerId,
            count = count, inventory = inventory, cable = cable, type = entry}
        attempts[firstId], attempts[secondId] = tx, tx
        local called, removed = pcall(function()
            return inventory:RemoveItem(cable, count, -1, true)
        end)
        local debit = math.max(0, math.min(count, before - inventory:GetNumItems(cable)))
        local owner = tx.owner == firstId and first or second
        if not called or removed ~= count or debit ~= count then
            compensate(tx, owner, debit)
            attempts[firstId], attempts[secondId] = nil, nil
            log(entry.kind .. " socket payment did not match the requested cable count")
            return
        end
        -- Both actors must accept the amount before the engine connects them.
        if not writeReceipt(first, economy.receipt("paired", secondId, count))
            or not writeReceipt(second, economy.receipt("paired", firstId, count)) then
            writeReceipt(first, clearedReceipt)
            writeReceipt(second, clearedReceipt)
            compensate(tx, owner, count)
            attempts[firstId], attempts[secondId] = nil, nil
            log(entry.kind .. " socket payment rolled back because its save tags could not be written")
            return
        end
        ok:set(true)
        tx.armed = true
    end

    local function finishPair(context, other, ok)
        local first, second = context:get(), other:get()
        local entry = socketType(first)
        if not entry or socketType(second) ~= entry then
            return
        end
        if not entry.cablePath then
            if ok:get() == true then
                fresh[first:GetAddress()], fresh[second:GetAddress()] = nil, nil
            end
            return
        end
        local firstId, secondId = socketId(first), socketId(second)
        local tx = firstId and attempts[firstId]
        if not tx or not tx.armed or tx.first ~= firstId or tx.second ~= secondId then
            return
        end
        tx.armed = false
        -- In the target Blueprint Ok becomes true only after both PairedModule writes.
        if ok:get() == true and ledger:recordBuild(tx.owner, tx.partner, tx.count) and ledger:confirmPair(firstId, secondId) then
            fresh[first:GetAddress()], fresh[second:GetAddress()] = nil, nil
            read[firstId], read[secondId] = true, true
            rememberPaidActor(first, firstId, tx.type)
            rememberPaidActor(second, secondId, tx.type)
            log(("Paid %d cable(s) for %s socket pair %s / %s"):format(tx.count, tx.type.kind:lower(), firstId, secondId))
        else
            writeReceipt(first, clearedReceipt)
            writeReceipt(second, clearedReceipt)
            compensate(tx, tx.owner == firstId and first or second, tx.count)
            log(tx.type.kind .. " pairing was not confirmed after the cable debit")
        end
        attempts[firstId], attempts[secondId] = nil, nil
    end

    local function onSocketEndPlay(context, _, reason)
        local actor = context:get()
        local kind = type(reason)
        local ended = kind == "number" and reason or reason:get()
        local address = actor:GetAddress()
        local receipt = paidActors[address]
        if not receipt and ended == destroyedReason then
            local entry = socketType(actor)
            if entry and entry.cablePath and inActiveWorld(actor) then
                trackSocket(actor)
                receipt = paidActors[address]
            end
        end
        paidActors[address], fresh[address] = nil, nil
        if ended ~= destroyedReason or not receipt or receipt.world ~= activeWorld() or not ledger:hasRecord(receipt.id) then
            return
        end

        local controller = FindFirstOf("VoyagePlayerController")
        local world = valid(controller) and controller:GetWorld()
        local inventory = valid(world or nil) and world:GetAddress() == receipt.world and inventoryFor(controller, world)
        local entry = receipt.type
        local cable = StaticFindObject(entry.cablePath)
        if not valid(inventory or nil) or not valid(cable) then
            log(entry.kind .. " socket refund could not resolve the local player inventory")
            return
        end
        local partnerId = ledger:partner(receipt.id)
        local partner
        if partnerId then
            for _, candidate in ipairs(FindAllOf(entry.className) or {}) do
                if socketType(candidate) == entry and inActiveWorld(candidate) and
                    not candidate:IsActorBeingDestroyed() and socketId(candidate) == partnerId then
                    local _, readable = restore(candidate)
                    if readable then
                        partner = candidate
                    end
                    break
                end
            end
            if not partner then
                log(entry.kind .. " socket refund could not update the unloaded partner receipt")
                return
            end
        end
        local tx = ledger:beginDismantle(receipt.id, partnerId)
        if not tx then
            log(entry.kind .. " socket refund could not confirm the paid partner receipt")
            return
        end
        if partner and not writeReceipt(partner, clearedReceipt) then
            ledger:finishDismantle(tx, false)
            log(entry.kind .. " socket refund could not clear the partner receipt")
            return
        end
        local delivered = giveCable(inventory, cable, tx.paid)
        ledger:finishRefund(tx, delivered)
        read[tx.socket] = true
        if partner then
            read[tx.partner] = true
            local remaining = ledger:save(tx.partner)
            if remaining and not writeReceipt(partner, remaining) then
                log(entry.kind .. " socket refund could not save the undelivered balance")
            end
        end
        log(("%s socket refund: %d of %d cable(s) returned"):format(entry.kind, delivered, tx.paid))
    end

    local hooks = {
        {placeItem, checkPlacement},
        {site .. ":AttachSpawnedActor", markBuilt},
        {socket .. "CanPair", checkPair},
        {socket .. "PairModule", finishPair},
        {socket .. "CustomEvent", onSocketEndPlay},
    }

    local function reset()
        ledger = economy.newLedger()
        fresh, read, attempts, paidActors = {}, {}, {}, {}
    end

    local function register()
        if registered then
            return
        end
        local required = {
            inventoryClass .. "GetNumItems", inventoryClass .. "RemoveItem",
            inventoryClass .. "AddItem",
        }
        for _, hook in ipairs(hooks) do
            required[#required + 1] = hook[1]
        end
        for _, path in ipairs(required) do
            if not valid(StaticFindObject(path)) then
                status = "waiting for " .. path
                return
            end
        end

        local function protect(callback, duringTravel)
            if callback then
                return function(...)
                    if registered and IsInGameThread() and (duringTravel or activeWorld()) then
                        local ok, result = pcall(callback, ...)
                        if ok then
                            return result
                        end
                        log("Wall socket payment callback failed: " .. tostring(result))
                    end
                end
            end
        end
        local installed = {}
        for _, hook in ipairs(hooks) do
            local ok, pre, post = pcall(RegisterHook, hook[1],
                protect(hook[2], hook[2] == checkPair), protect(hook[3]))
            if not ok then
                for _, installedHook in ipairs(installed) do
                    UnregisterHook(installedHook[1], installedHook[2], installedHook[3])
                end
                status = "could not register " .. hook[1] .. ": " .. tostring(pre)
                log(status)
                return
            end
            installed[#installed + 1] = {hook[1], pre, post}
        end
        registered = true
        status = "active for electric, gas, water and fuel sockets"
        log("Paid construction status: " .. status)
    end

    local function availableCable(world, entry)
        if registered and valid(world) and world:GetAddress() == activeWorld() then
            local inventory = inventoryFor(FindFirstOf("VoyagePlayerController"), world)
            local cable = StaticFindObject(entry.cablePath)
            if valid(inventory) then
                return valid(cable) and inventory:GetNumItems(cable) or 0
            end
        end
    end

    return register, function() return status end, availableCable, trackSocket, reset
end

return paidBuild
