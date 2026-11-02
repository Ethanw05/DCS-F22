-- GPL-3.0-or-later. Function names and physical aliases share the same actions.
local M = {}
-- Existing command IDs retain the pilot's physical bindings and get hat names.
-- Functional aliases occupy 15000..15051 so DCS keeps both rows independently.
M.controls = {
    [10700] = {name = "Designate Target; ACM: Boresight", hat = "TMS Hat - FORWARD"},
    [10701] = {name = "Select Wide Scan / Next Target; Hold: Search Mode", hat = "TMS Hat - RIGHT"},
    [10702] = {name = "Select Vertical Scan / Clear Target", hat = "TMS Hat - AFT"},
    [10703] = {name = "IFF Interrogate; Hold: IFF Line of Sight", hat = "TMS Hat - LEFT"},
    [10704] = {name = "Select HUD Focus", hat = "DMS Hat - UP"},
    [10705] = {name = "Select Right MFD Focus", hat = "DMS Hat - RIGHT"},
    [10706] = {name = "Select Primary MFD Focus", hat = "DMS Hat - DOWN"},
    [10707] = {name = "Select Left MFD Focus", hat = "DMS Hat - LEFT"},
    [10708] = {name = "Countermeasures - Run Normal Selected Program", hat = "Countermeasure Hat - UP"},
    [10709] = {name = "Countermeasures - Revoke Consent and Stop", hat = "Countermeasure Hat - RIGHT"},
    [10710] = {name = "Countermeasures - Authorize / SEMI Consent", hat = "Countermeasure Hat - DOWN"},
    [10711] = {name = "Countermeasures - Run Direct Selected Program", hat = "Countermeasure Hat - LEFT"},
    [10712] = {name = "Countermeasures - Run Direct Bank 3", hat = "Countermeasure Hat - DEPRESS"},
    [10713] = {name = "Cycle Focused Display Expansion", hat = "Zoom Hat - DEPRESS"},
    [10714] = {name = "Undesignate / Nosewheel Steering; Hold: Next Weapon Station"},
    [10715] = {name = "Disengage Autopilot"},
    [10716] = {name = "Weapon Trigger - First Stage"},
    [10717] = {name = "Fire Gun / Weapon Trigger - Second Stage"},
    [10718] = {name = "Fire Selected Weapon"},
    [10719] = {name = "Toggle Dogfight Override"},
    [10720] = {name = "Cycle Weapons"},
    [10721] = {name = "Return to NAV", hat = "WMS Hat - DOWN"},
    [10722] = {name = "Cycle Radar Width; Hold: Cycle Radar Height"},
    [10723] = {name = "Cage NAV Flight Path Marker / Weapon Seeker"},
    [10724] = {name = "Master Arm - Safe / Armed"},
    [10725] = {name = "Radar Emission - Transmit / Standby"},
    [10726] = {name = "Increase Focused Display Range", hat = "Range Switch - INCREASE"},
    [10727] = {name = "Decrease Focused Display Range", hat = "Range Switch - DECREASE"},
    [10728] = {name = "Select Gun", hat = "WMS Hat - FORWARD"},
    [10729] = {name = "Select AIM-9", hat = "WMS Hat - AFT"},
    [10730] = {name = "Select AIM-120", hat = "WMS Hat - UP"},
    [10731] = {name = "Select A/A / Return to NAV"},
    [10732] = {name = "Select A/G / Return to NAV"},
    [10733] = {name = "Designate Target / Enter STT", hat = "Cursor Control - DEPRESS"},
    [10734] = {name = "Select A/G Gun"},
    [10735] = {name = "Select A/G CCIP"},
    [10736] = {name = "Select A/G AUTO"},
    [10737] = {name = "Cycle A/G Delivery Mode"},
    [10738] = {name = "Designate Waypoint as Ground Target"},
    [10739] = {name = "Designate HUD Ground Point"},
    [10740] = {name = "Clear Ground Designation"},
    [10741] = {name = "Execute Focused Display Function", hat = "DMS Hat - DEPRESS"},
    [10743] = {name = "Cycle Radar Range", hat = "Radar Hat - UP"},
    [10744] = {name = "Cycle Radar HT 10 / 20 / 40 (A/A Only)", hat = "Radar Hat - RIGHT"},
    [10745] = {name = "Cycle Radar Azimuth", hat = "Radar Hat - DOWN"},
    [10746] = {name = "Toggle RWS / TWS (A/A), MAP / GMT (A/G)", hat = "Radar Hat - LEFT"},
    [10747] = {name = "Toggle A/A / A/G", hat = "Radar Hat - DEPRESS"},
    [10748] = {name = "Toggle AIM-120 Visual / MADDOG", generated = true},
    [10749] = {name = "Zoom Focused Display In", hat = "Zoom Hat - FORWARD", generated = true},
    [10750] = {name = "Zoom Focused Display Out", hat = "Zoom Hat - AFT", generated = true},
    [10751] = {name = "Restore Radar Normal View", generated = true},
}

M.aliases = {}
for command, control in pairs(M.controls) do
    if control.hat then M.aliases[command + 4300] = command end
end

local function functional_category(command)
    if command <= 10703 then return "F-22 Targeting" end
    if command <= 10707 or command == 10741 then return "F-22 Displays" end
    if command <= 10712 then return "F-22 Countermeasures" end
    if command == 10721 then return "F-22 Navigation" end
    if command <= 10730 then return "F-22 Weapons" end
    return "F-22 Radar"
end

function M.apply(profile, translate)
    for command, control in pairs(M.controls) do
        if control.generated then
            profile.keyCommands[#profile.keyCommands + 1] = {
                down = command, up = command, value_down = 1, value_up = 0, cockpit_device_id = 16,
                name = translate(control.name), category = translate("F-22 HOTAS - Stick"),
            }
        end
    end
    local count, matched = #profile.keyCommands, {}
    assert(count <= 2048, "Input command budget exceeded")
    for index = 1, count do
        local binding = profile.keyCommands[index]
        local control = binding.cockpit_device_id == 16 and M.controls[binding.down]
        if control then
            assert(not matched[binding.down], "Duplicate functional HOTAS binding")
            assert(binding.up == binding.down and binding.value_down == 1 and binding.value_up == 0,
                "HOTAS aliases require momentary press/release commands")
            matched[binding.down] = true
            binding.name = translate(control.hat or control.name)
            if control.hat then
                local alias = binding.down + 4300
                profile.keyCommands[#profile.keyCommands + 1] = {
                    down = alias, up = alias, value_down = 1, value_up = 0, cockpit_device_id = 16,
                    name = translate(control.name), category = translate(functional_category(binding.down)),
                }
            end
        end
    end
    for command in pairs(M.controls) do
        assert(matched[command], "Missing functional HOTAS binding: " .. command)
    end
end

function M.new_router()
    local sources, counts = {}, {}
    for alias, command in pairs(M.aliases) do
        sources[alias] = {command = command, down = false}
        sources[command] = {command = command, down = false}
        counts[command] = 0
    end
    return function(command, value)
        if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then return end
        local source = sources[command]
        if not source then return command, value end
        local target = source.command
        if value > 0 then
            if not source.down then
                source.down = true
                counts[target] = counts[target] + 1
            end
            -- Repeat downs still reach the existing power and physical latches.
            return target, 1
        end
        if not source.down then return end
        source.down = false
        counts[target] = counts[target] - 1
        -- Releasing either binding cannot release the other held binding.
        if counts[target] == 0 then return target, 0 end
    end
end

return M
