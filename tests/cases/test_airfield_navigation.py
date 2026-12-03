"""Runway endpoints and runway range must not masquerade as radio measurements."""
import unittest
from host import Host


class Airfields(unittest.TestCase):
    def test_runway_ends_selection_range_and_missing_terrain(self):
        h=Host()
        h.execute('''
        local A=dofile(LockOn_Options.script_path..'Systems/Airfield_Navigation.lua')
        local function get(k)return get_param_handle(k):get()end
        local function put(k,v)get_param_handle(k):set(v)end
        put('MAIN_POWER',1);put('F22_NAV_SCALE_NM',5)
        local t={GetTerrainConfig=function()return {
            [4]={names={en='Nellis'},roadnet='n'},[5]={names={en='Closed'},roadnet='c',abandoned=true},
            [6]={names={en='No runways'},roadnet='empty'}}end,
            getRunwayList=function(id)if id~='n' then return {} end
            return {{edge1x=0,edge1y=0,edge2x=3000,edge2y=0,edge1name='36',edge2name='18'}}end,
            GetHeight=function()return 500 end}
        local a=A.new(t);assert(#a.fields==1)
        local own={position_valid=true,x=-1852,y=0,heading=0,track=0}
        a:publish(get,put,own)
        assert(get('F22_APP_FIELD_TEXT')=='NELLIS' and get('F22_APP_RUNWAY_TEXT')=='RWY 36')
        assert(get('F22_APP_RWY_DRAW')==0,'preview is not the committed destination')
        assert(a:activate());a:publish(get,put,own)
        assert(get('F22_APP_RUNWAY_COURSE_TRUE')==0 and get('F22_APP_RANGE_TEXT')=='THR 1.0NM')
        assert(get('F22_APP_RWY_DRAW')==1 and get('F22_APP_RWY_Y2')>get('F22_APP_RWY_Y1'))
        a:step(0,1,own);a:publish(get,put,own)
        assert(get('F22_APP_RUNWAY_TEXT')=='RWY 18' and get('F22_APP_RUNWAY_COURSE_TRUE')==180)
        own.position_valid=false;a:publish(get,put,own)
        assert(get('F22_APP_RWY_DRAW')==0 and get('F22_APP_RANGE_TEXT')=='THR --')
        assert(get('F22_APP_RUNWAY_VALID')==1,'database does not disappear when position fails')
        A.new():publish(get,put,own)
        assert(get('F22_APP_RUNWAY_VALID')==0 and get('F22_APP_FIELD_TEXT')=='NO AIRFIELD DATA')
        ''')
