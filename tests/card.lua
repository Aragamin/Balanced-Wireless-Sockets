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
function cursor:K2_GetComponentToWorld() return {Translation = {X=0,Y=0,Z=0}} end
local hud = {WidgetTree = object(), StatusContainer = widget("VerticalBox"), ItemNameBox = widget("TextBlock"),
    ["As BP Fabrication Placement Component"] = cursor}
local entry = {cablePath = "cable"}
local failWidget = false
function StaticFindObject(path)
    if path == "cable" then return cable end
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
placement.findPlan = function() return price and {count = price} end
local register, reset = placement.new(nil,function(item) return item and entry end,5000,
    function(msg) failures[#failures+1]=msg end,function() return stock end,function() return world end)
register()
local function tick(dt)
    clock = clock + (dt or 0.15)
    hook({get = function() return hud end})
end
tick()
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
assert(made == previousWidgets and writes == previousWrites)
stock = 42
tick()
assert(lines[2].text == "Не хватает  7" and lines[2].color == amount.color and amount.color ~= normal)
assert(not hud.ItemNameBox.text and not hud.ItemNameBox.color)
stock, language, cable.Icon = 49, "de-DE", nil
tick()
assert(lines[2].text == "Im Rucksack  49" and amount.color == normal and icon.visibility == 1)
stock = nil
tick()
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
print("Cable card checks passed")
