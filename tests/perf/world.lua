-- Simulate elapsed scheduler time, without sleeping or inventing a cost
-- for UE4SS calls. Run the actual mod with a fresh Lua state per scenario.
local n, paired, seconds, optimized, spacing, plain, previous, kit = ...
local callbacks, timers, objects, sockets, commands = {}, {}, {}, {}, {}
local time, distances, pairsMade, controllerSearches, globals, components, static = 0, 0, 0, 0, 0, 0, 0
local function obj(path)
    local value = {path=path}
    function value:IsValid() return not self.gone end
    function value:GetAddress() return self end
    function value:GetFullName() return "Object " .. path end
    objects[path] = value
    return value
end
local world = obj("/Game/World")
local controller = obj("/Game/World:PersistentLevel.Controller")
controller.Pawn = obj("/Game/World:PersistentLevel.Pawn")
function controller:IsLocalController() return true end
function controller:GetWorld() return world end
function controller.Pawn:GetWorld() return world end
local class = "BP_WallSocket_Electric_C"
local asset = "/Game/Blueprints/Modules/Utility/Wireless/BP_WallSocket_Electric"
local path = asset .. "." .. class
local bp = obj(path)
function bp:GetFullName() return "BlueprintGeneratedClass " .. path end
local nativePath = "/Script/Voyage.VoyageModuleWallSocketActor"
local base, baseLookups, baseTests = obj(nativePath), 0, 0
function base:IsClass() return true end
local function isSocket(self, parent)
    assert(self:IsValid() and parent == base and parent:IsValid())
    baseTests = baseTests + 1
    return true
end
local default = obj(asset .. ".Default__" .. class)
default.Range = 500
local function add(id)
    local a = obj("/Game/World:PersistentLevel.Socket_" .. id)
    sockets[id] = a
    a.Range, a.UnpairMargin, a.x = 500, 100, id * spacing
    a.Tags = {GetArrayNum=function() return 0 end}
    a.SocketMesh, a.SocketView = bp, bp
    a.IsA = isSocket
    function a:GetClass() return bp end
    function a:GetWorld() return world end
    function a:IsActorBeingDestroyed() return false end
    function a:GetComponentByClass()
        components=components+1
        return {IsValid=function() return true end, PersistentUniqueId=id}
    end
    function a:K2_GetActorLocation() return {X=self.x,Y=0,Z=0} end
    function a:GetDistanceTo(b) distances=distances+1; return math.abs(self.x-b.x) end
    function a:CanPair(b) return self:GetDistanceTo(b)<=self.Range end
    function a:PairModule(b)
        pairsMade=pairsMade+1
        self.peer,b.peer=b,self
        return true
    end
    a.PairedModule = {
        GetObjectID=function() return {GetAssetPathName=function() return {
            ToString=function() return a.peer and "/Game/World" or "None" end} end} end,
        GetWeakPtr=function() return {Get=function() return a.peer and {
            IsValid=function() return true end, GetOwner=function() return a.peer end} end} end,
    }
    return a
end
for i=1,n do
    local a = add(i)
    if paired and i%2==0 then
        a.peer, sockets[i-1].peer = sockets[i-1], a
        a.x = a.peer.x + 200
    end
end
EngineTickAvailable, EGameThreadMethod = true, {EngineTick=1}
local notify, beginPlay, before, after, endPlay, place = {}
local messages, fake, ticks, dataSearches = {}, false, 0, 0
local originalClock = os.clock
function os.clock() return fake and ticks/1000 or originalClock() end
function NotifyOnNewObject(key, fn) notify[key]=fn end
function RegisterBeginPlayPreHook(fn) beginPlay=fn end
function RegisterEndPlayPreHook(fn) endPlay=fn end
function RegisterHook(key,fn)
    if key:find(":PlaceItem$",1) then place=fn end
    return 1,2
