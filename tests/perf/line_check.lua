local key, command, messages, writes, draws = nil, nil, {}, 0, 0
local function object()
    return {IsValid = function(self) return not self.dead end}
end
local asset, library, drawer, material, component = object(), object(), object(), object(), object()
asset.Range, asset.ConnectionLineMaterial = 16000, material
local entry = {defaultPath="electric"}
local paths = {
    electric = asset,
    ["/Script/Engine.Default__SubsystemBlueprintLibrary"] = library,
    ["/Script/Voyage.VoyageDrawingSubsystem"] = object(),
    ["/Script/Voyage.VoyageDrawingSubsystem:DrawVoyageLine"] = object(),
}
local current = {position={X=0,Y=0,Z=0}, lineTarget={X=11200,Y=0,Z=0}, count=112,
    world=1, component=2, time=0}
function library:GetWorldSubsystem(context, class)
    assert(context==component and class==paths["/Script/Voyage.VoyageDrawingSubsystem"])
    return drawer
end
function drawer:DrawVoyageLine(a,b,m,t,d,attach)
    assert(a==current.position and b==current.lineTarget and m==material and t==10 and d==0 and not attach)
    assert(asset.Range==500)
    draws=draws+1
end
function StaticFindObject(path) writes=writes+1; return paths[path] end
function RegisterConsoleCommandHandler(name,fn) assert(name=="bws_line");command=fn end
Key,ModifierKey,EGameThreadMethod={L=1},{CONTROL=2,ALT=3},{EngineTick=4}
function RegisterKeyBind(k,mods,fn) assert(k==1 and mods[1]==2 and mods[2]==3);key=fn end
function ExecuteInGameThread(fn,id) assert(id==4);fn() end
function IsInGameThread() return true end
local report=print
function print(msg) messages[#messages+1]=msg end
local line=require("bws_line")
local function frame(i)
    current.time=math.floor(i/10)
    line.frame(component,entry,16000,i/60,current)
end
local function mode(name) assert(command("",{name},{Log=function() end})) end
frame(0)
assert(asset.Range==500 and draws==1)
for i=1,60 do frame(i) end
assert(draws==61 and writes==4)
key()
for i=61,1080 do
    local old=draws
    frame(i)
    if i==120 or i==840 then assert(asset.Range==16000 and draws==old) end
    if i==360 then assert(asset.Range==500 and draws==old) end
    if i==600 then assert(asset.Range==500 and draws==old+1) end
end
local all=table.concat(messages)
local _,count=all:gsub("mean=16.67 p95=16.67","")
assert(count==4 and all:find("complete, returning to cached"),all)
line.clear()
assert(asset.Range==16000)
mode("short")
frame(1081)
assert(asset.Range==500)
mode("full")
frame(1082)
assert(asset.Range==16000)
mode("cached")
current.lineTarget.X=500
frame(1083)
assert(asset.Range==16000)
current.lineTarget.X=11200
frame(1084)
line.reset()
assert(asset.Range==16000)
drawer.dead=true
frame(1085)
assert(asset.Range==16000 and messages[#messages]:find("falling back to full"))
report("Preview modes, 4x4 s HUD sampling, cancellation, map reset and fallback passed")
