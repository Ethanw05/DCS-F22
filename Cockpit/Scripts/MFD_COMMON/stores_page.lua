-- GPL-3.0-or-later. F-22 bay synoptic with contextual store employment controls.
-- Layout evidence and deliberate adaptations: docs/resources/research/OVERHAUL_UI_HANDOFF.md.
return function(page_parameter,prefix,ui_parameter)
ui_parameter=ui_parameter or'F22_SMS_UI_PAGE'
local D=dofile(LockOn_Options.script_path..'MFD_COMMON/lcd.lua')(page_parameter,prefix)
local caps=dofile(LockOn_Options.script_path..'Systems/Store_Capabilities.lua')
local function text(v,x,y,p,c,s,g)return D.text(v,x,y,p,c,s,g)end
local function choice(v,x,y,p,code,c,s,g)return text(v,x,y,nil,c,s,D.choice(p,code,g))end
local strike=D.choice('F22_SMS_AA_CONTEXT',0)
local aa=D.choice('F22_SMS_AA_CONTEXT',1)
local aa_home=D.choice(ui_parameter,0,aa)
local class_keys=D.group(ui_parameter,-.1,1.1,strike)
local nongun=D.group('HUD_AG_SUBMODE',1.1,3.1,strike)
local normal=D.group(ui_parameter,-.1,1.1,nongun)
local home=D.choice(ui_parameter,0,nongun)
local program=D.choice(ui_parameter,1,nongun)
local gun=D.choice('HUD_AG_SUBMODE',1,class_keys)
local doors=D.choice(ui_parameter,2)
local mode=D.choice(ui_parameter,4,strike)
local coordinates=D.choice(ui_parameter,3,nongun)

-- Original front-view bays, not the separate FCS planform.
D.texture('bay_frame.dds',0,-.03,1.9)
for _,bay in ipairs({'L','C','R'})do
 D.texture('bay_'..bay..'.dds',0,-.03,1.9,D.group('BAY_'..bay..'_ARG',-.1,.01))
 D.texture('bay_'..bay..'_open.dds',0,-.03,1.9,D.group('BAY_'..bay..'_ARG',.01,1.1))
end
text('STORES',0,.81,nil,'blue',.0048)
choice('A/G',.32,.81,'HUD_MODE',7,'green',.004)
choice('NAV',.32,.81,'HUD_MODE',1,'blue',.004)
text('A/A',.32,.81,nil,'green',.004,aa)
choice('WPN UNAVAIL',0,-.80,'F22_WEAPON_SUPPORTED',0,'yellow',.0030,aa)
choice('MASTER SAFE',0,.70,'ARM_STATUS',0,'blue',.0033)
choice('MASTER ARM',0,.70,'ARM_STATUS',1,'green',.0033)
choice('GROUND SAFE',0,.70,'ARM_STATUS',2,'yellow',.0033)
text('RPM',0,.62,nil,'blue',.0031)
text('%.0f',-.46,.64,'RPM_L','green',.0048,D.choice('F22_ENGINE_L_RPM_VALID',1))
text('---',-.46,.64,nil,'green',.0048,D.choice('F22_ENGINE_L_RPM_VALID',0))
text('%.0f',.46,.64,'RPM_R','green',.0048,D.choice('F22_ENGINE_R_RPM_VALID',1))
text('---',.46,.64,nil,'green',.0048,D.choice('F22_ENGINE_R_RPM_VALID',0))
for code,label in ipairs(caps.labels)do choice(label,0,.51,'F22_SMS_LABEL',code,'green',.0045,nongun)end
choice('NO A/G STORE',0,.51,'F22_SMS_LABEL',0,'blue',.004,nongun)
text('CANNON 20 MM',0,.51,nil,'green',.0045,D.choice('HUD_AG_SUBMODE',1,strike))
text('%s',0,.51,'F22_WEAPON_NAME','green',.0045,aa)
D.box(0,.51,.79,.09,'green')
-- Cannon is a selected weapon. Only bomb delivery modes use this readback.
for code,label in pairs({[2]='CCIP',[3]='AUTO'})do choice(label,0,.35,'HUD_AG_SUBMODE',code,'green',.0043,nongun)end
text('LOAD %.0f',0,.35,'F22_WEAPON_COUNT','white',.0043,D.group('F22_WEAPON_KIND',-.1,4.9,aa))
local aa_gun=D.choice('F22_WEAPON_KIND',5,aa)
text('ROUNDS %.0f',0,.35,'F22_GUN_AMMO_COUNT','green',.0043,D.choice('F22_GUN_AMMO_VALID',1,aa_gun))
text('ROUNDS --',0,.35,nil,'blue',.0043,D.choice('F22_GUN_AMMO_VALID',0,aa_gun))
text('ROUNDS %.0f',0,-.43,'F22_GUN_AMMO_COUNT','green',.0035,D.choice('F22_GUN_AMMO_VALID',1,gun))
text('ROUNDS --',0,-.43,nil,'blue',.0035,D.choice('F22_GUN_AMMO_VALID',0,gun))

