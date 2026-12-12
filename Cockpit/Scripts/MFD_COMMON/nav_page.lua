-- GPL-3.0-or-later. Own native LCD navigation format; original F-22 atlas.
return function(page_parameter,view_parameter)
dofile(LockOn_Options.script_path..'MFD_COMMON/definitions.lua')
dofile(LockOn_Options.script_path..'fonts.lua')
SetScale(FOV)
local physical=GetScale();local aspect=GetAspect and GetAspect() or 1
local scale=.95*math.min(1,aspect);local seq=0;local prefix='F22_NAV_'..page_parameter
local material={white=MakeMaterial(nil,{240,247,246,255}),blue=MakeMaterial(nil,{113,188,240,255}),green=MakeMaterial(nil,{0,255,0,255}),background=MakeMaterial(nil,{0,0,0,255})}
local fonts={white="F22_LCD_FONT_WHITE",blue="F22_LCD_FONT_BLUE",green="F22_LCD_FONT_GREEN",yellow="F22_LCD_FONT_YELLOW"}
local function add(e,name,parent)
    seq=seq+1;local full_name=prefix..'_'..(name or seq);e.name=full_name
    if parent then e.parent_element=parent end
    e.collimated=false;e.h_clip_relation=h_clip_relations.COMPARE;e.level=2
    e.additive_alpha=false;e.use_mipfilter=true;Add(e);return full_name
end
-- Same stencil level/aperture as the original shared MFD subsets.
for _,relation in ipairs({h_clip_relations.REWRITE_LEVEL,h_clip_relations.INCREASE_IF_LEVEL}) do
    local e=CreateElement('ceMeshPoly');e.name=prefix..'_MASK_'..relation
    e.vertices={{-1,-aspect},{1,-aspect},{1,aspect},{-1,aspect}};e.indices={0,1,2,2,3,0}
    e.material=material.background;e.primitivetype='triangles';e.h_clip_relation=relation;e.level=1;e.collimated=false;e.isvisible=false
    Add(e)
