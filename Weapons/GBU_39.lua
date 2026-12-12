-- Adapted from Community JAS-39-C, commit 662166e106e82a0434445c41b7835ddbe092ca3d.
-- Upstream authors retain their rights; see tools/release/GRIPEN-SDB.md in the source checkout.
-- Local F-22 integration: unique IDs, GPS/INS type, consistent mass and rack empty weight.
-- 16.3 kg approximates the public 36 lb explosive fill, not total weapon mass.
-- Native flight/control coefficients and eject geometry are community estimates;
-- they are not authenticated F-22/SDB performance or host flight qualification.
local f22_sdb_bomb =
{
	category		= CAT_BOMBS,
	wsTypeOfWeapon	= {wsType_Weapon, wsType_Bomb, wsType_Bomb_Guided, WSTYPE_PLACEHOLDER},
	type			= 6,
    mass   			= 129.1,
    hMin   			= 300.0,
    hMax   			= 15000.0,
    Cx     			= 0.00074,
    VyHold 			= -100.0,
    Ag     			= -1.23,

	name			= "F22_GBU39",
	model			= "jas39_gbu-39",
	user_name		= _("GBU-39/B SDB GPS/INS"),
	scheme			= "bomb_jdam",
	class_name		= "wAmmunitionChangeableTrajectory",

	warhead = simple_warhead(16.3),
	warhead_air = simple_warhead(16.3),

	fm = {
		mass			= 129.1,
		caliber			= 0.274,
		cx_coeff		= {1, 0.45, 0.8, 0.15, 1.55},
		L				= 0.274/5,
		I				= 65.1,
		I_x				= 2.85,
		wind_time		= 0.0,
		wind_sigma		= 0.0,
		dCydA			= {0.04, 0.022},
		A				= 0.6,
		maxAoa			= math.rad(25),
		finsTau			= 0.1,
		fins_gain		= 100,
		ideal_fins 		= 1,
		Sw				= 0.059*5,
		Ma				= 6.3,
		Mw				= 3.0,
		Ma_x			= 9.5,
		Mw_x			= 3.5,
		model_roll 		= math.rad(-45),
        -- FM deployment controls used by AircraftWeaponPack. These request
        -- delayed deployment; bomb_jdam/Gripen visual linkage needs flight
        -- verification. Estimates, not recovered F-22 separation timings.
        wingsDeplDelay = 1.0,
        wingsDeplProcTime = 0.5,
    },

	seeker = {
		CEP 					= 5.0,
		coalition				= 2,
		coalition_rnd_coeff		= 5.0,
	},

	autopilot = {
		delay				= 1.5,
		op_time				= 9000,
		Tf					= 0.05,
		Knav				= 3.0,
		Kd					= 390.0,
		Ka					= 6.0,
		Tc					= 0.1,
		Kx					= 0.1,
		Krx					= 4.0,
		gload_limit			= 2.5,
		fins_limit			= math.rad(30),
		fins_limit_x		= math.rad(5),
		null_roll			= math.rad(-45),
		KD0					= 0.059 / 253,
		KDI					= 0.6 * 253 / 0.3,
		KLM					= 0.7 * 0.059 * 5 / 253,
	},

	shape_table_data =
	{
		{
			name     = "F22_GBU39",
			file     = "jas39_gbu-39",
			life     = 1,
			fire     = {0, 1},
			username = _("GBU39SDB"),
			index    = WSTYPE_PLACEHOLDER,
		},
	},

	targeting_data =
	{
		char_time				= 20.25,
	}
}

declare_weapon(f22_sdb_bomb)

declare_loadout({
	category 		= CAT_BOMBS,
	CLSID	 		= "{F22_BRU61_4X_GBU39}",
	wsTypeOfWeapon  = f22_sdb_bomb.wsTypeOfWeapon,
    -- DCS routes launch by the rack's category, independently of its contents.
    -- A missile container (4/4/32) sends these bombs to the missile launcher.
    attribute       = {wsType_Weapon, wsType_Bomb, wsType_Container, WSTYPE_PLACEHOLDER},
	Count 			= 4,
	Cx_pil			= f22_sdb_bomb.Cx,
	Picture			= "jas39_gbu39.png",
	displayName		= _('BRU-61/A - 4 x ' .. f22_sdb_bomb.user_name),
	Weight			= f22_sdb_bomb.mass * 4 + 145,
	ejectImpulse    = 140,
    ejectDirection   = {0, -1, 0},
	Elements = {
		-- Explicit inverse of the folded bomb's EDM AttachPoint below makes
		-- Position the carriage mount, independent of the animated pivot.
		-- Argument 2=1 folds the wings. The forward pair sits 30 mm lower
		-- to clear this airframe's forward bay structure; all eight bombs
		-- retain >=14 mm closed-door clearance in the offline mesh check.

		{
			ShapeName	=	"jas39_bru_61",
			IsAdapter = true,
		},

		{
			DrawArgs = {[1] = {1,1},[2] = {2,1},},
			Position	=	{-0.7,	-0.06,	-0.11}, --1
			attach_point_position = {-0.001100123, -0.22940309, 0.0006794},
			ShapeName	=	"jas39_gbu-39",
			Rotation = {0,0,0},
		},

		{
			DrawArgs = {[1] = {1,1},[2] = {2,1},},
			Position	=	{-0.7,	-0.06, 0.11}, --2
			attach_point_position = {-0.001100123, -0.22940309, 0.0006794},
			ShapeName	=	"jas39_gbu-39",
			Rotation = {0,0,0},
		},

		{
			DrawArgs = {[1] = {1,1},[2] = {2,1},},
			Position	=	{1.2,	-0.09, -0.11}, --3
			attach_point_position = {-0.001100123, -0.22940309, 0.0006794},
			ShapeName	=	"jas39_gbu-39",
			Rotation = {0,0,0},
		},

		{
			DrawArgs = {[1] = {1,1},[2] = {2,1},},
			Position	=	{1.2,	-0.09, 0.11}, --4
			attach_point_position = {-0.001100123, -0.22940309, 0.0006794},
			ShapeName	=	"jas39_gbu-39",
			Rotation = {0,0,0},
		},

	},

    Weight_Empty = 145,
    JettisonSubmunitionOnly = false,
})