-- Native stations: side 0/10, main 2/3/4/6/7/8, external 1/9, center 5.
local stations={{0,-.287,.035,-.48,.045},{10,.287,.035,.48,.045},
 {2,-.262,-.155,-.262,-.245},{3,-.166,-.155,-.166,-.245},{4,-.070,-.155,-.070,-.245},
 {6,.070,-.155,.070,-.245},{7,.166,-.155,.166,-.245},{8,.262,-.155,.262,-.245},
 {1,-.64,.10,-.64,-.01},{9,.64,.10,.64,-.01},{5,0,.07,0,.005}}
for _,station in ipairs(stations)do
 local index,x,y,lx,ly=unpack(station);local p=string.format('F22_SMS_STATION_%02d_',index)
 -- Alternate main-bay captions across two rows instead of compressing six
 -- weapon names into one line at cockpit-sized resolutions.
 if index==3 or index==6 or index==8 then ly=ly-.075 end
 local present=D.choice(p..'PRESENT',1)
 text('%.0f',x,y,p..'COUNT','white',.0030,present)
 for code,label in ipairs(caps.short_labels)do choice(label,lx,ly,p..'LABEL',code,'white',.0025,present)end
 local selected=D.choice(p..'SELECTED',1,D.group('HUD_AG_SUBMODE',1.1,3.1,present));D.box(x,y,.074,.071,'green',selected)
 D.box(x,y,.09,.09,'blue',D.choice(p..'ACTIVE',1,program))
 text('T',lx,ly-.05,nil,'blue',.0025,D.choice(ui_parameter,1,D.choice(p..'TARGET_VALID',1,present)))
end

-- Retained program readback stays visible while the UFC owns numeric entry.
text('PROFILE %.0f',0,-.43,'F22_SMS_PROFILE','green',.0035,home)
text('LOAD %.0f',-.30,-.54,'F22_SMS_AVAILABLE','white',.0033,home)
text('RACKS %.0f',.30,-.54,'F22_SMS_RACK_COUNT','white',.0033,
 D.group('F22_SMS_RACK_CAPACITY',1.1,4.1,home))
