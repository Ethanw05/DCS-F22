-- GPL-3.0-or-later. Independent route banks with explicit preview and activation.
local N=dofile(LockOn_Options.script_path..'Systems/Nav_Computer.lua')
local M={names={'PRIMARY','RECOVERY','ALTERNATE'}}
local function clone(source)
    local out=N.new({})
    for _,key in ipairs({'origin','route'}) do
        if source[key] then
            out[key]={}
            for k,v in pairs(source[key]) do
                if type(v)=='table' then
                    out[key][k]={};for a,b in pairs(v)do out[key][k][a]=b end
                else out[key][k]=v end
            end
        end
    end
    out.selected,out.range_index,out.automatic=source.selected,source.range_index,source.automatic
    if source.approach_spec then
        out.approach_spec={};for k,v in pairs(source.approach_spec)do out.approach_spec[k]=v end
    end
    return out
end
function M.new(primary)
    local self={banks={primary or N.new({}),N.new({}),N.new({})},active=1,preview=1,review=1}
    function self:cycle()self.preview=self.preview%3+1;self.review=1;return true,self.preview end
    function self:scroll(delta)
        self.review=math.max(1,math.min(math.max(1,#self.banks[self.preview].route-4),self.review+delta*5))
        return true
    end
    function self:copy()
        if self.preview==self.active then return false end
        self.banks[self.preview]=clone(self.banks[self.active]);return true,self.preview
    end
    function self:activate()
        local plan=self.banks[self.preview]
        if #plan.route==0 then return false end
        self.active=self.preview
        plan.direct_origin,plan.designation,plan.arrived=nil,nil,false
        return true,self.active
    end
    function self:publish(put)
        local plan=self.banks[self.preview]
        put('F22_PLAN_ACTIVE_TEXT',M.names[self.active])
        put('F22_PLAN_PREVIEW_NAME',M.names[self.preview])
        put('F22_PLAN_PREVIEW_TEXT',M.names[self.preview]..' / '..#plan.route)
        put('F22_PLAN_ACTIVE',self.active);put('F22_PLAN_PREVIEW',self.preview)
        for i=1,5 do
            local position=self.review+i-1
            local w=plan.route[position]
            put('F22_PLAN_REVIEW_'..i,w and string.format('%02d W%03d %s',position,w.id,w.name) or '')
        end
    end
    return self
end
return M
