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



CP1251_toUTF8 =
{
	[128]=	1026,
	[129]=	1027,
	[130]=	8218,
	[131]=	1107,
	[132]=	8222,
	[133]=	8214,
	[134]=	8224,
	[135]=	8225,
	[136]=	8364,
	[137]=	8240,
	[138]=	1033,
	[139]=	8249,
	[140]=	1034,
	[141]=	1036,
	[142]=	1035,
	[143]=	1039,
	[144]=	1106,
	[145]=	8216,
	[146]=	8217,
	[147]=	8220,
	[148]=	8221,
	[149]=	8226,
	[150]=	8211,
	[151]=	8212,
	[152]=	8481,
	[153]=	8482,
	[154]=	1113,
	[155]=	8250,
	[156]=	1114,
	[157]=	1116,
	[158]=	1115,
	[159]=	1119,
	[160]=	160	,
	[161]=	1038,
	[162]=	1118,
	[163]=	1032,
	[164]=	164	,
	[165]=	1168,
	[166]=	166	,
	[167]=	167	,
	[168]=	1025,
	[169]=	169	,
	[170]=	1028,
	[171]=	171	,
	[172]=	172	,
	[173]=	173	,
	[174]=	174	,
	[175]=	1031,
	[176]=	176	,
	[177]=	177	,
	[178]=	1030,
	[179]=	1110,
	[180]=	1169,
	[181]=	181	,
	[182]=	182	,
	[183]=	183	,
	[184]=	1105,
	[185]=	8470,
	[186]=	1108,
	[187]=	187	,
	[188]=	1112,
	[189]=	1029,
	[190]=	1109,
	[191]=	1111,
	-- ugly hack  
	[219]=	1102,
	[241]=	1103
}

local IndicationTexturesPath = LockOn_Options.script_path.."IndicationTextures/"
WHITE 		= {255,255,255,255}
RED 		= {255,0,0,255}
BLUE 		= {0,0,255,255}
GREEN 		= {0,255,0,255}
YELLOW 		= {255,255,0,255}
ORANGE      = {255, 102, 0, 255}--RGBA
TEAL 		= {0,255,255,255}
fontdescription = {}

local F22_PFD = 
{
    texture = IndicationTexturesPath.."FONT_PFD.dds",
    size = {8, 8},
    resolution = {2048, 2048},
    default = {141, 256},
    chars =
    {
        [1]   = {32, 141, 256}, -- [space]
        [2]   = {42, 141, 256}, -- *
        [3]   = {43, 141, 256}, -- +
        [4]   = {45, 141, 256}, -- -
        [5]   = {46, 141, 256}, -- .
        [6]   = {47, 141, 256}, -- /
        [7]   = {48, 141, 256}, -- 0
        [8]   = {49, 141, 256}, -- 1
        [9]   = {50, 141, 256}, -- 2
        [10]  = {51, 141, 256}, -- 3
        [11]  = {52, 141, 256}, -- 4
        [12]  = {53, 141, 256}, -- 5
        [13]  = {54, 141, 256}, -- 6
        [14]  = {55, 141, 256}, -- 7
        [15]  = {56, 141, 256}, -- 8
        [16]  = {57, 141, 256}, -- 9
        [17]  = {58, 141, 256}, -- :
        [18]  = {65, 141, 256}, -- A
        [19]  = {66, 141, 256}, -- B
        [20]  = {67, 141, 256}, -- C
        [21]  = {68, 141, 256}, -- D
        [22]  = {69, 141, 256}, -- E
        [23]  = {70, 141, 256}, -- F
        [24]  = {71, 141, 256}, -- G
        [25]  = {72, 141, 256}, -- H
        [26]  = {73, 141, 256}, -- I
        [27]  = {74, 141, 256}, -- J
        [28]  = {75, 141, 256}, -- K
        [29]  = {76, 141, 256}, -- L
        [30]  = {77, 141, 256}, -- M
        [31]  = {78, 141, 256}, -- N
        [32]  = {79, 141, 256}, -- O
        [33]  = {80, 141, 256}, -- P
        [34]  = {81, 141, 256}, -- Q
        [35]  = {82, 141, 256}, -- R
        [36]  = {83, 141, 256}, -- S
        [37]  = {84, 141, 256}, -- T
        [38]  = {85, 141, 256}, -- U
        [39]  = {86, 141, 256}, -- V
        [40]  = {87, 141, 256}, -- W
        [41]  = {88, 141, 256}, -- X
        [42]  = {89, 141, 256}, -- Y
        [43]  = {90, 141, 256}, -- Z
		[44]  = {37, 141, 256}, -- %
		[45]  = {100, 141, 256}, -- degree sign use "d" lowercase
    }
}



UFD_GRN  	= MakeFont(F22_PFD,GREEN,"UFD_FONT_GREEN")
UFD_FONT    = MakeFont(F22_PFD,WHITE,"UFD_FONT")
UFD_RED		= MakeFont(F22_PFD,RED,"UFD_FONT_RED")
UFD_YEL		= MakeFont(F22_PFD,YELLOW,"UFD_FONT_YELLOW")
UFD_TEAL	= MakeFont(F22_PFD,TEAL,"UFD_FONT_TEAL")
-- Radar display colours use our existing F-22 bitmap atlas, never the F/A-18 font.
UFD_RADAR_BLUE = MakeFont(F22_PFD,{113,188,240,255},"F22_RADAR_BLUE_FONT")
UFD_RADAR_MAGENTA = MakeFont(F22_PFD,{235,80,211,255},"F22_RADAR_MAGENTA_FONT")