end
local root=CreateElement('ceSimple');root.element_params={'MFD_OPACITY',page_parameter}
root.controllers={{'opacity_using_parameter',0},{'parameter_in_range',1,.9,1.1}}
local main=add(root,'ROOT')
local function group(name,x,y,params,controllers,parent)
    local e=CreateElement('ceSimple');e.init_pos={x*scale,y*scale,0};e.element_params=params
    local converted={}
    for _,c in ipairs(controllers or {}) do
        local row={};for k,v in ipairs(c) do row[k]=v end
        if row[1]=='move_left_right_using_parameter' or row[1]=='move_up_down_using_parameter' then row[3]=row[3]*physical*scale end
        converted[#converted+1]=row
    end
    e.controllers=converted;return add(e,name,parent or main)
end
local function text(value,x,y,param,color,parent,size)
    local e=CreateElement('ceStringSLine');e.material=fonts[color or 'white'];e.init_pos={x*scale,y*scale,0}
    local h=(size or .0047)*scale;e.stringdefs={h, (h) * 0.60,h*.08,0};e.alignment='CenterCenter'
    if param then e.element_params={param};e.formats={value};e.controllers={{'text_using_parameter',0,0}} else e.value=value end
    return add(e,nil,parent or main)
end
local function line(x1,y1,x2,y2,color,parent)
    local dx,dy=x2-x1,y2-y1;local length=math.sqrt(dx*dx+dy*dy)
    if length==0 then return end
    local nx,ny=-dy/length*.0025,dx/length*.0025
    local e=CreateElement('ceMeshPoly');e.material=material[color or 'white']
    e.primitivetype='triangles'
    e.vertices={{(x1-nx)*scale,(y1-ny)*scale},{(x2-nx)*scale,(y2-ny)*scale},
        {(x2+nx)*scale,(y2+ny)*scale},{(x1+nx)*scale,(y1+ny)*scale}}
    e.indices={0,1,2,0,2,3};add(e,nil,parent or main)
end
local art=dofile(LockOn_Options.script_path..'MFD_COMMON/texture_art.lua')
-- Map radius, point/leg slots and terrain grid come from their publishers.
local Nav=dofile(LockOn_Options.script_path..'Systems/Nav_Computer.lua')
local Terrain=dofile(LockOn_Options.script_path..'Systems/Nav_Terrain.lua')
add(art.quad('background',0,0,2,2*aspect),'BACKGROUND',main)
local page_key=view_parameter or page_parameter..'_DATA'
local format_root=main
main=group('STEERING',0,0,{page_key},{{'parameter_in_range',0,-.1,.1}},format_root)
text('RNG %.0f',-.58,.82,'F22_NAV_SCALE_NM','blue',nil,.0034)

text('NAV %s',0,.85,'F22_NAV_HEADING_TEXT','blue')
local map=group('MAP',0,.10,{},{});local compass=group('COMPASS',0,0,{'F22_NAV_COMPASS_ROT','F22_NAV_COMPASS_VALID'},{{'rotate_using_parameter',0,1},{'parameter_in_range',1,.9,1.1}},map)
local terrain_root=group('TERRAIN',0,0,{'F22_NAV_TERRAIN_VALID'},{{'parameter_in_range',0,.9,1.1}},map)
local terrain_colors={{7,11,7,255},{13,12,7,255},{17,14,11,255},{21,21,20,255}}
local terrain_materials={}
for i,c in ipairs(terrain_colors)do terrain_materials[i]=MakeMaterial(nil,c)end
for i=1,Terrain.slots do
 local p=string.format('F22_NAV_TERRAIN_%02d_',i)
 local tile=group('TERRAIN_TILE_'..i,0,0,{p..'X',p..'Y','F22_NAV_TERRAIN_ROT'},
  {{'move_left_right_using_parameter',0,1},{'move_up_down_using_parameter',1,1},{'rotate_using_parameter',2,1}},terrain_root)
 for level=1,4 do
  local e=CreateElement('ceMeshPoly');local h=Nav.radius/Terrain.grid*scale
  e.material=terrain_materials[level];e.primitivetype='triangles'
  e.vertices={{-h,-h},{h,-h},{h,h},{-h,h}};e.indices={0,1,2,0,2,3}
  e.element_params={p..'LEVEL'};e.controllers={{'parameter_in_range',0,level-.1,level+.1}}
  add(e,nil,tile)
 end
end
for i=0,71 do
    local a=i*2*math.pi/72;local r=i%2==0 and .61 or .59
    line(Nav.radius*math.sin(a),Nav.radius*math.cos(a),r*math.sin(a),r*math.cos(a),'blue',compass)
end
for i=0,11 do
    local a=i*math.pi/6
    local labels={[0]='N',[3]='E',[6]='S',[9]='W'}
    -- Text moves with the compass but stays upright in the LCD plane.
    local place=group('CARDINAL_POS_'..i,.665*math.sin(a),.665*math.cos(a),{}, {},compass)
    local upright=group('CARDINAL_UP_'..i,0,0,{'F22_NAV_COMPASS_ROT'},{{'rotate_using_parameter',0,-1}},place)
    text(labels[i] or string.format('%02d',i*3),0,0,nil,'white',upright,.0040)
end
local valid=group('VALID',0,0,{'F22_NAV_DISPLAY_VALID'},{{'parameter_in_range',0,.9,1.1}})
local bearing=group('BEARING',0,0,{'F22_NAV_BRG_ROT'},{{'rotate_using_parameter',0,1}},map)
local bearing_valid=group('BEARING_VALID',0,0,{'F22_NAV_GUIDANCE_VALID'},{{'parameter_in_range',0,.9,1.1}},bearing)
line(0,.59,-.025,.55,'green',bearing_valid);line(0,.59,.025,.55,'green',bearing_valid)
line(-.025,.55,.025,.55,'green',bearing_valid)
local steering=group('COMMANDED_TRACK',0,0,{'F22_NAV_STEER_VALID','F22_NAV_STEER_ROT'},
 {{'parameter_in_range',0,.9,1.1},{'rotate_using_parameter',1,1}},map)
line(-.025,.515,0,.535,'green',steering);line(0,.535,.025,.515,'green',steering)
local track=group('GROUND_TRACK',0,0,{'F22_NAV_TRACK_VALID','F22_NAV_TRACK_ROT'},
 {{'parameter_in_range',0,.9,1.1},{'rotate_using_parameter',1,1}},map)
line(0,.49,-.017,.46,'white',track);line(-.017,.46,0,.43,'white',track)
line(0,.43,.017,.46,'white',track);line(.017,.46,0,.49,'white',track)
local runway_line=CreateElement('ceSimpleLineObject')
runway_line.material=material.white;runway_line.vertices={{0,0},{.001,0}}
runway_line.primitivetype='lines';runway_line.width=.014*physical*scale
runway_line.element_params={'F22_APP_RWY_X1','F22_APP_RWY_Y1','F22_APP_RWY_X2','F22_APP_RWY_Y2','F22_APP_RWY_DRAW'}
runway_line.controllers={{'line_object_set_point_using_parameters',0,0,1,physical*scale,physical*scale},
 {'line_object_set_point_using_parameters',1,2,3,physical*scale,physical*scale},{'parameter_in_range',4,.9,1.1}}
add(runway_line,'DESTINATION_RUNWAY',map)
-- The controller was verified in common CockpitBase: point index, X/Y
-- parameter indices, physical X/Y gains. It updates real line vertices.
for i=1,Nav.slots do
    local p=string.format('F22_NAV_LEG_%02d_',i)
    for active=0,1 do
        local e=CreateElement('ceSimpleLineObject');e.material=material[active==1 and 'green' or 'blue']
        e.vertices={{0,0},{.001,0}};e.primitivetype='lines'
        e.width=(active==1 and .0112 or .0080)*physical*scale
        e.element_params={p..'X1',p..'Y1',p..'X2',p..'Y2',p..'VALID',p..'ACTIVE'}
        e.controllers={{'line_object_set_point_using_parameters',0,0,1,physical*scale,physical*scale},
            {'line_object_set_point_using_parameters',1,2,3,physical*scale,physical*scale},
            {'parameter_in_range',4,.9,1.1},{'parameter_in_range',5,active-.1,active+.1}}
        add(e,'LEG_'..i..'_'..active,map)
    end
    p=string.format('F22_NAV_PT_%02d_',i)
    local pos=group('POINT_'..i,0,0,{p..'X',p..'Y',p..'VALID'},{{'move_left_right_using_parameter',0,1},{'move_up_down_using_parameter',1,1},{'parameter_in_range',2,.9,1.1}},map)
    for active=0,1 do
        local show=group('POINT_STATE_'..i..'_'..active,0,0,{p..'ACTIVE'},{{'parameter_in_range',0,active-.1,active+.1}},pos)
        local c=active==1 and 'green' or 'blue';local r=active==1 and .026 or .017
        line(0,r,r,0,c,show);line(r,0,0,-r,c,show);line(0,-r,-r,0,c,show);line(-r,0,0,r,c,show)
        text('%.0f',.04,-.04,p..'ID',c,show,.0038)
    end
end
local soi=({PMFD=2,LMFD=3,RMFD=4,CMFD=5})[page_parameter:match('^(%w+)_')] or 0
local cursor=group('NAV_CURSOR',0,0,{'F22_NAV_CURSOR_X','F22_NAV_CURSOR_Y','F22_NAV_CURSOR_VALID','F22_NAV_CURSOR_SOI'},
 {{'move_left_right_using_parameter',0,1},{'move_up_down_using_parameter',1,1},{'parameter_in_range',2,.9,1.1},
  {'parameter_in_range',3,soi-.1,soi+.1}},map)
line(-.038,-.032,-.038,.032,'white',cursor);line(.038,-.032,.038,.032,'white',cursor)
text('%.18s',0,-.06,'F22_NAV_CURSOR_TEXT','white',cursor,.0035)
local own_symbol=group('OWNSHIP',0,0,{'F22_NAV_OWN_ROT'},{{'rotate_using_parameter',0,1}},map)
line(0,.04,-.027,-.025,'white',own_symbol);line(-.027,-.025,0,-.01,'white',own_symbol)
line(0,-.01,.027,-.025,'white',own_symbol);line(.027,-.025,0,.04,'white',own_symbol)
local hdg=group('HDG_BUG' ,0,0,{'F22_NAV_HDG_BUG_ROT'},{{'rotate_using_parameter',0,1}},map)
line(-.025,.62,-.025,.66,'white',hdg);line(-.025,.66,.025,.66,'white',hdg);line(.025,.66,.025,.62,'white',hdg)
local ils=group('ILS_REFERENCE',0,0,{'F22_NAV_ILS_DISPLAY'},{{'parameter_in_range',0,.9,1.1}},map)
local loc=group('ILS_LOC',0,-.24,{'F22_MFD_ILS_LOC_VALID','F22_MFD_ILS_LOC','F22_NAV_ILS_OVERLAY'},
 {{'parameter_in_range',0,.9,1.1},{'move_left_right_using_parameter',1,.20},{'parameter_in_range',2,.9,1.1}},ils)
line(-.018,0,0,.025,'green',loc);line(0,.025,.018,0,'green',loc)
line(.018,0,0,-.025,'green',loc);line(0,-.025,-.018,0,'green',loc)
-- Glideslope diamond lives under the ILS reference so it never shows without its scale.
local glide=group('ILS_GLIDESLOPE',.48,0,{'F22_MFD_ILS_GS_VALID','F22_MFD_ILS_GS'},
 {{'parameter_in_range',0,.9,1.1},{'move_up_down_using_parameter',1,.20}},ils)
line(-.025,0,0,.018,'green',glide);line(0,.018,.025,0,'green',glide)
line(.025,0,0,-.018,'green',glide);line(0,-.018,-.025,0,'green',glide)
text('LOC',0,-.29,nil,'blue',ils,.0032)
text('GS',.48,.28,nil,'blue',ils,.0032)
text('%s',.48,-.28,'F22_ILS_GS_TEXT','white',ils,.0030)
text('%s',0,-.42,'F22_APPROACH_FD_TEXT','white',ils,.0030)
text('%s',0,.42,'F22_ILS_COURSE_TEXT','white',ils,.0032)
text('%s',0,.34,'F22_ILS_MARKER_TEXT','white',ils,.0030)
for _,v in ipairs({-.20,-.10,0,.10,.20})do
 local half=v==0 and .035 or .008
 line(.48-half,v,.48+half,v,'blue',ils)
end
local no_loc=group('ILS_NO_LOC',0,0,{'HUD_ILS_LOC_VALID'},{{'parameter_in_range',0,-.1,.1}},ils)
local no_gs=group('ILS_NO_GS',0,0,{'HUD_ILS_GS_VALID'},{{'parameter_in_range',0,-.1,.1}},ils)
text('NO LOC',0,-.36,nil,'yellow',no_loc,.0032)
text('NO GS',.33,-.08,nil,'yellow',no_gs,.0032)
local cdi=group('CDI',0,0,{'F22_NAV_CDI_VALID','F22_NAV_COURSE_ROT'},
 {{'parameter_in_range',0,.9,1.1},{'rotate_using_parameter',1,1}},map)
line(0,.43,0,.22,'blue',cdi);line(0,-.22,0,-.43,'blue',cdi)
line(-.025,.39,0,.43,'blue',cdi);line(0,.43,.025,.39,'blue',cdi)
local deviation=group('CDI_DEVIATION',0,0,{'F22_NAV_CDI'},{{'move_left_right_using_parameter',0,.20}},cdi)
line(0,-.20,0,.20,'green',deviation)
for _,x in ipairs({-.20,-.10,.10,.20})do line(x,-.008,x,.008,'blue',cdi)end
text('%s',.65,.82,'F22_NAV_SOURCE_TEXT','green',nil,.0034)
text('%s',.65,.75,'F22_NAV_TO_FROM','blue',nil,.0032)
text('%s',.65,.68,'F22_NAV_CDI_SCALE_TEXT','blue',nil,.0034)
-- Shares the -0.48..-0.50 band with radio/maneuver/procedure status: show only when those are off.
local designation=group('DESIGNATION',0,0,{'F22_NAV_DESIGNATION_ACTIVE','F22_NAV_SOURCE','F22_MANEUVER_KIND',
 'F22_PROCEDURE_ACTIVE'},{{'parameter_in_range',0,.9,1.1},{'parameter_in_range',1,-.1,.1},
 {'parameter_in_range',2,-.1,.1},{'parameter_in_range',3,-.1,.1}})
text('%s',0,-.50,'F22_NAV_DESG_TEXT','green',designation,.0034)
local unavailable=group('UNAVAILABLE',0,0,{'F22_NAV_DISPLAY_VALID'},{{'parameter_in_range',0,-.1,.1}})
text('%.22s',0,-.60,'F22_NAV_STATUS_TEXT','yellow',unavailable,.0036)
local radio_status=group('RADIO_STATUS',0,0,{'F22_NAV_SOURCE','F22_NAV_DISPLAY_VALID'},
 {{'parameter_in_range',0,.9,2.1},{'parameter_in_range',1,.9,1.1}})
text('%.26s',0,-.48,'F22_NAV_STATUS_TEXT','yellow',radio_status,.0032)
local maneuver_status=group('ROUTE_MANEUVER',0,0,{'F22_NAV_SOURCE','F22_MANEUVER_KIND'},
 {{'parameter_in_range',0,-.1,.1},{'parameter_in_range',1,.9,2.1}})
text('%.26s',0,-.48,'F22_MANEUVER_TEXT','green',maneuver_status,.0032)
local procedure_status=group('ROUTE_APPROACH',0,0,{'F22_NAV_SOURCE','F22_PROCEDURE_ACTIVE'},
 {{'parameter_in_range',0,-.1,.1},{'parameter_in_range',1,.9,1.1}})
text('%.26s',0,-.48,'F22_PROCEDURE_TEXT','green',procedure_status,.0032)
for _,state in ipairs({3,4,5,6,7})do
 -- Under VALID: the UNAVAILABLE status owns (0,-.60) when the display is invalid.
 local status=group('DESIGNATION_STATUS_'..state,0,0,{'F22_NAV_DESIGNATE_STATUS'},
  {{'parameter_in_range',0,state-.1,state+.1}},valid)
 text('%.22s',0,-.60,'F22_NAV_DESIGNATE_STATUS_TEXT','yellow',status,.0036)
end
local fix=group('FIX_NAME',0,0,{'F22_NAV_DESIGNATE_STATUS'},{{'parameter_in_range',0,-.1,2.9}},valid)
text('%.22s',0,-.60,'F22_NAV_FIX_TEXT','white',fix,.0036)
text('%s',-.30,-.71,'F22_NAV_BRG_TEXT','white',valid,.0036)
text('%s',.30,-.71,'F22_NAV_DIST_TEXT','white',valid,.0036)
text('%s',-.30,-.82,'F22_NAV_HOME_FUEL','white',valid,.0034)
text('%s',.30,-.82,'F22_NAV_TTG_TEXT','white',valid,.0034)
main=format_root
for view=1,3 do
 local data=group('DATA_'..view,0,0,{page_key},{{'parameter_in_range',0,view-.1,view+.1}},format_root)
 text(({'WPT LIST','TACAN','ILS'})[view],0,.72,nil,'blue',data,.0045)
 if view==1 then
  for row=1,5 do
   text('%s',0,.50-(row-1)*.16,'F22_NAV_LIST_'..row,'green',data,.0043)
  end
  text('SELECT WPT WITH PREV / NEXT',0,-.48,nil,'blue',data,.0035)
  text('GO FOR DIRECT',0,-.62,nil,'blue',data,.0035)
 else
  text('%s',0,.43,view==2 and 'F22_TCN_TUNE_TEXT'or'F22_ILS_TUNE_TEXT','green',data,.005)
  text('%s',0,.16,view==3 and 'F22_ILS_COURSE_TEXT' or 'F22_TCN_COURSE_TEXT','white',data,.0045)
  if view==2 then
   local brg=group('TCN_BRG',0,0,{'F22_NAV_TCN_BRG_AVAILABLE','F22_TCN_MODE'},{{'parameter_in_range',0,.9,1.1},{'parameter_in_range',1,.9,4.1}},data)
   local rng=group('TCN_RANGE',0,0,{'F22_NAV_TCN_RANGE_AVAILABLE','F22_TCN_MODE'},{{'parameter_in_range',0,.9,1.1},{'parameter_in_range',1,.9,4.1}},data)
   text('%s',-.25,-.10,'F22_NAV_TCN_BRG_TEXT','white',brg,.0040)
   text('%s',.25,-.10,'F22_NAV_TCN_DIST_TEXT','white',rng,.0040)
   local no_brg=group('TCN_BRG_INVALID',0,0,{'F22_NAV_TCN_BRG_AVAILABLE','F22_TCN_MODE'},{{'parameter_in_range',0,-.1,.1},{'parameter_in_range',1,.9,4.1}},data)
   local no_rng=group('TCN_RANGE_INVALID',0,0,{'F22_NAV_TCN_RANGE_AVAILABLE','F22_TCN_MODE'},{{'parameter_in_range',0,-.1,.1},{'parameter_in_range',1,.9,4.1}},data)
   text('BRG INVALID',-.25,-.10,nil,'yellow',no_brg,.0035)
   text('DME INVALID',.25,-.10,nil,'yellow',no_rng,.0035)
   local off=group('TCN_OFF',0,0,{'F22_TCN_MODE'},{{'parameter_in_range',0,-.1,.1}},data)
   text('BRG ---',-.25,-.10,nil,'blue',off,.0035)
   text('DME ---',.25,-.10,nil,'blue',off,.0035)
  else
   for _,part in ipairs({{'LOC','F22_NAV_ILS_LOC_AVAILABLE',-.18},{'GS','F22_NAV_ILS_GS_AVAILABLE',.18}})do
    local show=group('ILS_'..part[1],0,0,{part[2]},{{'parameter_in_range',0,.9,1.1}},data)
    text(part[1],part[3],-.10,nil,'green',show,.0043)
    local invalid=group('ILS_'..part[1]..'_INVALID',0,0,{part[2]},{{'parameter_in_range',0,-.1,.1}},data)
    text(part[1]..' INVALID',part[3],-.10,nil,'yellow',invalid,.0035)
   end
  end
 end
end
local mark_data=group('MARK_TIME_DATA',0,0,{page_key},{{'parameter_in_range',0,3.9,4.1}},format_root)
text('MARK / ARRIVAL',0,.72,nil,'blue',mark_data,.0045)
for index,key in ipairs({'MARK_TEXT','MARK_LAT_TEXT','MARK_LON_TEXT','MARK_ALT_TEXT',
 'CLOCK_TEXT','ARRIVAL_TEXT','TIMING_DEST_TEXT','TIMING_TEXT'})do
 text('%s',0,.51-(index-1)*.145,'F22_NAV_'..key,index<=4 and'white'or'green',mark_data,.0043)
end
text('%s',0,-.76,'F22_NAV_MARK_SAVE_TEXT','green',mark_data,.0035)
local destination=group('DESTINATION',0,0,{page_key},{{'parameter_in_range',0,4.9,5.1}},format_root)
text('AIRFIELD PREVIEW',0,.72,nil,'blue',destination,.0045)
for i,key in ipairs({'F22_APP_FIELD_TEXT','F22_APP_RUNWAY_TEXT','F22_APP_RUNWAY_DETAILS',
 'F22_APP_ELEV_TEXT','F22_APP_ILS_DATABASE','F22_APP_TCN_DATABASE'})do
 text('%.28s',0,.52-(i-1)*.16,key,'white',destination,.0038)
end
text('%s',0,-.39,'F22_APP_ARRIVAL_FUEL','white',destination,.0037)
text('DEST %.22s',0,-.58,'F22_DEST_FIELD_TEXT','green',destination,.0035)
text('%s',0,-.70,'F22_DEST_RUNWAY_TEXT','green',destination,.0035)

end
