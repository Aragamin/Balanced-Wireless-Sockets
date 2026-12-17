-- Steam 27464364. Native automatic searches call C++ directly, bypassing
-- reflected hooks. Limit the search on instances and open it only for one
-- synchronous, authorized operation. The build ghost reads the CDO instead.
local native = {class = "/Script/Voyage.VoyageModuleWallSocketActor"}
local quote = require("bws_quote")
local gate = 1 -- cm, below the minimum socket spacing
local margin = 100 -- stock UnpairMargin, in cm

function native.guard(actor, range)
    if type(actor.Range) ~= "number" or type(actor.UnpairMargin) ~= "number" then
        return false
    end
    -- Tick breaks existing links only beyond Range + UnpairMargin. Raise
    -- the margin first, including during BeginPlay before the pawn exists.
    local limit = range + margin - gate
    if actor.UnpairMargin ~= limit then actor.UnpairMargin = limit end
    if actor.Range ~= gate then actor.Range = gate end
    return actor.Range == gate and actor.UnpairMargin == limit
end

function native.free(actor)
    return actor and actor:IsValid() and not actor:IsActorBeingDestroyed() and quote.hasPartnerReference(actor) == false
end

local function withRange(actor, range, action)
    actor.Range = range
    local ok, value = pcall(action)
    if actor:IsValid() then actor.Range = gate end
    if not ok then error(value) end
    return value == true
end

function native.canPair(a, b, limit)
    if not native.free(a) or not native.free(b) or a:GetAddress() == b:GetAddress() then return false end
    -- These fields are initialized by the native BeginPlay, after construction.
    if not (a.SocketMesh and a.SocketMesh:IsValid() and b.SocketMesh and b.SocketMesh:IsValid()
        and a.SocketView and a.SocketView:IsValid() and b.SocketView and b.SocketView:IsValid()) then
        return false
    end
    local distance = a:GetDistanceTo(b)
    if not (distance > gate and distance <= limit) then return false end
    return withRange(a, limit, function() return a:CanPair(b) end)
end

function native.connect(a, b, limit)
    -- Inventory callbacks may have changed either endpoint since CanPair.
    if not native.canPair(a, b, limit) then return false end
    return withRange(a, limit, function() return a:PairModule(b) end)
end

-- Only short-lived references, discarded before returning to the engine.
-- Exclude even a one-sided saved reference from the free pool.
function native.scan(actors, inspect, connect)
    local free, reserved, claimed = {}, {}, {}
    for _, actor in ipairs(actors) do
        if native.free(actor) then
            local state = inspect(actor)
            if state then
                if state.partner then claimed[state.partner] = true end
                state.actor = actor
                free[#free + 1] = state
            end
        else
            local peer = quote.linkedSocket(actor)
            if peer and peer:IsValid() then reserved[peer:GetAddress()] = true end
        end
    end
    if #free < 2 then return end
    local choices = {}
    for i, a in ipairs(free) do
        if not reserved[a.actor:GetAddress()] then
            for j = i + 1, #free do
                local b = free[j]
                if not reserved[b.actor:GetAddress()] then
                    local priority
                    if a.partner or b.partner then
                        if a.partner == b.id and b.partner == a.id and a.paid == b.paid then priority = 1 end
                    elseif not claimed[a.id] and not claimed[b.id] then
                        priority = (a.fresh or b.fresh) and 2 or 3
                    end
                    if priority then
                        local distance = a.actor:GetDistanceTo(b.actor)
                        if distance > gate and distance <= (priority == 3 and a.standard or a.limit) then
                            choices[#choices + 1] = {a = a, b = b, priority = priority, distance = distance}
                        end
                    end
                end
            end
        end
    end
    table.sort(choices, function(x, y)
        if x.priority ~= y.priority then return x.priority < y.priority end
        return x.distance < y.distance
    end)
    for _, pair in ipairs(choices) do
        local a, b = pair.a, pair.b
        if not a.used and not b.used then
            if b.fresh then a, b = b, a end
            -- A refused debit must not fall through to a different price.
            local success, attempted = connect(a.actor, b.actor)
            if success or attempted then a.used, b.used = true, true end
        end
    end
end

return native
