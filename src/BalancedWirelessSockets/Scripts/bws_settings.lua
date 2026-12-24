-- One INI for both standalone use and Caretaker Kit. The installed host is
-- optional. Loading the two private SDK modules does not start their loops.
local client = require("bws.vendor.CaretakerKitClient")
local ini = require("bws.vendor.CaretakerKitIni")
local locale = require("bws_locale")
local settings = {default = 100, minimum = 10, maximum = 200, step = 5}
local codec = assert(ini.codec({
    range = {section = "WirelessSockets", key = "RangeMeters", type = "number"},
}))

local function valid(value)
    return type(value) == "number" and math.tointeger(value)
        and value >= settings.minimum and value <= settings.maximum
        and (value - settings.minimum) % settings.step == 0
end

function settings.open(path, log)
    local file = assert(client.settingsFile(path, codec))
    local values, stamp = file.read()
    if not values then
        log("Cannot read Config.ini (" .. tostring(stamp) .. "). Using 100 m for this session.")
        return settings.default
    end
    if values.range == nil then
        local saved = file.apply({range = settings.default}, stamp)
        if saved then values, stamp = file.read() end
        if not saved or not values then
            log("Cannot initialize Config.ini. Using 100 m for this session.")
            return settings.default
        end
    end
    if not valid(values.range) then
        -- The first test build allowed every whole meter from 5 to 500.
        -- Snap old values in memory, leaving the user's file intact on load.
        local old = values.range
        if type(old) == "number" and math.tointeger(old) and old >= 5 and old <= 500 then
            values.range = math.min(settings.maximum, math.max(settings.minimum,
                math.floor(old / settings.step + 0.5) * settings.step))
            log(("RangeMeters=%d adjusted to %d m for the slider"):format(old, values.range))
        else
            log("Invalid RangeMeters in Config.ini. Use 10 to 200 in steps of 5. Using 100 m.")
            values.range = settings.default
        end
    end
    -- The SDK may sample custom storage. Keep that read entirely in memory.
    -- The file adapter checks its revision again before writing a user edit.
    local storage = {}
    function storage.read() return values, stamp end
    function storage.apply(delta, revision)
        if not valid(delta.range) then return nil, "settings_invalid_value" end
        local saved, reason = file.apply(delta, revision)
        if not saved then return nil, reason end
        local updated, nextStamp = file.read()
        if not updated or updated.range ~= delta.range then return nil, "settings_write_failed" end
        values, stamp = updated, nextStamp
        return true
    end
    return math.tointeger(values.range), storage
end

function settings.attach(storage, version, onRange, log)
    local mod = assert(client.connect({
        modId = "BalancedWirelessSockets", modName = "Balanced Wireless Sockets", modVersion = version,
    }))
    local strings = assert(mod.i18n.define({
        sourceLocale = "en", catalogs = locale.catalogs, gameLanguage = locale.code, picker = false,
    }))
    mod.ui.setCategory("wiring")
    mod.ui.setIcon("power")
    local prefs, reason = mod.settings.define("sockets", {
        label = strings:key("group"),
        storage = storage,
        fields = {{
            id = "range", type = "integer", default = settings.default,
            domain = {kind = "range", min = settings.minimum, max = settings.maximum, step = settings.step},
            ui = {widget = "slider"}, unit = "meter",
            label = strings:key("range"),
            shortDescription = strings:key("hint"),
        }},
    })
    if not prefs then mod:disconnect(); error(reason) end
    prefs:onChanged(function(group)
        local meters, status = group:get("range")
        if status == "ready" and valid(meters) then onRange(math.tointeger(meters)) end
    end)
    log("Caretaker Kit range setting registered")
    return mod, prefs
end

function settings.start(root, version, onRange, log)
    local meters, storage = settings.open(root .. "/Config.ini", log)
    onRange(meters)
    if not storage or not ModRef or type(ExecuteInGameThreadWithDelay) ~= "function" then return end
    local mod, closed
    local function tryHost(remaining)
        if closed then return end
        local ok, host = pcall(function() return ModRef:GetSharedVariable("CaretakerKit/1/host") end)
        if ok and type(host) == "string" and host ~= "" then
            local attached, value = pcall(settings.attach, storage, version, onRange, log)
            if attached then mod = value else log("Caretaker Kit unavailable: " .. tostring(value)) end
        elseif remaining > 0 then
            ExecuteInGameThreadWithDelay(2000, function() tryHost(remaining - 1) end)
        end
    end
    -- Allow either UE4SS load order. No persistent client polling without Kit.
    ExecuteInGameThreadWithDelay(1500, function() tryHost(2) end)
    return function()
        closed = true
        if mod then mod:disconnect() end
    end
end

return settings
