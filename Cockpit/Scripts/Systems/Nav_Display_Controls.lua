-- GPL-3.0-or-later. One physical-bezel contract for NAV labels and actions.
local command=dofile(LockOn_Options.script_path..'Systems/Nav_Commands.lua')
local controls={
 [1]={label='WPT',device='NAV_SYSTEM',command=command.source_select,value=0,pulse=true,selected_parameter='F22_NAV_SOURCE',selected_value=0},
 [2]={label='TCN',device='NAV_SYSTEM',command=command.source_select,value=1,pulse=true,selected_parameter='F22_NAV_SOURCE',selected_value=1},
 [3]={label='ILS',device='NAV_SYSTEM',command=command.ils_overlay,selected_parameter='F22_NAV_ILS_OVERLAY'},
 [4]={label='AUTO',device='NAV_SYSTEM',command=command.auto,selected_parameter='F22_NAV_AUTO',condition='F22_NAV_ROUTE_SELECTED'},
 [6]={label='PREV',device='NAV_SYSTEM',command=command.previous},
 [7]={label='NEXT',device='NAV_SYSTEM',command=command.next},
 [8]={label='DESG',device='NAV_SYSTEM',command=command.designate},
 [9]={label='D-TO',device='NAV_SYSTEM',command=command.direct},
 [10]={label='MARK',device='NAV_SYSTEM',command=command.mark_and_select,show_view=4},
 [11]={label='FIELDS',device='NAV_SYSTEM',command=command.airfield_nearest,show_view=5},
 [12]={label='RECOVER',device='NAV_SYSTEM',command=command.recover,show_view=5},
 [13]={label='MENU',page=0},
 [14]={label='RNG+',device='NAV_SYSTEM',command=command.range_out},
 [15]={label='RNG-',device='NAV_SYSTEM',command=command.range_in},
 [16]={label='LIST',device='NAV_SYSTEM',command=command.list_open,show_view=1},
 [17]={label='UNDESG',device='NAV_SYSTEM',command=command.undesignate,condition='F22_NAV_DESIGNATION_ACTIVE'},
 [18]={parameter='F22_NAV_MAP_TEXT',device='NAV_SYSTEM',command=command.map_orientation},
}
local pages={[0]={}}
for button,row in pairs(controls)do pages[0][button]=row end
for view=1,3 do
 pages[view]={
  [13]={label='MENU',page=0},[2]={label='WPT',device='NAV_SYSTEM',command=command.list_open,show_view=1},[3]={label='TCN',view=2},[4]={label='ILS',view=3},
  [12]={label='RTN',view=0},[6]={label='UFC',device='ICP_SYSTEM',command=11029+view},
 }
 if view==1 then
  pages[view][19]={label='PREV',device='NAV_SYSTEM',command=command.list_previous}
  pages[view][20]={label='NEXT',device='NAV_SYSTEM',command=command.list_next}
  pages[view][7]={label='MARKS',view=4}
  pages[view][9]={label='PLAN',device='ICP_SYSTEM',command=11404}
  pages[view][10]={label='GO',device='NAV_SYSTEM',command=command.list_go,show_view=0,condition='F22_NAV_LIST_VALID'}
 end
 if view==2 then
  pages[view][6]={label='UFC',device='ICP_SYSTEM',command=11409}
  pages[view][7]={label='MODE',device='FLIGHT_GUIDANCE',command=10936}
 end
 if view==3 then pages[view][6]={label='UFC',device='ICP_SYSTEM',command=11403}end
 if view==2 then pages[view][8]={label='OBS',device='FLIGHT_GUIDANCE',command=10948,selected_parameter='F22_NAV_OBS'}end
end
pages[4]={
 [13]={label='MENU',page=0},[12]={label='RTN',view=0},
 [6]={label='UFC',device='ICP_SYSTEM',command=11034},
 [7]={label='MARK OWN',device='NAV_SYSTEM',command=command.mark_capture},
 [8]={label='MARK TGT',device='NAV_SYSTEM',command=command.mark_target},
 [9]={label='D-TO',device='NAV_SYSTEM',command=command.mark_direct,show_view=0},
 [10]={label='SAVE WPT',device='NAV_SYSTEM',command=command.mark_to_waypoint},
 [19]={label='PREV',device='NAV_SYSTEM',command=command.mark_previous},
 [20]={label='NEXT',device='NAV_SYSTEM',command=command.mark_next},
}
pages[5]={
 [13]={label='MENU',page=0},[12]={label='RTN',view=0},
 [6]={label='NEAREST',device='NAV_SYSTEM',command=command.airfield_nearest},
 [7]={label='RUNWAY',device='NAV_SYSTEM',command=command.runway_next},
 [8]={label='LOAD ILS',device='NAV_SYSTEM',command=command.recovery_select,value=2,condition='F22_APP_ILS_KHZ'},
 [9]={label='LOAD TCN',device='NAV_SYSTEM',command=command.recovery_select,value=1,condition='F22_APP_TCN_TUNE'},
 [10]={label='GO',device='NAV_SYSTEM',command=command.destination_activate,condition='F22_APP_RUNWAY_VALID'},
 [18]={label='SET HOME',device='NAV_SYSTEM',command=command.home_field,condition='F22_APP_RUNWAY_VALID'},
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
 if not get or view~=3 then return page end
 local result={};for button,row in pairs(page)do result[button]=row end
 result[7]={label='FD',device='FLIGHT_GUIDANCE',command=11037,pulse=true,
  value=1-get('F22_APPROACH_FD'),selected=get('F22_APPROACH_FD')==1,x=.86,y=.14}
 return result
end
return controls
