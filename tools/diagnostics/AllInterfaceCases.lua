-- GPL-3.0-or-later. Real bezel command identities and encoded mouse edges.
-- Exercises shared routing/readbacks, not rendered pixel/font or VR geometry.
local M = {fields={},cases={}}
local panels = {{'LMFD',5,3000},{'RMFD',5,3020},{'CMFD',5,3040},{'PMFD',6,3000}}
local pages = {1,7,6,13,11,8,9,10,12,14}
local buttons = {[0]=13}
for i,page in ipairs(pages) do buttons[page]=i end
for _,name in ipairs({'MAIN_POWER','F22_SOI','F22_CM_NORMAL_BANK','EFM_NWS_SELECTED',
    'HUD_NWS_ACTIVE','EFM_GROUND_VALID','EFM_WEIGHT_ON_WHEELS','EFM_PHYSICAL_VALID',
    'EFM_POWER_OWNER','EFM_PHYSICAL_STAMP','EFM_PHYSICAL_CLOCK_KIND','F22_AP_CLOCK',
    'F22_NAV_DESIGNATED','HUD_AG_TARGET_VALID'}) do M.fields[#M.fields+1]=name end
for _,panel in ipairs(panels) do
    for _,suffix in ipairs({'FORMAT','VIEW','PRESENTED_FORMAT'}) do
        M.fields[#M.fields+1]='F22_'..panel[1]..'_'..suffix
    end
end
local function finite(v) return type(v)=='number' and v==v and math.abs(v)<1e12 end
local function frame(s,ground)
    return s.EFM_POWER_OWNER==1 and s.EFM_PHYSICAL_VALID==1 and s.MAIN_POWER==1
        and s.EFM_PHYSICAL_CLOCK_KIND==1 and finite(s.F22_AP_CLOCK) and finite(s.EFM_PHYSICAL_STAMP)
        and s.F22_AP_CLOCK-s.EFM_PHYSICAL_STAMP>=0 and s.F22_AP_CLOCK-s.EFM_PHYSICAL_STAMP<=.25
        and s.EFM_GROUND_VALID==1 and s.EFM_WEIGHT_ON_WHEELS==(ground and 1 or 0)
end
local function edge(ctx,panel,button,down)
    ctx.command(panel[2],panel[3]+button,panel[2]+(down and .375 or .25))
end
local function click(ctx,panel,button)
    edge(ctx,panel,button,true);edge(ctx,panel,button,false)
end
local function focus(ctx,value)
    local command=({10704,10706,10707,10705})[value]
    if command then ctx.press(16,command)
    elseif value==5 then click(ctx,panels[3],13);click(ctx,panels[3],12) end
end
local function select(ctx,panel,page)
    click(ctx,panel,13)
    if page~=0 and buttons[page] then click(ctx,panel,buttons[page]) end
end
local function stage(plan,send,check,reason,dwell)
    plan[#plan+1]={send=send,check=check,reason=reason,dwell=dwell or .2}
end
local function step(ctx,s)
    local d=ctx.data
    if d.failure then return 'FAIL',d.failure end
    local current=d.plan[d.index]
    if current.check(ctx,s) then
        d.valid_since=d.valid_since or s.time
        if s.time-d.valid_since<current.dwell then return end
        d.index,d.valid_since=d.index+1,nil
        if d.index>#d.plan then return 'PASS','pilot_controls_observed_and_restored' end
        d.since=s.time;d.plan[d.index].send(ctx,s)
    else d.valid_since=nil end
    if s.time-d.since>4 then return 'FAIL',current.reason end
end
local function start_plan(ctx,s,builder)
    local d=ctx.data
    d.plan,d.index,d.since={},1,s.time
    builder(ctx,s,d.plan)
    if not d.failure then d.plan[1].send(ctx,s) end
end
local function panel_state(ctx,s,panel,page)
    if s.MAIN_POWER~=1 or s['F22_'..panel[1]..'_FORMAT']~=page
        or s['F22_'..panel[1]..'_PRESENTED_FORMAT']~=page then return false end
    for _,other in ipairs(panels) do
        if other~=panel and s['F22_'..other[1]..'_FORMAT']~=ctx.data.formats[other[1]] then return false end
    end
    return true
end
local function save_panel(ctx,s,panel)
    local d=ctx.data
    d.original,d.soi=s['F22_'..panel[1]..'_FORMAT'],s.F22_SOI
    d.formats={}
    for _,other in ipairs(panels) do d.formats[other[1]]=s['F22_'..other[1]..'_FORMAT'] end
    if not buttons[d.original] then d.failure='initial_display_format_unavailable' end
end
local function page_stage(plan,panel,button,page)
    stage(plan,function(ctx)click(ctx,panel,button)end,
        function(ctx,s)return panel_state(ctx,s,panel,page)end,'bezel_page_not_observed')
end
local function menu_plan(ctx,s,plan,panel)
    save_panel(ctx,s,panel)
    page_stage(plan,panel,13,0)
    for button,page in ipairs(pages) do
        page_stage(plan,panel,button,page)
        page_stage(plan,panel,13,0)
        page_stage(plan,panel,12,page)
        page_stage(plan,panel,13,0)
    end
    if ctx.data.original~=0 then page_stage(plan,panel,buttons[ctx.data.original],ctx.data.original) end
end
local function cleanup_panel(ctx,s,panel)
    for _,button in ipairs({1,12,13}) do edge(ctx,panel,button,false) end
    if buttons[ctx.data.original] then select(ctx,panel,ctx.data.original) end
    focus(ctx,ctx.data.soi)
    local bank=s.F22_CM_NORMAL_BANK
    if ctx.data.bank and finite(bank) and bank>=1 and bank<=10 and bank%1==0 then
        for _=1,(ctx.data.bank-bank)%10 do ctx.press(20,11105) end
    end
end
local function bank_stage(plan,panel,send,expected,reason,dwell)
    stage(plan,send,function(ctx,s)
        return panel_state(ctx,s,panel,13) and s.F22_CM_NORMAL_BANK==expected
    end,reason,dwell)
end
local function held_transition(plan,panel,kind,expected)
    if kind=='page' then
        page_stage(plan,panel,13,0)
        stage(plan,function(ctx)edge(ctx,panel,1,false)end,
            function(_,s)return s.F22_CM_NORMAL_BANK==expected end,'page_change_repeated_bank')
        page_stage(plan,panel,4,13)
    else
        stage(plan,function(ctx)ctx.press(16,10704)end,
            function(_,s)return s.F22_SOI==1 and s.F22_CM_NORMAL_BANK==expected end,'focus_change_failed')
        stage(plan,function(ctx)edge(ctx,panel,1,false)end,
            function(_,s)return s.F22_CM_NORMAL_BANK==expected end,'focus_change_repeated_bank')
    end
end
local function held_plan(ctx,s,plan,panel,kind)
    save_panel(ctx,s,panel)
    local bank=s.F22_CM_NORMAL_BANK
    if not finite(bank) or bank<1 or bank>10 or bank%1~=0 then
        ctx.data.failure='initial_bank_unavailable';return
    end
    ctx.data.bank=bank
    local first,second=bank%10+1,(bank+1)%10+1
    page_stage(plan,panel,13,0);page_stage(plan,panel,4,13)
    bank_stage(plan,panel,function(c)edge(c,panel,1,true)end,first,'held_bank_not_forwarded')
    bank_stage(plan,panel,function(c)edge(c,panel,1,true)end,first,'held_down_repeated_bank',.6)
    held_transition(plan,panel,kind,first)
    bank_stage(plan,panel,function(c)click(c,panel,1)end,second,'original_owner_release_not_rearmed')
    bank_stage(plan,panel,function(c)
        for _=1,8 do click(c,panel,1) end
    end,bank,'bank_not_restored')
    stage(plan,function(c)select(c,panel,ctx.data.original)end,
        function(c,value)return panel_state(c,value,panel,c.data.original)end,'format_not_restored')
end
for _,panel in ipairs(panels) do
    M.cases[#M.cases+1]={id='interface.'..panel[1]:lower()..'_menu_roundtrip',timeout=45,
        start=function(ctx,s)start_plan(ctx,s,function(c,value,plan)menu_plan(c,value,plan,panel)end)end,
        step=step,cleanup=function(ctx,s)cleanup_panel(ctx,s,panel)end}
    for _,kind in ipairs({'page','focus'}) do
        M.cases[#M.cases+1]={id='interface.'..panel[1]:lower()..'_held_'..kind,timeout=18,
            start=function(ctx,s)start_plan(ctx,s,function(c,value,plan)held_plan(c,value,plan,panel,kind)end)end,
            step=step,cleanup=function(ctx,s)cleanup_panel(ctx,s,panel)end}
    end
end
local function nws_matches(s,target,ground)
    return frame(s,ground) and s.EFM_NWS_SELECTED==target and s.HUD_NWS_ACTIVE==(ground and target or 0)
end
local function ground_plan(ctx,s,plan)
    local initial=s.EFM_NWS_SELECTED
    if not frame(s,true) or (initial~=0 and initial~=1) then ctx.data.failure='ground_steering_unavailable';return end
    ctx.data.nws=initial
    stage(plan,function(c)c.command(16,10714,1)end,
        function(_,value)return nws_matches(value,1-initial,true)end,'ground_nws_not_toggled')
    stage(plan,function(c)c.command(16,10714,1)end,
        function(_,value)return nws_matches(value,1-initial,true)end,'held_ground_nws_repeated',.8)
    stage(plan,function(c)c.command(16,10714,0)end,
        function(_,value)return nws_matches(value,1-initial,true)end,'ground_release_repeated_nws')
    stage(plan,function(c)c.press(16,10714)end,
        function(_,value)return nws_matches(value,initial,true)end,'ground_nws_not_restored')
end
M.cases[#M.cases+1]={id='interface.ground_nws_hold_restore',ground=true,timeout=10,
    start=function(ctx,s)start_plan(ctx,s,ground_plan)end,step=step,
    cleanup=function(ctx,s)
        ctx.command(16,10714,0)
        if frame(s,true) and ctx.data.nws~=nil and s.EFM_NWS_SELECTED~=ctx.data.nws then ctx.press(16,10714) end
    end}
local function air_plan(ctx,s,plan)
    ctx.data.nws,ctx.data.designated=s.EFM_NWS_SELECTED,s.F22_NAV_DESIGNATED
    if not frame(s,false) or (ctx.data.nws~=0 and ctx.data.nws~=1) then
        ctx.data.failure='airborne_steering_unavailable';return
    end
    stage(plan,function(c)c.press(8,10841)end,
        function(_,value)return value.F22_NAV_DESIGNATED==1 and value.HUD_AG_TARGET_VALID==1 end,
        'waypoint_designation_not_established')
    stage(plan,function(c)c.press(16,10714)end,function(c,value)
        return nws_matches(value,c.data.nws,false) and value.F22_NAV_DESIGNATED==0 and value.HUD_AG_TARGET_VALID==0
    end,'airborne_tap_did_not_clear_designation_or_changed_nws')
    if ctx.data.designated==1 then
        stage(plan,function(c)c.press(8,10841)end,
            function(_,value)return value.F22_NAV_DESIGNATED==1 end,'prior_designation_not_restored')
    end
end
M.cases[#M.cases+1]={id='interface.airborne_undesignate',timeout=12,
    start=function(ctx,s)start_plan(ctx,s,air_plan)end,step=step,
    cleanup=function(ctx,s)
        ctx.command(16,10714,0)
        if ctx.data.designated==1 and s.F22_NAV_DESIGNATED~=1 then ctx.press(8,10841) end
    end}
return M
