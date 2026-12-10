-- GPL-3.0-or-later. Function names and physical aliases share the same actions.
local M = {}
-- Existing command IDs retain the pilot's physical bindings and get hat names.
-- Functional aliases use command + 4300 and share the same input owner.
M.controls = {
    [10700] = {name = "Designate / Bug; Hold: STT Selected Target; ACM: Boresight", hat = "TMS Hat - FORWARD"},
    [10701] = {name = "Step Shoot List; Hold: AUTO / Manual Radar Mode; ACM: Wide Acquisition", hat = "TMS Hat - RIGHT"},
    [10702] = {name = "Cancel / Return to Search; ACM: Vertical Acquisition", hat = "TMS Hat - AFT"},
    [10703] = {name = "IFF SCAN; Hold: IFF LOS", hat = "TMS Hat - LEFT"},
    [10704] = {name = "Select HUD Focus", hat = "DMS Hat - UP"},
    [10705] = {name = "Select Right MFD Focus", hat = "DMS Hat - RIGHT"},
    [10706] = {name = "Select Tactical / Primary Display Focus", hat = "DMS Hat - DOWN"},
    [10707] = {name = "Select Left MFD Focus", hat = "DMS Hat - LEFT"},
    [10708] = {name = "Countermeasures - Single Flare", hat = "CMS Hat - FORWARD"},
    [10709] = {name = "Countermeasures - Run Program 2", hat = "CMS Hat - RIGHT"},
    [10710] = {name = "Countermeasures - Single Chaff", hat = "CMS Hat - AFT"},
    [10711] = {name = "Countermeasures - Run Program 1", hat = "CMS Hat - LEFT"},
    [10712] = {name = "Countermeasures - Continuous Flare and Chaff (Hold)", hat = "CMS Hat - DEPRESS"},
    [10713] = {name = "Expand / FOV - Cycle Focused Display"},
    [10714] = {name = "Ground: Toggle NWS; Air: Undesignate / Break Lock", hat = "Pinky Button",
        category = "F-22 HOTAS - Stick"},
    [10715] = {name = "Disengage Autopilot"},
    [10716] = {name = "Weapon Trigger - First Stage"},
    [10717] = {name = "Fire Gun / Weapon Trigger - Second Stage"},
    [10718] = {name = "Fire Selected Weapon"},
    [10719] = {name = "Toggle Dogfight Override"},
    [10720] = {name = "Tap: Cycle NAV / A/A / A/G; Hold: Select A/A", hat = "Master Mode Control Button",
        category = "F-22 HOTAS - Stick"},
    [10721] = {name = "Return to NAV"},
    [10722] = {name = "Cycle Radar Width; Hold: Cycle Radar Height"},
    [10723] = {name = "Cage NAV Flight Path Marker / Weapon Seeker"},
    [10724] = {name = "Master Arm - Safe / Armed"},
    [10725] = {name = "Radar Emission - Transmit / Standby"},
    [10726] = {name = "Increase Focused Display Range", hat = "S6 - FORWARD - Range Increase",
        category = "F-22 HOTAS - S6"},
    [10727] = {name = "Decrease Focused Display Range", hat = "S6 - AFT - Range Decrease",
        category = "F-22 HOTAS - S6"},
    [10728] = {name = "Select A/A Gun and Gun Acquisition", hat = "WMS - FORWARD - Gun",
        category = "F-22 HOTAS - WMS"},
    [10729] = {name = "Select AIM-9", hat = "WMS - AFT - Sidewinder", category = "F-22 HOTAS - WMS"},
    [10730] = {name = "Select AIM-120", hat = "WMS - UP - AIM-120", category = "F-22 HOTAS - WMS"},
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
    [10741] = {name = "Select Lower MFD Focus"},
    [10743] = {name = "Cycle Radar Range"},
    [10744] = {name = "Cycle Radar HT 10 / 20 / 40 (A/A Only)"},
    [10745] = {name = "Cycle Radar Azimuth"},
    [10746] = {name = "Radar - Cycle Manual Mode (RS / MTT / VRS) (A/A), SAR MAP / GMT (A/G)"},
    [10747] = {name = "Toggle A/A / A/G"},
    [10748] = {name = "Toggle AIM-120 Visual / MADDOG", generated = true},
    [10749] = {name = "Zoom Focused Display In", hat = "S6 - RIGHT - Expand In",
        category = "F-22 HOTAS - S6", generated = true},
    [10750] = {name = "Zoom Focused Display Out", hat = "S6 - LEFT - Expand Out",
        category = "F-22 HOTAS - S6", generated = true},
    [10751] = {name = "Restore Radar Normal View", hat = "S6 - DEPRESS - Radar Normal View",
        category = "F-22 HOTAS - S6", generated = true},
    [10755] = {name = "Restore Last A/G Weapon", hat = "WMS - DOWN - A/G Weapon",
        category = "F-22 HOTAS - WMS", generated = true},
    [10756] = {name = "Step Same Munition; Hold: Cycle A/G Weapons Only", hat = "WMS - DEPRESS",
        category = "F-22 HOTAS - WMS", generated = true},
}

M.aliases = {}
for command, control in pairs(M.controls) do
    if control.hat then M.aliases[command + 4300] = command end
end

local functional_categories = {
    [10713] = "F-22 Displays", [10715] = "F-22 Autopilot", [10721] = "F-22 Navigation", [10722] = "F-22 Radar",
    [10725] = "F-22 Radar", [10726] = "F-22 Displays", [10727] = "F-22 Displays",
    [10733] = "F-22 Targeting", [10741] = "F-22 Displays", [10748] = "F-22 Weapons",
    [10749] = "F-22 Displays", [10750] = "F-22 Displays", [10751] = "F-22 Displays",
    [10755] = "F-22 Weapons", [10756] = "F-22 Weapons",
}
local function functional_category(command)
    local category = functional_categories[command]
    if category then return category end
    if command <= 10703 then return "F-22 Targeting" end
    if command <= 10707 then return "F-22 Displays" end
    if command <= 10712 then return "F-22 Countermeasures" end
    if command <= 10740 then return "F-22 Weapons" end
    return "F-22 Radar"
end

function M.apply(profile, translate)
    for command, control in pairs(M.controls) do
        if control.generated then
            profile.keyCommands[#profile.keyCommands + 1] = {
                down = command, up = command, value_down = 1, value_up = 0, cockpit_device_id = 16,
                name = translate(control.name), category = translate(functional_category(command)),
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
            -- Physical rows identify the adopted control; auxiliary functions
            -- belong to their system, not to an invented throttle hat.
            if control.category then
                binding.category = translate(control.category)
            elseif not control.hat then
                binding.category = translate(functional_category(binding.down))
            end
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
