-- GPL-3.0-or-later. Bounded measured radar history for asynchronous RF association.
local M={capacity=128}
local function finite(v)return type(v)=='number' and v==v and math.abs(v)<1e9 end
local axes={'n','u','e','position_sigma_m'}
local function usable(o)
    if not finite(o.time)then return false end
    for _,axis in ipairs(axes)do if not finite(o[axis])then return false end end
    return o.position_sigma_m>=0
end
function M.at(history,stamp,output)
    if not history or history.count == 0 or not finite(stamp) then return end
    -- Accepted timestamps strictly increase. Search the chronological indices
    -- of the ring, rather than walking all 128 samples for every RF pairing.
    local first = history.head - history.count
    local lo, hi = 1, history.count
    for _ = 1, 8 do
        if lo > hi then break end
        local middle = math.floor((lo + hi) / 2)
        local sample = history.samples[(first + middle - 1) % M.capacity + 1]
        if sample.time == stamp then return sample end
        if sample.time < stamp then lo = middle + 1 else hi = middle - 1 end
    end
    if hi < 1 or lo > history.count then return end
    local a = history.samples[(first + hi - 1) % M.capacity + 1]
    local b = history.samples[(first + lo - 1) % M.capacity + 1]
    if b.time - a.time > .5 then return end
    local f = (stamp - a.time) / (b.time - a.time)
    local p = output or {}
    p.time = stamp
    for _,axis in ipairs(axes)do p[axis]=a[axis]*(1-f)+b[axis]*f end
    -- Preserve the existing interpolation error and both sensor epochs.
    p.position_sigma_m=p.position_sigma_m+math.sqrt(100*(b.time-a.time)^3/3)
    return p
end
function M.new()
    local state={tracks={}}
    function state:update(batch,now)
        local epoch=batch and batch.epoch
        if epoch~=self.epoch then self.tracks={};self.epoch=epoch end
        local contacts=batch and batch.contacts or {}
        for source in pairs(self.tracks)do if not contacts[source]then self.tracks[source]=nil end end
        local count=0
        for source,o in pairs(contacts)do
            count=count+1
            if count<=64 and usable(o) and now-o.time>=0 and now-o.time<=1 then
                local h=self.tracks[source]
                if not h then h={samples={},count=0,head=0,time=-1};self.tracks[source]=h end
                if o.time>h.time then
                    h.head=h.head%M.capacity+1;h.count=math.min(M.capacity,h.count+1);h.time=o.time
                    local p=h.samples[h.head] or {};h.samples[h.head]=p;p.time=o.time
                    for _,axis in ipairs(axes)do p[axis]=o[axis] end
                end
            end
        end
    end
    return state
end
return M
