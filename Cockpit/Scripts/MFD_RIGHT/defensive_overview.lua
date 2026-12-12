return function(page_parameter,prefix,detail_parameter)
-- GPL-3.0-or-later. User screenshot layout; measured/source-aware mod data.
local D=dofile(LockOn_Options.script_path..'MFD_COMMON/lcd.lua')(page_parameter,prefix)
local physical=GetScale()
local palette=dofile(LockOn_Options.script_path..'MFD_COMMON/radar_palette.lua')
D.materials.blue=MakeMaterial(nil,palette.linear.blue)
D.materials.cyan=MakeMaterial(nil,{0,255,255,255})
D.materials.red=MakeMaterial(nil,{255,78,78,255})
D.fonts.cyan="F22_LCD_FONT_TEAL"
local page_root=D.root
local view=detail_parameter or 'F22_DEF_DETAIL_RMFD'
local primary=D.choice(view,0,page_root)
local setup=D.choice(view,1,page_root)
D.root=primary
local function group(params,controllers,parent,x,y)
 local e=CreateElement('ceSimple');local converted={}
 for _,row in ipairs(controllers)do
  local c={};for i,v in ipairs(row)do c[i]=v end
  if c[1]=='move_left_right_using_parameter'or c[1]=='move_up_down_using_parameter'then c[3]=c[3]*physical*D.scale end
  converted[#converted+1]=c
 end
 e.element_params=params;e.controllers=converted;e.init_pos={(x or 0)*D.scale,(y or 0)*D.scale,0}
 return D.add(e,parent or D.root)
end
local function line(x,y,u,v,color,parent,width)
 local e=CreateElement('ceSMultiLine');e.material=D.materials[color or 'blue']
 e.vertices={{x*D.scale,y*D.scale},{u*D.scale,v*D.scale}};e.indices={0,1};e.thickness=math.max((width or .8)*2, 2.4);e.fuzziness=.2
 return D.add(e,parent or D.root)
end
local ecm_api={group=function(_,params,controllers,parent)return group(params,controllers,parent)end,
 line=line,text=function(value,x,y,param,color,parent,size)return D.text(value,x,y,param,color,size,parent)end}
local coverage=dofile(LockOn_Options.script_path..'Systems/ECM_Coverage_Indicator.lua')
local contact_label=dofile(LockOn_Options.script_path..'Systems/Contact_Label_Indicator.lua')
local function circle(x,y,r,color,parent)
 D.art('ring',x,y,2*r/.98,2*r/.98,color,parent)
end
local class_marker=dofile(LockOn_Options.script_path..'Systems/Defensive_Contact_Indicator.lua')
local aircraft=dofile(LockOn_Options.script_path..'MFD_COMMON/aircraft_contact.lua')
ecm_api.aircraft=function(parent,name,parameter,color)
 aircraft(name,parent,parameter,color,D.scale,physical,2)
end
ecm_api.circle=circle
local cy=.045
-- Texture rings are independent from the rotating heading tape.
local compass=group({'F22_RADAR_HEADING_DEG'},{{'rotate_using_parameter',0,math.pi/180}},D.root,0,cy)
D.art('compass',0,0,1.7143,1.7143,'blue',compass)
circle(0,cy,.42,'blue')
for i,label in ipairs({'N','E','S','W'})do
 local a=(i-1)*math.pi/2
 D.text(label,.76*math.sin(a),.76*math.cos(a),nil,'blue',.0036,compass)
end
-- Adapt shared overlay names to this LCD's generated parent identifiers.
local overlay_names = {}
local overlay_api = {materials=D.materials,move_gain=physical*D.scale}
overlay_api.group = function(name,params,controllers,parent)
 overlay_names[name] = group(params,controllers,overlay_names[parent] or parent)
end
overlay_api.add = function(element,name,parent)
 return D.add(element,overlay_names[parent] or parent,name)
end
overlay_api.icon = function(asset,x,y,w,h,color,parent)
 return D.art(asset,x,y,w,h,color,overlay_names[parent] or parent)
end
overlay_api.text = function(value,x,y,param,color,parent,size)
 return D.text(value,x,y,param,color,size,overlay_names[parent] or parent)
end
dofile(LockOn_Options.script_path..'MFD_COMMON/planned_threats.lua')(
 overlay_api,'DEF',physical*D.scale,primary)
dofile(LockOn_Options.script_path..'MFD_COMMON/missile_flyout.lua')(
 overlay_api,'DEF',primary)
D.art('ownship',0,cy,.15,.20,'white',D.root,'OWNSHIP_F22')
D.text('%03.0f',0,.95,'F22_RADAR_HEADING_DEG','white',.0055)
line(-.07,.99,-.07,.91,'blue');line(-.07,.91,0,.885,'blue')
line(.07,.99,.07,.91,'blue');line(.07,.91,0,.885,'blue')
ecm_api.icon=function(asset,x,y,w,h,color,parent)return D.art(asset,x,y,w,h,color,parent)end
local current=D.choice('F22_DEF_OV_CURRENT',1)
local ranged=D.choice('F22_DEF_OV_RANGE_VALID',1,current)
D.text('%.0f',.52,.77,'F22_DEF_OV_RANGE_NM','white',.0052,ranged)
D.text('REL RF',-.63,.77,nil,'blue',.0028,D.choice('F22_RWR_FILTER',0,
 group({'F22_DEF_OV_PROXIMITY_COUNT'},{{'parameter_in_range',0,.5,16.5}},current)))
D.text('THRT',-.63,.77,nil,'white',.0028,D.choice('F22_RWR_FILTER',1,current))
D.text('PRI',.52,.77,nil,'white',.0034,D.choice('F22_DEF_OV_RANGE_VALID',0,current))
D.text('NO DATA',0,.76,nil,'yellow',.0034,D.choice('F22_DEF_OV_CURRENT',0))
D.text('RF OFF',0,.84,nil,'white',.0030,D.choice('F22_RWR_POWER',0,current))
D.text('MUTE',.65,.84,nil,'yellow',.0028,D.choice('F22_RWR_MUTE',1,current))
dofile(LockOn_Options.script_path..'Systems/RWR_Warning_Indicator.lua')(
 ecm_api,primary,prefix..'_RF_WARNING',0,.84,.0048)

for i=1,16 do
 local p=string.format('F22_DEF_OV_%02d_',i)
 local at=group({p..'X',p..'Y',p..'VALID',p..'ALPHA'},
  {{'move_left_right_using_parameter',0,1},{'move_up_down_using_parameter',1,1},
   {'parameter_in_range',2,.9,1.1},{'opacity_using_parameter',3}},current,0,cy)
 local bearing=group({p..'ROT'},{{'rotate_using_parameter',0,1}},at)
 coverage(ecm_api,bearing,prefix..'_COVERAGE_'..i,1,{p..'RF_CURRENT'},{{'parameter_in_range',0,.9,1.1}})
 local symbol=D.choice(p..'PULSE',1,at)
 for _,aff in ipairs({{-1,'yellow'},{0,'red'},{1,'green'},{3,'cyan'}})do
  local label_color=D.choice(p..'ALERT',0,D.choice(p..'AFFILIATION',aff[1],symbol))
  contact_label(ecm_api,p,.0,-.095,label_color,prefix..'_CONTACT_'..i..'_ID_'..aff[1],aff[2],.0030)
  class_marker(ecm_api,label_color,prefix..'_CLASS_'..i..'_'..aff[1],p..'KIND',aff[2],p)
 end
 local warning=D.choice(p..'ALERT',1,symbol)
 contact_label(ecm_api,p,.0,-.095,warning,prefix..'_CONTACT_WARNING_'..i,'red',.0030)
 class_marker(ecm_api,warning,prefix..'_WARNING_CLASS_'..i,p..'KIND','red',p)
 local rf_only=D.choice(p..'MWS_CURRENT',0,symbol)
 D.text('LOCK',0,.073,nil,'yellow',.0032,D.choice(p..'SIGNAL',2,rf_only))
 D.text('LAUNCH',0,.073,nil,'red',.0032,
  D.choice(p..'SIGNAL',3,rf_only))
 D.text('MISSILE',0,.073,nil,'red',.0032,D.choice(p..'MWS_CURRENT',1,symbol))
 -- A conditional passive location retains its estimate qualifier.
 D.text('E',-.045,.025,nil,'blue',.0026,D.choice(p..'GEO',1,symbol))
 D.text('>',0,-.055,nil,'white',.0026,D.choice(p..'OFFSCALE',1,symbol))
 D.text('IR',.015,-.05,nil,'white',.0025,D.choice(p..'IRST',1,symbol))
 D.text('ID?',.08,.07,nil,'yellow',.0025,D.choice(p..'IDENTITY_CONFLICT',1,symbol))
end

-- Compact expendable readbacks occupy the same lower-right region as the photo.
dofile(LockOn_Options.script_path..'Systems/ECM_Indicator.lua')(
 ecm_api,.51,-.43,primary,prefix..'_OWN_ECM',.0032)
local counts=D.choice('F22_EW_BACKEND_READY',1)
D.text('CHAFF %.0f',.63,-.61,'F22_CHAFF_COUNT','white',.0032,counts)
D.text('FLARE %.0f',.63,-.69,'F22_FLARE_COUNT','white',.0032,counts)
D.text('CHAFF --',.63,-.61,nil,'white',.0032,D.choice('F22_EW_BACKEND_READY',0))
D.text('FLARE --',.63,-.69,nil,'white',.0032,D.choice('F22_EW_BACKEND_READY',0))
for mode,label in ipairs({'MAN','SEMI','AUTO'})do
 D.text(label..' P%.0f',-.56,-.64,'F22_CM_NORMAL_BANK','white',.0032,D.choice('F22_CM_MODE',mode))
end
local not_testing=D.choice('F22_CM_SELF_TEST',0)
local healthy=D.choice('F22_CM_FAILURE',0,not_testing)
local operating=D.choice('F22_CM_SYSTEM',2,healthy)
for state,label in pairs({[0]='CM OFF',[1]='CM STBY',[2]='CM ON'})do
 if state~=2 then D.text(label,-.56,-.72,nil,'yellow',.0030,D.choice('F22_CM_SYSTEM',state,healthy))end
end
D.text('CM TEST',-.56,-.72,nil,'yellow',.0030,D.choice('F22_CM_SELF_TEST',1))
D.text('CM FAIL',-.56,-.72,nil,'yellow',.0030,D.choice('F22_CM_FAILURE',1,not_testing))
D.text('CM LOW',.63,-.52,nil,'yellow',.0030,D.choice('F22_CM_LOW',1))
D.text('CONSENT?',-.56,-.72,nil,'yellow',.0030,D.choice('F22_CM_AWAITING_CONSENT',1,operating))
D.text('RUN P%.0f',-.56,-.72,'F22_CM_RUNNING_BANK','white',.0030,D.choice('F22_CM_EXECUTING',1,operating))
local waiting=D.choice('F22_CM_EXECUTING',0,D.choice('F22_CM_PROGRAM_RUNNING',1,operating))
D.text('REQUESTED',-.56,-.72,nil,'white',.0030,waiting)
-- Programming has one explicit entry/return; no draft or IFF table on DEF.
D.root=setup
D.text('DEF SETUP',0,.73,nil,'blue',.0048)
for _,item in ipairs({{'BANK %.0f',.48,'SELECTED'},{'CHAFF %.0f',.28,'CHAFF'},
 {'FLARE %.0f',.08,'FLARE'},{'INTERVAL %.2f S',-.12,'INTERVAL'},{'CYCLES %.0f',-.32,'CYCLES'}})do
 D.text(item[1],0,item[2],'F22_CM_PROGRAM_'..item[3],'white',.0043)
end
D.text('UNSAVED',0,-.47,nil,'yellow',.0034,D.choice('F22_CM_DRAFT_DIRTY',1))
D.text('SAVED',0,-.47,nil,'white',.0034,D.choice('F22_CM_DRAFT_DIRTY',0))
D.text('INVALID DRAFT',0,-.55,nil,'yellow',.0034,D.choice('F22_CM_DRAFT_ERROR',1))
D.text('EDIT PROGRAM / SAVE',0,-.68,nil,'blue',.0031)

end
