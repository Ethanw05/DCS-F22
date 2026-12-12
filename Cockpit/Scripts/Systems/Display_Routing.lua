-- GPL-3.0-or-later. One format contract for all four main displays.
local P={menu=0,tsd=1,stores=6,nav=7,eng=8,fcs=9,fuel=10,adi=11,checks=12,def=13,irst=14,atk=15,ground=16}
local M={pages=P,panels={'LMFD','RMFD','CMFD','PMFD'},
 -- Power-up formats by physical role (Brower, Avionics Handbook ch.32): left
 -- Attack, right Defensive, lower-centre stores/expendables, primary 8x8 TSD.
 defaults={P.atk,P.def,P.stores,P.tsd},
 -- Top row, left systems column, right navigation column, then bottom shortcuts.
 menu_keys={[1]=P.atk,[3]=P.tsd,[5]=P.def,
  [20]=P.eng,[19]=P.fcs,[18]=P.fuel,[17]=P.stores,[16]=P.irst,
  [6]=P.nav,[7]=P.adi,
  [14]=P.checks},
 suffix={[0]='MENU_PAGE',[1]='RDR_PAGE',[6]='BAY_PAGE',[7]='HSI_PAGE',[8]='ENG_PAGE',
  [9]='FCS_PAGE',[10]='FUEL_PAGE',[11]='ADI_PAGE',[12]='CHECKLIST_PAGE',[13]='RWR_PAGE',[14]='IRST_PAGE',
  [15]='ATK_PAGE',[16]='GROUND_PAGE'},
 names={[0]='MENU',[1]='TSD',[6]='STORES',[7]='NAV',[8]='ENG',[9]='FCS',[10]='FUEL',
  [11]='ADI',[12]='CHECKS',[13]='DEF',[14]='IRST',[15]='ATK',[16]='A/G RDR'},
 -- TSD, ATK and A/G radar all support radar cursor focus.
 scope={[1]=1,[15]=1,[16]=1},
 primary_bezel_first=11201,primary_bezel_last=11220,primary_menu=11221,
 focus_by_panel={3,4,5,2},focused_range_command=11223,
 stores_ufc={first_option=11420,last_option=11423,clear=11424,enter=10994}}
function M.flag(panel,page)
 if panel=='PMFD'and page==P.stores then return 'PMFD_STORES_PAGE'end
 return panel..'_'..assert(M.suffix[page],'unknown MFD format')
end
-- True when the presented format lights the given format's elements.
function M.shows(page,presented)
 return presented==page or page==P.tsd and presented==P.atk
end
M.formats={};for page in pairs(M.suffix)do M.formats[page]=M.flag('PMFD',page)end
function M.supply(current, values)
 local main = current and values.MAIN_POWER == 1
 local spool = values.APU_RPM_STATE -- 0..1 achieved APU spool
 local limited = current and values.MAIN_POWER == 0 and values.BATTERY_POWER == 1
     and type(spool) == 'number' and spool >= 0.5 and spool <= 1
 return main, limited
end
-- Historical side-page transport is retained for external consumers.
M.legacy={[0]=0,[1]=9,[6]=5,[7]=8,[8]=1,[9]=2,[10]=3,[11]=4,[12]=6,[13]=7,[14]=10,[15]=9,[16]=9}
return M