end
function RegisterLoadMapPreHook(fn) before=fn end
function RegisterLoadMapPostHook(fn) after=fn end
function RegisterConsoleCommandHandler(key,fn) commands[key]=fn end
function IsInGameThread() return true end
function ExecuteInGameThread(fn) callbacks[#callbacks+1]=fn end
function ExecuteInGameThreadWithDelay(ms,fn)
    assert(ms>0)
    timers[#timers+1]={at=time+ms,fn=fn}
end
function StaticFindObject(key)
    static=static+1
    if key==nativePath then baseLookups=baseLookups+1; return base end
    if key:find("Default__BP_WallSocket_Data_C",1,true) then dataSearches=dataSearches+1 end
    if fake then
        if key:find("Default__BP_WallSocket_Data_C",1,true) then ticks=ticks+23
        elseif key:find("PersistentLevel.Socket_",1,true) then ticks=ticks+1 end
    end
    if key:find("^/Script/") or key:find(":AttachSpawnedActor$") or key:find(":Tick$") then return bp end
    return objects[key]
end
function FindAllOf(key)
    globals=globals+1
    if key==class then return sockets end
end
function FindFirstOf(key)
    assert(key=="VoyagePlayerController")
    controllerSearches=controllerSearches+1
    return controller
end
function print(line)
    messages[#messages+1]=line
    assert(not line:find("failed") and not line:find("Could not"),line)
end
local function advance(ms)
    local deadline=time+ms
    while true do
        while #callbacks>0 do table.remove(callbacks,1)() end
        table.sort(timers,function(a,b) return a.at<b.at end)
        if not timers[1] or timers[1].at>deadline then break end
        local timer=table.remove(timers,1)
        time=timer.at
        timer.fn()
    end
    time=deadline
end
local function perf(command)
    local result
    assert(commands.bws_perf("",{command},{Log=function(_,line) result=line end}))
    return result
end
require("main")
advance(0)
if kit then
    advance(6000)
    local original=globals
    kit(function() advance(0); return default.Range end)
    assert(globals==original and #timers==0 and pairsMade==0)
    return table.concat(messages)
end
if plain then
    assert(commands.bws_perf==nil and commands.bws_line==nil)
    if optimized and not previous then
        assert(commands.bws_rescan and not commands.bws_quote and not commands.bws_payment)
    end
end
if optimized and (paired or n==0) then
    assert(#timers==0, "settled group has an unnecessary timer")
end
advance(3000)
assert(default.Range==((optimized and n==0) and 500 or (optimized and 10000 or 5000)) and (n==0 or sockets[n].Range==1))
if optimized then assert(dataSearches==0,"searched for an unloaded Data blueprint") end
globals, controllerSearches, distances, components, static = 0, 0, 0, 0, 0
if not plain then perf("start") end
advance(seconds*1000)
local summary
if not plain then
    summary=perf("stop")
    assert(summary:find("stopped"))
    assert(tonumber(summary:match("FindAllOf=(%d+)"))==globals)
    assert(tonumber(summary:match("FindFirstOf=(%d+)"))==controllerSearches)
end
assert(pairsMade==0)
if optimized then
    assert(globals==0 and controllerSearches==0 and static==0,summary)
    assert(#timers==0 and #callbacks==0)
    if not plain then
        assert(tonumber(summary:match("passes=(%d+)"))==0,summary)
        assert(tonumber(summary:match("StaticFindObject=(%d+)"))==0,summary)
    end
    assert(distances==0,distances)
    assert(components==0,components)
else
    assert(globals==5*seconds and controllerSearches==seconds,summary)
    assert(distances==(paired and 0 or seconds*n*(n-1)/2))
    assert(components==(paired and 0 or seconds*n))
end
local measured,lookups=distances,components
local lifecycle
if optimized and n==0 then
    -- Simulate streaming unrelated actors. Only count work in the two hooks.
    local otherClass, classReads, fullNames = obj("/Game/OtherClass"), 0, 0
    function otherClass:GetFullName()
        fullNames = fullNames + 1
        return "BlueprintGeneratedClass /Game/Other.Actor_C"
    end
    local other = obj("/Game/World:PersistentLevel.Other")
    function other:GetClass() classReads=classReads+1; return otherClass end
    function other:IsA(parent)
        assert(parent==base and parent:IsValid())
        baseTests=baseTests+1
        return false
    end
    local ctx = {get=function() return other end}
    if not plain then perf("start") end
    for i=1,10000 do
        beginPlay(ctx)
        endPlay(ctx,2)
    end
    assert(globals==0 and static==0 and controllerSearches==0)
    assert(#callbacks==0 and #timers==0)
    lifecycle=("events=20000 classReads=%d fullNames=%d isA=%d baseLookups=%d"):format(
        classReads,fullNames,baseTests,baseLookups)
    if previous then
        assert(classReads==20000 and fullNames==20000 and baseTests==0,lifecycle)
        return lifecycle
    end
    assert(classReads==0 and fullNames==0 and baseTests==20000 and baseLookups==1,lifecycle)
    if not plain then
        assert(perf("stop"):find("passes=0 ",1,true))
        local report=table.concat(messages)
        assert(report:find("hook=BeginPlay calls=10000 ",1,true),report)
        assert(report:find("hook=EndPlay calls=10000 ",1,true),report)
        assert(report:find("filtered=20000 ",1,true),report)
        -- No control polling during the 20+20 second lifecycle comparison.
        messages={}
        assert(perf("hooks"):find("fullNames",1,true))
        beginPlay(ctx)
        endPlay(ctx,2)
        assert(classReads==2 and fullNames==2 and baseTests==20000)
        advance(20000)
        beginPlay(ctx)
        endPlay(ctx,2)
        advance(20000)
        report=table.concat(messages)
        assert(report:find("fullNames events=2 filtered=0 ",1,true),report)
        assert(report:find("classFilter events=2 filtered=2 ",1,true),report)
        assert(globals==0 and static==0 and #timers==0 and perf(nil):find("stopped"))
        perf("hooks")
        perf("stop")
        beginPlay(ctx)
        assert(baseTests==20003 and classReads==2)
        advance(41000)
        assert(#timers==0 and perf(nil):find("stopped"))
        classReads,fullNames=0,0
    end
    -- A third-party subclass and a CDO must still fail the exact checks.
    other.IsA=isSocket
    beginPlay(ctx)
    endPlay(ctx,2)
    default.GetClass, default.IsA=function() return bp end, isSocket
    beginPlay({get=function() return default end})
    assert(#callbacks==0 and classReads==2 and fullNames==2 and default.Range==500)
end
if n>=2 then
    -- A silent position change alone must not trigger background pairing.
    local a,b=sockets[1],sockets[2]
    a.peer,b.peer=nil,nil
    a.x=b.x+500
    if optimized then
        advance(4000)
        assert(not a.peer)
        if n==40 then
            local cursor=obj("/World.Cursor")
            cursor.SourceActor=a
            function cursor:GetWorld() return world end
            local item=obj("/Game/Data/Assets/Cable/DA_Module_WallSocket_Electric.DA_Module_WallSocket_Electric")
            function item:GetFullName() return "VoyageItem "..self.path end
            if not plain then perf("start") end
            place({get=function() return cursor end},{get=function() return item end})
            assert(not a.peer)
            advance(0)
            assert(a.peer==b and #timers==0)
            if not plain then
                assert(perf("stop"):find("FindAllOf=1 ",1,true))
                assert(table.concat(messages):find("reason=move ",1,true))
            end
        else
            commands.bws_rescan("",{}, {Log=function() end})
        end
    end
    advance(1500)
    assert(a.peer==b and pairsMade==1)
    advance(1500)
    assert(pairsMade==1)
elseif optimized then
    -- Same-tick construction callbacks must coalesce into one class lookup.
    local a=add(1)
    notify[path]()
    notify[path]()
    beginPlay({get=function() return a end})
    advance(0)
    assert(globals==1 and a.Range==1)
    local b=add(2)
    b.x=a.x+501
    beginPlay({get=function() return b end})
    advance(0)
    assert(globals==2 and b.Range==1 and not a.peer)
    endPlay({get=function() return a end},2)
    a.gone=true
    objects[a.path]=nil
    advance(1100)
    assert(globals==3)
    advance(1100)
    assert(globals==3 and not b.peer)
    -- Old queued work and cached paths cannot leak into the next map.
    notify[path]()
    before()
    base.gone=true
    base=obj(nativePath)
    function base:IsClass() return true end
    sockets={}
    after()
    advance(0)
    assert(globals==8 and baseLookups==2)
    local replacement=add(1)
    replacement.x=b.x+20
    local checked=baseTests
    beginPlay({get=function() return replacement end})
    assert(baseTests==checked+1 and replacement.Range==1)
    notify[path]()
    advance(1100)
    assert(globals==9 and pairsMade==0 and not replacement.peer)
    local pawn=controller.Pawn
    controller.Pawn=nil
    advance(1100)
    local late=add(2)
    late.x=replacement.x+500
    notify[path]()
    advance(0)
    assert(pairsMade==0)
    controller.Pawn=pawn
    advance(1100)
    assert(pairsMade==1 and late.peer==replacement)
    advance(3000)
    assert(#timers==0)
    -- Data can load on demand, before its first placed instance.
    local data=obj((default.path:gsub("Electric","Data")))
    data.Range=500
    notify[(path:gsub("Electric","Data"))]()
    advance(0)
    assert(data.Range==10000 and dataSearches==1)
    objects[data.path]=nil
end

if not plain and optimized and (n==0 or n==40) then
    -- Inject known costs to check stage attribution, independent of host timing.
    advance(3000)
    fake, messages, ticks=true,{},0
    assert(perf("compare"):find("Auto-stop",1,true))
    advance(41000)
    local log=table.concat(messages)
    assert(log:find("passes=20 ",1,true) and log:find("over_2ms=20 ",1,true),log)
    assert(log:find("stage=default.Data calls=20 total_ms=460.000 peak_ms=23.000 misses=20",1,true),log)
    local count=n==40 and 800 or 40
    assert(log:find("stage=resolve calls="..count.." total_ms="..count..".000",1,true),log)
    assert(log:find("passes=0 total_ms=0.000",1,true) and log:find("mode=events"),log)
    local _, spikes=log:gsub("BWS spike","")
    assert(spikes==5 and #timers==0,log)
    perf("compare")
    advance(2000)
    perf("stop")
    perf("start")
    advance(41000)
    assert(perf("stop"):find("passes=0 ",1,true))
    perf("compare")
    advance(1000)
    before()
    after()
    advance(45000)
    assert(#timers==0 and perf(nil):find("stopped"))
end
if optimized and n==0 then
    -- A failed IsA must fall back on this event and stay off until map travel.
    local actor=add(3)
    local attempts=0
    function actor:IsA() attempts=attempts+1; error("unsupported IsA overload") end
    local ctx={get=function() return actor end}
    beginPlay(ctx)
    assert(actor.Range==1 and attempts==1)
    actor.Range=500
    beginPlay(ctx)
    assert(actor.Range==1 and attempts==1)
end
return summary,measured,lookups,lifecycle