text('EDIT PROFILE %.0f',0,-.40,'F22_SMS_PROFILE','blue',.0035,program)
text('QTY %.0f',-.35,-.52,'F22_SMS_QUANTITY','white',.0036,program)
text('MULT %.0f',.35,-.52,'F22_SMS_PAIR','white',.0036,program)
text('INTERVAL %.0f MS',0,-.64,'F22_SMS_INTERVAL_MS','white',.0035,D.choice('F22_SMS_INTERVAL_MODE',0,program))
text('SPACING %.0f FT',0,-.64,'F22_SMS_SPACING_FT','white',.0035,D.choice('F22_SMS_INTERVAL_MODE',1,program))
local typing=D.group('F22_SMS_ENTRY_LENGTH',.5,8.5,program)
text('INPUT %.0f',0,-.75,'F22_SMS_ENTRY_VALUE','green',.0035,typing)
text('SELECT FIELD / TYPE ON ICP',0,-.75,nil,'blue',.0027,D.choice('F22_SMS_ENTRY_LENGTH',0,program))
choice('CHECK VALUE',0,-.84,'F22_SMS_ENTRY_ERROR',1,'yellow',.0030,program)
for _,field in ipairs({{1,-.35,-.52,.52},{5,.35,-.52,.52},{2,0,-.64,.95},{3,0,-.64,.95}})do
 D.box(field[2],field[3],field[4],.085,'green',D.choice('F22_SMS_ENTRY_FIELD',field[1],program))
end
local noentry=D.choice('F22_SMS_ENTRY_FIELD',0,normal)
text('STN %.0f',-.48,-.35,'F22_SMS_TARGET_STATION_DISPLAY','blue',.0032,coordinates)
text('PP %.0f',.48,-.35,'F22_SMS_MISSION_SLOT','blue',.0028,coordinates)
local target_geo = D.choice('F22_SMS_TARGET_GEO_VALID',1,coordinates)
text('%s',0,-.45,'F22_SMS_TARGET_LAT_TEXT','white',.0032,target_geo)
text('%s',0,-.53,'F22_SMS_TARGET_LON_TEXT','white',.0032,target_geo)
text('ELEV %.0f FT',0,-.61,'F22_SMS_TARGET_ELEV_FT','white',.0032,
 D.choice('F22_SMS_TARGET_VALID',1,coordinates))
text('RACK LOAD %.0f / 4',0,-.70,'F22_SMS_STATION_LOAD','blue',.0030,
 D.choice('F22_SMS_RACK_CAPACITY',4,coordinates))
choice('NO TARGET',0,-.79,'F22_SMS_TARGET_VALID',0,'yellow',.0030,coordinates)
text('GEO UNAVAILABLE',0,-.45,nil,'yellow',.0030,
 D.choice('F22_SMS_TARGET_GEO_VALID',0,D.choice('F22_SMS_TARGET_VALID',1,coordinates)))
for code,label in ipairs({'HUD POINT','RADAR POINT','WAYPOINT'})do
 choice(label,0,-.79,'F22_SMS_TARGET_ORIGIN',code,'blue',.0030,
  D.choice('F22_SMS_TARGET_VALID',1,coordinates))
end

-- Employment cues remain on Attack/HUD. Stores shows only actionable status.
for code,label in pairs({[1]='RELEASING',[3]='CHECK PROGRAM',[4]='MODE UNAVAILABLE',[6]='RELEASE PENDING',[7]='RELEASE UNCONFIRMED',[8]='WPN UNAVAIL',[9]='CHECK PROGRAM'})do
 choice(label,0,-.80,'F22_SMS_STATUS',code,(code==7 or code==8)and 'yellow' or 'green',.0030,noentry)
end

-- Alternatives appear only in the explicit MODE sublevel.
text('DELIVERY MODES',0,-.43,nil,'blue',.0038,mode)

text('BAY DOORS',0,-.43,nil,'blue',.0038,doors)
for i,bay in ipairs({'L','C','R'})do
 local x=(i-2)*.42;local param='BAY_'..bay..'_ARG'
 text(({L='LEFT',C='MAIN',R='RIGHT'})[bay],x,-.55,nil,'blue',.0032,doors)
 text('CLOSED',x,-.64,nil,'green',.0031,D.group(param,-.1,.01,doors))
 text('TRANSIT',x,-.64,nil,'yellow',.0031,D.group(param,.01,.99,doors))
 text('OPEN',x,-.64,nil,'green',.0031,D.group(param,.99,1.1,doors))
end
text('GROUND OVERRIDE OPEN',0,-.85,nil,'yellow',.0028,D.choice('GROUND_ORIDE',1,doors))


end
