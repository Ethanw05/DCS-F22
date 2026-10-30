-- Executed read-only inside DCS export. No parameter setters or scene truth.
local function get(name)
    local v=get_param_handle(name):get()
    assert(type(v)=="number" and v==v and math.abs(v)<1e12,"Invalid parameter: "..name)
    return v
end
local self=LoGetSelfData()
assert(self and self.Name=="F-22A","Player is not F-22A")
local now=LoGetModelTime()
local sequence,epoch=get("F22_AG_NATIVE_SEQUENCE"),get("F22_AG_NATIVE_SOURCE_EPOCH")
assert(sequence>0 and sequence%2==0,"Native publication unavailable")
local fields={
    "F22_AG_NATIVE_TRACK_VALID","F22_AG_NATIVE_TRACK_ASSOCIATION_VALID",
    "F22_AG_DESIGNATION_LIVE","F22_AG_DESIGNATION_VALID",
    "F22_AG_NATIVE_TRACK_ID","F22_AG_NATIVE_TRACK_TIME",
    "F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE","F22_SMS_AVAILABLE","MASTER_ARM",
    "F22_AG_CURSOR_X","F22_AG_CURSOR_Y","F22_AG_GMT_COUNT","F22_AG_GMT_QUERY_COUNT",
    "F22_AG_GMT_SLOW_REJECTS","F22_AG_GMT_ASSOCIATION_REJECTS",
    "F22_AG_RELEASE_INHIBIT_REASON","F22_AG_SOLUTION_VALID","F22_AG_AUTO_RELEASE",
    "F22_AG_GUIDANCE_CACHE_VALID","BAY_C_ARG","F22_AG_MODE","F22_AP_ACTIVE",
    "F22_AG_GMT_MIN_SPEED_KT","F22_AG_GMT_MAX_SPEED_KT",
}
local values={now,epoch}
for i=1,#fields do values[#values+1]=get(fields[i]) end
local count=0
for i=1,64 do
    if i<=get("F22_AG_GMT_COUNT") then
        local p="F22_AG_GMT_"..i.."_"
        local age=now-get(p.."TIME")
        if get(p.."ASSOCIATION_VALID")==1 and age>=0 and age<=1 then count=count+1 end
    end
end
local x,y=get("F22_AG_CURSOR_X"),get("F22_AG_CURSOR_Y")
local best,tx,ty=math.huge,0,0
for i=1,64 do
    local p="F22_AG_GMT_DISPLAY_"..i.."_"
    if get(p.."VALID")==1 and get(p.."ALPHA")>=.9 then
        local px,py=get(p.."X"),get(p.."Y")
        local d=(px-x)^2+(py-y)^2
        if math.abs(px)<=.8 and py>=-.68 and py<=.76 and d<best then best,tx,ty=d,px,py end
    end
end
values[#values+1]=count
values[#values+1]=best<math.huge and 1 or 0
values[#values+1]=tx; values[#values+1]=ty
assert(sequence==get("F22_AG_NATIVE_SEQUENCE") and epoch==get("F22_AG_NATIVE_SOURCE_EPOCH"),
    "Native publication changed during sample")
for i=1,#values do values[i]=string.format("%.9g",values[i]) end
return table.concat(values,",")
