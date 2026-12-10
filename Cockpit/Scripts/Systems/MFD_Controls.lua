-- GPL-3.0-or-later. Labels and actions share one contract.
local R=dofile(LockOn_Options.script_path..'Systems/Display_Routing.lua')
local P=R.pages
local caps=dofile(LockOn_Options.script_path..'Systems/Store_Capabilities.lua')
local nav=dofile(LockOn_Options.script_path..'Systems/Nav_Display_Controls.lua')
local defensive=dofile(LockOn_Options.script_path..'Systems/Defensive_Controls.lua')
local M={}
local function row(label,action,value)return {label=label,action=action,value=value}end
local aa_choices={{1,'GUN',10728,5},{2,'AIM9',10729,3},{3,'MRM',10730,2}}
local function aa_stores(c,get)
 for _,spec in ipairs(aa_choices)do
  c[spec[1]]={label=spec[2],device='COMBAT_SYSTEM',command=spec[3],selected=get('HUD_MODE')==spec[4]}
 end
 c[18]={label='STEP',device='WEAPON_SYSTEM',command=10804}
end
local function radar_setup(get)
 local c={[13]=row('MENU','menu'),[12]=row('RTN','view',0)}
 c[1]={label='DL',device='RWR_SYSTEM',command=10917,selected=get('F22_DATALINK_ENABLE')==1}
 c[2]=row('DONOR','view',6)
 c[9]={label='NAV',device='RWR_SYSTEM',command=10915,selected=get('F22_TSD_NAV_LAYER')>.5}
 -- Direct mode selections: AUTO (sensor manager), Cued Search, Raid Assessment.
 c[10]={label='AUTO',device='RADAR_COMPUTER',command=10654,selected=get('F22_RADAR_AUTO_SELECTED')==1}
 c[7]={label='CUED',device='RADAR_COMPUTER',command=10668,selected=get('F22_RADAR_CUED_SELECTED')==1}
 c[8]={label='RAID',device='RADAR_COMPUTER',command=10669,selected=get('F22_RADAR_RAID_SELECTED')==1}
 for _,spec in ipairs({{3,'BORE',10605,1},{4,'VERT',10604,2},{5,'WIDE',10622,3}})do
  c[spec[1]]={label=spec[2],device='RADAR_COMPUTER',command=spec[3],selected=get('F22_ACM_MODE')==spec[4]}
 end
 c[6]={label='SEARCH',device='RADAR_COMPUTER',command=10661}
 return c
end
local function radar(label,command)
 return {label=label,device='RADAR_COMPUTER',command=command}
end
local function ground_submenu(view,get)
 if view~=2 and view~=3 then return end
 local c={[13]=row('MENU','menu'),[12]=row('RTN','view',0)}
 if view==3 then
  -- Ground modes: SAR MAP and GMT (AG_Radar_Modes.lua list).
  local mode=get('F22_AG_MODE')
  for _,spec in ipairs({{1,'SAR MAP',10601},{2,'GMT',10602}})do
   c[spec[1]]=radar(spec[2],spec[3]);c[spec[1]].home=true
  end
  c[1].selected=mode==1;c[2].selected=mode==2 or mode==3
 else
  c[18]=radar('GAIN+',10641);c[17]=radar('GAIN-',10642)
 end
 return c
