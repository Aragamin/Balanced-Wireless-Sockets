-- Compare the large-group broad phase with exact 3D distances. Enumerate
-- every legal choice (no successful connect) to check direction and priority.
local native, quote = require("bws_native"), require("bws_quote")
local actors, expected, actual = {}, {}, {}
local function actor(x,y,z)
    local a = {id=#actors+1, point={X=x,Y=y,Z=z}}
    actors[a.id]=a
    function a:GetAddress() return self.id end
    function a:IsValid() return true end
    function a:IsActorBeingDestroyed() return false end
    function a:K2_GetActorLocation() return self.point end
    function a:GetDistanceTo(b) return quote.distance(self.point,b.point) end
    return a
end
quote.hasPartnerReference=function(a) return a.peer~=nil end
quote.linkedSocket=function(a) return a.peer end
local function check()
    local function inspect(a)
        return {id=a.id, partner=a.partner, paid=a.paid, fresh=a.fresh, limit=5000, standard=500}
    end
    local function record(a,b)
        actual[#actual+1]=a.id.."/"..b.id
    end
    local blocked={}
    for _,a in ipairs(actors) do
        if a.peer then blocked[a.peer]=true end
        if a.partner then blocked[actors[a.partner]]=true end
    end
    for i,a in ipairs(actors) do
        for j=i+1,#actors do
            local b=actors[j]
            local priority
            if a.partner==j and b.partner==i and a.paid==b.paid then
                priority=1
            elseif not (a.partner or b.partner or blocked[a] or blocked[b]) then
                priority=(a.fresh or b.fresh) and 2 or 3
            end
            local d=a:GetDistanceTo(b)
            if priority and not a.peer and not b.peer and d>1 and d<=(priority==3 and 500 or 5000) then
                expected[#expected+1]={i=i,j=j,priority=priority,d=d}
            end
        end
    end
    table.sort(expected,function(a,b)
        if a.priority~=b.priority then return a.priority<b.priority end
        if a.d~=b.d then return a.d<b.d end
        if a.i~=b.i then return a.i<b.i end
        return a.j<b.j
    end)
    native.scan(actors,inspect,record,function(a) return (a.partner or a.fresh) and 5000 or 500 end)
    assert(#expected==#actual)
    for k,item in ipairs(expected) do
        local i,j=item.i,item.j
        if actors[j].fresh then i,j=j,i end
        assert(actual[k]==i.."/"..j)
    end
end
math.randomseed(501)
for round=1,60 do
    actors,expected,actual={},{},{}
    actor(0,0,0)
    actor(0,0,500)
    actor(0,0,501)
    actor(0,0,5000).fresh=true
    actor(0,0,5001).fresh=true
    actor(0,0,1)
    actor(0,0,-5000)
    actors[1].partner,actors[7].partner=7,1
    actors[1].paid,actors[7].paid=50,50
    actor(0,0,510).peer=actors[2]
    actor(0,0,520).partner=3
    for i=10,80 do
        local x,y,z=math.random(-600,600),math.random(-600,600),math.random(-600,600)
        if round%3==0 then x=x*15 elseif round%3==1 then y=y*15 else z=z*15 end
        actor(x,y,z).fresh=i%7==0
    end
    check()
end
print("Large-group 3D pairing checks passed")
