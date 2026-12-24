-- GenerateLocation reads the class default for SphereOverlapActors. During
-- a long preview only, let it handle the stock 5 m and draw the quoted pair
-- directly. The build check and native pairing use the configured limit.
local preview = {}
local stock = 500
local active, unavailable

local function valid(obj)
    return obj and obj:IsValid()
end

local function restore(state)
    local default = state.default
    if valid(default) and default.Range == stock then
        default.Range = state.limit
    end
end

function preview.clear()
    if not active then return end
    local previous = active
    active = nil
    local ok, err = pcall(restore, previous)
    if not ok then previous.log("Could not restore preview range: " .. tostring(err)) end
end

function preview.reset()
    preview.clear()
    unavailable = nil
end

local function draw(component, entry, plan, log)
    if active and (active.entry ~= entry or active.world ~= plan.world
            or active.component ~= plan.component or active.limit ~= plan.range) then
        preview.clear()
    end
    if not active then
        if plan.attempted then return end
        plan.attempted = true
        local default = StaticFindObject(entry.defaultPath)
        -- Class initialization or a setting change can be pending until the next tick.
        if not valid(default) or default.Range ~= plan.range then return end
        local api = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
        local cls = StaticFindObject("/Script/Voyage.VoyageDrawingSubsystem")
        local fn = StaticFindObject("/Script/Voyage.VoyageDrawingSubsystem:DrawVoyageLine")
        assert(valid(api) and valid(cls) and valid(fn), "missing drawing API")
        active = {default=default, entry=entry, component=plan.component, world=plan.world,
            limit=plan.range, log=log, drawing=api:GetWorldSubsystem(component, cls),
            material=default.ConnectionLineMaterial}
    end
    if active.sample ~= plan.time then
        local default = active.default
        assert(valid(default), "lost socket class default")
        if default.Range == plan.range then default.Range = stock end
        assert(default.Range == stock, "preview range changed")
        active.sample = plan.time
    end
    assert(valid(active.drawing) and valid(active.material), "missing subsystem or material")
    -- Same one-frame material, thickness and lifetime as GenerateLocation.
    active.drawing:DrawVoyageLine(plan.position, plan.lineTarget, active.material, 10.0, 0.0, nil)
end

function preview.show(component, entry, plan, log)
    if not plan.lineTarget then return preview.clear() end
    if unavailable then return end
    local ok, reason = pcall(draw, component, entry, plan, log)
    if not ok then
        preview.clear()
        unavailable = true
        log("Using the game's socket preview: " .. tostring(reason))
    end
end

return preview
