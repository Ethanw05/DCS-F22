-- GPL-3.0-or-later. Mission actors and event receipts only; never writes avionics.
-- ConvoyBuilder is embedded from the existing tested road-formation module.
F22SuiteFixture = { schema = 1, ready = false, shots = 0,
    weapon_counts = {}, category_counts = {sdb=0,aam=0,gun=0} }
local M = F22SuiteFixture
local groups, active, serial = {}, nil, 0
local function player()
    local units = coalition.getPlayers(coalition.side.BLUE)
    for i = 1, math.min(#units, 16) do
        if units[i]:getTypeName() == "F-22A" then return units[i] end
    end
    error("F22 player unavailable")
end
local function position(distance, offset)
    local unit = player()
    local p, orientation = unit:getPoint(), unit:getPosition()
    local horizontal = math.sqrt(orientation.x.x^2 + orientation.x.z^2)
    assert(horizontal > .1 and horizontal <= 1.01, "fixture heading unavailable")
    local north, east = orientation.x.x / horizontal, orientation.x.z / horizontal
    return { x = p.x + north * distance - east * offset,
        y = p.z + east * distance + north * offset,
        alt = p.y, heading = math.atan2(orientation.x.z, orientation.x.x) }
end
local function spawn(country_id, category, group)
    local result = coalition.addGroup(country_id, category, group)
    assert(result, "fixture spawn failed")
    groups[#groups + 1] = result
    return result
end
local function retire()
    for _, group in ipairs(groups) do
        if group:isExist() then group:destroy() end
    end
    groups = {}
end
local function point(p, speed, action)
    return { x = p.x, y = p.y, alt = p.alt, alt_type = "BARO", speed = speed,
        speed_locked = true, type = "Turning Point", action = action or "Turning Point",
        task = { id = "ComboTask", params = { tasks = {} } } }
end
local air_roles = {hostile = "CAP", tanker = "Refueling", awacs = "AWACS"}
local function air_tasks(role, id)
    local tasks = {}
    if role ~= "hostile" then
        -- Installed MissionEditor/modules/me_action_db.lua distinguishes these
        -- enroute tasks; a KC-135 must not be initialized as an AWACS aircraft.
        tasks[1] = { id = role == "tanker" and "Tanker" or "AWACS",
            number = 1, enabled = true, auto = false, params = {} }
    end
    if role == "awacs" then
        tasks[2] = { id = "WrappedAction", number = 2, enabled = true, auto = false,
            params = { action = { id = "EPLRS", params = { value = true, groupId = id } } } }
    end
    return tasks
end
local function air_unit(index, kind, role, approaching)
    local p = position(index == 1 and 14000 or 24000, (index - 2) * 2500)
    local heading = p.heading + (approaching and math.pi or 0)
    local id = 10000 + serial * 20 + index
    local friendly = role ~= "hostile"
    local first = point(p, approaching and 200 or 250)
    first.task.params.tasks = air_tasks(role, id)
    local second = point({ x = p.x + math.cos(heading) * 150000,
        y = p.y + math.sin(heading) * 150000, alt = p.alt }, first.speed)
    local group = spawn(friendly and country.id.USA or country.id.RUSSIA, Group.Category.AIRPLANE,
        { name = "F22Suite Air " .. id, groupId = id,
          task = assert(air_roles[role], "unsupported aircraft fixture role"),
          units = { { name = "F22Suite Aircraft " .. id, unitId = id, type = kind,
            skill = "Excellent", x = p.x, y = p.y, alt = p.alt, alt_type = "BARO",
            heading = heading, speed = first.speed, payload = { pylons = {}, fuel = 6000,
                flare = 60, chaff = 60, gun = 100 }, callsign = { 1, 1, index, name = "Enfield1" .. index } } },
          route = { points = { first, second } } })
    group:getController():setOption(AI.Option.Air.id.ROE, AI.Option.Air.val.ROE.WEAPON_HOLD)
    return group
end
local function navigation()
    local group = air_unit(3, "KC-135", "tanker", false)
    -- Installed me_action_db.fill_TACAN: tanker X uses system4, AA=false;
    -- channel47 reply frequency is (962+47-1) MHz = 1008 MHz.
    group:getController():setCommand({ id = "ActivateBeacon", params = { type = 4, system = 4,
        bearing = true, modeChannel = "X", channel = 47, AA = false,
        frequency = 1008000000, callsign = "TST" } })
    return "OK"
end
local function air()
    air_unit(1, "Su-27", "hostile", false)
    air_unit(2, "MiG-29S", "hostile", true)
    air_unit(3, "E-3A", "awacs", false)
    return "OK"
end
local function ground(speed)
    for i = 1, 2 do
        local p, finish = position(18000, (i - 1) * 2500), position(32000, (i - 1) * 2500)
        local x, y = land.getClosestPointOnRoads("roads", p.x, p.y)
        local ex, ey = land.getClosestPointOnRoads("roads", finish.x, finish.y)
        assert(x and y and ex and ey, "road fixture unavailable")
        local path = land.findPathOnRoads("roads", x, y, ex, ey)
        assert(path and #path >= 2, "road path unavailable")
        local a, b = path[1], path[#path]
        if (a.x-x)^2+(a.y-y)^2 > (b.x-x)^2+(b.y-y)^2 then
            local reversed = {}
            for n = #path, 1, -1 do reversed[#reversed + 1] = path[n] end
            path = reversed
        end
        local group = ConvoyBuilder.build({ index = i, speed = speed or 10 }, path)
        local own = player():getPoint()
        local orientation = player():getPosition().x
        local dx, dz = group.x - own.x, group.y - own.z
        local forward, lateral = dx * orientation.x + dz * orientation.z,
            -dx * orientation.z + dz * orientation.x
        assert(forward > 5000 and forward < 30000 and math.abs(lateral) < forward * .577,
            "road snap outside radar fixture footprint")
        group.name, group.groupId = "F22Suite Convoy " .. i, 20000 + serial * 20 + i
        for n, unit in ipairs(group.units) do
            unit.unitId = group.groupId * 10 + n; unit.name = group.name .. " " .. n
        end
        spawn(country.id.RUSSIA, Group.Category.GROUND, group)
    end
    return "OK"
end
local function emitter(fire)
    local p = position(fire and 8000 or 20000, 0)
    assert(land.getSurfaceType({x=p.x,y=p.y}) ~= 3, "emitter over water")
    local types = { "SA-11 Buk SR 9S18M1", "SA-11 Buk LN 9A310M1", "SA-11 Buk CC 9S470M1" }
    local id, units = 30000 + serial * 20, {}
    for i, kind in ipairs(types) do
        units[i] = { type = kind, name = "F22Suite SAM " .. id .. " " .. i,
            unitId = id + i, x = p.x + i * 30, y = p.y, heading = 0, skill = "Excellent" }
    end
    local group = spawn(country.id.RUSSIA, Group.Category.GROUND,
        { name = "F22Suite SAM " .. id, groupId = id, units = units,
            route = { points = { point(p, 0, "Off Road") } } })
    local options = AI.Option.Ground
    group:getController():setOption(options.id.ALARM_STATE, options.val.ALARM_STATE.RED)
    group:getController():setOption(options.id.ROE, fire and options.val.ROE.OPEN_FIRE or options.val.ROE.WEAPON_HOLD)
    return "OK"
end
local function sea()
    for distance = 10000, 30000, 5000 do
        for offset = -10000, 10000, 5000 do
            local p = position(distance, offset)
            if math.abs(offset) <= distance * .577 and land.getSurfaceType({x=p.x,y=p.y}) == 3 then
                local finish = position(distance + 5000, offset)
                if land.getSurfaceType({x=finish.x,y=finish.y}) == 3 then
                    local id = 40000 + serial
                    p.alt, finish.alt = 0, 0
                    spawn(country.id.RUSSIA, Group.Category.SHIP, { name = "F22Suite Ship " .. id,
                        groupId = id, units = { { type = "ELNYA", name = "F22Suite Ship " .. id,
                            unitId = id, x = p.x, y = p.y, heading = p.heading, skill = "Excellent" } },
                        route = { points = { point(p, 8), point(finish, 8) } } })
                    return "OK"
                end
            end
        end
    end
    return "UNAVAILABLE_NO_WATER"
end
function M.activate(kind, reset)
    if kind == active and not reset then return "OK" end
    assert(serial < 100, "fixture reset capacity")
    retire(); serial = serial + 1; active = nil
    local builders = { air = air, ground = ground, sea = sea, navigation = navigation,
        ground_slow = function() return ground(2.05) end,
        convoy = function()
            ConvoyBuilder.run()
            for i = 1, 8 do
                local group = Group.getByName(string.format("Test Convoy %02d", i))
                assert(group and group:isExist() and group:getSize() == 5, "incomplete convoy fixture")
                groups[#groups + 1] = group
            end
            return "OK"
        end,
        emitters = function() return emitter(false) end, missile = function() return emitter(true) end }
    assert(builders[kind], "unknown fixture")
    local ok, result = pcall(builders[kind])
    if not ok then
        retire() -- A failed later actor must not leave a partial usable scene.
        env.error("F22_SUITE_FIXTURE " .. tostring(result)); return "FIXTURE_ERROR"
    end
    if result == "OK" then active = kind end
    env.info("F22_SUITE_FIXTURE " .. kind .. " " .. result)
    return result
end
local events = {}
function M.target()
    local p = position(18000, 0)
    assert(land.getSurfaceType({x=p.x,y=p.y}) ~= 3, "target over water")
    local altitude = land.getHeight({x=p.x,y=p.y})
    local lat, lon = coord.LOtoLL({x=p.x,y=altitude,z=p.y})
    return string.format("%.9f,%.9f,%.3f",lat,lon,altitude)
end
function M.count(category)
    assert(M.category_counts[category], "unknown shot category")
    return tostring(M.category_counts[category])
end
function events.onEvent(_, event)
    if event.id == world.event.S_EVENT_SHOOTING_START and event.initiator
        and event.initiator:getTypeName() == "F-22A" then
        M.category_counts.gun = M.category_counts.gun + 1
        env.info("F22_SUITE_GUN_START " .. M.category_counts.gun)
    end
    if event.id ~= world.event.S_EVENT_SHOT or not event.weapon or not event.initiator then return end
    if event.initiator:getTypeName() ~= "F-22A" then return end
    local name = event.weapon:getTypeName()
    M.weapon_counts[name] = math.min(1000, (M.weapon_counts[name] or 0) + 1)
    if name:find("GBU39", 1, true) or name:find("GBU_39", 1, true) then
        M.shots = M.shots + 1; M.category_counts.sdb = M.category_counts.sdb + 1
    elseif name:find("AIM",1,true) then M.category_counts.aam = M.category_counts.aam + 1 end
    env.info("F22_SUITE_SHOT " .. name .. " " .. M.weapon_counts[name])
end
world.addEventHandler(events)
M.ready = true -- Publish only after event receiver installation completes.
env.info("F22_ALL_SYSTEMS_FIXTURE_READY")
