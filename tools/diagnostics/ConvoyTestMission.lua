-- Test-only independent physical weapon-spawn evidence. Never supplies targets.
F22ConvoyTestShots=0
local events={}
function events.onEvent(_,event)
    if not event or event.id~=world.event.S_EVENT_SHOT then return end
    if F22ConvoyTestShots>=8 or not event.initiator or not event.weapon then return end
    local ok,name,kind=pcall(function()
        return event.initiator:getName(),event.weapon:getTypeName()
    end)
    if not ok or name~="Raptor 1-1" or type(kind)~="string" then return end
    if not kind:lower():gsub("[^a-z0-9]",""):find("gbu39",1,true) then return end
    F22ConvoyTestShots=F22ConvoyTestShots+1
    env.info(string.format("F22_CONVOY_TEST_SHOT t=%.3f count=%d type=%s",timer.getTime(),F22ConvoyTestShots,kind))
end
world.addEventHandler(events)
