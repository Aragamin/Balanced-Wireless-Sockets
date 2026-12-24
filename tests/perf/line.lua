-- Diagnostic ZIP only. Sampling piggybacks on the existing builder tick.
-- No world scans, overrides of the global drawing API or extra tick hooks.
local line = {}
local modes = {"full", "short", "cached", "full"}
local mode, run, active = "cached", nil, nil
local function log(s) print("[BalancedWirelessSockets] line " .. s .. "\n") end
local function valid(obj) return obj and obj:IsValid() end

local function radius(state, value)
    if not valid(state.default) then error("lost socket class default") end
    if state.default.Range ~= value then state.default.Range = value end
    if state.default.Range ~= value then error("preview range was not applied") end
end

function line.clear()
    if run and run.start then
        log("cancelled: preview ended")
        run = nil
    end
    local old = active
    active = nil
    if old and valid(old.default) and old.default.Range == 500 then
        local ok, err = pcall(radius, old, old.limit)
        if not ok then log("restore failed: " .. tostring(err)) end
    end
end

function line.reset()
    run = nil
    line.clear()
end

local function draw(state, component, from, to)
    if not state.drawing then
        local api = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
        local cls = StaticFindObject("/Script/Voyage.VoyageDrawingSubsystem")
        local fn = StaticFindObject("/Script/Voyage.VoyageDrawingSubsystem:DrawVoyageLine")
        assert(valid(api) and valid(cls) and valid(fn), "missing drawing API")
        state.drawing = api:GetWorldSubsystem(component, cls)
        state.material = state.default.ConnectionLineMaterial
    end
    assert(valid(state.drawing) and valid(state.material), "missing subsystem or material")
    -- Same argument order and one-frame lifetime as GenerateLocation, op 1542.
    state.drawing:DrawVoyageLine(from, to, state.material, 10.0, 0.0, nil)
end

local function sample(now, count)
    if not run then return mode end
    local test = run
    if not test.start then
        test.start, test.last, test.values = now, now, {}
        test.low, test.high = count, count
        log(("phase %d/4 %s, quote=%d"):format(test.index, modes[test.index], count))
    end
    local dt = now - test.last
    if dt < 0 or dt > 1 then
        log("cancelled: clock discontinuity")
        run = nil
        return mode
    end
    if test.last - test.start >= 0.6 and dt > 0 then
        test.values[#test.values+1] = dt * 1000
        test.low, test.high = math.min(count, test.low), math.max(count, test.high)
    end
    test.last = now
    if now - test.start >= 4 then
        local t, total = test.values, 0
        if #t == 0 then error("no HUD samples") end
        for _, ms in ipairs(t) do total = total + ms end
        table.sort(t)
        log(("%s HUD intervals n=%d mean=%.2f p95=%.2f max=%.2f ms quote=%d..%d"):format(
            modes[test.index], #t, total/#t, t[math.ceil(#t*0.95)], t[#t], test.low, test.high))
        if test.index == #modes then
            run = nil
            log("complete, returning to " .. mode)
            return mode
        end
        test.index, test.start = test.index+1, nil
    end
    return modes[test.index]
end

local function update(component, entry, limit, now, preview)
    if not run and mode == "full" and not active then return end
    local to = preview.lineTarget
    if not to or not entry.defaultPath then return line.clear() end
    local from = preview.position
    local dx, dy, dz = from.X-to.X, from.Y-to.Y, from.Z-to.Z
    if dx*dx+dy*dy+dz*dz <= 500*500 then return line.clear() end
    if active and (active.entry ~= entry or active.world ~= preview.world or active.limit ~= limit
            or active.componentId ~= preview.component) then line.clear() end
    if not active then
        local default = StaticFindObject(entry.defaultPath)
        assert(valid(default) and default.Range == limit, "unexpected class default")
        active = {default=default, entry=entry, componentId=preview.component,
            world=preview.world, limit=limit}
    end
    local choice = sample(now, preview.count)
    if active.choice ~= choice or active.sample ~= preview.time then
        radius(active, choice == "full" and limit or 500)
        active.choice, active.sample = choice, preview.time
    end
    if choice == "cached" then
        if run then
            local ok, err = pcall(draw, active, component, from, to)
            if not ok then
                log("cached phase skipped: " .. tostring(err))
                run.index, run.start = #modes, nil
                if mode == "cached" then mode = "full" end
            end
        else
            draw(active, component, from, to)
        end
    end
end

function line.frame(...)
    local ok, reason = pcall(update, ...)
    if not ok then
        run = nil
        pcall(line.clear)
        log("falling back to full: " .. tostring(reason))
        mode = "full"
    end
end

local function selectMode(command)
    if command == "test" then
        run = {index=1}
        return "armed: hold one long paid socket preview for 17 seconds"
    elseif command == "full" or command == "short" or command == "cached" then
        run, mode = nil, command
        line.clear()
    end
    return "mode=" .. mode .. " | bws_line [test|full|short|cached]"
end

if type(RegisterKeyBind) == "function" and Key and ModifierKey then
    local ok, reason = pcall(RegisterKeyBind, Key.L, {ModifierKey.CONTROL, ModifierKey.ALT}, function()
        ExecuteInGameThread(function() log(selectMode("test")) end, EGameThreadMethod.EngineTick)
    end)
    if not ok then log("use bws_line test: " .. tostring(reason)) end
end
if type(RegisterConsoleCommandHandler) == "function" then
    RegisterConsoleCommandHandler("bws_line", function(_, args, out)
        if not IsInGameThread() then out:Log("Use the in-game console."); return true end
        local msg = selectMode(args[1])
        log(msg)
        out:Log(msg)
        return true
    end)
end
return line
