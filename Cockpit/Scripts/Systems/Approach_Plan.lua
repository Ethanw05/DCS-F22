-- GPL-3.0-or-later. Pilot-entered procedure fix roles; radio guidance remains independent.
local M={}
local function index(route,id)
    for i,w in ipairs(route)do if w.id==id then return i end end
end
function M.new()
    local self={iaf=0,faf=0,map=0,active=false,missed=false,requested=false,suspended=false}
    function self:configure(role,id,plan)
        if self.active or not ({iaf=true,faf=true,map=true})[role] or not index(plan.route,id) then return false end
        self[role]=id;return true,id
    end
    function self:validate(plan)
        local i,f,m=index(plan.route,self.iaf),index(plan.route,self.faf),index(plan.route,self.map)
        if not i or not f or not m then return false,'SET IAF / FAF / MAP' end
        if i>=f or f>=m then return false,'CHECK FIX ORDER' end
        if not plan.route[m+1] then return false,'ADD MISSED ROUTE' end
        -- Explicit altitude constraints belong to planned flight altitude, never terrain elevation.
        for n=i,#plan.route do
            local w=plan.route[n]
            if not w.msl then return false,'SET LEG ALTITUDES' end
        end
        return true,'READY - PILOT ENTERED'
    end
    function self:activate(plan)
        local ok,reason=self:validate(plan)
        if not ok then return false,reason end
        plan:select_id(self.iaf)
        self.active,self.missed,self.requested,self.suspended=true,false,false,false
        return true
    end
    function self:cancel()
        self.active,self.missed,self.requested,self.suspended=false,false,false,false
        return true
    end
    function self:go_missed()
        if not self.active or self.missed then return false end
        self.requested=true;return true
    end
    function self:sequencing(plan)
        if not self.active then return nil end
        local m=index(plan.route,self.map)
        if not m then self:cancel();return false end
        return self.missed or plan.selected<m
    end
    function self:update(plan,solution)
        if not self.active then return end
        local m=index(plan.route,self.map)
        if not m then self:cancel();return end
        -- An early go-around keeps the published lateral path to the MAP.
        -- It never commands a premature direct turn to the missed holding fix.
        if not self.missed and plan.selected==m and solution then
            local passed=solution.along and solution.length and solution.cross
                and solution.along>=solution.length and math.abs(solution.cross)<.3*1852
            -- Proximity is not MAP passage: a turn must not start before the fix.
            if passed or self.suspended then
                self.suspended=true
                if self.requested then
                    plan:step(1);self.missed,self.suspended=true,false
                end
            end
        end
    end
    function self:publish(put,plan,prefix)
        prefix=prefix or 'F22_PROCEDURE_'
        local ok,reason=self:validate(plan)
        local i,f,m=index(plan.route,self.iaf),index(plan.route,self.faf),index(plan.route,self.map)
        local state=reason
        if self.active then
            state=self.missed and 'MISSED APPROACH' or self.suspended and 'MAP - SEQUENCE SUSP'
                or self.requested and 'GO AROUND - TO MAP' or plan.selected>=f and 'FINAL APPROACH'
                or plan.selected>i and 'INTERMEDIATE' or 'INITIAL APPROACH'
        end
        put(prefix..'TEXT',state)
        put(prefix..'ACTIVE',self.active and 1 or 0)
        put(prefix..'GO_AROUND',self.active and (self.requested or self.missed) and 1 or 0)
        put(prefix..'SUSPENDED',self.active and self.suspended and 1 or 0)
        put(prefix..'READY',ok and 1 or 0)
        for _,r in ipairs({'iaf','faf','map'})do
            put(prefix..r:upper(),self[r])
        end
        local w=plan.route[plan.selected]
        put(prefix..'ALT_TEXT',w and w.msl and string.format('LEG ALT %.0f FT MSL',w.msl/.3048) or 'LEG ALT --')
    end
    return self
end
return M
