--[[
    Grinnelli Designs F-22A Raptor
    Copyright (C) 2024, Joseph Grinnelli
    
    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.
    
    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.
    
    You should have received a copy of the GNU General Public License
    along with this program.  If not, see https://www.gnu.org/licenses.
--]]

--F-22A by Grinnellidesigns - Version 4 - 4-23-19
--F-22A by Grinnellidesigns - Version 5 - 11-17-20
--F-22A by Grinnellidesigns - Version 6 - 7-31-24

F_22A = 
{
      
		Name 			= 'F-22A',--AG
		DisplayName		= _('F-22A'),--AG
        Picture 		= "F-22A.png",
        Rate 			= "50",
        Shape			= "F-22A",--AG	
        WorldID			=  WSTYPE_PLACEHOLDER,
	shape_table_data 	= 
	{
		{
			file  	 	= 'F-22A';--AG
			life  	 	= 20; -- lifebar
			vis   	 	= 2; -- visibility gain.
			desrt    	= 'F-22A_destr'; -- Name of destroyed object file name
			fire  	 	= { 300, 2}; -- Fire on the ground after destoyed: 300sec 2m
			username	= 'F-22A';--AG
			index       =  WSTYPE_PLACEHOLDER;
			classname   = "lLandPlane";
			positioning = "BYNORMAL";
		},
		{
			name  		= "F-22A_destr";
			file  		= "F-22A_destr";
			fire  		= { 240, 2};
		},
	},

	-- Exercise opponents and generic multiplayer coalitions share this aircraft.
	Countries = {"USA", "USAF Aggressors", "Russia", "CJTF Blue", "CJTF Red"},
	
	mapclasskey 		= "P0091000024",
	-- Native network participation is separate from the legacy EPLRS flag.
	attribute  			= {wsType_Air, wsType_Airplane, wsType_Fighter, WSTYPE_PLACEHOLDER, "Fighters", "Refuelable", "Datalink", "Link16"},--AG WSTYPE_PLACEHOLDER
	Categories= {"{78EFB7A2-FD52-4b57-A6A6-3BF0E1D6555F}", "Interceptor",},
	
		M_empty						=	19700,--19700	-- kg Updated to reflect real F-22 values
		M_nominal					=	27900,--27637	-- kg Updated to reflect real F-22 values
		M_max						=	38000,--38000	-- kg Updated to reflect real F-22 values
		M_fuel_max					=	8200,--7937		-- kg Updated to reflect real F-22 values
		H_max						=	22000,--20000	-- m  Updated to reflect real F-22 values
		average_fuel_consumption	=	0.271,
		CAS_min						=	58,		-- Minimum CAS speed (m/s) (for AI)
		V_opt						=	220,	-- Cruise speed (m/s) (for AI)
		V_take_off					=	61,		-- Take off speed in m/s (for AI)
		V_land						=	71,		-- Land speed in m/s (for AI)
		has_afteburner				=	true,
		has_speedbrake				=	true,
		radar_can_see_ground		=	true,
		
		nose_gear_pos 				                = {5.981,	-1.8,	0.0},
	    nose_gear_amortizer_direct_stroke   		=  0,      -- down from nose_gear_pos !!!
	    nose_gear_amortizer_reversal_stroke  		= -0.317,  -- up 
	    nose_gear_amortizer_normal_weight_stroke 	= -0.199,  -- down from nose_gear_pos
	    nose_gear_wheel_diameter 	                =  0.587,  -- in m
		
		main_gear_pos 						 	    = {-0.472,	-1.74,	-1.676},
		main_gear_amortizer_direct_stroke	 	    =  -0.4,     -- 
	    main_gear_amortizer_reversal_stroke  	    =  -0.2,     --  up 
	    main_gear_amortizer_normal_weight_stroke  	=  -0.2,     --  down from main_gear_pos .2
	    main_gear_wheel_diameter 				    =   0.822, --  in m


	
	
		effects_presets =   {{effect = "OVERWING_VAPOR", file = current_mod_path.."/Effects/F-22A_overwingVapor.lua"}},

		AOA_take_off				=	0.16,	-- AoA in take off (for AI)
		stores_number				=	11,
		bank_angle_max				=	60,		-- Max bank angle (for AI)
		Ny_min						=	-3,		-- Min G (for AI)
		Ny_max						=	9,		-- Max G (for AI)
		tand_gear_max				=	3.73,	--XX  FA18 3.73, 
		V_max_sea_level				=	403,	-- Max speed at sea level in m/s (for AI)
		V_max_h						=	666.96,	-- Max speed at max altitude in m/s (for AI): Mach_max at H_max, ISA (checked by tools/generate_ai_sfm.py)
		wing_area					=	78.06,	-- m2; same reference area as EFM/source/RAPTOR.h
		thrust_sum_max 				= 	22975.02, -- 2 * 112654 N / 9.80665: EFM static dry thrust, kgf
		thrust_sum_ab 				= 	31751.52, -- 2 * 155688 N / 9.80665: EFM static AB thrust, kgf
		Vy_max						=	275,	-- Max climb speed in m/s (for AI)
		flaps_maneuver				=	1,
		Mach_max					=	2.25,	-- Max speed in Mach (for AI)
		range						=	2540,	-- Max range in km (for AI)
		RCS							=	0.0001,   -- Radar Cross Section m2
		Ny_max_e					=	8,		-- Max G (for AI)
		detection_range_max			=	800,
		IR_emission_coeff			=	0.15,	-- Normal engine -- IR_emission_coeff = 1 is Su-27 without afterburner. It is reference. was /25
		IR_emission_coeff_ab		=	0.3,		-- With afterburner
		tanker_type					=	1,		--F14=2/S33=4/M29=0/S27=0/F15=1/F16=1/To=0/F18=2/A10A=1/M29K=4/M2000=2/F4=0/F5=0/
		wing_span					=	13.05,	--XX   wing spain in m 13.05 19.54 
		wing_type 					= 	0,		-- 0=FIXED_WING/ 1=VARIABLE_GEOMETRY/ 2=FOLDED_WING/ 3=ARIABLE_GEOMETRY_FOLDED
		length						=	19.1,	--XX
		height						=	4.88,	--XX
		crew_size					=	1, 		--XX
		engines_count				=	2, 		--XX
		wing_tip_pos 				= 	{-4.366,	0.45,	6.357},-- wingtip coords for visual effects
		
		EPLRS 					    = true,--can you be seen on the A-10C TAD Page?
		TACAN_AA					= true,--I think this will not work for a client slot but AI might add a TACAN for the unit.
		brakeshute_name				= 0,
		is_tanker					= false,
		air_refuel_receptacle_pos 	= {8.319, 0.803, 1.148},
		sound_name	=	"aircraft/F-22A/Sounds",

		engines_nozzles = 
		{
			[1] = 
			{
				pos = 	{-6.901,	0.000,	-1.45},
				elevation	=	0,          -- AFB cone elevation  
				diameter	=	1.3, --1.0,          --1.072 AFB cone diameter
				exhaust_length_ab	=	12.00, --8.629 lenght in m
				exhaust_length_ab_K	=	1,  --0.76 AB animation
				smokiness_level     = 	0.01,
				afterburner_circles_count = 8,
				afterburner_circles_pos = {0.2, 0.8},
				afterburner_circles_scale = 1.3,
				afterburner_effect_texture = "F22_burner",
			},
			[2] = 
			{
				pos = 	{-6.901,	0.000,	1.45},---6.701,	-0.215,	1.524  Tribwerke
				elevation	=	0,--0
				diameter	=	1.3, --1.0,--1.072
				exhaust_length_ab	=	12.00,--8.629
				exhaust_length_ab_K	=	1,--0.76
				smokiness_level     = 	0.01, 
				afterburner_circles_count = 8,
				afterburner_circles_pos = {0.2, 0.8},
				afterburner_circles_scale = 1.3,
				afterburner_effect_texture = "F22_burner",
			},
		},
		
		crew_members = 
		{
			[1] = 
			{
				ejection_seat_name	=	17,--17=FA-18 58=F-15
				drop_canopy_name	=	"F-22A_Canopy";  --need to update this .EDM file for it to work again.
				pos = 	{6.89,	1.34,	0},
			},
		},
	
		fires_pos = 
		{
			[1] = 	{ 0.931,	0.811,	 0}, -- Body center ?
			[2] = 	{-0.132,		0.390, 	 2.576}, --Left wing fire? {-2.0,		0.8, 	 3.4},
			[3] = 	{-0.132,		0.390,	-2.576}, --Right wing fire?
			[4] = 	{-0.82,	    0.265,	 2.774},
			[5] = 	{-0.82,	    0.265,	-2.774},
			[6] = 	{-0.82,	    0.255,	 4.274},
			[7] = 	{-0.82,	    0.255,	-4.274},
			[8] = 	{-4.593,	   0.242,	 0.639}, --engine fire L
			[9] = 	{-4.593,	   0.242,	-0.639}, --engine fire R
			[10] = 	{-0.515,	0.807,	 0.7},
			[11] = 	{-0.515,	0.807,	-0.7},
		},
	
		chaff_flare_dispenser = 
		{
			[1] = 
			{
				dir = 	{-1,	-1,	1},
				pos = 	{0.548,	-0.400,	1.445}, --	{0.548,	-0.396,	1.445}, --{-1.453,	-0.206,	1.467},
			}, 
			[2] = 
			{
				dir = 	{-1,	-1,	-1},
				pos = 	{0.548,	-0.400,	-1.445}, --{-3.776,	-2.0,	0.422},
			}, 
		}, 

		passivCounterm = {
			CMDS_Edit = true,
			SingleChargeTotal = 240,
			-- RR-170
			chaff = {default = 120, increment = 1, chargeSz = 1},
			-- MJU-7
			flare = {default = 120, increment = 2, chargeSz = 2}
        },
	
        CanopyGeometry 	= {
            azimuth 	= {-145.0, 145.0},-- pilot view horizontal (AI)
            elevation 	= {-50.0, 90.0}-- pilot view vertical (AI)
        },

		Sensors 		= {
		RADAR 			= "AN/APG-63",-- AI/DCS detection only; the player radar is the mod's own AESA
		-- No built-in IRST or optics: the IRST comes only with the {F22_IRST} pod (IRST Pod.lua).
		RWR			= "Abstract RWR"-- AI only; the player RWR is the mod's own
		},
		Countermeasures = {
			-- Stands in for electronic attack through the radar array (the aircraft
			-- has no separate jammer). The value must be a jammer name the game
			-- knows; it gives AI and the host jammer effect something to use.
			ECM 			= "AN/ALQ-135"-- AI only; DCS core ECM entry
		},

	AddPropAircraft = {
        { id = "F22_MISSION_CARTRIDGE", control = 'spinbox', label = _('PP mission cartridge (0 = none)'),
          defValue = 0, min = 0, max = 99, step = 1, playerOnly = true },
        { id = "F22_PP_ROUTE_POINT", control = 'spinbox', label = _('Preload PP1 from ground at route point (0 = none)'),
          defValue = 0, min = 0, max = 256, step = 1, playerOnly = true },
		{ id = "F22_COM1_KHZ", control = 'spinbox', label = _('COM1 startup frequency (kHz, 0 = default)'),
		  defValue = 0, min = 0, max = 399975, step = 25, playerOnly = true },
		{ id = "F22_COM2_KHZ", control = 'spinbox', label = _('COM2 startup frequency (kHz, 0 = default)'),
		  defValue = 0, min = 0, max = 399975, step = 25, playerOnly = true },
		{ id = "F22_COM3_KHZ", control = 'spinbox', label = _('COM3 startup frequency (kHz, 0 = default)'),
		  defValue = 0, min = 0, max = 399975, step = 25, playerOnly = true },
		{ id = "F22_ILS_KHZ", control = 'spinbox', label = _('ILS startup frequency (kHz, 0 = default)'),
		  defValue = 0, min = 0, max = 111950, step = 50, playerOnly = true },
		{ id = "F22_TCN_CHANNEL", control = 'spinbox', label = _('TACAN startup channel'),
		  defValue = 1, min = 1, max = 126, playerOnly = true },
		{ id = "F22_TCN_BAND", control = 'comboList', label = _('TACAN startup band'),
		  defValue = 0, values = {{id = 0, dispName = _('X')}, {id = 1, dispName = _('Y')}}, playerOnly = true },
		{ id = "F22_TCN_MODE", control = 'comboList', label = _('TACAN startup mode'), defValue = 2,
		  values = {{id = 0, dispName = _('OFF')}, {id = 1, dispName = _('REC')}, {id = 2, dispName = _('T/R')},
		            {id = 3, dispName = _('A/A REC')}, {id = 4, dispName = _('A/A T/R')}}, playerOnly = true },
			{id = "BAY_DOOR_OPTION", control = 'checkbox', label = _('Close WeaponBay on Cold Start'), defValue = false},
	},

	Failures = {
		-- Source-limited engine failure profile; selected by the mission author.
		{ id = 'f22_left_starter', label = _('F-22: Left starter'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_starter', label = _('F-22: Right starter'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_ignition', label = _('F-22: Left ignition / no light-off'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_ignition', label = _('F-22: Right ignition / no light-off'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_hung_start', label = _('F-22: Left hung start'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_hung_start', label = _('F-22: Right hung start'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_hot_start', label = _('F-22: Left hot start'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_hot_start', label = _('F-22: Right hot start'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_control_degraded', label = _('F-22: Left engine control degraded'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_control_degraded', label = _('F-22: Right engine control degraded'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_control_failed', label = _('F-22: Left engine control unavailable'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_control_failed', label = _('F-22: Right engine control unavailable'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_augmentation', label = _('F-22: Left augmentation unavailable'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_augmentation', label = _('F-22: Right augmentation unavailable'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		-- Owned EFM planned faults; disabled until selected by the mission author.
		{ id = 'f22_battery', label = _('F-22: Battery'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_generator', label = _('F-22: Left generator'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_generator', label = _('F-22: Right generator'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_apu', label = _('F-22: APU'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_hydraulics', label = _('F-22: Left hydraulic circuit leak'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_hydraulics', label = _('F-22: Right hydraulic circuit leak'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_feed', label = _('F-22: Left engine fuel feed'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_feed', label = _('F-22: Right engine fuel feed'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_fuel_transfer', label = _('F-22: Fuel transfer'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_air_data', label = _('F-22: Air data invalid'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_ecs', label = _('F-22: Environmental control'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_cooling', label = _('F-22: Equipment cooling'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_oxygen', label = _('F-22: Oxygen generation'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_hyd_pump_1', label = _('F-22: Left hydraulic pump 1'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_hyd_pump_2', label = _('F-22: Left hydraulic pump 2'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_hyd_pump_1', label = _('F-22: Right hydraulic pump 1'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_hyd_pump_2', label = _('F-22: Right hydraulic pump 2'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_left_engine_fire', label = _('F-22: Left engine fire'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
		{ id = 'f22_right_engine_fire', label = _('F-22: Right engine fire'), enable = false, hh = 0, mm = 0, mmint = 1, prob = 100 },
	},
	-- Mission Editor flight frequency only. The cockpit COM radios accept
	-- 118-151.975 and 225-399.975 MHz (Cockpit/Scripts/Systems/CNI_Preload.lua);
	-- UHF startup frequencies are set with the F22_COM*_KHZ properties above.
	HumanRadio = {
		frequency 		= 127.5,
		editable 		= true,
		minFrequency	= 118.000,
		maxFrequency 	= 151.975,
		modulation 		= MODULATION_AM
	},

	net_animation = {
					 600,--center weapons bay
					 601,--left weapons bay
					 602,--right weapons bay
					 603,--LEF
					 604,--Taxi Lights
					 605,--Landing Lights
					 606,--Form Light
					 607,--Nav White
					 608,--AntiCol
					 609,--AAR Light
					 610,--engine right clamshell
					 611,--engine left clamshell
					 612,--Nav Lights
					 613,--Nav Lights
					 614,--Canon Door
					 615,--Canon Spin
					 616,--GPU Cart Vis
					 617,--GPU Movement
					 618,--GPU Beacon
					 619,--Canopy Cycle
					 620,--Garfield Window Cling
					 621,--Visor Color
					 622,--TVN Right
					 623,--TVN Left
					},

	Guns = {gun_mount("M_61", { count = 480 },{muzzle_pos = {0.50000, 0.500000, -0.000000}})},   -- M_61: DCS core M61A2 gun mount

	pylons_enumeration = {1, 11, 10, 2, 3, 9, 4, 5, 7, 8, 6},
	
	Pylons = {

        pylon(1, 0, 1.342000, 0.183859, -3.17000, --Left Side Bay
            {
				use_full_connector_position = true,
            },
            {
			    { CLSID = "CATM-9M", attach_point_position = {0.01, 0.030, 0.0}, Cx_gain_empty = 0.0, Cx_gain_item = 0},			
				{ CLSID = "{5CE2FF2A-645A-4197-B48D-8720AC69394F}", attach_point_position = {-0.02, -0.043, 0.0}, Cx_gain_empty = 0.0, Cx_gain_item = 0}, --AIM9X
				{ CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}", attach_point_position = {-0.07, -0.038, 0.0}, Cx_gain_empty = 0.0, Cx_gain_item = 0}, --AIM9M		
				{ CLSID = "{AIM9X-BLKII}", attach_point_position = {0.14, 0.02, 0.0}, Cx_gain_empty = 0.0, Cx_gain_item = 0},
            }
        ),
        pylon(2, 0, -0.210, -0.9, -1.487,--Left Wing Pylon
            {
				use_full_connector_position = true,
				arg 	  		= 309,
				arg_increment = 1,
            },
            {
				{ CLSID = "<CLEAN>" },				
				{ CLSID = "{LDTP_FUEL_Tank}",arg_value = 1,attach_point_position = {1.36,  -0.220, 0.00}, Cx_gain_empty = 0.0, Cx_gain_item = 1.5},					
				{ CLSID = "{5CE2FF2A-645A-4197-B48D-8720AC69394F}",attach_point_position = {0.22, -0.11,  0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5}, --AIM9X
                { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}",attach_point_position = {0.22, -0.11,  0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5}, --AIM9M		
				{ CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}",attach_point_position = {0.1, -0.14, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5}, --AIM_120C
		        { CLSID = "{AIM-120C-7}",attach_point_position = {0.1, -0.14, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},	
				{ CLSID = "{AIM-120C-8}",attach_point_position = {0.1, -0.14, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
				{ CLSID = "{AIM-120D-3}",attach_point_position = {0.1, -0.14, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},			
				{ CLSID = "{LAU_115_2xAIM9X-II}"  ,attach_point_position = {-0.3, -0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
		        { CLSID = "{LAU_115_2xAIM-120C-7}" ,attach_point_position = {-0.7, -0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
				{ CLSID = "{LAU_115_2xAIM-120C-8}" ,attach_point_position = {-0.7, -0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
				{ CLSID = "{LAU_115_2xAIM-120D-3}" ,attach_point_position = {-0.7, -0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
				{ CLSID = "{LAU_115_2xAIM-260A}"   ,attach_point_position = {-0.75,-0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},				
            }
        ),
        pylon(3, 1, 1.2, -0.1, -2.95,--Weapons Bay Left 1
            {
				use_full_connector_position = true,
            },
            {
				{ CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}", attach_point_position = {0.18, -0.10, -0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}}, --AIM_120C
			    { CLSID = "{AIM-120C-7}", attach_point_position = {0.18, -0.10, -0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
			      forbidden = {
			    { station = 4, loadout = {"{MAKO_A2G_C}"}}}},
				{ CLSID = "{AIM-120C-8}", attach_point_position = {0.18, -0.10, -0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},
				{ CLSID = "{AIM-120D-3}", attach_point_position = {0.18, -0.10, -0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},
				{ CLSID = "{AIM-260A}"  , attach_point_position = {0.22, -0.11, -0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},
            }
        ),
        pylon(4, 1, 2.649, -0.48, -0.37,--Weapons Bay Left 2
            {
				use_full_connector_position = true,
				arg 	  		= 311,
				arg_increment = 1,
            },
            {	
				{ CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}", attach_point_position = {0.18, -0.11, -0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 5, loadout = {"{GBU_32_V_2B}"}},
				{ station = 5, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 5, loadout = {"{GBU32_JDAM}"}}}}, --AIM_120C
			    { CLSID = "{AIM-120C-7}", attach_point_position = {0.18, -0.11, -0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
			      forbidden = {
			    { station = 5, loadout = {"{GBU_32_V_2B}"}},
			    { station = 5, loadout = {"{F22_BRU61_4X_GBU39}"}},
			    { station = 5, loadout = {"{GBU32_JDAM}"}}}},
				{ CLSID = "{AIM-120C-8}", attach_point_position = {0.18, -0.11, -0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 5, loadout = {"{GBU_32_V_2B}"}},
				{ station = 5, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 5, loadout = {"{GBU32_JDAM}"}}}},
				{ CLSID = "{AIM-120D-3}", attach_point_position = {0.18, -0.11, -0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 5, loadout = {"{GBU_32_V_2B}"}},
				{ station = 5, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 5, loadout = {"{GBU32_JDAM}"}}}},
                { CLSID = "{AIM-260A}"  , attach_point_position = {0.22, -0.11, -0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
                  forbidden = {
                { station = 5, loadout = {"{GBU_32_V_2B}"}},
                { station = 5, loadout = {"{F22_BRU61_4X_GBU39}"}},
                { station = 5, loadout = {"{GBU32_JDAM}"}}}},
                { CLSID = "{MAKO_A2G_C}", attach_point_position = {-0.03,-0.08, -0.20}, Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0,
                  forbidden = {
				{ station = 5, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}},
				{ station = 5, loadout = {"{AIM-120C-7}"}},
				{ station = 5, loadout = {"{AIM-120C-8}"}},
				{ station = 5, loadout = {"{AIM-120D-3}"}},
				{ station = 5, loadout = {"{AIM-260A}"}},
				{ station = 5, loadout = {"{GBU_32_V_2B}"}},
				{ station = 5, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 5, loadout = {"{GBU32_JDAM}"}},
				{ station = 3, loadout = {"{AIM-260A}"}},		
                { station = 3, loadout = {"{AIM-120D-3}"}},	
				{ station = 3, loadout = {"{AIM-120C-8}"}},
				{ station = 3, loadout = {"{AIM-120C-7}"}},
				{ station = 3, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}}}},				
            }
        ),
        pylon(5, 1, -2.083, -0.30, -0.37,--Weapons Bay Left 3
            {
				use_full_connector_position = true,
				arg 	  		= 312,
				arg_increment = 1,
            },
            {
				{ CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}",	Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = { --AIM_120C
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},				
			    { CLSID = "{AIM-120C-7}", Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = {
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},					
				{ CLSID = "{AIM-120C-8}", Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = {
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},					
				{ CLSID = "{AIM-120D-3}", Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = {	
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},				
				{ CLSID = "{AIM-260A}"  , attach_point_position = {0.22, -0.11,  0.00}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},
 				{ CLSID = "{MAKO_A2G_C}", attach_point_position = {0.03, -0.08, -0.05}, Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0},	
                -- Experimental host-native DCS guided-bomb option, NOT verified
                -- in DCS; released through the mod's own A/G delivery (NativeAGWeapons).
                { CLSID = "{GBU_32_V_2B}", attach_point_position = {0.12, -0.10, -0.13},
                  Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0,
                  forbidden = {
                      { station = 4, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}},
                      { station = 4, loadout = {"{AIM-120C-7}"}},
                      { station = 4, loadout = {"{AIM-120C-8}"}},
                      { station = 4, loadout = {"{AIM-120D-3}"}},
                      { station = 4, loadout = {"{AIM-260A}"}},
                      { station = 4, loadout = {"{MAKO_A2G_C}"}}
                  } },
                -- Explicit model-space carriage translation; see flight/SDB_GEOMETRY.md.
                { CLSID = "{F22_BRU61_4X_GBU39}", connector = "Pylon5",
                  attach_point_position = {-0.012, 0.060, -0.100},
                  Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0,
                  forbidden = {
                      { station = 4, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}},
                      { station = 4, loadout = {"{AIM-120C-7}"}},
                      { station = 4, loadout = {"{AIM-120C-8}"}},
                      { station = 4, loadout = {"{AIM-120D-3}"}},
                      { station = 4, loadout = {"{AIM-260A}"}},
                      { station = 4, loadout = {"{MAKO_A2G_C}"}}
                  } },
				{ CLSID = "{GBU32_JDAM}", attach_point_position = {0.12, -0.10, -0.13}, Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = {	
				{ station = 4, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}},	
				{ station = 4, loadout = {"{AIM-120C-7}"}},	
				{ station = 4, loadout = {"{AIM-120C-8}"}},		
				{ station = 4, loadout = {"{AIM-120D-3}"}},	
				{ station = 4, loadout = {"{AIM-260A}"}},
				{ station = 4, loadout = {"{MAKO_A2G_C}"}}}},				
            }
        ),
        pylon(6, 1, 1.6, -0.31, 0,
            {
				-- Station 6 has no connector of its own: it rides on the left-bay
				-- "Pylon4" connector, so every attach_point_position below is an offset
				-- from Pylon4. Moving or animating Pylon4 in the EDM moves these stores.
				use_full_connector_position = true,
                connector = "Pylon4"
            },
            {
				{ CLSID = "<CLEAN>" },					
				{ CLSID = "{INV-SMOKE-RED}", 	attach_point_position = {-7.0, 0.75, 0.575}},	--red
				{ CLSID = "{INV-SMOKE-GREEN}", 	attach_point_position = {-7.0, 0.75, 0.575}},	--green
				{ CLSID = "{INV-SMOKE-BLUE}", 	attach_point_position = {-7.0, 0.75, 0.575}},	--blue
				{ CLSID = "{INV-SMOKE-WHITE}", 	attach_point_position = {-7.0, 0.75, 0.575}},	--white
				{ CLSID = "{INV-SMOKE-YELLOW}", attach_point_position = {-7.0, 0.75, 0.575}},	--yellow
				{ CLSID = "{INV-SMOKE-ORANGE}",	attach_point_position = {-7.0, 0.75, 0.575}},	--orange
                { CLSID = "{F22_IRST}",arg_value = 1, attach_point_position = {-2.81,  0.349, 4.95}, Cx_gain_empty = 0.0, Cx_gain_item = 1.0},
            }
        ),
        pylon(7, 1, -2.083, -0.30, 0.37,--Weapons Bay Right 3
            {
				use_full_connector_position = true,
				arg 	  		= 312,
				arg_increment = 1,
            },
            {
				{ CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}",	Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = { --AIM_120C
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},					
			    { CLSID = "{AIM-120C-7}", Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = {
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},					
				{ CLSID = "{AIM-120C-8}", Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = {
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},					
				{ CLSID = "{AIM-120D-3}", Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = {	
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},					
				{ CLSID = "{AIM-260A}"  , attach_point_position = {0.22, -0.11, 0.00}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},				
                { CLSID = "{MAKO_A2G_C}", attach_point_position = {0.03, -0.08, 0.05}, Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0},					
                -- Experimental host-native DCS guided-bomb option, NOT verified
                -- in DCS; released through the mod's own A/G delivery (NativeAGWeapons).
                { CLSID = "{GBU_32_V_2B}", attach_point_position = {0.12, -0.10, 0.13},
                  Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0,
                  forbidden = {
                      { station = 8, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}},
                      { station = 8, loadout = {"{AIM-120C-7}"}},
                      { station = 8, loadout = {"{AIM-120C-8}"}},
                      { station = 8, loadout = {"{AIM-120D-3}"}},
                      { station = 8, loadout = {"{AIM-260A}"}},
                      { station = 8, loadout = {"{MAKO_A2G_C}"}}
                  } },
                -- Internal carrier mount meets the bay support structure.
                { CLSID = "{F22_BRU61_4X_GBU39}", connector = "Pylon7",
                  attach_point_position = {-0.012, 0.060, 0.100},
                  Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0,
                  forbidden = {
                      { station = 8, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}},
                      { station = 8, loadout = {"{AIM-120C-7}"}},
                      { station = 8, loadout = {"{AIM-120C-8}"}},
                      { station = 8, loadout = {"{AIM-120D-3}"}},
                      { station = 8, loadout = {"{AIM-260A}"}},
                      { station = 8, loadout = {"{MAKO_A2G_C}"}}
                  } },
				{ CLSID = "{GBU32_JDAM}", attach_point_position = {0.12, -0.10, 0.13}, Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0,  forbidden = {		
				{ station = 8, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}},	
				{ station = 8, loadout = {"{AIM-120C-7}"}},	
				{ station = 8, loadout = {"{AIM-120C-8}"}},		
				{ station = 8, loadout = {"{AIM-120D-3}"}},					
				{ station = 8, loadout = {"{AIM-260A}"}},
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},					
            }
        ),
        pylon(8, 1, 2.649, -0.48, 0.37,--Weapons Bay Right 2
            {
				use_full_connector_position = true,
				arg 	  		= 311,
				arg_increment = 1,
            },
            {
				{ CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}", attach_point_position = {0.18, -0.11, 0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 7, loadout = {"{GBU_32_V_2B}"}},
				{ station = 7, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 7, loadout = {"{GBU32_JDAM}"}}}}, --AIM_120C
			    { CLSID = "{AIM-120C-7}", attach_point_position = {0.18, -0.11,  0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
			      forbidden = {
			    { station = 7, loadout = {"{GBU_32_V_2B}"}},
			    { station = 7, loadout = {"{F22_BRU61_4X_GBU39}"}},
			    { station = 7, loadout = {"{GBU32_JDAM}"}}}},
				{ CLSID = "{AIM-120C-8}", attach_point_position = {0.18, -0.11,  0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 7, loadout = {"{GBU_32_V_2B}"}},
				{ station = 7, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 7, loadout = {"{GBU32_JDAM}"}}}},
				{ CLSID = "{AIM-120D-3}", attach_point_position = {0.18, -0.11,  0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 7, loadout = {"{GBU_32_V_2B}"}},
				{ station = 7, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 7, loadout = {"{GBU32_JDAM}"}}}},
				{ CLSID = "{AIM-260A}"  , attach_point_position = {0.22, -0.11,  0.09}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 7, loadout = {"{GBU_32_V_2B}"}},
				{ station = 7, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 7, loadout = {"{GBU32_JDAM}"}}}},
				{ CLSID = "{MAKO_A2G_C}", attach_point_position = {-0.03,-0.08,  0.20}, Type = 1, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 7, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}},
				{ station = 7, loadout = {"{AIM-120C-7}"}},
				{ station = 7, loadout = {"{AIM-120C-8}"}},
				{ station = 7, loadout = {"{AIM-120D-3}"}},
				{ station = 7, loadout = {"{AIM-260A}"}},
				{ station = 7, loadout = {"{GBU_32_V_2B}"}},
				{ station = 7, loadout = {"{F22_BRU61_4X_GBU39}"}},
				{ station = 7, loadout = {"{GBU32_JDAM}"}},
				{ station = 9, loadout = {"{AIM-260A}"}},		
                { station = 9, loadout = {"{AIM-120D-3}"}},	
				{ station = 9, loadout = {"{AIM-120C-8}"}},
				{ station = 9, loadout = {"{AIM-120C-7}"}},
				{ station = 9, loadout = {"{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"}}}},					
            }
        ),
		pylon(9, 1, 1.2, -0.1, 2.95,--Weapons Bay Right 1
            {
				use_full_connector_position = true,
            },
            {
			
				{ CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}", attach_point_position = {0.18, -0.10, 0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}}, --AIM_120C
			    { CLSID = "{AIM-120C-7}", attach_point_position = {0.18, -0.10, 0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
			      forbidden = {
			    { station = 8, loadout = {"{MAKO_A2G_C}"}}}},
				{ CLSID = "{AIM-120C-8}", attach_point_position = {0.18, -0.10, 0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},
				{ CLSID = "{AIM-120D-3}", attach_point_position = {0.18, -0.10, 0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},
				{ CLSID = "{AIM-260A}"  , attach_point_position = {0.22, -0.11, 0.1}, Cx_gain_empty = 0.0, Cx_gain_item = 0,
				  forbidden = {
				{ station = 8, loadout = {"{MAKO_A2G_C}"}}}},
            }
        ),
		pylon(10, 0, -0.210, -0.9, 1.487,--Right Wing Pylon
            {
				use_full_connector_position = true,
				arg 	  		= 317,
				arg_increment = 1,
            },
            {
				{ CLSID = "<CLEAN>" },				
				{ CLSID = "{LDTP_FUEL_Tank}",arg_value = 1,attach_point_position = {1.36,  -0.227, 0.00}, Cx_gain_empty = 0.0, Cx_gain_item = 1.5},				
				{ CLSID = "{5CE2FF2A-645A-4197-B48D-8720AC69394F}",attach_point_position = {0.22, -0.11,  0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5}, --AIM9X
                { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}",attach_point_position = {0.22, -0.11,  0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5}, --AIM9M			
				{ CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}",attach_point_position = {0.1,  -0.14,  0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5}, --AIM_120C
		        { CLSID = "{AIM-120C-7}",attach_point_position = {0.1, -0.14, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},		
				{ CLSID = "{AIM-120C-8}",attach_point_position = {0.1, -0.14, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
				{ CLSID = "{AIM-120D-3}",attach_point_position = {0.1, -0.14, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},					
				{ CLSID = "{LAU_115_2xAIM9X-II}"  ,attach_point_position = {-0.3, -0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
		        { CLSID = "{LAU_115_2xAIM-120C-7}",attach_point_position = {-0.7, -0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
				{ CLSID = "{LAU_115_2xAIM-120C-8}",attach_point_position = {-0.7, -0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
				{ CLSID = "{LAU_115_2xAIM-120D-3}",attach_point_position = {-0.7, -0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},
				{ CLSID = "{LAU_115_2xAIM-260A}"  ,attach_point_position = {-0.75,-0.16, 0.0}, arg_increment = 0.7, Cx_gain_empty = 0.0, Cx_gain_item = 2.5},					
            }
        ),
		pylon(11, 0, 1.342000, 0.183859, 3.17000,--Right Side Bay
            {
				use_full_connector_position = true,
            },
            {
                { CLSID = "CATM-9M", attach_point_position = {0.01, 0.020, 0.0}, Cx_gain_empty = 0.0, Cx_gain_item = 0},							
				{ CLSID = "{5CE2FF2A-645A-4197-B48D-8720AC69394F}", attach_point_position = {-0.02, -0.047, 0.0}, Cx_gain_empty = 0.0, Cx_gain_item = 0}, --AIM9X
				{ CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}", attach_point_position = {-0.07, -0.043, 0.0}, Cx_gain_empty = 0.0, Cx_gain_item = 0}, --AIM9M		
				{ CLSID = "{AIM9X-BLKII}", attach_point_position = {0.14, 0.01, 0.0}, Cx_gain_empty = 0.0, Cx_gain_item = 0},				
            }
        ),	
},

	Tasks = {
        aircraft_task(CAP),
     	aircraft_task(Escort),
      	aircraft_task(FighterSweep),
		aircraft_task(Intercept),
		aircraft_task(Reconnaissance),
		aircraft_task(GroundAttack),
    },	
	DefaultTask = aircraft_task(CAP),

		-- Generated from our player EFM. DCS owns AI integration and throttle control.
	SFM_Data = dofile(current_mod_path .. "/FM/AI_SFM.lua"),

-- index meaning see in  Scripts\Aircrafts\_Common\Damage.lua
	Damage = {
		-- NOSE, COCKPIT & AVIONICS
		[0]  = {critical_damage = 5, args = {146}}, 								--[[damage_cells["NOSE_CENTER"] = 0]]
		[1]  = {critical_damage = 3, args = {296}}, 								--[[damage_cells["NOSE_LEFT_SIDE"] = 1]]
		[2]  = {critical_damage = 3, args = {297}}, 								--[[damage_cells["NOSE_RIGHT_SIDE"] = 2]]
		[3]  = {critical_damage = 8, args = {65}},  								--[[damage_cells["COCKPIT"] = 3]]
		[4]  = {critical_damage = 2, args = {298}}, 								--[[damage_cells["CABIN_LEFT_SIDE"] = 4]]
		[5]  = {critical_damage = 2, args = {301}}, 								--[[damage_cells["CABIN_RIGHT_SIDE"] = 5]]
-- extras

		
		[12] = {critical_damage = 1, args = {161}},
		[37] = {critical_damage = 2, args = {228}},
		[38] = {critical_damage = 2, args = {218}},
		[40] = {critical_damage = 2, args = {241}, deps_cells = {54}},
		
		[54] = {critical_damage = 2, args = {247}},
		[59] = {critical_damage = 3, args = {148}},
-----		
		
		-- CONTROL SURFACES
		[53] = {critical_damage = 2, args = {248}},	
		[25] = {critical_damage = 2, args = {226}},	
		[51] = {critical_damage = 2, args = {240}},	
		[52] = {critical_damage = 2, args = {238}},	
		[26] = {critical_damage = 2, args = {216}},
		-- Cells 19-22, 33, 34, 41, 55 and 58 (AIR_BRAKE_L/R, WING_*_PART_OUT/IN,
		-- FIN_L_CENTER, TAIL, TAIL_BOTTOM) are not in the F-22A.EDM collision shell;
		-- defining them made DCS log "No cell for property records ... Corrupt
		-- damage model" (dcs.log 2026-12-09), so they are not declared.

		-- ENGINE & FUEL TANKS
		[11] = {critical_damage = 1, args = {167}},	

		-- FUSELAGE & WINGS
		[39] = {critical_damage = 2, args = {244}, deps_cells = {53}},
		
		[43] = {critical_damage = 2, args = {243}, deps_cells = {39, 53}},		--[43] = {critical_damage = 10, args = {246}, deps_cells = {41,88}},	
		[44] = {critical_damage = 2, args = {242}, deps_cells = {40, 54}},		--note
		
		[23] = {critical_damage = 5, args = {223}},				
		[29] = {critical_damage = 5, args = {224}, deps_cells = {23, 25}},	    
		[35] = {critical_damage = 6, args = {225}, deps_cells = {23, 29, 25, 37}},	
		[36] = {critical_damage = 6, args = {215}, deps_cells = {24, 30, 26, 38}},	
		[30] = {critical_damage = 5, args = {214}, deps_cells = {24, 26}},	    
		[24] = {critical_damage = 5, args = {213}},				
		[9]  = {critical_damage = 3, args = {154}}, 								
		[82] = {critical_damage = 2, args = {152}},								
		[10] = {critical_damage = 3, args = {153}},
		[56] = {critical_damage = 2, args = {158}},
		[57] = {critical_damage = 2, args = {157}},

		-- LANDING GEAR
		[8]  = {critical_damage = 3, args = {265}},	
		[15] = {critical_damage = 2, args = {267}}, 	
		[16] = {critical_damage = 2, args = {266}},	
		[83] = {critical_damage = 2, args = {134}},						
		[84] = {critical_damage = 2, args = {136}},						
		[85] = {critical_damage = 2, args = {135}},						

		-- WEAPONS
		[7]  = {critical_damage = 2, args = {249}},

		-- The collision shell's "Line_MAIN" segment is the main fuselage line
		-- (same alias as Scripts/Aircrafts/_Common/Damage.lua); without it DCS logs
		-- "No property record for segment Line_MAIN".
		cell_indices = {
			["Line_MAIN"] = 10,
		},
	},


	DamageParts = 
	{  
		[1] = "F-22A-oblomok-wing-r", -- wing R
		[2] = "F-22A-oblomok-wing-l", -- wing L
		[3] = "F-22A-oblomok-noise", -- nose
		[4] = "F-22A-oblomok-tail-r", -- tail R
		[5] = "F-22A-oblomok-tail-l", -- tail L
	},

	lights_data = {
	typename = "collection",lights = {	
					[1] = { typename = "collection", lights = {{typename="argumentlight", argument=608}}},
					[2] = { typename = "collection", lights = {{typename="argumentlight", argument=605}}},
					[3] = { typename = "collection", lights = {
                        {typename="argumentlight", argument=607},
                        {typename="argumentlight", argument=612},
                        {typename="argumentlight", argument=613}}},
					[4] = { typename = "collection", lights = {{typename="argumentlight", argument=606}}},
                    [6] = { typename = "collection", lights = {{typename="argumentlight", argument=604}}},

									}
					},
}

add_aircraft(F_22A)
