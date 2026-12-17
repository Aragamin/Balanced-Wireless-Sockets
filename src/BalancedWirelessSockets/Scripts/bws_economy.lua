local economy = {}

local unitsPerCable = 100
local maxCables = 65535
local recordPrefix = "BWS3"

function economy.cableCount(separation)
    if type(separation) ~= "number" or separation ~= separation or separation < 0 or
        separation > maxCables * unitsPerCable then
        return nil
    end
    return math.ceil(separation / unitsPerCable)
end

local function validAmount(count)
    return type(count) == "number" and count >= 1 and count <= maxCables and count % 1 == 0
end

local function validId(id)
    return type(id) == "string" and #id <= 21 and id:match("^%-?[1-9]%d*$") ~= nil
end

function economy.receipt(state, partner, paid)
    if (state == "pending" or state == "paired") and validId(partner) and validAmount(paid) then
        return ("%s:%s:%s:%d"):format(recordPrefix, state, partner, paid)
    end
end

function economy.newLedger()
    local records = {}
    local refunds = {}
    local ledger = {}

    function ledger:recordBuild(socket, partner, paid)
        if not validId(socket) or not validId(partner) or socket == partner or not validAmount(paid) or
            records[socket] then
            return false
        end
        records[socket] = {state = "pending", partner = partner, paid = paid}
        return true
    end

    function ledger:canPair(socket, partner)
        local first, second = records[socket], records[partner]
        if first and second then
            return false
        end
        local record = first or second
        if record then
            return record.state == "pending" and record.partner == (first and partner or socket)
        end
    end

    function ledger:confirmPair(socket, partner)
        if self:canPair(socket, partner) ~= true then
            return false
        end
        local paid = (records[socket] or records[partner]).paid
        records[socket] = {state = "paired", partner = partner, paid = paid}
        records[partner] = {state = "paired", partner = socket, paid = paid}
        return true
    end

    function ledger:hasRecord(socket)
        return records[socket] ~= nil
    end

    function ledger:amount(socket)
        local record = records[socket]
        return record and record.paid
    end

    function ledger:partner(socket)
        local record = records[socket]
        if record and record.state == "paired" then
            return record.partner
        end
    end

    function ledger:beginDismantle(socket, livePartner)
        local record = records[socket]
        if not record or refunds[socket] then
            return nil
        end
        local other
        if record.state == "paired" then
            if record.partner ~= livePartner or refunds[livePartner] then
                return nil
            end
            local mirror = records[livePartner]
            if not mirror or mirror.state ~= "paired" or mirror.partner ~= socket or mirror.paid ~= record.paid then
                return nil
            end
            other = livePartner
        end
        local transaction = {socket = socket, partner = other, recordPartner = record.partner,
            paid = record.paid, included = false}
        refunds[socket] = transaction
        if other then
            refunds[other] = transaction
        end
        return transaction
    end

    function ledger:finishDismantle(transaction, succeeded)
        if not transaction or refunds[transaction.socket] ~= transaction then
            return false
        end
        local socket, partner = transaction.socket, transaction.partner
        local paidOut = succeeded == true and transaction.included
        refunds[socket] = nil
        if partner then
            refunds[partner] = nil
        end
        if paidOut then
            records[socket] = nil
            if partner then
                records[partner] = nil
            end
        end
        return paidOut
    end

    function ledger:finishRefund(transaction, delivered)
        local socket, partner = transaction.socket, transaction.partner
        if refunds[socket] ~= transaction then
            return false
        end
        local remaining = transaction.paid - delivered
        transaction.included = true
        self:finishDismantle(transaction, true)
        if remaining > 0 then
            if partner then
                self:recordBuild(partner, socket, remaining)
            else
                self:recordBuild(socket, transaction.recordPartner, remaining)
            end
        end
        return true
    end

    function ledger:forgetUnpaired(socket)
        local record = records[socket]
        if not record or record.state ~= "paired" or refunds[socket] then
            return
        end
        local mirror = records[record.partner]
        records[socket] = nil
        if mirror and mirror.state == "paired" and mirror.partner == socket then
            records[record.partner] = nil
        end
    end

    function ledger:save(socket)
        local record = records[socket]
        if record then
            return economy.receipt(record.state, record.partner, record.paid)
        end
    end

    function ledger:restore(socket, payload)
        if not validId(socket) or type(payload) ~= "string" or #payload > 48 or records[socket] then
            return false
        end
        local state, partner, count = payload:match("^" .. recordPrefix .. ":(%a+):(%-?%d+):(%d+)$")
        local paid = tonumber(count)
        if (state ~= "pending" and state ~= "paired") or not validId(partner) or partner == socket or not validAmount(paid) then
            return false
        end
        records[socket] = {state = state, partner = partner, paid = paid}
        return true
    end

    return ledger
end

return economy
