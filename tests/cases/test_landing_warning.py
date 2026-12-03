"""Landing recognition follows configuration, with hazardous paths still protected."""
import unittest
from host import Host


class LandingWarning(unittest.TestCase):
    def test_low_speed_recovery_does_not_reduce_measured_lift(self):
        h = Host()
        h.execute('''
        local E=dofile(LockOn_Options.script_path..'Systems/Terrain_Escape.lua')
        local s={now=0,fcs_valid=true,fcs_fault=false,n=0,u=500,e=0,
          vn=74,vu=-2,ve=0,cas=74,nz=1,heading=0,roll=0,gear=true,approach=true}
        local r=E.solve(s,function()return 0 end)
        assert(r.valid and not r.landing and not r.threat,
          'Sustained measured 1 G cannot become a forced <1 G recovery')
        assert(r.paths[1].safe and r.paths[2].safe)
        s.u=100;s.vu=-30
        assert(E.solve(s,function()return 0 end).threat,'excessive sink must still warn')
        s.u=500;s.vu=-2
        assert(E.solve(s,function(n)return n>500 and 1500 or 0 end).threat,
          'rising terrain must still warn')
        ''')

    def test_unselected_visual_landing_and_hazardous_paths(self):
        h = Host()
        h.execute('''
        local R=dofile(LockOn_Options.script_path..'Systems/Recovery_Context.lua')
        local E=dofile(LockOn_Options.script_path..'Systems/Terrain_Escape.lua')
        local function get(k)return get_param_handle(k):get()end
        local function put(k,v)get_param_handle(k):set(v)end
        local s={now=0,powered=true,valid=true,ground=false,gear=true,gear_down=true,
          fcs_valid=true,fcs_fault=false,n=0,u=80,e=0,vn=75,vu=-4,ve=0,cas=74,
          nz=1,heading=0,roll=0}
        local flat=function()return 0 end
        s.approach=R.update(s,get,put)
        assert(s.approach and get('F22_RECOVERY_INTENT')==0)
        assert(E.solve(s,flat).landing)
        for _,cas in ipairs({74,70,69})do
          s.cas=cas
          for _,vu in ipairs({-4.9,-1,0})do
            s.vu=vu;assert(E.solve(s,flat).landing)
          end
        end
        s.vu=-15;assert(E.solve(s,flat).threat)
        s.vu=-4;s.cas=110;assert(not E.solve(s,flat).landing)
        s.cas=74;s.u=200;assert(not E.solve(s,flat).landing)
        s.u=80
        assert(E.solve(s,function(n)return n>500 and 1500 or 0 end).threat)
        put('F22_RECOVERY_INTENT',1)
        put('HUD_ILS_LOC_VALID',1);put('HUD_ILS_GS_VALID',0)
        assert(R.update(s,get,put),'loss of glideslope disarmed landing recognition')
        s.vu=5;assert(not R.update(s,get,put))
        s.vu=-4;s.gear_down=false;assert(not R.update(s,get,put))
        s.gear_down=true;s.ground=true;assert(not R.update(s,get,put))
        s.ground=false;s.valid=false;assert(not R.update(s,get,put))
        ''')
