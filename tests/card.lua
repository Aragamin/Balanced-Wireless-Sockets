-- Builder tick, without a running UE process. Enforce the stock hierarchy:
-- leave ItemNameBox untouched and mount a single, passive row per WidgetTree.
local placement = require("bws_placement")
local clock, language, hook, stock, price = 0, "ru-RU", nil, 62, 49
local writes, made, failures = 0, 0, {}
local function object(fields)
    local obj = fields or {}
    function obj:GetAddress() return self end
    function obj:IsValid() return not self.dead end
    return obj
end
local function display(value) return {ToString = function() return value end} end
local transforms, names, plans, x = 0, 0, 0, 0
local function widget(kind)
    local w = object({kind = kind, children = {}})
    function w:SetVisibility(v) assert(v == 1 or v == 3) self.visibility = v end
    function w:SetWidthOverride(v) self.width = v end
    function w:SetHeightOverride(v) self.height = v end
    function w:SetMinDesiredWidth(v) self.minWidth = v end
    function w:SetFontSize(v) self.font = v end
    function w:SetJustification(v) self.align = v end
    function w:SetColorAndOpacity(v) self.color = v.SpecifiedColor end
    function w:SetBrushColor(v) self.bg = v end
    function w:SetBrushFromTexture(v,match) assert(not match) self.image = v end
    function w:SetText(value) writes = writes + 1 self.text = value end
    function w:SetPadding(v) self.padding = v end
    function w:SetSize(v) self.size = v end
    function w:SetVerticalAlignment(v) self.vertical = v end
    function w:AddChild(child)
        assert(not child.parent)
        self.children[#self.children+1] = child
        child.parent = self
        return widget("Slot")
    end
    w.AddChildToHorizontalBox, w.AddChildToVerticalBox = w.AddChild, w.AddChild
    return w
end

local world, cable = object(), object({Name = display("Электрокабель"), Icon = object()})
local cursor = object({CurrentItem = object({Name = display("Настенная электрическая розетка")}),
    AttachToComponent = object(), CanPlace = true})
function cursor:GetWorld() return world end
function cursor:K2_GetComponentToWorld()
    transforms = transforms + 1
    return {Translation = {X=x,Y=0,Z=0}}
end
function cursor.CurrentItem.Name:ToString()
    names = names + 1
    return "Настенная электрическая розетка"
end
local hud = {WidgetTree = object(), StatusContainer = widget("VerticalBox"), ItemNameBox = widget("TextBlock"),
    ["As BP Fabrication Placement Component"] = cursor}
local entry = {cablePath = "cable", kind = "Electric"}
local failWidget, cableLookups = false, 0
function StaticFindObject(path)
    if path == "cable" then cableLookups = cableLookups+1; return cable end
    if path:find("KismetInternationalizationLibrary",1,true) then
        return object({GetCurrentLanguage = function() return display(language) end})
    end
    if path:find("GameplayStatics",1,true) then return object({GetRealTimeSeconds = function() return clock end}) end
    if path:find(":Tick",1,true) then return object() end
    local kind = path:match("^/Script/UMG%.(%w+)$")
    if kind then return object({kind = kind}) end
end
function StaticConstructObject(class, tree, name, flags)
    assert(tree == hud.WidgetTree and name == "None" and flags == 0x40)
    made = made+1
    if failWidget then return nil end
    return widget(class.kind)
end
function FName(s) return s end
function FText(s) return s end
function RegisterHook(_,fn) hook = fn end
function IsInGameThread() return true end
local realPlan = placement.findPlan
placement.findPlan = function()
    plans = plans + 1
    return price and {count = price}
end
local register, reset = placement.new(nil,function(item) return item and entry end,5000,
    function(msg) failures[#failures+1]=msg end,function(_,_,item) assert(item==cable); return stock end,function() return world end)
register()
local function tick(dt)
    clock = clock + (dt or 0.15)
    hook({get = function() return hud end})
end
tick()
assert(cableLookups==1)
assert(#failures==0,failures[1])
local root = assert(hud.StatusContainer.children[1])
local row = root.children[1].children
local icon, lines, amount = row[2], row[3].children, row[4].children[1]
assert(root.visibility == 3 and icon.children[1].image == cable.Icon)
assert(lines[1].text == "Электрокабель" and lines[2].text == "В рюкзаке  62")
assert(amount.text == "≈ 49" and not hud.ItemNameBox.text)
local normal = amount.color
local previousWrites, previousWidgets = writes, made
for i = 1,120 do tick(1/60) end
print(("Stationary preview, 121 ticks: transforms=%d itemNames=%d plans=%d"):format(transforms,names,plans))
assert(transforms <= 25 and names == 0 and plans >= 7 and plans <= 9)
assert(made == previousWidgets and writes == previousWrites)
stock = 42
tick()
assert(lines[2].text == "Не хватает  7" and lines[2].color == amount.color and amount.color ~= normal)
assert(not hud.ItemNameBox.text and not hud.ItemNameBox.color)
stock, language, cable.Icon = 49, "de-DE", nil
tick()
assert(lines[2].text == "Im Rucksack  49" and amount.color == normal and icon.visibility == 1)
local catalogs = require("bws_locale").catalogs
cable.Name = display("<MISSING STRING TABLE ENTRY>")
for code, text in pairs(catalogs) do
    language = code
    for _, kind in ipairs({"Electric", "Water", "Gas", "Fuel"}) do
        entry.kind, stock = kind, 49
        tick()
        assert(lines[1].text == text[kind] and lines[2].text == text.stock .. "  49", code)
        stock = 42
        tick()
        assert(lines[2].text == text.shortage .. "  7", code)
    end
end
language, entry.kind, cable.Name = "de-DE", "Electric", display("Original")
stock = nil
tick()
assert(lines[1].text == "Original")
assert(lines[2].visibility == 1 and amount.text == "≈ 49")
cursor.CanPlace = false
tick()
assert(root.visibility == 1)
cursor.CanPlace, price = true, nil
tick()
assert(root.visibility == 1)
price, stock = 12, 14
tick(0.3)
assert(root.visibility == 3 and amount.text == "≈ 12" and #hud.StatusContainer.children == 1)
-- Two small moves together exceed the threshold. Neither a stationary
-- preview nor a stream of short steps may postpone the full refresh.
local baseline = plans
x, price = 15, 13
tick(0.105)
assert(plans == baseline and amount.text == "≈ 12")
x = 30
tick(0.045)
assert(plans == baseline)
tick(0.060)
assert(plans == baseline+1 and amount.text == "≈ 13")
tick(0.11)
tick(0.10)
assert(plans == baseline+1)
price = 14
tick(0.05)
assert(plans == baseline+2 and amount.text == "≈ 14")
-- Surface changes and clock resets must bypass the sampling interval.
cursor.AttachToComponent, price = object(), 15
tick(0.01)
assert(plans == baseline+3 and amount.text == "≈ 15")
tick(0.11)
price = 12
tick(-0.02)
assert(plans == baseline+4 and amount.text == "≈ 12" and names == 0)
cursor.SourceActor = object()
tick()
assert(root.visibility == 1)
cursor.SourceActor = nil
reset()
hud.StatusContainer, hud.WidgetTree = widget("VerticalBox"), object()
tick()
assert(#hud.StatusContainer.children == 1 and hud.StatusContainer.children[1] ~= root)
reset()
hud.StatusContainer, hud.WidgetTree, failWidget = widget("VerticalBox"), object(), true
tick()
assert(#failures == 1 and #hud.StatusContainer.children == 0 and hud.ItemNameBox.text:find("≈ 12",1,true))
assert(names == 1)
print("Cable card checks passed")

-- Run the real quote and line together. The drawing path must never become
-- the source of the range or price used for payment.
reset()
local renderer, material, mathLibrary = object(), object(), object()
local default = object({Range=11000, ConnectionLineMaterial=material})
local origin = {X=10300, Y=0, Z=0}
local peer = object({PairedModule={
    GetWeakPtr=function() return {Get=function() end} end,
    GetObjectID=function() return {GetAssetPathName=function() return display("None") end} end,
}})
local renders, locations, resolves, limit = 0, 0, 0, 11000
function peer:GetWorld() return world end
function peer:IsActorBeingDestroyed() return false end
function peer:IsValidSurfacePairing(surface) return surface==cursor.AttachToComponent end
function peer:K2_GetActorLocation() locations=locations+1; return origin end
peer.VoyageModuleSocketView = object({K2_GetComponentLocation=function() return {X=origin.X,Y=0,Z=12} end})
function mathLibrary:TransformLocation(transform,offset)
    return {X=transform.Translation.X,Y=0,Z=offset.Z}
end
function renderer:DrawVoyageLine(a,b,m,t,d,attach)
    assert(a.X==x and b.X==origin.X and m==material and t==10 and d==0 and attach==nil)
    assert(default.Range==500)
    renders=renders+1
end
entry.defaultPath="mock socket class"
local priorFind = StaticFindObject
function StaticFindObject(path)
    if path=="peer" then return peer end
    if path==entry.defaultPath then return default end
    if path:find("KismetMathLibrary",1,true) then return mathLibrary end
    if path:find("DrawingSubsystem",1,true) then return object() end
    if path:find("SubsystemBlueprintLibrary",1,true) then
        resolves=resolves+1
        return object({GetWorldSubsystem=function(_,context) assert(context==cursor); return renderer end})
    end
    return priorFind(path)
end
local paths={"peer"}
hud.StatusContainer, hud.WidgetTree, failWidget = widget("VerticalBox"), object(), false
x, stock, failures = 0, 110, {}
placement.findPlan = realPlan
register, reset = placement.new(function(actor) if actor==peer then return entry end end,
    function() return entry end, function() return limit end,
    function(msg) failures[#failures+1]=msg end, function() return stock end,
    function() return world end, function() return paths end)
register()
for i=1,120 do tick(1/60) end
local function priceText() return hud.StatusContainer.children[1].children[1].children[4].children[1].text end
assert(priceText()=="≈ 103" and renders==120 and resolves==1 and locations<=9 and #failures==0)
cursor.CanPlace=false
tick()
assert(default.Range==11000 and renders==120)
cursor.CanPlace=true
origin.X=500
tick()
assert(priceText()=="≈ 5" and default.Range==11000 and renders==120)
origin.X=10300
tick(0.3)
assert(renders==121 and default.Range==500)
paths={}
tick()
assert(default.Range==11000 and renders==121)
paths={"peer"}
tick()
assert(default.Range==500 and renders==122)
-- A settings change supersedes the older range, even if the HUD is still open.
limit, default.Range = 10000, 10000
tick()
assert(default.Range==10000 and renders==122)
limit, default.Range = 20000, 20000
tick()
assert(default.Range==500 and renders==123)
reset()
assert(default.Range==20000)
hud.StatusContainer, hud.WidgetTree=widget("VerticalBox"), object()
renderer.dead=true
tick()
assert(default.Range==20000 and #failures==1 and priceText()=="≈ 103")
renderer.dead=false
tick(0.3)
assert(default.Range==20000 and #failures==1)
reset()
hud.StatusContainer, hud.WidgetTree=widget("VerticalBox"), object()
tick()
assert(default.Range==500 and renders==124)
reset()
assert(default.Range==20000)
print("Long preview, cancellation, range edits, fallback and world reset passed")
