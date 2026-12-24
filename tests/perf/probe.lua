-- Prepend to diagnostic builds only. This chunk shadows three lookups and
-- one dispatcher locally. No globals, UObject references or per-tick logging.
local function installProbe()
    local probe = {}
    local clock = os and os.clock
    local function now() return clock and clock()*1000 or 0 end
    local session, running, control, phase = 0, false, nil, "events"
    local stats, pass
    local function reset(name)
        phase, running = name, true
        probe.unfiltered = name == "fullNames"
        stats = {start=now(), passes=0, total=0, peak=0, slow=0, all=0, first=0, static=0,
            found=0, findMs=0, sections={}, groups={}, reasons={}, slowest={}, missing={},
            hooks={}, events=0, filtered=0}
    end
    reset("idle")
    running = false

    local function log(line)
        print("[BalancedWirelessSockets] " .. line .. "\n")
    end
    local function summary()
        local scan = stats.sections.scan
        return ("BWS perf %s | passes=%d total_ms=%.3f peak_ms=%.3f over_2ms=%d FindAllOf=%d FindFirstOf=%d StaticFindObject=%d found=%d global_search_ms=%.3f scan_ms=%.3f mode=%s%s"):format(
            running and "running" or "stopped", stats.passes, stats.total, stats.peak, stats.slow, stats.all,
            stats.first, stats.static, stats.found, stats.findMs, scan and scan.ms or 0, phase,
            clock and "" or " timing_unavailable")
    end

    local function add(rows, name, ms)
        local row = rows[name]
        if not row then
            row = {n=0, ms=0, peak=0}
            rows[name] = row
        end
        row.n, row.ms, row.peak = row.n+1, row.ms+ms, math.max(row.peak, ms)
    end
    local function detail(label, rows)
        local names = {}
        for name in pairs(rows) do names[#names+1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local row = rows[name]
            log(("BWS detail %s %s=%s calls=%d total_ms=%.3f peak_ms=%.3f misses=%d"):format(
                phase, label, name, row.n, row.ms, row.peak, stats.missing[name] or 0))
        end
    end
    local function finish()
        running = false
        probe.unfiltered = false
        log(summary())
        detail("stage", stats.sections)
        detail("group", stats.groups)
        detail("reason", stats.reasons)
        if stats.events > 0 or phase == "fullNames" or phase == "classFilter" then
            log(("BWS lifecycle %s events=%d filtered=%d limit=32768"):format(
                phase, stats.events, stats.filtered))
            detail("hook", stats.hooks)
        end
        for _, p in ipairs(stats.slowest) do
            log(("BWS spike %s offset_ms=%.1f cost_ms=%.3f reason=%s group=%s dominant=%s stage_ms=%.3f"):format(
                phase, p.start-stats.start, p.cost, p.reason, p.kind or "-", p.top, p.max))
        end
    end

    -- Keep hook measurements separate from the deferred passes. The two
    -- lifecycle callbacks return no values. Do not retain actor references.
    function probe.measure(name, callback)
        return function(...)
            if not running then return callback(...) end
            local sample, start = stats, now()
            callback(...)
            if not running or sample ~= stats then return end
            add(sample.hooks, name, now()-start)
            sample.events = sample.events+1
            if sample.events >= 32768 then probe.cancel() end
        end
    end
    function probe.filtered()
        if running then stats.filtered = stats.filtered+1 end
    end

    -- Stage totals partition each pass. Group and reason totals are separate
    -- views of the same work, not extra durations to add to the stages.
    function probe.step(name)
        if not pass then return end
        local t = now()
        local ms = t-pass.mark
        add(stats.sections, pass.section, ms)
        local sum = (pass.sums[pass.section] or 0) + ms
        pass.sums[pass.section] = sum
        if sum > pass.max then pass.top, pass.max = pass.section, sum end
        pass.section, pass.mark = name, t
    end
    function probe.group(name)
        if not pass then return end
        probe.step("other")
        if name then
            pass.groupStart, pass.kind = pass.mark, name
        elseif pass.groupStart then
            add(stats.groups, pass.kind, pass.mark-pass.groupStart)
            pass.groupStart = nil
        end
    end
    function probe.reason(name)
        if pass then pass.reason = name end
    end
    function probe.miss()
        if pass then stats.missing[pass.section] = (stats.missing[pass.section] or 0) + 1 end
    end

    local function run(callback, method)
        local scheduled = stats
        return ExecuteInGameThread(function(...)
            if not running or scheduled ~= stats then return callback(...) end
            local start = now()
            pass = {start=start, mark=start, section="other", reason="poll", sums={}, top="other", max=0}
            callback(...)
            probe.step("other")
            local p = pass
            pass = nil
            p.cost = p.mark-start
            add(stats.reasons, p.reason, p.cost)
            stats.total = stats.total + p.cost
            stats.peak = math.max(stats.peak, p.cost)
            stats.passes = stats.passes + 1
            if p.cost > 2.0001 then
                stats.slow = stats.slow + 1
                local peaks = stats.slowest
                peaks[#peaks+1] = p
                table.sort(peaks, function(a,b) return a.cost>b.cost end)
                peaks[6] = nil
            end
            if stats.passes >= 2048 then probe.cancel() end
        end, method)
    end

    -- Reproduce the test.2 scheduler for one bounded comparison only.
    -- The regular build has neither this loop nor the profiler.
    function probe.attach(types, paths, queue)
        log("Lifecycle comparison ready. Run bws_perf hooks for 20 s fullNames + 20 s classFilter.")
        control = function(id)
            local slot = 0
            local function tick()
                if session ~= id or not running or phase ~= "control" then return end
                slot = slot % #types + 1
                queue(types[slot], "control")
                local delay = 1000 // #types
                while slot < #types do
                    local group = paths(types[slot+1])
                    if group and #group>0 then break end
                    slot = slot + 1
                    delay = delay + 1000 // #types
                end
                ExecuteInGameThreadWithDelay(delay, tick)
            end
            tick()
        end
    end
    function probe.cancel()
        session = session + 1
        if running then finish() end
    end
    local function compare(hooks)
        probe.cancel()
        local id = session
        reset(hooks and "fullNames" or "control")
        local later = ExecuteInGameThreadWithDelay
        later(20000, function()
            if session ~= id then return end
            finish()
            reset(hooks and "classFilter" or "events")
            log("BWS comparison: " .. phase .. " for 20 s")
            later(20000, function()
                if session == id then probe.cancel() end
            end)
        end)
        if not hooks then control(id) end
    end
    if type(RegisterConsoleCommandHandler)=="function" then
        RegisterConsoleCommandHandler("bws_perf", function(_, args, output)
            local cmd = args[1]
            if (cmd == "compare" or cmd == "hooks") and control then
                local hooks = cmd == "hooks"
                compare(hooks)
                local plan = hooks and "20 s fullNames + 20 s classFilter" or "20 s control + 20 s events"
                log("BWS comparison: " .. plan)
                output:Log(plan .. ". Auto-stop. See UE4SS.log.")
                return true
            elseif cmd == "start" then
                probe.cancel()
                reset(control and "events" or "baseline")
            elseif cmd == "stop" then
                probe.cancel()
                output:Log(summary())
                return true
            elseif cmd then
                output:Log(control and "bws_perf [hooks|compare|start|stop]" or "bws_perf [start|stop]")
                return true
            end
            log(summary())
            output:Log(summary())
            return true
        end)
        log("Diagnostic build ready. Use bws_perf start / stop.")
    end

    local function search(fn, key)
        return function(name)
            if not pass then return fn(name) end
            local t = now()
            local value = fn(name)
            stats.findMs = stats.findMs + (now() - t)
            stats[key] = stats[key] + 1
            if key == "all" and value then stats.found = stats.found + #value end
            return value
        end
    end
    return probe, run, search(FindAllOf, "all"), search(FindFirstOf, "first"), function(path)
        if pass then stats.static = stats.static + 1 end
        return StaticFindObject(path)
    end
end
local bwsProbe, ExecuteInGameThread, FindAllOf, FindFirstOf, StaticFindObject = installProbe()
