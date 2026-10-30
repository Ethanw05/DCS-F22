-- Mission-only road formation and truth logging; never feeds aircraft sensors.
local M = {}
local MAX_POINTS, SPACING, MAX_SECONDS = 4096, 55, 1800
local TYPES = {"Ural-375", "BTR-80", "BMP-2", "T-72B", "Ural-375"}
local started = false
local seeds = {}
for index = 1, 8 do
    local direction = index % 2 == 1 and 1 or -1
    local x = -350000 + (index - 1) * 4200
    local y = 624000 + ((index - 1) % 3) * 4000
    seeds[index] = {index=index, x=x, y=y, endx=x+direction*16000,
                    endy=y+direction*3500, speed=(15+(index-1)*3)/3.6}
end

local function finite(value, limit)
    return type(value) == "number" and value == value and math.abs(value) <= limit
end

local function separation(a, b)
    local dx, dy = b.x-a.x, b.y-a.y
    return math.sqrt(dx*dx+dy*dy)
end

local function clean_path(raw)
    assert(type(raw) == "table" and #raw >= 2 and #raw <= MAX_POINTS,
           "Road path count outside 2..4096")
    local path, length = {}, 0
    for index = 1, #raw do
        local p = raw[index]
        assert(type(p) == "table" and finite(p.x, 20000000) and finite(p.y, 20000000),
               "Invalid road coordinate")
        local distance = #path > 0 and separation(path[#path], p) or 0
        if #path == 0 or distance > 0.01 then
            length = length + distance
            assert(length <= 1000000, "Road path exceeds 1000 km")
            path[#path+1] = {x=p.x, y=p.y, distance=length}
        end
    end
    assert(#path >= 2 and length >= (#TYPES-1)*SPACING+100,
           "Road too short for formation and 100 m forward route")
    return path
end

local function sample(path, distance)
    for index = 1, #path-1 do
        local a, b = path[index], path[index+1]
        -- At a corner, face the outgoing road segment.
        if distance < b.distance or index == #path-1 then
            local fraction = (distance-a.distance)/(b.distance-a.distance)
            assert(fraction >= 0 and fraction <= 1, "Road sample out of bounds")
            return {x=a.x+(b.x-a.x)*fraction, y=a.y+(b.y-a.y)*fraction,
                    heading=math.atan2(b.y-a.y,b.x-a.x)}
        end
    end
    error("Road sample unavailable")
end

local function waypoint(p, speed, first)
    return {x=p.x, y=p.y, type="Turning Point", action="On Road",
            speed=speed, speed_locked=true, ETA=0, ETA_locked=first,
            task={id="ComboTask", params={tasks={}}}}
end

function M.build(seed, raw)
    assert(type(seed) == "table" and finite(seed.speed, 30) and seed.speed > 0,
           "Invalid convoy speed")
    assert(finite(seed.index, 8) and seed.index >= 1 and seed.index % 1 == 0,
           "Invalid convoy index")
    local path = clean_path(raw)
    local lead_distance = (#TYPES-1)*SPACING
    local leader = sample(path, lead_distance)
    local units, points = {}, {waypoint(leader, seed.speed, true)}
    for index = 1, #path do
        if path[index].distance > lead_distance+0.01 then
            points[#points+1] = waypoint(path[index], seed.speed, false)
        end
    end
    points[1].task.params.tasks[1] = {id="WrappedAction", number=1, enabled=true,
        auto=false, params={action={id="Option", params={name=0,value=4}}}}
    for index = 1, #TYPES do
        local p = sample(path, (#TYPES-index)*SPACING)
        units[index] = {type=TYPES[index],
            name=string.format("Convoy %02d Vehicle %d",seed.index,index),
            unitId=1000+seed.index*10+index, x=p.x, y=p.y, heading=p.heading,
            skill="Excellent", playerCanDrive=false,
            transportable={randomTransportable=false}}
    end
    return {name=string.format("Test Convoy %02d",seed.index),groupId=100+seed.index,
        x=leader.x, y=leader.y, start_time=0, visible=false, hidden=false,
        uncontrollable=false, task="Ground Nothing", units=units, route={points=points}}
end

local function road_path(seed)
    local x, y = land.getClosestPointOnRoads("roads",seed.x,seed.y)
    local ex, ey = land.getClosestPointOnRoads("roads",seed.endx,seed.endy)
    assert(finite(x,20000000) and finite(y,20000000) and
           finite(ex,20000000) and finite(ey,20000000), "Road location unavailable")
    local path = clean_path(land.findPathOnRoads("roads",x,y,ex,ey))
    local first, last = path[1], path[#path]
    local start, finish = {x=x,y=y}, {x=ex,y=ey}
    if separation(first,start)+separation(last,finish) >
       separation(last,start)+separation(first,finish) then
        local reversed = {}
        for index = #path, 1, -1 do reversed[#reversed+1] = path[index] end
        path = reversed
    end
    return path
end

local function read_unit(name)
    local unit = Unit.getByName(name)
    if not unit or not unit:isExist() then return nil end
    local p, v = unit:getPoint(), unit:getVelocity()
    if not p or not v or not finite(p.x,20000000) or not finite(p.z,20000000) or
       not finite(v.x,1000) or not finite(v.y,1000) or not finite(v.z,1000) then
        return nil
    end
    return {x=p.x,y=p.z,speed=math.sqrt(v.x*v.x+v.y*v.y+v.z*v.z)}
end

local function log_positions(names, samples)
    for first = 1, #names, #TYPES do
        local fields = {}
        for index = first, math.min(first+#TYPES-1,#names) do
            local p = samples[index]
            if p then
                fields[#fields+1] = string.format("%s:(%.2f,%.2f)@%.2f",
                    names[index],p.x,p.y,p.speed)
            end
        end
        env.info("F22_CONVOY positions_xz_m_speed_mps "..table.concat(fields," "))
    end
end

local function nearest_spacing(samples)
    local nearest = math.huge
    for index = 1, #samples do
        if samples[index] then
            for other = index+1, #samples do
                if samples[other] then
                    nearest = math.min(nearest,separation(samples[index],samples[other]))
                end
            end
        end
    end
    return nearest < math.huge and nearest or -1
end

local function diagnostics(state, now)
    if not finite(now,1000000000) or now < state.start or
       now-state.start > MAX_SECONDS or state.ticks >= MAX_SECONDS/2 then return nil end
    state.ticks = state.ticks+1
    local samples, count, missing, minimum, maximum = {}, 0, 0, math.huge, 0
    for index = 1, #state.names do
        local ok, value = pcall(read_unit,state.names[index])
        samples[index] = ok and value or false
        if samples[index] then
            count = count+1
            minimum, maximum = math.min(minimum,value.speed), math.max(maximum,value.speed)
        else missing = missing+1 end
    end
    env.info(string.format("F22_CONVOY t=%.1f observed=%d missing=%d speed_mps=%.2f..%.2f nearest_m=%.2f",
        now-state.start,count,missing,count>0 and minimum or -1,count>0 and maximum or -1,
        nearest_spacing(samples)))
    if now-state.start <= 60 then
        log_positions(state.names,samples)
    end
    return now+2
end

function M.run()
    if started then return end
    started = true
    local spawned, names = 0, {}
    for index = 1, #seeds do
        local ok, why = pcall(function()
            local group = M.build(seeds[index],road_path(seeds[index]))
            assert(coalition.addGroup(0,Group.Category.GROUND,group),"Convoy spawn failed")
            for unit = 1, #group.units do names[#names+1] = group.units[unit].name end
            spawned = spawned+1
        end)
        if not ok then env.error("F22 Convoy Test: "..tostring(why)) end
    end
    trigger.action.outText(string.format(
        "CONVOY TEST: %d/8 road convoys, %d vehicles. F10 map shows live targets. "..
        "Select A/G, GUN or CCIP; arm before attack.",
        spawned,spawned*#TYPES),25)
    if spawned < #seeds then
        trigger.action.outText("Some convoys could not spawn: see dcs.log for road routing details.",30)
    end
    if #names > 0 then
        local now = timer.getTime()
        if finite(now,1000000000) then
            local scheduled = timer.scheduleFunction(diagnostics,{names=names,start=now,ticks=0},now+2)
            if not scheduled then env.error("F22_CONVOY diagnostic schedule unavailable") end
        end
    end
end

return M
