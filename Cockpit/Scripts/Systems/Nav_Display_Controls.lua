-- GPL-3.0-or-later. One physical-bezel contract for NAV labels and actions.
local command=dofile(LockOn_Options.script_path..'Systems/Nav_Commands.lua')
local controls={
 [1]={label='SEQ1',device='NAV_SYSTEM',command=command.sequence_display,selected_parameter='F22_NAV_SEQUENCE_VISIBLE'},
 [2]={label='PLAN',device='ICP_SYSTEM',command=11404},
 [12]={parameter='F22_NAV_MAP_TEXT',device='NAV_SYSTEM',command=command.map_orientation},
 [4]={label='TUNE',device='ICP_SYSTEM',command=11031},
 [3]={label='DEST',view=5},
 [13]={label='MENU',page=0},
 [16]={label='HDG',device='ICP_SYSTEM',command=11033},
 [11]={label='DATA',view=1},
 [5]={label='MARK/TIME',view=4},
 [6]={label='NAV',device='NAV_SYSTEM',command=command.source_select,value=0,pulse=true,selected_parameter='F22_NAV_SOURCE',selected_value=0},
 [7]={label='TCN',device='NAV_SYSTEM',command=command.source_select,value=1,pulse=true,selected_parameter='F22_NAV_SOURCE',selected_value=1},
 [8]={label='ILS',device='NAV_SYSTEM',command=command.source_select,value=2,pulse=true,selected_parameter='F22_NAV_SOURCE',selected_value=2},
 [9]={label='WPDSG',device='NAV_SYSTEM',command=command.designate},
 [10]={label='UNDESG',device='NAV_SYSTEM',command=command.undesignate,condition='F22_NAV_DESIGNATION_ACTIVE'},
 [17]={label='D-TO',device='NAV_SYSTEM',command=command.direct},
 [18]={parameter='F22_NAV_AUTO_TEXT',device='NAV_SYSTEM',command=command.auto,condition='F22_NAV_ROUTE_SELECTED'},
 [15]={label='RNG-',device='NAV_SYSTEM',command=command.range_in},
 [14]={label='RNG+',device='NAV_SYSTEM',command=command.range_out},
 [19]={label='PREV',device='NAV_SYSTEM',command=command.previous},
 [20]={label='NEXT',device='NAV_SYSTEM',command=command.next},
}
local pages={[0]={}}
for button,row in pairs(controls)do pages[0][button]=row end
for view=1,3 do
 pages[view]={
  [13]={label='MENU',page=0},[2]={label='WYPT',view=1},[3]={label='TCN',view=2},[4]={label='ILS',view=3},
  [12]={label='RTN',view=0},[6]={label='UFC',device='ICP_SYSTEM',command=11029+view},
 }
 if view==1 then
  pages[view][19]=controls[19];pages[view][20]=controls[20]
 end
 if view==2 then
  pages[view][6]={label='UFC',device='ICP_SYSTEM',command=11409}
  pages[view][7]={label='MODE',device='FLIGHT_GUIDANCE',command=10936}
 end
 if view==3 then pages[view][6]={label='UFC',device='ICP_SYSTEM',command=11403}end
 if view==1 or view==2 then pages[view][8]={label='OBS',device='FLIGHT_GUIDANCE',command=10948,selected_parameter='F22_NAV_OBS'}end
end
pages[4]={
 [13]={label='MENU',page=0},[12]={label='RTN',view=0},
 [6]={label='UFC',device='ICP_SYSTEM',command=11034},
 [7]={label='MARK OWN',device='NAV_SYSTEM',command=command.mark_capture},
 [8]={label='MARK TGT',device='NAV_SYSTEM',command=command.mark_target},
 [9]={label='M-TO',device='NAV_SYSTEM',command=command.mark_direct},
 [19]={label='PREV',device='NAV_SYSTEM',command=command.mark_previous},
 [20]={label='NEXT',device='NAV_SYSTEM',command=command.mark_next},
}
pages[5]={
 [13]={label='MENU',page=0},[12]={label='RTN',view=0},
 [6]={label='NEAREST',device='NAV_SYSTEM',command=command.airfield_nearest},
 [7]={label='RUNWAY',device='NAV_SYSTEM',command=command.runway_next},
 [8]={label='LOAD ILS',device='NAV_SYSTEM',command=command.recovery_select,value=2,condition='F22_APP_ILS_KHZ'},
 [9]={label='LOAD TCN',device='NAV_SYSTEM',command=command.recovery_select,value=1,condition='F22_APP_TCN_TUNE'},
 [10]={label='SET DEST',device='NAV_SYSTEM',command=command.destination_activate,condition='F22_APP_RUNWAY_VALID'},
 [19]={label='PREV FLD',device='NAV_SYSTEM',command=command.airfield_previous},
 [20]={label='NEXT FLD',device='NAV_SYSTEM',command=command.airfield_next},
}
pages[3][8]={label='IDENT',device='ICP_SYSTEM',command=11405}
pages[3][9]={label='MINIMA',device='ICP_SYSTEM',command=11406}
pages[3][16]={label='TOOLS',device='ICP_SYSTEM',command=11408}
pages[3][17]={label='PROC',device='ICP_SYSTEM',command=11407}
pages[3][18]={label='GO ARND',device='NAV_SYSTEM',command=command.approach_missed}
pages[3][19]={label='CANCEL',device='NAV_SYSTEM',command=command.approach_cancel}
local top={-.565,-.2825,0,.2825,.565}
local side={.42,.14,-.14,-.42,-.70}
for _,page in pairs(pages)do for button,row in pairs(page)do
 if button<=5 then row.x,row.y=top[button],.92
 elseif button<=10 then row.x,row.y=.86,side[button-5]
 elseif button<=15 then row.x,row.y=top[16-button],-.92
 else row.x,row.y=-.88,side[21-button]end
end end
function controls.for_page(view,get)
 local page=pages[view]or pages[0]
 if not get or view~=0 and view~=3 then return page end
 local result={};for button,row in pairs(page)do result[button]=row end
 if view==0 then
  local source,support=get('F22_NAV_SOURCE'),get('F22_ILS_SUPPORT_SOURCE')
  result[4]={label='TUNE',device='ICP_SYSTEM',command=source==2 and 11403 or source==1 and 11409 or 11031,x=.2825,y=.92}
  result[8]={label=support==0 and 'ILS/NAV' or 'ILS/TCN',device='NAV_SYSTEM',command=command.ils_select,
   value=source==2 and 1-support or support,pulse=true,selected=source==2,x=.86,y=-.14}
 else
  result[7]={label='FD',device='FLIGHT_GUIDANCE',command=11037,pulse=true,
   value=1-get('F22_APPROACH_FD'),selected=get('F22_APPROACH_FD')==1,x=.86,y=.14}
 end
 return result
end
return controls
