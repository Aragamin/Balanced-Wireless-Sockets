local economy = require("bws_economy")
local placement = require("bws_placement")
local quote = require("bws_quote")

local native = require("bws_native")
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

function paidBuild.new(socketType, socketItemType, range, vanillaRange, log, activeWorld, changed, localController, lifecycleType)
    lifecycleType = lifecycleType or socketType
    local getRange = type(range) == "function" and range or function() return range end
    -- Receipts measure the two ports. Actor origins may differ by up to
    -- twice the 12 cm port offset. Only a matching receipt can use this.
    local function restoredRange(paid)
        local current = getRange()
        if not paid or paid * 100 <= current then return current end
        return math.max(current, math.min(50000, paid * 100 + 24))
    end
    localController = localController or function() return FindFirstOf("VoyagePlayerController") end
    local ledger = economy.newLedger()
    local fresh, read, attempts, paidActors = {}, {}, {}, {}
    local registered, lifecycle = false, false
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

    local function restore(actor, savedPayload, entry)
        entry = entry or socketType(actor)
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
        local receipt = paidActors[actor:GetAddress()]
        if receipt and ledger:partner(receipt.id) then
            local limit = restoredRange(ledger:amount(receipt.id))
            if limit > getRange() then native.guard(actor, limit) end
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
        if not entry then return end
        local cursor = context:get()
        if not inActiveWorld(cursor) then return end
        if valid(cursor.SourceActor) then
            -- Existing actor moved through the build tool. Recheck after
            -- PlaceItem returns, without marking the socket as newly built.
            if changed then changed(entry, "move") end
            return
        end
        if not entry.cablePath then return end
        local world = cursor:GetWorld()
        local plan = placement.findPlan(transform:get(), surface:get(), world, entry, socketType, getRange())
        if not plan or not plan.count or plan.count < 1 then
            return
        end
        local inventory = inventoryFor(localController(), world)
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
            -- A restored actor can be reattached. Its link or BWS3 receipt
            -- takes precedence over any fabrication notification.
            if not native.free(actor) then return end
            local payload, indices = readReceipt(actor)
            if not indices or (payload and payload ~= clearedReceipt) then return end
            fresh[actor:GetAddress()] = {id = socketId(actor), name = actor:GetFullName()}
            if changed then changed(entry, "built") end
        end
    end

    local function state(actor)
        local entry = socketType(actor)
        if not entry or not inActiveWorld(actor) or not native.free(actor) then return end
        local id, readable
        if entry.cablePath then
            id, readable = restore(actor, nil, entry)
            if not readable then return end
        else
            id = socketId(actor)
        end
        local marker = fresh[actor:GetAddress()]
        if marker and (marker.name ~= actor:GetFullName() or (marker.id and marker.id ~= id)) then
            marker, fresh[actor:GetAddress()] = nil, nil
        end
        if marker and id then marker.id = id end
        local partner = id and ledger:partner(id)
        if id and ledger:hasRecord(id) and not partner then return end
        local paid = partner and ledger:amount(id)
        return {id = id, partner = partner, paid = paid,
            fresh = marker ~= nil, limit = restoredRange(paid), standard = vanillaRange}
    end

    local function debit(first, second, entry, firstId, secondId)
        if not firstId or not secondId or firstId == secondId or attempts[firstId] or attempts[secondId] then
            return
        end
        local firstPort, secondPort = first.VoyageModuleSocketView, second.VoyageModuleSocketView
        local world = first:GetWorld()
        if ledger:hasRecord(firstId)
            or ledger:hasRecord(secondId) or not same(world, second:GetWorld())
            or not valid(firstPort) or not valid(secondPort) then
            return
        end
        local length = quote.distance(firstPort:K2_GetComponentLocation(), secondPort:K2_GetComponentLocation())
        local count = economy.cableCount(length)
        local inventory = inventoryFor(localController(), world)
        local cable = StaticFindObject(entry.cablePath)
        if not count or count < 1 or not valid(inventory) or not valid(cable) then
            return
        end
        local before = inventory:GetNumItems(cable)
        if before < count then
            local marker = fresh[first:GetAddress()]
            local message = ("%s socket needs %d cable(s); player has %d"):format(entry.kind, count, before)
            if marker and marker.shortage ~= message then
                marker.shortage = message
                log(message)
            end
            return
        end

        local tx = {owner = firstId, partner = secondId,
            count = count, inventory = inventory, cable = cable, type = entry}
        attempts[firstId], attempts[secondId] = tx, tx
        local called, removed = pcall(function()
            return inventory:RemoveItem(cable, count, -1, true)
        end)
        local debit = math.max(0, math.min(count, before - inventory:GetNumItems(cable)))
        if not called or removed ~= count or debit ~= count then
            compensate(tx, first, debit)
            attempts[firstId], attempts[secondId] = nil, nil
            log(entry.kind .. " socket payment did not match the requested cable count")
            return
        end
        -- Both actors must accept the amount before the engine connects them.
        if not writeReceipt(first, economy.receipt("paired", secondId, count))
            or not writeReceipt(second, economy.receipt("paired", firstId, count)) then
            writeReceipt(first, clearedReceipt)
            writeReceipt(second, clearedReceipt)
            compensate(tx, first, count)
            attempts[firstId], attempts[secondId] = nil, nil
            log(entry.kind .. " socket payment rolled back because its save tags could not be written")
            return
        end
        return tx
    end

    local function finishPair(first, second, tx, success)
        local firstId, secondId = tx.owner, tx.partner
        if success and ledger:recordBuild(tx.owner, tx.partner, tx.count) and ledger:confirmPair(firstId, secondId) then
            fresh[first:GetAddress()], fresh[second:GetAddress()] = nil, nil
            read[firstId], read[secondId] = true, true
            rememberPaidActor(first, firstId, tx.type)
            rememberPaidActor(second, secondId, tx.type)
            log(("Paid %d cable(s) for %s socket pair %s / %s"):format(tx.count, tx.type.kind:lower(), firstId, secondId))
        else
            writeReceipt(first, clearedReceipt)
            writeReceipt(second, clearedReceipt)
            compensate(tx, first, tx.count)
            log(tx.type.kind .. " pairing was not confirmed after the cable debit")
        end
        attempts[firstId], attempts[secondId] = nil, nil
    end

    local function connect(first, second)
        if not lifecycle or not activeWorld() then return false end
        local entry = socketType(first)
        if not entry or socketType(second) ~= entry then return false end
        local a, b = state(first), state(second)
        if not a or not b then return false end
        if b.fresh and not a.fresh then first, second, a, b = second, first, b, a end
        local recovering = a.partner or b.partner
        if recovering and (a.partner ~= b.id or b.partner ~= a.id or a.paid ~= b.paid) then return false end
        if not registered and not recovering then return false end
        local building = a.fresh or b.fresh
        local limit = (recovering or building) and a.limit or vanillaRange
        local tx
        if entry.cablePath and building and not recovering then
            -- Only a debit needs a separate preflight. The normal connection
            -- path validates both sockets immediately before PairModule.
            if not native.canPair(first, second, limit) then return false end
            tx = debit(first, second, entry, a.id, b.id)
            if not tx then return false, true end
        end
        local ok, result, attempted = pcall(native.connect, first, second, limit)
        local success = ok and result == true
        if tx then finishPair(first, second, tx, success) end
        if not ok then log("Native pairing failed: " .. tostring(result)) end
        if success then
            fresh[first:GetAddress()], fresh[second:GetAddress()] = nil, nil
            -- The menu can change while a free endpoint is already loaded.
            if valid(first) then native.guard(first, a.limit, true) end
            if valid(second) then native.guard(second, a.limit, true) end
            if recovering then log("Restored paid pair " .. a.id .. " / " .. b.id .. " without debit") end
        end
        return success, tx ~= nil or not ok or attempted
    end

    -- trackSocket has already restored receipts from loaded actors.
    -- This bound can reject distant candidates, never authorize a connection.
    local function searchRadius(actor)
        local address = actor:GetAddress()
        local receipt = paidActors[address]
        if receipt then return restoredRange(ledger:amount(receipt.id)) end
        return fresh[address] and getRange() or vanillaRange
    end

    local function scan(actors)
        if lifecycle and activeWorld() then return native.scan(actors, state, connect, searchRadius) end
    end

    local function onSocketEndPlay(context, reason)
        local actor = context:get()
        if not actor then return end
        local address = actor:GetAddress()
        local entry = paidActors[address] and paidActors[address].type or lifecycleType(actor)
        if not entry and not fresh[address] then return end
        if changed and entry then changed(entry, "end") end
        local kind = type(reason)
        local ended = kind == "number" and reason or reason:get()
        if type(ended) ~= "number" then return end
        ended = ended & 255 -- UE4SS wraps the one-byte EEndPlayReason as IntProperty
        local receipt = paidActors[address]
        if not receipt and ended == destroyedReason and valid(actor) then
            if entry and entry.cablePath and inActiveWorld(actor) then
                trackSocket(actor)
                receipt = paidActors[address]
            end
        end
        paidActors[address], fresh[address] = nil, nil
        if ended ~= destroyedReason or not receipt or receipt.world ~= activeWorld() or not ledger:hasRecord(receipt.id) then
            return
        end

        local controller = localController()
        local world = valid(controller) and controller:GetWorld()
        local inventory = valid(world or nil) and world:GetAddress() == receipt.world and inventoryFor(controller, world)
        local cable = StaticFindObject(entry.cablePath)
        if not valid(inventory or nil) or not valid(cable) then
            log(entry.kind .. " socket refund could not resolve the local player inventory")
            return
        end
        local partnerId = ledger:partner(receipt.id)
        local partner
        if partnerId then
            local function matches(candidate)
                return socketType(candidate) == entry and inActiveWorld(candidate) and
                    not candidate:IsActorBeingDestroyed() and persistentId(socketComponent(candidate)) == partnerId
            end
            -- Unreal can clear the link before EndPlay. Use it when present,
            -- but confirm the stored partner id even on the direct path.
            if valid(actor) then
                local ok, peer = pcall(quote.linkedSocket, actor)
                if ok and peer and matches(peer) then partner = peer end
            end
            if not partner then
                for _, candidate in ipairs(FindAllOf(entry.className) or {}) do
                    if matches(candidate) then partner = candidate; break end
                end
            end
            if partner then
                local _, readable = restore(partner, nil, entry)
                if not readable then partner = nil end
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
    }

    local function reset()
        ledger = economy.newLedger()
        fresh, read, attempts, paidActors = {}, {}, {}, {}
    end

    local function register()
        if registered then return true end
        local required = {
            inventoryClass .. "GetNumItems", inventoryClass .. "RemoveItem",
            inventoryClass .. "AddItem", native.class .. ":CanPair",
            native.class .. ":PairModule", native.class .. ":IsValidSurfacePairing",
        }
        for _, path in ipairs(required) do
            if not valid(StaticFindObject(path)) then
                status = "waiting for " .. path
                return
            end
        end

        local function protect(callback)
            if callback then
                return function(...)
                    if (registered or callback == onSocketEndPlay) and IsInGameThread() and activeWorld() then
                        local ok, result = pcall(callback, ...)
                        if ok then
                            return result
                        end
                        log("Wall socket payment callback failed: " .. tostring(result))
                    end
                end
            end
        end
        if not lifecycle then
            RegisterEndPlayPreHook(protect(onSocketEndPlay))
            lifecycle = true
        end
        -- Restoring paid pairs and handling teardown must not wait for
        -- the fabrication site blueprint to be loaded.
        for _, hook in ipairs(hooks) do
            if not valid(StaticFindObject(hook[1])) then
                status = "waiting for " .. hook[1]
                return
            end
        end
        local installed = {}
        for _, hook in ipairs(hooks) do
            local ok, pre, post = pcall(RegisterHook, hook[1],
                protect(hook[2]))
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
        return true
    end

    local function availableCable(world, entry, cable)
        if registered and valid(world) and world:GetAddress() == activeWorld() then
            local inventory = inventoryFor(localController(), world)
            cable = cable or StaticFindObject(entry.cablePath)
            if valid(inventory) then
                return valid(cable) and inventory:GetNumItems(cable) or 0
            end
        end
    end

    return register, function() return status end, availableCable, trackSocket, reset, scan, connect
end

return paidBuild
