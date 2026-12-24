-- A passive row in the stock builder. The builder owns its lifetime and layout.
local card = {}
local locale = require("bws_locale")

function card.stock(stock, count, format, text)
    if type(stock) ~= "number" then return "" end
    text = text or locale.current()
    if stock < count then return text.shortage .. "  " .. format(count - stock) end
    return text.stock .. "  " .. format(stock)
end

local function valid(obj)
    return obj and obj:IsValid()
end

local function padding(x, y)
    return {Left = x, Top = y, Right = x, Bottom = y}
end

local function paint(label, color)
    label:SetColorAndOpacity({SpecifiedColor = color, ColorUseRule = 0})
end

-- Linear Slate colors. The warm accent follows the game's build heading.
local white = {R = 0.96, G = 0.96, B = 0.96, A = 1}
local muted = {R = 0.54, G = 0.63, B = 0.68, A = 1}
local amber = {R = 1, G = 0.345, B = 0.075, A = 1}
local red = {R = 1, G = 0.165, B = 0.12, A = 1}

local function create(widget)
    local tree, parent = widget.WidgetTree, widget.StatusContainer
    assert(valid(tree) and valid(parent), "builder container missing")
    local function make(kind)
        local class = StaticFindObject("/Script/UMG." .. kind)
        assert(valid(class), kind .. " unavailable")
        local w = StaticConstructObject(class, tree, FName("None"), 0x40)
        assert(valid(w), "could not construct " .. kind)
        w:SetVisibility(3) -- HitTestInvisible
        return w
    end
    local function text(size)
        local w = make("TextBlock")
        w:SetFontSize(size)
        return w
    end
    local function border(color, x, y)
        local w = make("Border")
        w:SetPadding(padding(x, y))
        w:SetBrushColor(color)
        return w
    end

    local root = border({R = 0.008, G = 0.014, B = 0.018, A = 0.89}, 0, 0)
    root:SetVisibility(1) -- Collapsed until the first complete price is ready.
    local row = make("HorizontalBox")
    root:AddChild(row)
    local railBox, rail = make("SizeBox"), border(amber, 0, 0)
    railBox:SetWidthOverride(2)
    railBox:AddChild(rail)
    row:AddChildToHorizontalBox(railBox)
    local iconBox, image = make("SizeBox"), make("Image")
    iconBox:SetWidthOverride(26)
    iconBox:SetHeightOverride(26)
    iconBox:AddChild(image)
    local iconSlot = row:AddChildToHorizontalBox(iconBox)
    iconSlot:SetVerticalAlignment(2)
    iconSlot:SetPadding({Left = 5, Top = 0, Right = 0, Bottom = 0})
    local lines, name, stock = make("VerticalBox"), text(9), text(8)
    paint(name, white)
    lines:AddChildToVerticalBox(name)
    lines:AddChildToVerticalBox(stock)
    local body = row:AddChildToHorizontalBox(lines)
    body:SetPadding(padding(6, 4))
    body:SetVerticalAlignment(2)
    body:SetSize({SizeRule = 1, Value = 1})
    local badge, amount = make("Border"), text(12)
    badge:SetPadding(padding(6, 3))
    badge:SetVerticalAlignment(2)
    amount:SetJustification(1)
    amount:SetMinDesiredWidth(36)
    badge:AddChild(amount)
    row:AddChildToHorizontalBox(badge)

    local view = {root = root, name = name, stock = stock, amount = amount, rail = rail,
        iconBox = iconBox, image = image, badge = badge, owner = parent:GetAddress()}
    local slot = parent:AddChildToVerticalBox(root)
    assert(valid(slot), "cannot attach the cable row")
    slot:SetPadding({Left = 0, Top = 2, Right = 0, Bottom = 2})
    return view
end

local function update(view, path, stamp, name, amount, stock, shortage, cable)
    if view.visible and view.path == path and view.stamp == stamp then return end
    cable = cable or StaticFindObject(path)
    local icon = valid(cable) and cable.Icon
    local address = icon and valid(icon) and icon:GetAddress() or false
    if view.texture ~= address then
        if address then view.image:SetBrushFromTexture(icon, false) end
        view.iconBox:SetVisibility(address and 3 or 1)
        view.texture = address
    end
    if view.title ~= name then
        view.name:SetText(FText(name))
        view.title = name
    end
    if view.cost ~= amount then
        view.amount:SetText(FText(amount))
        view.cost = amount
    end
    if view.inventory ~= stock then
        view.stock:SetText(FText(stock))
        view.stock:SetVisibility(stock == "" and 1 or 3)
        view.inventory = stock
    end
    if view.shortage ~= shortage then
        local accent = shortage and red or amber
        view.badge:SetBrushColor({R = accent.R, G = accent.G, B = accent.B, A = 0.13})
        view.rail:SetBrushColor(accent)
        paint(view.stock, shortage and red or muted)
        paint(view.amount, accent)
        view.shortage = shortage
    end
    view.path, view.stamp = path, stamp
    if not view.visible then
        view.root:SetVisibility(3)
        view.visible = true
    end
end

function card.new(log)
    local view, failed
    local function hide()
        if view and view.visible then
            if valid(view.root) then view.root:SetVisibility(1) end
            view.visible = false
        end
    end
    local function render(widget, parent, ...)
        if not view or view.owner ~= parent:GetAddress() or not valid(view.root) then
            hide()
            view = create(widget)
        end
        update(view, ...)
    end
    local function show(widget, ...)
        if failed then return false end
        local parent = widget.StatusContainer
        if not valid(parent) or not valid(widget.WidgetTree) then return false end
        local ok, reason = pcall(render, widget, parent, ...)
        if not ok then
            failed = true
            pcall(hide)
            log("Using compact cable text: " .. tostring(reason))
        end
        return ok
    end
    local function reset()
        view, failed = nil, nil
    end
    return show, hide, reset
end

return card
