-- Steam 27464364. Native automatic searches call C++ directly, bypassing
-- reflected hooks. Limit the search on instances and open it only for one
-- synchronous, authorized operation. The build ghost reads the CDO instead.
local native = {class = "/Script/Voyage.VoyageModuleWallSocketActor"}
local quote = require("bws_quote")
local gate = 1 -- cm, below the minimum socket spacing
local margin = 100 -- stock UnpairMargin, in cm

function native.guard(actor, range, newLink)
    local radius, slack = actor.Range, actor.UnpairMargin
    if type(radius) ~= "number" or type(slack) ~= "number" then
        return false
    end
    -- Tick breaks existing links only beyond Range + UnpairMargin. Raise
    -- the margin first, including during BeginPlay before the pawn exists.
    local limit = range + margin - gate
    if radius == gate then
        if slack == limit then return true end
        -- A smaller setting is for new links. Keep the existing threshold
        -- while this instance still references its previous partner.
        if not newLink and slack > limit and quote.hasPartnerReference(actor) then return true end
    end
    if slack ~= limit then actor.UnpairMargin = limit end
    if radius ~= gate then actor.Range = gate end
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
    if not native.canPair(a, b, limit) then return false, false end
    return withRange(a, limit, function() return a:PairModule(b) end), true
end

-- A projected gap greater than the search radius excludes every subsequent
-- point along that axis. Use a centimetre of slack for float conversion.
local axes = {"X", "Y", "Z"}
local function project(points)
    local low, high = {}, {}
    for _, point in ipairs(points) do
        local location = point.actor:K2_GetActorLocation()
        for _, axis in ipairs(axes) do
            local value = location[axis]
            if not (value > -math.huge and value < math.huge) then return end
            point[axis] = value
            low[axis] = math.min(low[axis] or value, value)
            high[axis] = math.max(high[axis] or value, value)
        end
    end
    local axis = "X"
    for _, key in ipairs(axes) do
        if high[key] - low[key] > high[axis] - low[axis] then axis = key end
    end
    table.sort(points, function(a, b) return a[axis] < b[axis] end)
    return axis
end

local function nearby(a, b, limit)
    local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
    return dx*dx + dy*dy + dz*dz <= (limit + 1) * (limit + 1)
end

-- Delay component and receipt queries until at least one pair is possible.
-- Once needed, include distant claims and occupied one-way links too.
local function inspectGroup(points, occupied, inspect)
    local reserved, claimed = {}, {}
    for _, actor in ipairs(occupied) do
        local peer = quote.linkedSocket(actor)
        if peer and peer:IsValid() then reserved[peer:GetAddress()] = true end
    end
    for _, point in ipairs(points) do
        local state = inspect(point.actor)
        if state then
            if state.partner then claimed[state.partner] = true end
            if not reserved[point.actor:GetAddress()] then
                state.actor, state.order = point.actor, point.order
                point.state = state
            end
        end
    end
    return claimed
end

local function priorityOf(a, b, claimed)
    if a.partner or b.partner then
        if a.partner == b.id and b.partner == a.id and a.paid == b.paid then return 1 end
    elseif not claimed[a.id] and not claimed[b.id] then
        return (a.fresh or b.fresh) and 2 or 3
    end
end

-- Return only indices into the input group for the build preview. No
-- actor reference or position snapshot escapes this game-thread call.
function native.scan(actors, inspect, connect, searchRadius)
    local points, occupied, free, reach = {}, {}, {}, 0
    for index, actor in ipairs(actors) do
        if native.free(actor) then
            local radius = searchRadius(actor)
            reach = math.max(reach, radius)
            points[#points + 1] = {actor = actor, order = index, radius = radius}
            free[index] = true
        else
            occupied[#occupied + 1] = actor
        end
    end
    if #points < 2 then return free end
    local axis = project(points)
    local choices, claimed = {}, nil
    for i, left in ipairs(points) do
        for j = i + 1, #points do
            local right = points[j]
            if axis and right[axis] - left[axis] > reach + 1 then break end
            local radius = math.max(left.radius, right.radius)
            if not axis or nearby(left, right, radius) then
                if not claimed then claimed = inspectGroup(points, occupied, inspect) end
                local a, b = left.state, right.state
                local priority = a and b and priorityOf(a, b, claimed)
                if priority then
                    if a.order > b.order then a, b = b, a end
                    local limit = priority == 3 and a.standard or a.limit
                    if not axis or limit == radius or nearby(left, right, limit) then
                        local distance = a.actor:GetDistanceTo(b.actor)
                        if distance > gate and distance <= limit then
                            choices[#choices + 1] = {a = a, b = b, priority = priority, distance = distance}
                        end
                    end
                end
            end
        end
    end
    if #choices == 0 then return free end
    table.sort(choices, function(x, y)
        if x.priority ~= y.priority then return x.priority < y.priority end
        if x.distance == y.distance then
            if x.a.order ~= y.a.order then return x.a.order < y.a.order end
            return x.b.order < y.b.order
        end
        return x.distance < y.distance
    end)
    for _, pair in ipairs(choices) do
        local a, b = pair.a, pair.b
        if not a.used and not b.used then
            if b.fresh then a, b = b, a end
            -- A refused debit must not fall through to a different price.
            local success, attempted = connect(a.actor, b.actor)
            if success then free[a.order], free[b.order] = nil, nil end
            if success or attempted then a.used, b.used = true, true end
        end
    end
    return free
end

return native
