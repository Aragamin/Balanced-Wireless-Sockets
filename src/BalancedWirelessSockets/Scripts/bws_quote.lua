local economy = require("bws_economy")
local quote = {}

local function valid(object)
    return object ~= nil and object:IsValid()
end

function quote.distance(left, right)
    local dx, dy, dz = left.X - right.X, left.Y - right.Y, left.Z - right.Z
    local value = math.sqrt(dx * dx + dy * dy + dz * dz)
    if value == value and value < math.huge then
        return value
    end
end

quote.estimate = economy.cableCount

function quote.hasPartnerReference(socket)
    local link = socket.PairedModule
    if link then
        local asset = link:GetObjectID():GetAssetPathName():ToString()
        return asset ~= "" and asset ~= "None"
    end
end

function quote.linkedSocket(socket)
    local soft = socket.PairedModule
    if not soft then
        return nil
    end
    local component = soft:GetWeakPtr():Get()
    if not valid(component) then
        local id = soft:GetObjectID()
        local asset = id:GetAssetPathName():ToString()
        local subPath = id:GetSubPathString():ToString()
        if asset == "" or asset == "None" or subPath == "" then
            return nil
        end
        component = StaticFindObject(asset .. ":" .. subPath)
    end
    if valid(component) then
        return component:GetOwner()
    end
end

return quote
