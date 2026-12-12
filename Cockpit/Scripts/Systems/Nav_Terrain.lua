-- GPL-3.0-or-later. Bounded elevation shading from the installed terrain database.
local N=dofile(LockOn_Options.script_path..'Systems/Nav_Computer.lua')
-- grid x grid tiles; the map radius spans grid/2 cells.
local M={grid=9}
M.slots=M.grid*M.grid
local G,HALF=M.grid,(M.grid-1)/2
function M.new(terrain)
    local self={enabled=false,cells={},cursor=1}
    function self:toggle()self.enabled=not self.enabled;return true end
    function self:publish(put,own,range,powered)
        put('F22_NAV_TERRAIN_SELECTED',self.enabled and 1 or 0)
        local available=self.enabled and powered and own and own.position_valid
            and terrain and type(terrain.GetHeight)=='function' and N.finite(range) and range>0
        put('F22_NAV_TERRAIN_VALID',available and 1 or 0)
        if not available then return end
        local cell=range*N.M_PER_NM/(G/2)
        local n,e=math.floor(own.x/cell),math.floor(own.y/cell)
        if self.n~=n or self.e~=e or self.range~=range then
            local previous = self.cells
            self.cells = {}
            if self.range == range then
                for i=1,M.slots do
                    local row = math.floor((i-1)/G) + n-self.n
                    local col = (i-1)%G + e-self.e
                    if row>=0 and row<G and col>=0 and col<G then
                        self.cells[i] = previous[row*G+col+1]
                    end
                end
            end
            self.n,self.e,self.range,self.cursor=n,e,range,1
        end
        -- Eight bounded queries per 50-ms device update, never a full terrain scan.
        for _=1,8 do
            while self.cursor<=M.slots and self.cells[self.cursor] do self.cursor=self.cursor+1 end
            if self.cursor>M.slots then break end
            local k=self.cursor;self.cursor=k+1
            local north,east=(n+math.floor((k-1)/G)-HALF+.5)*cell,(e+(k-1)%G-HALF+.5)*cell
            local ok,h=pcall(terrain.GetHeight,north,east)
            if ok and N.finite(h) and h>=-500 and h<10000 then
                self.cells[k]={n=north,e=east,level=h<500 and 1 or h<1500 and 2 or h<2500 and 3 or 4}
            end
        end
        local heading=own.map_heading or own.heading
        local sn,cs=math.sin(heading),math.cos(heading)
        local scale=N.radius/(range*N.M_PER_NM)
        put('F22_NAV_TERRAIN_ROT',heading)
        for i=1,M.slots do
            local p=self.cells[i];local root=string.format('F22_NAV_TERRAIN_%02d_',i)
            local x,y
            if p then
                local dn,de=p.n-own.x,p.e-own.y
                x,y=(de*cs-dn*sn)*scale,(dn*cs+de*sn)*scale
            end
            -- Entire rotated square must remain within the compass aperture.
            local visible=p and math.sqrt(x*x+y*y)+N.radius*math.sqrt(2)/G<N.radius
            put(root..'LEVEL',visible and p.level or 0)
            put(root..'X',x or 0);put(root..'Y',y or 0)
        end
    end
    return self
end
return M
