-- GPL-3.0-or-later. Shared routing, independent display selections/subpages.
local R=dofile(LockOn_Options.script_path..'Systems/Display_Routing.lua')
local C=dofile(LockOn_Options.script_path..'Systems/MFD_Controls.lua')
local layout=dofile(LockOn_Options.script_path..'MFD_COMMON/display_layout.lua')
local attack=dofile(LockOn_Options.script_path..'Systems/Attack_Display.lua')
local M={}
function M.new(param,send,ground_override)
 local s={panels={},held={},forwarded={},powered=false}
 local handles = {}
 local function handle(key)
  if not handles[key] then handles[key] = param(key) end
  return handles[key]
 end
 local function get(k)return handle(k):get()end
 local function put(k,v)handle(k):set(v)end
 local sync_role
 local function page_available(panel,page)
  local ag=get('HUD_MODE')==7
  if page==R.pages.nav then return panel~=3 and (not ag or panel~=4) end
  if page==R.pages.ground then return ag and panel==4 end
  if page==R.pages.atk or page==R.pages.tsd then return not ag end
  return R.suffix[page]~=nil
 end
 local function control(panel,b)
  local p=s.panels[panel]
  local action=p.controls:read(p.page,p.view)[b]
  if action and action.action=='page' and not page_available(panel,action.value) then return end
  return action
 end
 for i,name in ipairs(R.panels)do
  local p=R.defaults[i]
  s.panels[i]={page=p,last=p,view=0,controls=C.cached(get),
   labels={},selections={},outputs={}}
  put('F22_SMS_UI_PAGE_'..name,0)
  for b=1,20 do
   local prefix='F22_MFD_'..name
   s.panels[i].outputs[b]={key=prefix..'_KEY_'..b,span=prefix..'_SPAN_'..b,selected=prefix..'_SEL_'..b}
   put('F22_MFD_'..name..'_KEY_'..b,'');put('F22_MFD_'..name..'_SEL_'..b,0)
   put('F22_MFD_'..name..'_SPAN_'..b,layout.label_span(''))
  end
  for page in pairs(R.suffix)do put(R.flag(name,page),0)end
 end
 put('F22_MFD_CONTROLS_ENABLED',0)
 put('F22_MFD_LABEL_ONE',1);put('F22_MFD_LAYOUT_READY',1);put('F22_DEF_DISPLAY_RANGE_NM',40)
 put('F22_SMS_AA_CONTEXT',0);put('F22_SMS_PROGRAM_PAGE',0)
 -- The attack format owns its range scale; it never follows the radar/TSD range.
 put('F22_ATK_RANGE_NM',attack.default_range)
 function s:release_panel(panel)
  for button=1,20 do
   local key=panel..':'..button
   local owner=self.forwarded[key]
   if owner then send(owner.device,owner.command,0);self.forwarded[key]=nil end
  end
 end
 local function data_view()
  if get('HUD_MODE')~=7 then return false end
  for panel=1,4 do
   local p=s.panels[panel]
   if p.page==R.pages.ground and p.view==2 then return true end
  end
  return false
 end
 local function data_view_changed(previous)
  local requested=data_view()
  -- Only a pilot page transition issues control intent. Publish/update must
  -- not undo the saved DATA key by repeatedly enforcing display page state.
  if previous~=requested and get('F22_AG_GAIN_INDEX')>=1
   and (get('F22_AG_DATA')>.5)~=requested then
   send('RADAR_COMPUTER',10640,1);send('RADAR_COMPUTER',10640,0)
  end
 end
 function s:select(panel,page)
  local p=self.panels[panel]
  if not page_available(panel,page) then return end
  local previous=data_view()
  if p.page~=page or p.view~=0 then self:release_panel(panel)end
  if page==R.pages.menu and p.page~=R.pages.menu then p.last=p.page end
  p.page=page;p.view=0;data_view_changed(previous);self:publish()
 end
 local actions={}
 actions.menu=function(panel) s:select(panel,R.pages.menu)end
 actions['return']=function(panel,p) s:select(panel,p.last)end
 actions.page=function(panel,_,a) s:select(panel,a.value)end
 actions.view=function(panel,p,a)
  local previous=data_view()
  s:release_panel(panel);p.view=a.view or a.value
  data_view_changed(previous);s:publish()
 end
 actions.ground_override=function()ground_override()end
 local function step_def_range(direction)
  local ranges={5,10,20,40,80,160};local value=get('F22_DEF_DISPLAY_RANGE_NM');local index=4
  for i,n in ipairs(ranges)do if n==value then index=i end end
  put('F22_DEF_DISPLAY_RANGE_NM',ranges[math.max(1,math.min(#ranges,index+direction))])
 end
 local function step_atk_range(direction)
  put('F22_ATK_RANGE_NM',attack.step_range(get('F22_ATK_RANGE_NM'),direction))
 end
 actions.def_range=function(_,_,a)step_def_range(a.value)end
 actions.atk_range=function(_,_,a)step_atk_range(a.value)end
 function s:step_focused_range(direction)
  if not self.powered or (direction~=1 and direction~=-1)then return end
  local focus=get('F22_SOI')
  for panel,id in ipairs(R.focus_by_panel)do
   if id==focus then
    local page=self.panels[panel].page
    if page==R.pages.atk then step_atk_range(direction)
    elseif page==R.pages.def then step_def_range(direction)end
    return
   end
  end
 end
 actions.stores_edit=function(panel,p,a)
  s:release_panel(panel);p.view=a.value;s:publish()
  local open=get('F22_UFC_PAGE')=='STORES'
  if open~=(a.value==1)then send('ICP_SYSTEM',10989,1);send('ICP_SYSTEM',10989,0)end
 end
 local function action_name(a)
  if a.action then return a.action end
  if a.page==0 then return 'menu' end
  if a.view then return 'view' end
 end
 local function execute(panel,p,a,key)
  local action=actions[action_name(a)]
  if action then action(panel,p,a)
  elseif a.device then
   if not a.pulse then s.forwarded[key]=a end
   send(a.device,a.command,a.value or 1)
   if a.home or a.show_view then actions.view(panel,p,{view=a.show_view or 0}) end
  end
 end
 function s:button(panel,b,down)
  local key=panel..':'..b
  if not down then
   self.held[key]=nil
   local owner=self.forwarded[key];self.forwarded[key]=nil
   if owner then send(owner.device,owner.command,0)end
   return
  end
  if self.held[key]or not self.powered then return end
  self.held[key]=true
  sync_role()
  local p=self.panels[panel];local a=control(panel,b)
  if not a or a.condition and get(a.condition)<.5 then return end
  -- DEF has its own bezel actions. Use DMS to select it as SOI explicitly.
  if p.page~=R.pages.def and (a.action~='page' or a.value~=R.pages.def) then
   send('COMBAT_SYSTEM',10742,R.focus_by_panel[panel])
  end
  -- Absorb the focus change this press caused (the dispatch is synchronous) so
  -- update() does not release the key that is still held on this panel.
  local focus=get('F22_SOI')
  if self.focus~=nil and focus~=self.focus then
   for other=1,4 do if other~=panel then self:release_panel(other)end end
  end
  self.focus=focus
  execute(panel,p,a,key)
  self:publish()
 end
 local function publish_format(index,name,p)
  local presented=-1
  if s.powered then presented=p.page
  elseif s.limited and index==1 then presented=R.pages.eng end
  put('F22_'..name..'_PRESENTED_FORMAT',presented)
  put('F22_'..name..'_FORMAT',p.page);put('F22_'..name..'_VIEW',p.view)
  if name=='PMFD' then put('F22_PMFD_PAGE',p.page)
  else put(name..'_PAGE',R.legacy[p.page])end
  for page in pairs(R.suffix)do put(R.flag(name,page),R.shows(page,presented)and 1 or 0)end
 end
 local function publish_subpages(name,p)
  put('F22_SMS_UI_PAGE_'..name,p.page==R.pages.stores and p.view or 0)
  put('F22_DEF_DETAIL_'..name,p.page==R.pages.def and p.view or 0)
  put(name..'_MASK',s.powered and get('MFD_OPACITY')>0 and R.scope[p.page] and 1 or 0)
 end
 local function button_label(panel,a)
  if not s.powered or not a then return ''end
  if a.condition and get(a.condition)<.5 then return ''end
  if a.action=='page' and not page_available(panel,a.value) then return ''end
  local label=a.label
  if not label and a.parameter then label=get(a.parameter)end
  return type(label)=='string'and label or''
 end
 local function button_selected(a)
  if not a then return false end
  if a.selected_parameter then
   local value=get(a.selected_parameter)
   if a.selected_value~=nil then return value==a.selected_value end
   return value>.5
  end
  return a.selected or false
 end
 local function publish_controls(panel,name,p)
  local controls=p.controls:read(p.page,p.view)
  local track_pair=controls[4] and controls[4].track_step==-1
   and controls[5] and controls[5].track_step==1
  put('F22_MFD_'..name..'_TRACK_PAIR',s.powered and track_pair and 1 or 0)
  for b=1,20 do
   local a=controls[b];local label=button_label(panel,a)
   local output=p.outputs[b]
   -- Label/span/selection outputs have one owner. Read selections every update,
   -- and publish changes immediately without repeating identical native writes.
   if p.labels[b] ~= label then
    put(output.key,label);put(output.span,layout.label_span(label))
    p.labels[b]=label
   end
   local selected=label~='' and button_selected(a) and 1 or 0
   if p.selections[b] ~= selected then
    put(output.selected,selected);p.selections[b]=selected
   end
  end
 end
 function s:publish()
  local any_stores=false
  for i,name in ipairs(R.panels)do
   local p=self.panels[i]
   publish_format(i,name,p);publish_subpages(name,p);publish_controls(i,name,p)
   if self.powered and p.page==R.pages.stores then any_stores=true end
  end
  local aa=get('HUD_MODE')>=2 and get('HUD_MODE')<=6
  put('F22_SMS_PROGRAM_PAGE',any_stores and not aa and 1 or 0);put('F22_SMS_AA_CONTEXT',aa and 1 or 0)
 end
 sync_role=function()
  local role=get('HUD_MODE')==7 and'AG'or'AA'
  if s.role==role then return end
  local previous=s.role
  for panel=1,4 do s:release_panel(panel)end
  if role=='AG' or previous=='AG' then
   local pages=role=='AG' and {R.pages.nav,R.pages.def,R.pages.stores,R.pages.ground} or R.defaults
   for index,p in ipairs(s.panels) do
    p.page,p.last,p.view=pages[index],pages[index],0
   end
  end
  s.role=role
 end
 function s:update(powered,limited)
  if self.powered and not powered then
   for key,owner in pairs(self.forwarded)do send(owner.device,owner.command,0);self.forwarded[key]=nil end
   self.held={}
  end
  local focus=get('F22_SOI')
  if self.focus~=nil and focus~=self.focus then
   for panel=1,4 do self:release_panel(panel)end
  end
  self.focus=focus
  sync_role()
  local enabled=powered==true
  if self.powered~=enabled then put('F22_MFD_CONTROLS_ENABLED',enabled and 1 or 0) end
  self.powered=enabled;self.limited=limited==true and not enabled;self:publish()
 end
 return s
end
return M
