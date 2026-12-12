-- GPL-3.0-or-later. Command rows shared by keyboard/default.lua and joystick/default.lua.
-- Each profile calls this once with its DCS environment (getfenv(1): `_` and the iCommand*
-- constants) and a table of its device-only pieces:
--   combos      = {{command, combos}, ...} default keys attached to the shared row whose
--                 down (or pressed) is command; keyboard only.
--   weapon_bay  = rows placed after the ICP rows (the two profiles name them differently).
--   wheel_brakes = rows placed after the nose-wheel steering rows.
-- Command ids, values and names below are the identity of users' saved binds: keep them.
return function(res, env, device)
    local _ = env._
    local flight_guidance_device = 25 -- Checked against the registered device contract.

    local Dogfight      = 10005
    local MasterArm     = 10007
    local MasterArm_T   = 10008
    local Battery       = 10009
    local Battery_T     = 10010
    local L_GEN         = 10011
    local L_GEN_T       = 10012
    local R_GEN         = 10013
    local R_GEN_T       = 10014
    local AAR           = 10015
    local AAR_T         = 10016
    local DayNight      = 10017
    local DayNight_T    = 10018
    local Park          = 10019
    local Park_T        = 10020
    local Detent_F      = 10021
    local Detent_S      = 10022
    local APU           = 10025
    local PICKLE        = 10026
    local L_cutoff      = 10028
    local R_cutoff      = 10029
    local ICP_COM1      = 10041
    local ICP_COM2      = 10042
    local ICP_NAV       = 10043
    local ICP_STPT      = 10044
    local ICP_ALT       = 10045
    local ICP_HUD       = 10046
    local ICP_AP        = 10047
    local ICP_OP1       = 10048
    local ICP_OP2       = 10049
    local ICP_OP3       = 10050
    local ICP_OP4       = 10051
    local ICP_OP5       = 10052
    local ICP_OTHR      = 10053
    local CLIPBOARD_L   = 10054
    local CLIPBOARD_R   = 10055
    local LIGHT_TAXI      = 10151
    local LIGHT_TAXI_T    = 10152
    local LIGHT_LANDING   = 10153
    local LIGHT_LANDING_T = 10154

    local function append(target, rows)
        for index = 1, #(rows or {}) do target[#target + 1] = rows[index] end
    end

    local rows = {
    -- COM controller35 owns intent; native adapter is the sole tuning/PTT executor.
    {down=11467,up=11467,value_down=1,value_up=0,cockpit_device_id=35,
        name=_('COM Push-to-Talk (hold)'),
        category=_('F-22A Communications')},
    {down=11466,up=11466,value_down=1,value_up=0,cockpit_device_id=35,
        name=_('Selected COM Radio Menu'),
        category=_('F-22A Communications')},
    {down=11468,up=11468,value_down=1,value_up=0,cockpit_device_id=35,
        name=_('Select Next COM Transmitter (COM1/COM2)'),
        category=_('F-22A Communications')},
    {down=11469,up=11469,value_down=1,value_up=0,cockpit_device_id=35,
        name=_('Select COM 1'),
        category=_('F-22A Communications')},
    {down=11470,up=11470,value_down=1,value_up=0,cockpit_device_id=35,
        name=_('Select COM 2'),
        category=_('F-22A Communications')},
    {down=11471,up=11471,value_down=1,value_up=0,cockpit_device_id=35,
        name=_('Tune-Select COM 3 (receive-only monitor)'),
        category=_('F-22A Communications')},

    {down = env.iCommandPlaneTrimUp, up = env.iCommandPlaneTrimStop, name = "F-22: Trim Up", category = "Flight Control"},
    {down = env.iCommandPlaneTrimDown, up = env.iCommandPlaneTrimStop, name = "F-22: Trim Down",
        category = "Flight Control"},
    {down = env.iCommandPlaneTrimCancel, name = "F-22: Reset Trim", category = "Flight Control"},
    { down = 11905, cockpit_device_id = flight_guidance_device, value_down = 1.0,
        name = _("Taxi Lights Toggle"), category = _("External Lights") },
    { down = 11906, cockpit_device_id = flight_guidance_device, value_down = 1.0,
        name = _("Landing Lights Toggle"), category = _("External Lights") },
    { down = 11907, cockpit_device_id = flight_guidance_device, value_down = 1.0,
        name = _("Formation Light Toggle"), category = _("External Lights") },
    { down = 11908, cockpit_device_id = flight_guidance_device, value_down = 1.0,
        name = _("Navigation White Light Toggle"), category = _("External Lights") },
    { down = 11909, cockpit_device_id = flight_guidance_device, value_down = 1.0,
        name = _("Anti-Collision Light Toggle"), category = _("External Lights") },
    { down = 11910, cockpit_device_id = flight_guidance_device, value_down = 1.0,
        name = _("AAR Light Toggle"), category = _("External Lights") },
    { down = 11911, cockpit_device_id = flight_guidance_device, value_down = 1.0,
        name = _("Navigation Lights Toggle"), category = _("External Lights") },
    { down = 11912, cockpit_device_id = flight_guidance_device, value_down = 1.0,
        name = _("Master External Lights Toggle"), category = _("External Lights") },

    -- Aircraft systems (117xx).
    {down = 11700, name = _('Alternate Landing Gear Extension (SES)'), category = _('F-22A Systems')},
    {down = 11701, value_down = 1, name = _('Nosewheel Steering Select'), category = _('F-22A Systems')},
    {down = 11701, value_down = 0, name = _('Nosewheel Steering Deselect'), category = _('F-22A Systems')},
    {down = 11702, value_down = 1, name = _('Arresting Hook Extend'), category = _('F-22A Systems')},
    {down = 11702, value_down = 0, name = _('Arresting Hook Retract'), category = _('F-22A Systems')},
    {down = 11703, name = _('Left Engine Fire Isolation'), category = _('F-22A Systems')},
    {down = 11704, name = _('Right Engine Fire Isolation'), category = _('F-22A Systems')},
    {down = 11705, name = _('Selected Engine Fire Bottle Discharge'), category = _('F-22A Systems')},
    {down = 11706, name = _('Ground Service SES and Oxygen Reserves'), category = _('F-22A Systems')},
    {down = 11707, value_down = 1, name = _('Left Engine Bleed On'), category = _('F-22A Systems')},
    {down = 11707, value_down = 0, name = _('Left Engine Bleed Off'), category = _('F-22A Systems')},
    {down = 11708, value_down = 1, name = _('Right Engine Bleed On'), category = _('F-22A Systems')},
    {down = 11708, value_down = 0, name = _('Right Engine Bleed Off'), category = _('F-22A Systems')},
    {down = 11709, value_down = 1, name = _('ECS On'), category = _('F-22A Systems')},
    {down = 11709, value_down = 0, name = _('ECS Off'), category = _('F-22A Systems')},
    {down = 11710, value_down = 1, name = _('Defog On'), category = _('F-22A Systems')},
    {down = 11710, value_down = 0, name = _('Defog Off'), category = _('F-22A Systems')},
    {down = 11711, value_down = 1, name = _('Manual Backup Oxygen On'), category = _('F-22A Systems')},
    {down = 11711, value_down = 0, name = _('Manual Backup Oxygen Off'), category = _('F-22A Systems')},
    {down = 11727, value_down = 0, name = _('ABOS Switch - OFF'), category = _('F-22A Systems')},
    {down = 11727, value_down = 1, name = _('ABOS Switch - AUTO'), category = _('F-22A Systems')},
    {down = 11727, value_down = 2, name = _('ABOS Switch - ON'), category = _('F-22A Systems')},
    {down = 11714, value_down = 100, name = _('Bingo Fuel Increase 100 kg'), category = _('F-22A Systems')},
    {down = 11714, value_down = -100, name = _('Bingo Fuel Decrease 100 kg'), category = _('F-22A Systems')},
    {down = 11716, name = _('Ground Service Hydraulic Fluid'), category = _('F-22A Systems')},
    {down = 11717, name = _('Ground Tow Brake Pressure Service'), category = _('F-22A Systems')},
    {down = 11718, value_down = 1, name = _('Ground Maintenance Hydraulic Transfer On'), category = _('F-22A Systems')},
    {down = 11718, value_down = 0, name = _('Ground Maintenance Hydraulic Transfer Off'),
        category = _('F-22A Systems')},
    {down = 11719, value_down = 1, name = _('Left Engine Starter On'), category = _('F-22A Engine Start')},
    {down = 11719, value_down = 0, name = _('Left Engine Starter Off'), category = _('F-22A Engine Start')},
    {down = 11720, value_down = 1, name = _('Right Engine Starter On'), category = _('F-22A Engine Start')},
    {down = 11720, value_down = 0, name = _('Right Engine Starter Off'), category = _('F-22A Engine Start')},
    {down = 11721, value_down = 1, name = _('Left Engine Fuel On'), category = _('F-22A Engine Start')},
    {down = 11721, value_down = 0, name = _('Left Engine Fuel Off'), category = _('F-22A Engine Start')},
    {down = 11722, value_down = 1, name = _('Right Engine Fuel On'), category = _('F-22A Engine Start')},
    {down = 11722, value_down = 0, name = _('Right Engine Fuel Off'), category = _('F-22A Engine Start')},
    {down = 11723, value_down = 1, name = _('Left Engine Ignition On'), category = _('F-22A Engine Start')},
    {down = 11723, value_down = 0, name = _('Left Engine Ignition Off'), category = _('F-22A Engine Start')},
    {down = 11724, value_down = 1, name = _('Right Engine Ignition On'), category = _('F-22A Engine Start')},
    {down = 11724, value_down = 0, name = _('Right Engine Ignition Off'), category = _('F-22A Engine Start')},
    {down = 11725, value_down = 1, name = _('Left Engine Start Fault Reset'), category = _('F-22A Engine Start')},
    {down = 11726, value_down = 1, name = _('Right Engine Start Fault Reset'), category = _('F-22A Engine Start')},
    }

    -- MFD option select buttons: 20 per display, command = first id + button - 1.
    local mfds = {
        {10061, 'MFD Left OSB ',   'F-22A MFD Left'},
        {10091, 'MFD Right OSB ',  'F-22A MFD Right'},
        {10111, 'MFD Center OSB ', 'F-22A MFD Center'},
        {10131, 'PMFD OSB ',       'F-22A PMFD'},
    }
    for display = 1, #mfds do
        local first, label, category = mfds[display][1], mfds[display][2], mfds[display][3]
        for button = 1, 20 do
            rows[#rows + 1] = {down = first + button - 1, name = _(label .. button), category = _(category)}
        end
    end

    append(rows, {
    --CLIPBOARD BINDS
    {down = CLIPBOARD_L,                name = _('Clipboard Left Show/Hide'),            category = _('F-22A Systems')},
    {down = CLIPBOARD_R,                name = _('Clipboard Right Show/Hide'),           category = _('F-22A Systems')},
    --F-22 Weapons
    {down = Detent_F, up = Detent_F, value_down = 1, value_up = 0,
        name = _('Weapons: Trigger First Detent'), category = _('F-22A HOTAS')},
    {down = Detent_S, up = Detent_S, value_down = 1, value_up = 0,
        name = _('Weapons: Trigger Second Detent'), category = _('F-22A HOTAS')},
    {down = PICKLE, up = PICKLE,        name = _('Weapons: Release'),                    category = _('F-22A HOTAS')},
    --ICP BINDS
    {down=11401,up=11401,value_down=1,value_up=0,cockpit_device_id=7,name=_('ICP IFF'),category=_('F-22A ICP')},
    {down=11402,up=11402,value_down=1,value_up=0,cockpit_device_id=7,name=_('ICP DVR'),category=_('F-22A ICP')},
    {down = ICP_COM1,                   name = _('ICP COMM 1'),                          category = _('F-22A ICP')},
    {down = ICP_COM2,                   name = _('ICP COMM 2'),                          category = _('F-22A ICP')},
    {down = ICP_NAV,                    name = _('ICP NAV'),                             category = _('F-22A ICP')},
    {down = ICP_STPT,                   name = _('ICP STPT'),                            category = _('F-22A ICP')},
    {down = ICP_ALT,                    name = _('ICP ALT'),                             category = _('F-22A ICP')},
    {down = ICP_HUD,                    name = _('ICP HUD'),                             category = _('F-22A ICP')},
    {down = ICP_AP,                     name = _('ICP AP'),                              category = _('F-22A ICP')},
    {down = ICP_OTHR,                   name = _('ICP OTHR'),                            category = _('F-22A ICP')},
    {down = ICP_OP1,                    name = _('ICP Option 1'),                        category = _('F-22A ICP')},
    {down = ICP_OP2,                    name = _('ICP Option 2'),                        category = _('F-22A ICP')},
    {down = ICP_OP3,                    name = _('ICP Option 3'),                        category = _('F-22A ICP')},
    {down = ICP_OP4,                    name = _('ICP Option 4'),                        category = _('F-22A ICP')},
    {down = ICP_OP5,                    name = _('ICP Option 5'),                        category = _('F-22A ICP')},
    })
    append(rows, device.weapon_bay)
    append(rows, {
    {down = Dogfight,                   name = _('Dogfight MFD Override'),              category = _('F-22A HOTAS')},
    {down = APU, up = APU, value_down = 1, value_up = 0,
        name = _('APU Start'), category = _('F-22A HOTAS')},
    {down = L_cutoff, up = L_cutoff, value_down = 1, value_up = 0,
        name = _('Throttle (Left) - OFF/IDLE'),          category = _('F-22A HOTAS')},
    {down = R_cutoff, up = R_cutoff, value_down = 1, value_up = 0,
        name = _('Throttle (Right) - OFF/IDLE'),         category = _('F-22A HOTAS')},
    --Special Switch Functionality
    {down = Battery, up = Battery, value_down = 1, value_up = 0,
        name = _('Battery On/Off'), category = _('F-22A Systems')},
    {down = Battery_T,                  name = _('Battery Toggle'),                     category = _('F-22A Systems')},
    {down = MasterArm, up = MasterArm,  name = _('Master Arm On/Off'),                  category = _('F-22A Systems')},
    {down = MasterArm_T,                name = _('Master Arm Toggle'),                  category = _('F-22A Systems')},
    {down = DayNight, up = DayNight, value_down = 1, value_up = 0,
        name = _('Day/Night Mode'),                     category = _('F-22A Systems')},
    {down = DayNight_T,                 name = _('Day/Night Mode Toggle'),              category = _('F-22A Systems')},
    {down = L_GEN, up = L_GEN, value_down = 1, value_up = 0,
        name = _('Left Generator On/Off'), category = _('F-22A Systems')},
    {down = L_GEN_T,                    name = _('Left Generator Toggle'),              category = _('F-22A Systems')},
    {down = R_GEN, up = R_GEN, value_down = 1, value_up = 0,
        name = _('Right Generator On/Off'), category = _('F-22A Systems')},
    {down = R_GEN_T,                    name = _('Right Generator Toggle'),             category = _('F-22A Systems')},
    {down = AAR, up = AAR, value_down = 1, value_up = 0,
        name = _('Air-Air Refuel Open/Close'),          category = _('F-22A Systems')},
    {down = AAR_T,                      name = _('Air-Air Refuel Toggle'),              category = _('F-22A Systems')},
    {down = Park, up = Park, value_down = 1, value_up = 0,
        name = _('Parking Brake On/Off'),               category = _('F-22A Systems')},
    {down = Park_T,                     name = _('Parking Brake Toggle'),               category = _('F-22A Systems')},
    {down = LIGHT_TAXI, up = LIGHT_TAXI,        name = _('Taxi Light On/Off'),          category = _('F-22A Systems')},
    {down = LIGHT_TAXI_T,               name = _('Taxi Light Toggle'),                  category = _('F-22A Systems')},
    {down = LIGHT_LANDING, up = LIGHT_LANDING,  name = _('Landing Light On/Off'),       category = _('F-22A Systems')},
    {down = LIGHT_LANDING_T,            name = _('Landing Light Toggle'),               category = _('F-22A Systems')},
    -- Systems (DCS host commands)
    {down = env.iCommandPlaneAirRefuel, name = _('Refueling Boom'), category = _('Systems')},
    {down = env.iCommandPlaneJettisonFuelTanks, name = _('Jettison Fuel Tanks'), category = _('Systems')},
    {down = env.iCommandPlane_HOTAS_NoseWheelSteeringButton, up = env.iCommandPlane_HOTAS_NoseWheelSteeringButton,
        name = _('Nose Gear Maneuvering Range'), category = _('Systems')},
    {down = env.iCommandPlane_HOTAS_NoseWheelSteeringButtonOff,
        up = env.iCommandPlane_HOTAS_NoseWheelSteeringButtonOff,
        name = _('Nose Wheel Steering'), category = _('Systems')},
    })
    append(rows, device.wheel_brakes)
    append(rows, {
    -- Modes
    {down = env.iCommandPlaneModeBVR,   name = _('(2) Beyond Visual Range Mode'),                       category = _('Modes')},
    {down = env.iCommandPlaneModeVS,    name = _('(3) Close Air Combat Vertical Scan Mode'),            category = _('Modes')},
    {down = env.iCommandPlaneModeBore,  name = _('(4) Close Air Combat Bore Mode'),                     category = _('Modes')},
    -- Sensors
    {down = env.iCommandPlaneChangeLock, up = env.iCommandPlaneChangeLockUp,
        name = _('Target Lock'),                            category = _('Sensors')},
    {down = env.iCommandSensorReset,           name = _('Radar - Return To Search/NDTWS'),  category = _('Sensors')},
    {down = env.iCommandRefusalTWS,            name = _('Unlock TWS Target'),               category = _('Sensors')},
    {down = env.iCommandPlaneRadarOnOff,       name = _('Radar On/Off'),                    category = _('Sensors')},
    {down = env.iCommandPlaneRadarChangeMode,  name = _('Radar Mode - AUTO / Manual Toggle'),       category = _('Sensors')},
    {down = env.iCommandPlaneRadarCenter,      name = _('Target Designator To Center'),     category = _('Sensors')},

    {pressed = env.iCommandPlaneRadarUp,    up = env.iCommandPlaneRadarStop,
        name = _('Target Designator Up'),    category = _('Sensors')},
    {pressed = env.iCommandPlaneRadarDown,  up = env.iCommandPlaneRadarStop,
        name = _('Target Designator Down'),  category = _('Sensors')},
    {pressed = env.iCommandPlaneRadarLeft,  up = env.iCommandPlaneRadarStop,
        name = _('Target Designator Left'),  category = _('Sensors')},
    {pressed = env.iCommandPlaneRadarRight, up = env.iCommandPlaneRadarStop,
        name = _('Target Designator Right'), category = _('Sensors')},

    {down = env.iCommandPlaneZoomIn,  name = _('Display Zoom In'),  category = _('Sensors')},
    {down = env.iCommandPlaneZoomOut, name = _('Display Zoom Out'), category = _('Sensors')},

    {down = env.iCommandDecreaseRadarScanArea, name = _('Radar Scan Zone Decrease'), category = _('Sensors')},
    {down = env.iCommandIncreaseRadarScanArea, name = _('Radar Scan Zone Increase'), category = _('Sensors')},

    {down = env.iCommandViewNightVisionGogglesOn,       name = _('Night Vision Goggles'),           category = _('Sensors')},
    {pressed = env.iCommandPlane_Helmet_Brightess_Up,   name = _('Night Vision Goggles Gain Up'),   category = _('Sensors')},
    {pressed = env.iCommandPlane_Helmet_Brightess_Down, name = _('Night Vision Goggles Gain Down'), category = _('Sensors')},

    {down = env.iCommandChangeRWRMode,                  name = _('RWR/SPO Mode Select'),       category = _('Sensors')},
    {down = env.iCommandPlaneThreatWarnSoundVolumeDown,
        name = _('RWR/SPO Sound Signals Volume Down'),  category = _('Sensors')},
    {down = env.iCommandPlaneThreatWarnSoundVolumeUp,
        name = _('RWR/SPO Sound Signals Volume Up'),    category = _('Sensors')},

    -- Own radar computer (not the stock DCS radar request labels).
    {down=10600,value_down=1,cockpit_device_id=14,name=_('Radar Emission - Transmit / Standby'),category=_('F-22 Radar')},
    -- Radar mode names follow the public APG-77 function list (Malas, NAECON 1997).
    {down=10654,value_down=1,cockpit_device_id=14,name=_('Radar Mode - AUTO (Sensor Manager)'),
        category=_('F-22 Radar')},
    {down=10601,value_down=1,cockpit_device_id=14,name=_('Radar Mode - Range Search (RS) (A/G: MAP)'),
        category=_('F-22 Radar')},
    {down=10602,value_down=1,cockpit_device_id=14,name=_('Radar Mode - Multiple Target Track (MTT) (A/G: GMT)'),
        category=_('F-22 Radar')},
    {down=10655,value_down=1,cockpit_device_id=14,name=_('Radar Mode - Velocity Range Search (VRS)'),
        category=_('F-22 Radar')},
    {down=10668,value_down=1,cockpit_device_id=14,name=_('Radar Mode - Cued Search (CUED)'),
        category=_('F-22 Radar')},
    {down=10669,value_down=1,cockpit_device_id=14,name=_('Radar Mode - Raid Assessment on Primary (RAID)'),
        category=_('F-22 Radar')},
    {down=10603,value_down=1,cockpit_device_id=14,
        name=_('Radar Mode - AUTO / Manual Toggle (A/A), Cycle Modes (A/G)'),category=_('F-22 Radar')},
    {down=10604,value_down=1,cockpit_device_id=14,name=_('ACM - Vertical Scan (VACQ)'),category=_('F-22 Radar')},
    {down=10605,value_down=1,cockpit_device_id=14,name=_('ACM - Boresight Scan (BORE)'),category=_('F-22 Radar')},
    {down=10606,value_down=1,cockpit_device_id=14,name=_('Target Designation - Designate / Enter STT'),
        category=_('F-22 Radar')},
    {down=10607,value_down=1,cockpit_device_id=14,name=_('Radar Range - Increase'),category=_('F-22 Radar')},
    {down=10608,value_down=1,cockpit_device_id=14,name=_('Radar Range - Decrease'),category=_('F-22 Radar')},
    {down=10609,value_down=1,cockpit_device_id=14,name=_('Target Designation - Clear / Break Lock'),
        category=_('F-22 Radar')},
    {down=10610,value_down=1,cockpit_device_id=14,name=_('Radar Cursor - Up'),category=_('F-22 HOTAS - Throttle')},
    {down=10611,value_down=1,cockpit_device_id=14,name=_('Radar Cursor - Down'),category=_('F-22 HOTAS - Throttle')},
    {down=10612,value_down=1,cockpit_device_id=14,name=_('Radar Cursor - Left'),category=_('F-22 HOTAS - Throttle')},
    {down=10613,value_down=1,cockpit_device_id=14,name=_('Radar Cursor - Right'),category=_('F-22 HOTAS - Throttle')},
    {down=10614,value_down=1,cockpit_device_id=14,name=_('Radar Antenna Elevation - Up'),
        category=_('F-22 HOTAS - Throttle')},
    {down=10615,value_down=1,cockpit_device_id=14,name=_('Radar Antenna Elevation - Down'),
        category=_('F-22 HOTAS - Throttle')},
    {down=10616,value_down=1,cockpit_device_id=14,
        name=_('Search Width - Cycle Azimuth'),category=_('F-22 Radar')},
    {down=10617,value_down=1,cockpit_device_id=14,name=_('Search Volume and Cursor - Recenter'),category=_('F-22 Radar')},
    {down=10618,value_down=1,cockpit_device_id=14,name=_('Target Designation - Next Track'),category=_('F-22 Radar')},
    {down=10653,value_down=1,cockpit_device_id=14,
     name=_('Target Designation - Previous Track'),category=_('F-22 Radar')},
    {down=10619,value_down=1,cockpit_device_id=14,name=_('Identification - IFF Interrogate'),category=_('F-22 Radar')},
    {down=10631,value_down=1,cockpit_device_id=14,name=_('Identification - Automatic IFF On/Off'),
        category=_('F-22 Radar')},
    })

    -- F22 combat controls (HOTAS_Controls.apply owns their final names and categories).
    local function hotas(command, name, category, device_id)
        return {down=command,up=command,value_down=1,value_up=0,cockpit_device_id=device_id or 16,
            name=_(name),category=_(category)}
    end
    local throttle, stick = 'F-22 HOTAS - Throttle', 'F-22 HOTAS - Stick'
    append(rows, {
    hotas(10743, 'Radar - Cycle Range', throttle),
    hotas(10744, 'Radar - Cycle HT 10 / 20 / 40 (A/A Only)', throttle),
    hotas(10745, 'Radar - Cycle Azimuth', throttle),
    hotas(10746, 'Radar - Cycle Manual Mode (RS / MTT / VRS) (A/A), MAP / GMT (A/G)', throttle),
    hotas(10747, 'Master Mode - Toggle A/A / A/G', throttle),
    hotas(10714, 'Nosewheel Steering / Undesignate; Hold: Next Weapon Station', stick),
    hotas(10701, 'Target Management Right - Step Shoot List; Hold: AUTO / Manual Mode; ACM: Wide Scan', stick),
    hotas(10727, 'Radar Range - Decrease', throttle),
    hotas(10723, 'Contextual Cage - NAV FPM / Weapon Seeker (uncage extends AIM-9)', throttle),
    hotas(10721, 'Master Mode - Navigation', throttle),
    hotas(10703, 'Target Management Left - IFF Interrogate; Hold: Interrogate Line of Sight', stick),
    hotas(10720, 'Weapon Select - Cycle Weapons (Optional)', throttle),
    hotas(10725, 'Radar Emission - Transmit / Standby', throttle),
    hotas(10710, 'Countermeasures Aft - Single Chaff', stick),
    hotas(10718, 'Weapon Release - Fire Selected Weapon', stick),
    hotas(10709, 'Countermeasures Right - Run Program 2', stick),
    hotas(10729, 'Weapon Select - AIM-9 Sidewinder', throttle),
    hotas(10717, 'Trigger - Second Stage / Fire Gun', stick),
    hotas(10706, 'Sensor Control Switch Down - Focus Primary / Acquire Ground Target', stick),
    hotas(10704, 'Sensor Control Switch Up - Select HUD', stick),
    hotas(10722, 'Radar Coverage - Press: Scan Width; Hold: Scan Height', throttle),
    hotas(10705, 'Sensor Control Switch Right - Select Right MFD', stick),
    hotas(10728, 'Weapon Select - Gun', throttle),
    hotas(10726, 'Radar Range - Increase', throttle),
    hotas(10724, 'Master Arm - Safe / Armed', throttle),
    hotas(10719, 'Dogfight Override - Toggle (Optional)', throttle),
    hotas(10707, 'Sensor Control Switch Left - Select Left MFD', stick),
    hotas(10711, 'Countermeasures Left - Run Program 1', stick),
    hotas(10712, 'Countermeasures Depress - Continuous Flare and Chaff (Hold)', stick),
    hotas(10708, 'Countermeasures Forward - Single Flare', stick),
    hotas(10715, 'Paddle - Disengage Autopilot', stick),
    hotas(10713, 'Sensor Display - Expand / Normal', stick),
    hotas(10730, 'Weapon Select - AIM-120 AMRAAM', throttle),
    hotas(10814, 'AIM-120 - Toggle Target / VISUAL (MADDOG)', 'F-22 Weapons', 4),
    hotas(10716, 'Trigger - First Stage', stick),
    hotas(10702, 'Target Management Down - Break Lock; ACM: Vertical Scan', stick),
    hotas(10700, 'Target Management Up - Designate / STT; ACM: Boresight Scan', stick),
    hotas(10731, 'Master Mode - Air-to-Air / Return to Navigation', throttle),
    hotas(10732, 'Master Mode - Air-to-Ground / Return to Navigation', throttle),
    hotas(10733, 'Radar Cursor Press - Designate / STT', throttle),
    })

    append(rows, {
    {down=10628,value_down=1,cockpit_device_id=14,name=_('Target Designation - Secondary at Cursor'),
        category=_('F-22 Radar')},
    {down=10629,value_down=1,cockpit_device_id=14,name=_('Target Designation - Swap Primary / Secondary (A/G: Step Marker TGT 1-4)'),
        category=_('F-22 Radar')},
    {down=10630,value_down=1,cockpit_device_id=14,name=_('Target Designation - Clear Secondary (A/G: Clear Other Markers)'),category=_('F-22 Radar')},
    {down=10900,value_down=1,cockpit_device_id=18,name=_('F-22 RWR power'),category=_('F-22 Sensors')},
    {down=10901,value_down=1,cockpit_device_id=18,name=_('F-22 RWR audio mute'),category=_('F-22 Sensors')},
    {down=10902,value_down=1,cockpit_device_id=18,name=_('F-22 RWR ALL / threat filter'),category=_('F-22 Sensors')},
    {down=10903,value_down=1,cockpit_device_id=18,name=_('F-22 HUD EW repeater'),category=_('F-22 Sensors')},
    {down=3009,up=3009,value_down=1,value_up=0,cockpit_device_id=1,name=_('F-22 UFD ADI / cautions swap'),
        category=_('F-22 Sensors')},
    {down=10904,value_down=1,cockpit_device_id=18,name=_('F-22 RWR volume up'),category=_('F-22 Sensors')},
    {down=10905,value_down=1,cockpit_device_id=18,name=_('F-22 RWR volume down'),category=_('F-22 Sensors')},
    })

    -- Momentary press/release rows (device 8, navigation, unless given).
    local function momentary(command, name, device_id, category)
        return {down=command,up=command,value_down=1,value_up=0,cockpit_device_id=device_id or 8,
            name=_(name),category=_(category or 'F-22 Navigation')}
    end
    append(rows, {
    momentary(10830, 'F-22 Next steerpoint'),
    momentary(10831, 'F-22 Previous steerpoint'),
    momentary(11824, 'F-22 Airfield preview - Next'),
    momentary(11825, 'F-22 Airfield preview - Previous'),
    momentary(11826, 'F-22 Airfield preview - Next runway'),
    momentary(11827, 'F-22 Airfield preview - Nearest'),
    momentary(12043, 'F-22 Set previewed destination'),
    momentary(10832, 'F-22 Navigation AUTO / MAN sequencing'),
    momentary(10833, 'F-22 Navigation range decrease'),
    momentary(10834, 'F-22 Navigation range increase'),
    momentary(10835, 'F-22 Direct to selected steerpoint'),
    momentary(10836, 'F-22 Reload mission route'),
    })

    -- Keyboard default combos for shared rows, matched by command (down, else pressed).
    local combos = device.combos or {}
    for index = 1, #combos do
        local command, keys, matched = combos[index][1], combos[index][2], 0
        for row = 1, #rows do
            if command ~= nil and (rows[row].down or rows[row].pressed) == command then
                rows[row].combos = keys
                matched = matched + 1
            end
        end
        assert(command == nil or matched == 1, 'Input combo does not match exactly one shared row')
    end
    append(res.keyCommands, rows)

    -- Preserve the base command names/default key combinations, but own routing.
    for index = 1, #res.keyCommands do
        local binding = res.keyCommands[index]
        local command
        if env.iCommandPlaneDropFlareOnce and binding.down==env.iCommandPlaneDropFlareOnce then command=11114
        elseif env.iCommandPlaneDropChaffOnce and binding.down==env.iCommandPlaneDropChaffOnce then command=11115
        elseif env.iCommandActiveJamming and binding.down==env.iCommandActiveJamming then
            command=11116
            binding.name=_('EA - Electronic Attack On / Off (needs radar emitting)')
        end
        if command then
            binding.down=command;binding.up=command;binding.value_down=1;binding.value_up=0
            binding.cockpit_device_id=20
        end
    end

    rows = {
    momentary(10920, 'F-22 Missile warning power', 22, 'F-22 Sensors'),
    momentary(10921, 'F-22 Missile warning audio mute', 22, 'F-22 Sensors'),
    {down=10622,value_down=1,cockpit_device_id=14,name=_('ACM - Wide Scan (WIDE)'),category=_('F-22 Radar')},
    {down=10623,value_down=1,cockpit_device_id=14,
        name=_('Search Height (A/A) - Cycle 10 / 20 / 40 Degrees; A/G: Freeze Fallback Picture'),category=_('F-22 Radar')},
    {down=10632,value_down=1,cockpit_device_id=14,name=_('Target Designation - Enter STT on Primary Target'),
        category=_('F-22 Radar')},
    }
    append(res.keyCommands, rows)

    -- Group the inherited flight axes, trim hat and speedbrake with the HOTAS.
    -- Only presentation changes: DCS command identity and saved assignments survive.
    local inherited_hotas = {
        {env.iCommandPlaneTrimUp, _('Trim Hat - Nose Up'), _(stick)},
        {env.iCommandPlaneTrimDown, _('Trim Hat - Nose Down'), _(stick)},
        {env.iCommandPlaneTrimLeft, _('Trim Hat - Left Wing Down'), _(stick)},
        {env.iCommandPlaneTrimRight, _('Trim Hat - Right Wing Down'), _(stick)},
        {env.iCommandPlaneAirBrake, _('Speedbrake - Toggle Extend / Retract'), _(throttle)},
        {env.iCommandPlaneAirBrakeOn, _('Speedbrake - Extend'), _(throttle)},
        {env.iCommandPlaneAirBrakeOff, _('Speedbrake - Retract'), _(throttle)},
    }
    for index = 1, #res.keyCommands do
        local binding = res.keyCommands[index]
        for spec = 1, #inherited_hotas do
            local command = inherited_hotas[spec][1]
            if command and (binding.down==command or binding.pressed==command) then
                binding.name=inherited_hotas[spec][2];binding.category=inherited_hotas[spec][3]
            end
        end
    end
    local inherited_axes = {
        {env.iCommandPlanePitch, _('Stick - Pitch'), _(stick)},
        {env.iCommandPlaneRoll, _('Stick - Roll'), _(stick)},
        {env.iCommandPlaneThrustCommon, _('Throttle - Both Engines'), _(throttle)},
        {env.iCommandPlaneThrustLeft, _('Throttle - Left Engine'), _(throttle)},
        {env.iCommandPlaneThrustRight, _('Throttle - Right Engine'), _(throttle)},
    }
    local axes = res.axisCommands or {}
    for index = 1, #axes do
        local binding = axes[index]
        for spec = 1, #inherited_axes do
            if inherited_axes[spec][1] and binding.action==inherited_axes[spec][1] then
                binding.name=inherited_axes[spec][2];binding.category=inherited_axes[spec][3]
            end
        end
    end

    local ag = 'F-22 HOTAS - Throttle'
    rows = {
    hotas(10734, 'Air-to-Ground - Select Gun', ag),
    hotas(10735, 'Air-to-Ground - Select CCIP Bomb Delivery', ag),
    hotas(10736, 'Air-to-Ground - Select AUTO Bomb Delivery', ag),
    hotas(10737, 'Air-to-Ground - Cycle Gun / CCIP / AUTO', ag),
    hotas(10738, 'Air-to-Ground - Designate Selected Steerpoint', stick),
    hotas(10739, 'Air-to-Ground - Designate HUD Line of Sight', stick),
    hotas(10740, 'Air-to-Ground - Clear Ground Designation', stick),
    hotas(10741, 'Select Lower MFD Focus', stick),

    -- Independent navigation and EFM flight guidance.
    momentary(10930, 'Navigation Source - Cycle WPT / TACAN / ILS', flight_guidance_device),
    momentary(10931, 'Navigation Course - Increase', flight_guidance_device),
    momentary(10932, 'Navigation Course - Decrease', flight_guidance_device),
    momentary(10933, 'TACAN Channel - Increase', flight_guidance_device),
    momentary(10934, 'TACAN Channel - Decrease', flight_guidance_device),
    momentary(10935, 'TACAN Band - X / Y', flight_guidance_device),
    momentary(10936, 'TACAN Mode - OFF / REC / T-R / A-A REC / A-A T-R', flight_guidance_device),
    momentary(10937, 'ILS Frequency - Next Channel', flight_guidance_device),
    momentary(10938, 'ILS Frequency - Previous Channel', flight_guidance_device),
    momentary(10939, 'Navigation Reference - True / Magnetic', flight_guidance_device),
    momentary(10940, 'Navigation GPS Aiding - Toggle Simulator Model', flight_guidance_device),
    momentary(10941, 'Navigation Course - Resume Route Leg', flight_guidance_device),
    momentary(10942, 'INS - Restart Ground Alignment', flight_guidance_device),
    momentary(10950, 'Autopilot - Barometric Altitude Hold', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10951, 'Autopilot - Attitude Hold Toggle', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10952, 'Autothrottle - Calibrated Airspeed Hold', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10953, 'Autopilot and Autothrottle - Disengage', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10954, 'Autopilot - Heading Select', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10955, 'Autopilot - Navigation Coupled', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10956, 'Autopilot Selected Heading - Decrease 1 Degree', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10957, 'Autopilot Selected Heading - Increase 1 Degree', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10958, 'Autopilot Selected Altitude - Decrease 100 Feet', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10959, 'Autopilot Selected Altitude - Increase 100 Feet', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10960, 'Autopilot - Radar Altitude Hold', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10963, 'Autopilot Vertical Speed - Decrease 100 FPM', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10964, 'Autopilot Vertical Speed - Increase 100 FPM', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10965, 'Autothrottle Selected Speed - Decrease 5 Knots or 0.01 Mach', flight_guidance_device,
        'F-22 Autopilot'),
    momentary(10966, 'Autothrottle Selected Speed - Increase 5 Knots or 0.01 Mach', flight_guidance_device,
        'F-22 Autopilot'),
    momentary(10967, 'Autopilot Selected Heading - Sync Current Heading', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10968, 'Autothrottle - Mach Hold', flight_guidance_device, 'F-22 Autopilot'),
    momentary(10969, 'Autopilot - Vertical Speed Hold', flight_guidance_device, 'F-22 Autopilot'),
    {down=10961,up=10962,value_down=1,value_up=1,cockpit_device_id=flight_guidance_device,
        name=_('Autopilot Override Paddle - Hold / Release'),category=_('F-22 Autopilot')},
    momentary(10838, 'Navigation - Store Own Position Markpoint'),
    momentary(10840, 'Navigation - Undo Last Coordinate Edit or Markpoint'),
    momentary(10841, 'Navigation - WPDSG Designate Selected Waypoint as Target'),
    momentary(10842, 'Navigation - Undesignate Target / Return to Waypoint'),
    momentary(10943, 'Navigation Source - Waypoint', flight_guidance_device),
    momentary(10944, 'Navigation Source - TACAN', flight_guidance_device),
    momentary(10945, 'Navigation Source - ILS', flight_guidance_device),

    -- Altimetry and pilot warnings; physical assignments remain pilot-selected.
    momentary(11020, 'Altimeter - Standard Pressure / Restore QNH', 27, 'F-22 Altimetry'),
    momentary(11021, 'Altimeter Pressure - Increase', 27, 'F-22 Altimetry'),
    momentary(11022, 'Altimeter Pressure - Decrease', 27, 'F-22 Altimetry'),
    momentary(11023, 'Altimeter Pressure Units - INHG / HPA', 27, 'F-22 Altimetry'),
    momentary(11000, 'Pilot Caution - Acknowledge', 28, stick),
    momentary(11001, 'Pilot Warning Voice - Test / Cancel', 28, 'F-22 Warnings'),
    momentary(11002, 'Pilot Warning Voice - Volume Increase', 28, 'F-22 Warnings'),
    momentary(11003, 'Pilot Warning Voice - Volume Decrease', 28, 'F-22 Warnings'),
    momentary(11004, 'Pilot Warning Voice - Mute / Unmute', 28, 'F-22 Warnings'),
    momentary(11007, 'ICAW List - Next Page', 28, 'F-22 Warnings'),
    momentary(11008, 'ICAW Checklist - First Listed Message', 28, 'F-22 Warnings'),
    {down=11009,value_down=100,cockpit_device_id=28,name=_('Joker Fuel Increase 100 kg'),category=_('F-22 Warnings')},
    {down=11009,value_down=-100,cockpit_device_id=28,name=_('Joker Fuel Decrease 100 kg'),category=_('F-22 Warnings')},
    {down=11852,value_down=1,cockpit_device_id=flight_guidance_device,name=_('Standby Flight Group - GINS 1'),category=_('F-22 Warnings')},
    {down=11852,value_down=2,cockpit_device_id=flight_guidance_device,name=_('Standby Flight Group - GINS 2'),category=_('F-22 Warnings')},

    -- Independent native datalink terminal; bind to controls as desired.
    momentary(10917, 'Link16 - On / Off', 18, 'F-22 Datalink'),
    }
    local ground_radar = {
        {10638, 'SIL Toggle'}, {10639, 'ACTIVE One Scan'}, {10640, 'DATA Toggle'},
        {10641, 'Gain Increase'}, {10642, 'Gain Decrease'}, {10645, 'Reset'},
        {10646, 'MAP EXP1'}, {10647, 'MAP EXP2'}, {10648, 'MAP EXP3'},
        {10672, 'Stored Map Step (Overview / MAP 1-4)'},
    }
    rows[#rows + 1] = momentary(10991, 'A/G Radar - Assign Stores To Markers (ASGN)', 4, 'F-22 Ground Radar')
    rows[#rows + 1] = momentary(10992, 'A/G Radar - Clear Store Assignment (ASGN CLR)', 4, 'F-22 Ground Radar')
    for index = 1, #ground_radar do
        rows[#rows + 1] = momentary(ground_radar[index][1], 'A/G Radar - ' .. ground_radar[index][2], 14,
            'F-22 Ground Radar')
    end
    -- Opt-in graphics diagnostics (GroundVideoCapture.h): dump the A/G radar render
    -- targets to Saved Games/DCS/Logs/F22RadarCapture. Unbound by default.
    rows[#rows + 1] = momentary(10670, 'DIAG: Capture ground radar textures', 14, 'F-22 Diagnostics')
    rows[#rows + 1] = momentary(10671, 'DIAG: Ground radar capture sweep', 14, 'F-22 Diagnostics')
    -- Additional controls have no default combos; saved physical assignments remain intact.
    append(rows, {
    momentary(11100, 'CM - Normal Selected Program', 20, 'F-22 Countermeasures'),
    momentary(11101, 'CM - Direct Access Program', 20, 'F-22 Countermeasures'),
    momentary(11109, 'CM - Self Test', 20, 'F-22 Countermeasures'),
    momentary(11113, 'CM - Stop Program', 20, 'F-22 Countermeasures'),
    })
    append(res.keyCommands, rows)
end
