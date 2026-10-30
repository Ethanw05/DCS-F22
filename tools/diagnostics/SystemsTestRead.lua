-- The hook prepends the checked-in schema; reads only, no aircraft-state writes.
local function get(name)
    local v=get_param_handle(name):get()
    assert(type(v)=="number" and v==v and math.abs(v)<1e12,"Invalid parameter: "..name)
    return v
end
local own=LoGetSelfData()
assert(own and own.Name=="F-22A","Player is not F-22A")
local generation,stamp=get("EFM_PHYSICAL_GENERATION"),get("EFM_PHYSICAL_STAMP")
local com=get("F22_COM_RESULT_SEQUENCE")
local com_generation=get("F22_COM_RESULT_GENERATION")
local values={LoGetModelTime(),own.Position.x,own.Position.z,own.Position.y}
for i=1,#schema do values[#values+1]=get(schema[i][2]) end
local snares=LoGetSnares()
values[#values+1]=snares and snares.flare or -1
values[#values+1]=snares and snares.chaff or -1
assert(generation==get("EFM_PHYSICAL_GENERATION") and stamp==get("EFM_PHYSICAL_STAMP"),
    "Physical publication changed during sample")
assert(com%2==0 and com==get("F22_COM_RESULT_SEQUENCE")
    and com_generation==get("F22_COM_RESULT_GENERATION"),"Radio publication changed during sample")
for i=1,#values do
    local v=values[i]
    assert(type(v)=="number" and v==v and math.abs(v)<1e12,"Invalid export observation")
    values[i]=string.format("%.12g",v)
end
return table.concat(values,",")
