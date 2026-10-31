-- GPL-3.0-or-later. Inert outside the explicitly named automation mission.
local root=lfs.writedir().."Scripts/F22ConvoyTest/"
local function read(path)
    local f=assert(io.open(path,"r"),"Cannot open "..path)
    local data=f:read("*a"); f:close(); return assert(data)
end
local Driver=dofile(root.."ConvoyTestDriver.lua")
local expression=read(root.."ConvoyTestRead.lua")
local convoy_names={"time","epoch","track_valid","association","live","target_valid",
    "track_id","track_time","request","stores","armed","cursor_x","cursor_y",
    "count","queries","slow_rejects","association_rejects","release_reason",
    "solution","auto","cache","bay","mode","autopilot","speed_min","speed_max",
    "fresh_count","candidate","target_x","target_y"}
local cb={}
local all_host
local driver,csv,base,active,last,errors,reported
local names,scenario=convoy_names,"convoy"
local function configure(filename)
    local name=filename:gsub("\\","/"):match("([^/]+)$")
    if name=="F22-Convoy-AutoTest.miz" then
        scenario,names="convoy",convoy_names
        Driver=dofile(root.."ConvoyTestDriver.lua")
        expression=read(root.."ConvoyTestRead.lua")
    elseif name=="F22-Systems-AutoTest.miz" then
        scenario="systems"
        Driver=dofile(root.."SystemsTestDriver.lua")
        local schema=dofile(root.."SystemsTestSchema.lua")
        names={"time","export_n","export_e","export_alt"}
        for i=1,#schema do names[#names+1]=schema[i][1] end
        names[#names+1]="export_flare"; names[#names+1]="export_chaff"
        expression="local schema=(function()\n"..read(root.."SystemsTestSchema.lua").."\nend)()\n"
            ..read(root.."SystemsTestRead.lua")
    else return false end
    return true
end
local function emit(kind,message)
    log.write(scenario=="systems" and "F22_SYSTEMS_AUTOTEST" or "F22_CONVOY_AUTOTEST",
        log.INFO,kind.." "..message)
end
local function remote(context,code)
    local ok,value,err=pcall(net.dostring_in,context,code)
    assert(ok and type(value)=="string" and (err==true or err==nil or err==""),tostring(err or value))
    return value
end
local function command(device,id,value)
    local code=string.format("GetDevice(%d):SetCommand(%d,%.9g); return 'OK'",device,id,value)
    assert(remote("export",code)=="OK","Command was not delivered")
    emit("INPUT",string.format("device=%d command=%d value=%.6g",device,id,value))
end
local function sample()
    local text=remote("export",expression)
    local values={}
    for cell in text:gmatch("[^,]+") do
        local value=tonumber(cell)
        assert(value and value==value and math.abs(value)<1e12,"Invalid sample")
        values[#values+1]=value
        assert(#values<=#names,"Oversized sample")
    end
    assert(#values==#names,"Incomplete sample")
    local result={}
    for i=1,#names do result[names[i]]=values[i] end
    result.shots=0
    if scenario=="convoy" then
        assert(result.stores>=0 and result.stores<=8 and result.stores%1==0,"Invalid SDB inventory")
        result.shots=tonumber(remote("mission","return tostring(F22ConvoyTestShots or -1)"))
        assert(result.shots and result.shots>=0 and result.shots<=8,"Mission observer unavailable")
    end
    assert(csv:write(text..","..result.shots..","..driver.stage.."\n"),"CSV write failed")
    return result
end
local function report()
    if reported then return end
    reported=true
    local f=assert(io.open(base..".json","w"),"Cannot write test result")
    -- Result/reason are fixed driver labels, not arbitrary exception strings.
    local details=driver.summary and driver:summary() or string.format('"max_fresh_contacts":%d,'..
        '"tracking_seconds":%.3f,"observation_updates":%d',driver.max_count,driver.streak,driver.updates)
    assert(f:write(string.format('{"status":"%s","reason":"%s","scenario":"%s",%s}\n',
        driver.result,driver.reason,scenario,details)))
    f:close()
    csv:flush(); csv:close(); csv=nil
    emit("REPORT",base..".json")
end
local function abort(reason,detail)
    emit("ERROR",tostring(detail))
    if scenario=="systems" then
        local ok,err=pcall(driver.stop_inputs,driver)
        if not ok then emit("CLEANUP_ERROR",tostring(err)) end
    end
    -- Attempt every input release even if one unavailable device rejects it.
    for _,input in ipairs({{16,10718,0},{14,10620,0},{14,10621,0},{4,10806,0}}) do
        local ok,err=pcall(command,unpack(input))
        if not ok then emit("CLEANUP_ERROR",tostring(err)) end
    end
    driver.stage,driver.result,driver.reason="done","ERROR",reason
    report()
end
local function output_path()
    local prefix=lfs.writedir().."Logs/F22-"..(scenario=="systems" and "Systems" or "Convoy")
        .."-AutoTest-"..os.date("%Y%m%d-%H%M%S")
    for i=1,100 do
        local path=prefix.."-"..i
        local old=io.open(path..".csv","r")
        if not old then return path end
        old:close()
    end
    error("Test recording name capacity exceeded")
end
function cb.onSimulationStart()
    if all_host and not all_host.done then all_host:stop("simulation_restarted") end
    all_host=nil
    local filename=(DCS.getMissionFilename() or ""):gsub("\\", "/")
    local mission_name = filename:match("([^/]+)$")
    if mission_name=="F22-All-Systems-AutoTest.miz" or mission_name=="F22-GMT-Diagnostic.miz"
        or mission_name=="F22-SDB-Diagnostic.miz" or mission_name=="F22-SAR-Phase-Diagnostic.miz"
        or mission_name=="F22-SAR-Surface-Diagnostic.miz" or mission_name=="F22-SAR-Scene-Diagnostic.miz" then
        active=false
        local kind = mission_name=="F22-GMT-Diagnostic.miz" and "gmt"
            or mission_name=="F22-SDB-Diagnostic.miz" and "sdb"
            or mission_name=="F22-SAR-Scene-Diagnostic.miz" and "sar_scene"
            or mission_name=="F22-SAR-Surface-Diagnostic.miz" and "sar_surface"
            or mission_name=="F22-SAR-Phase-Diagnostic.miz" and "sar_phase" or "cockpit"
        local ok,value=pcall(function() return dofile(root.."AllSystemsHost.lua").new(kind) end)
        if ok then all_host=value else log.write("F22_ALL_SYSTEMS",log.ERROR,tostring(value)) end
        return
    end
    if csv then csv:close(); csv=nil end
    active=configure(DCS.getMissionFilename() or "")
    if not active then return end
    last,errors,reported=-1,0,false
    driver=Driver.new(command,emit)
    base=output_path()
    csv=io.open(base..".csv","w")
    if not csv then active=false; emit("ERROR","Cannot open CSV"); return end
    csv:write(table.concat(names,",")..",shots,stage\n")
    local identity=assert(io.open(base..".identity.json","w"))
    identity:write(read(root.."installation.json")); identity:close()
    emit("START",base)
end
local function advance_all_host()
    local ok,err=pcall(all_host.frame,all_host)
    if not ok then
        all_host:stop("host_error: "..tostring(err))
        DCS.setPause(true)
    end
end
function cb.onSimulationFrame()
    if all_host then advance_all_host(); return end
    if not active or reported then return end
    local now=DCS.getModelTime()
    if now-last<.1 and now>=last then return end
    last=now
    if driver.stage=="warmup" then
        local ok,err=pcall(driver.tick,driver,now,{})
        if not ok then abort("setup_error",err); DCS.setPause(true) end
        return
    end
    local ok,s=pcall(sample)
    if not ok then
        errors=errors+1
        if errors==1 then emit("SAMPLE_ERROR",tostring(s)) end
        if errors>=50 then abort("bridge_unavailable",s); DCS.setPause(true) end
        return
    end
    errors=0
    local driven,err=pcall(driver.tick,driver,s.time,s)
    if not driven then abort("driver_error",err); DCS.setPause(true) end
    if driver.stage=="done" and not reported then report(); DCS.setPause(true) end
    if csv then csv:flush() end
end
function cb.onSimulationStop()
    if all_host then all_host:stop("mission_stopped"); all_host=nil end
    if active and not reported then abort("mission_stopped","Stopped before completion") end
    active=false
end
DCS.setUserCallbacks(cb)