end
function M.for_page(page,view,get)
 local c={[13]=row('MENU','menu')}
 if page==P.menu then
  c[13]=row('MENU','none');c[13].selected=true;c[12]=row('RTN','return')
  for b,destination in ipairs(R.order)do c[b]=row(R.names[destination],'page',destination)end
 elseif page==P.nav then
  for b,a in pairs(nav.for_page(view,get))do c[b]=a end
 elseif page==P.stores then
  local aa=get('HUD_MODE')>=2 and get('HUD_MODE')<=6
  if view>0 then c[12]=row('RTN','view',0)end
  if view==4 then
   if not aa and get('HUD_AG_SUBMODE')~=1 then
    for button,mode in ipairs({{3,'AUTO'},{2,'CCIP'}})do
     if get('F22_SMS_MODE_AVAILABLE_'..mode[1])>.5 then
      c[button]={label=mode[2],device='WEAPON_SYSTEM',command=10806+mode[1],home=true,
       selected=get('HUD_AG_SUBMODE')==mode[1]}
     end
    end
   end
  elseif view==2 then
   if get('WoW')>.5 then c[10]=row('GND OVR','ground_override')end
  elseif view==3 then
   c[12]=row('RTN','view',0)
   c[6]={label='PP EDIT',device='ICP_SYSTEM',command=11124}
   c[8]={label='PP/TOO',device='WEAPON_SYSTEM',command=11122,selected=get('F22_SMS_MISSION_MODE')==2}
   c[9]={label='LOAD PP',device='WEAPON_SYSTEM',command=11123}
   c[7]={label='WPT DESG',device='NAV_SYSTEM',command=10841}
   c[14]={label='PP SLOT',device='WEAPON_SYSTEM',command=11121}
   c[15]={label='STN STEP',device='WEAPON_SYSTEM',command=10804}
   c[16]={label='SAVE DESG',device='WEAPON_SYSTEM',command=10987}
   c[17]={label='ERASE PP',device='WEAPON_SYSTEM',command=10988}
  elseif view==1 then
   c[12]=row('DONE','stores_edit',0)
   for option,label in ipairs({'QTY','MULT','INTVL','UNITS'})do
    c[13+option]={label=label,device='ICP_SYSTEM',command=R.stores_ufc.first_option+option-1}
   end
   c[18]={label='ENTER',device='ICP_SYSTEM',command=R.stores_ufc.enter}
   c[19]={label='CLEAR',device='ICP_SYSTEM',command=R.stores_ufc.clear}
  else
   c[10]=row('DOORS','view',2)
   if aa then
    aa_stores(c,get)
   else
    for b=1,5 do
     local p='F22_SMS_STORE_'..b..'_';local code=get(p..'LABEL');local index=get(p..'INDEX')
     if index>0 and caps.short_labels[code]then
      c[b]={label=caps.short_labels[code],device='WEAPON_SYSTEM',command=10981,value=index,selected=get(p..'SELECTED')>.5}
     end
    end
    if get('HUD_MODE')==7 then
     c[20]={label='GUN',device='WEAPON_SYSTEM',command=10807,selected=get('HUD_AG_SUBMODE')==1}
    end
    if get('HUD_AG_SUBMODE')~=1 and (get('F22_SMS_MODE_AVAILABLE_2')>.5 or get('F22_SMS_MODE_AVAILABLE_3')>.5)then
     c[6]=row('MODES','view',4)
    end
    if get('HUD_AG_SUBMODE')~=1 and get('F22_SMS_LABEL')>0 then
     c[7]={label='PROFILE',device='WEAPON_SYSTEM',command=10982}
     c[8]=row('EDIT','stores_edit',1)
     c[11]=row('TARGET','view',3)
    end
   end
  end
 elseif page==P.tsd or page==P.atk then
  local ag=get('HUD_MODE')==7
  if page==P.atk and not ag then
   -- Attack format: its own range scale and the primary/secondary swap only.
   c[14]=row('RNG+','atk_range',1);c[15]=row('RNG-','atk_range',-1)
   c[11]=radar('SWAP',10629)
   return c
  end
  if not ag and view==1 then return radar_setup(get)end
  c[15]=radar('RNG-',10608);c[14]=radar('RNG+',10607);c[6]=radar('EMIT',10600)
  c[20]=radar(string.format('AZ %.0f',get(ag and 'F22_AG_RADAR_WIDTH_DEG'or'F22_RADAR_SEARCH_WIDTH_DEG')),10616)
  c[16]=radar('CNTR',10617)
  if not ag and view==6 then
   c[6]={label='NEXT',device='RWR_SYSTEM',command=11140}
   c[7]={label='PREV',device='RWR_SYSTEM',command=11141}
   c[8]={label='FOLLOW',device='RWR_SYSTEM',command=11144}
   c[9]={label='REJECT',device='RWR_SYSTEM',command=11142}
   if get('F22_DONOR_HANDOFF_AVAILABLE')==1 then
    c[10]={label='CUE',device='RWR_SYSTEM',command=11143,selected=get('F22_RADAR_DONOR_STATUS')>0}
   end
   c[12]=row('RTN','view',1)
   return c
  end
  if ag and get('F22_AG_GAIN_INDEX')>=1 then
   local submenu=ground_submenu(view,get)
   if submenu then return submenu end
   -- Current ground-radar controls, arranged on the common physical bezel.
   if get('F22_AG_RANGE_AVAILABLE')<.5 then c[14]=nil;c[15]=nil;c[20]=nil end
   c[7]=radar('SIL',10638);c[7].selected=get('F22_AG_SILENT')>.5
   if get('F22_AG_ACTIVE_AVAILABLE')>.5 then c[8]=radar('ACTIVE',10639)end
   c[10]=radar('RSET',10645)
   local mode,expansion=get('F22_AG_MODE'),get('F22_AG_EXPANSION')
   c[1]=radar('SAR',10601);c[1].selected=mode==1
   c[2]=radar('GMT',10602);c[2].selected=mode==2 or mode==3
   c[3]=row('EXP1','none');c[4]=row('EXP2','none');c[5]=row('EXP3','none')
   if get('F22_AG_EXP1_AVAILABLE')>.5 then c[3]=radar('EXP1',10646);c[3].selected=expansion==1 end
   if get('F22_AG_OPTIONS_AVAILABLE')>.5 then
    c[4]=radar('EXP2',10647);c[4].selected=expansion==2
    c[5]=radar('EXP3',10648);c[5].selected=expansion==3
   end
   do
    -- FRZ holds the current image (10623); the map otherwise refreshes itself.
    if get('F22_AG_RADAR_OPERATING')>.5 and get('F22_AG_SILENT')<.5 then
     c[9]=radar('FRZ',10623);c[9].selected=get('F22_AG_VIDEO_FROZEN')>.5
    end
    -- Steps the weapon designation between the two map targets (10629).
    local active=get('F22_AG_TGT_ACTIVE')
    if get('F22_AG_TGT_COUNT')>.5 then
     c[19]=radar(active>.5 and string.format('TGT %.0f',active) or 'TGT',10629)
    end
    c[11]=row('DATA','view',2);c[12]=row('MODES','view',3)
    c[18]=radar('EL UP',10614);c[17]=radar('EL DN',10615)
   end
  elseif not ag then
   c[3]=radar('SWAP',10629)
   c[4]=radar('',10653);c[4].track_step=-1
   c[5]=radar('',10618);c[5].track_step=1
   -- AUTO <-> last manual mode; selected while the sensor manager runs.
   c[7]=radar('AUTO/MAN',10603);c[7].selected=get('F22_RADAR_AUTO_SELECTED')==1;c[10]=row('SETUP','view',1)
   c[8]=radar('EXP',10624);c[8].selected=get('F22_RADAR_EXPANDED')==1
   c[11]=radar('VRS',10655);c[11].selected=get('F22_RADAR_VSR_SELECTED')==1
   c[19]=radar(string.format('HT %.0f',get('F22_RADAR_SEARCH_HEIGHT_DEG')),10623)
   c[18]=radar('EL UP',10614);c[17]=radar('EL DN',10615)
  end
 elseif page==P.checks then
  for button,label in ipairs({'START','TAXI','T/O','LAND','STOP'})do c[button]=row(label,'view',button-1)end
  c[6]=row('FAULTS','view',5)
  if view>=5 then
   c[7]={label='NEXT',device='PILOT_WARNING_SYSTEM',command=11005}
   c[8]={label='PREV',device='PILOT_WARNING_SYSTEM',command=11006}
   c[9]={label='ACK',device='PILOT_WARNING_SYSTEM',command=11000}
   c[10]=row('REF','view',6)
   if view==6 then c[12]=row('RTN','view',5)end
  end
 elseif page==P.fcs then
  -- Automatic recovery status is shown on the page; it is not an ON/OFF option.
 elseif page==P.irst then
  for _,spec in ipairs({{1,'POWER',11300},{2,'SCAN',11301},{3,'NEXT',11307},{4,'TRACK',11308},
   {5,'DROP',11309},{6,'RAD CUE',11310},{14,'AZ R',11305},{15,'AZ L',11304},
   {16,'CNTR',11306},{17,'EL DN',11303},{18,'EL UP',11302}})do
   c[spec[1]]={label=spec[2],device='IRST_SYSTEM',command=spec[3]}
  end
  c[1].selected=get('F22_IRST_POWER')==1;c[4].selected=get('F22_IRST_TRACKING')==1
  c[6].condition='F22_IRST_CUE_AVAILABLE'
 elseif page==P.def then
  return defensive.for_page(view,get)
 end
 return c
end
-- A page's descriptors depend only on its page/view and the parameters read
-- while building it. Poll those inputs every update; rebuild only on change.
-- Labels/selection parameters referenced by descriptors remain live in the
-- controller. Each panel owns its cache so held-button descriptors stay intact.
function M.cached(get)
 local state = {keys={}, values={}}
 local function observed(key)
  local value = get(key)
  if state.values[key] == nil then state.keys[#state.keys+1] = key end
  state.values[key] = value
  return value
 end
 function state:read(page, view)
  local changed = self.page ~= page or self.view ~= view or not self.controls
  if not changed then
   for i=1,#self.keys do
    local key = self.keys[i]
    if get(key) ~= self.values[key] then changed = true; break end
   end
  end
  if changed then
   for i=#self.keys,1,-1 do self.values[self.keys[i]]=nil;self.keys[i]=nil end
   self.controls = M.for_page(page, view, observed)
   self.page, self.view = page, view
  end
  return self.controls
 end
 return state
end
return M
