-- GPL-3.0-or-later. Original warning policy; not claimed ALR-94 recordings.
-- Hornet/Viper-style policy with our existing recordings: a one-shot new-emitter
-- tone, a lock tone that repeats while any emitter holds a fresh lock, and a
-- distinct repeating detected-launch alarm. No routine sweep or disappearing-
-- contact tones. The recordings are not claimed ALR-67/ALR-56M recordings.
local Receiver=dofile(LockOn_Options.script_path..'Systems/RWR_Computer.lua')
-- lock.wav is 0.6 s: replay every 1.2 s (tone + equal gap) while a lock persists;
-- a new lock may cut in early but never re-trigger inside one tone length.
local M={names={'new_contact','lock','launch'},lock_repeat=1.2,lock_min_gap=0.6}
local function observation(known,c)
    local level=Receiver.coasting(c)and 0 or c.signal
    local old=known[c.source]
    local acquired=level>0 and not old
    local locked=level==2 and (not old or old.level<2)
    return level,acquired,locked
end
function M.new()
    local a={known={},last_lock=nil}
    function a:update(contacts,powered,muted,alert,clock)
        if not powered then
            self.known={};self.last_lock=nil
            return {loop=nil,event=nil}
        end
        local present={};local added,locked,held=false,false,false
        for i=1,math.min(#contacts,16) do
            local c=contacts[i]
            local level,new_source,new_lock=observation(self.known,c)
            present[c.source]={level=level}
            added=added or new_source;locked=locked or new_lock
            held=held or level==2
        end
        self.known=present
        if not held then self.last_lock=nil end
        -- Muting updates identity history; unmuting never replays a backlog.
        if muted then return {loop=nil,event=nil} end
        if alert==3 then return {loop='launch',event=nil} end
        local since=self.last_lock and clock and clock-self.last_lock
        local due=held and (not since or since<0
            or since>=(locked and M.lock_min_gap or M.lock_repeat))
        if type(clock)~='number' then due=locked end -- No clock: onset tone only.
        if due then
            self.last_lock=clock
            return {loop=nil,event='lock',repeated=not locked}
        end
        return {loop=nil,event=added and 'new_contact' or nil}
    end
    return a
end
return M
