local root = assert(..., "Expected an isolated temporary directory")
local path = root .. "/Config.ini"
local settings = require("bws_settings")
local messages = {}
local function log(message) messages[#messages+1]=message end
local function read()
    local file = assert(io.open(path, "rb"))
    local bytes = file:read("a")
    file:close()
    return bytes
end
local function write(bytes)
    local file = assert(io.open(path, "wb"))
    assert(file:write(bytes))
    file:close()
end
local meters,storage = settings.open(path,log)
assert(meters==100 and storage and read():find("RangeMeters=100",1,true))
local timers,clientPoll={},nil
ModRef={GetSharedVariable=function() return nil end}
function ExecuteInGameThreadWithDelay(_,fn) timers[#timers+1]=fn end
function LoopInGameThreadWithDelay(_,fn) clientPoll=fn; return true end
local close=settings.start(root,"0.6.0",function(m) assert(m==100) end,log)
for i=1,3 do assert(table.remove(timers,1))() end
assert(not clientPoll and #timers==0)
close()
for _,bad in ipairs({"0","4","501","51.25","oops"}) do
    local initial="[WirelessSockets]\nRangeMeters="..bad.."\n"
    write(initial)
    assert(settings.open(path,log)==100 and read()==initial)
end
write("; custom\r\n[WirelessSockets]\r\nRangeMeters=87\r\nOther=42\r\n")
meters,storage=settings.open(path,log)
assert(meters==85 and read():find("RangeMeters=87",1,true))
local applied
local mod,prefs=settings.attach(storage,"0.6.0",function(m) applied=m end,log)
assert(prefs:get("range")==85 and not prefs:set("range",5) and not prefs:set("range",200.5))
assert(not prefs:set("range",137) and not prefs:set("range",205) and not prefs:set("range",250) and not prefs:set("range",500))
for value=10,200,5 do assert(prefs:set("range",value) and applied==value) end
assert(prefs:set("range",200) and applied==200)
assert(read():find("; custom",1,true) and read():find("Other=42",1,true))
assert(settings.open(path,log)==200)
write("[WirelessSockets]\nRangeMeters=88\n")
assert(not prefs:set("range",195) and applied==200 and settings.open(path,log)==90)
mod:disconnect()
for _, old in ipairs({5,6,9,10,12,13,137,198,200,201,205,248,250,251,255,498,500}) do
    local bytes="[WirelessSockets]\nRangeMeters="..old.."\n"
    write(bytes)
    local n=settings.open(path,log)
    if old>200 then assert(n==200) end
    assert(n>=10 and n<=200 and n%5==0 and math.abs(n-math.min(200,math.max(10,old)))<=2 and read()==bytes)
end
print("Standalone, INI validation, Kit settings, restart and conflict checks passed")
