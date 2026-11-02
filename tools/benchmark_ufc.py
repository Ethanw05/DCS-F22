"""Time the actual UFC update against a Git revision using Lua 5.1 host ports."""
import argparse
import json
from pathlib import Path

import benchmark_hotpaths as bench

SETUP = '''
values={MAIN_POWER=1,HUD_WP_INDEX=1,F22_NAV_FIX_GEO_VALID=1,F22_MISSION_ROUTE_GENERATION=1,
    F22_TCN_CHANNEL=1,F22_ILS_FREQ_KHZ=110300,F22_ALT_PRESSURE_MMHG=760,
    F22_SMS_PROGRAM_PAGE=1,F22_SMS_LABEL=1,F22_SMS_PROFILE=1,F22_SMS_SELECTED_INDEX=1}
lookups,writes=0,0
local function get(key) return values[key] or 0 end
local function put(key,value) writes=writes+1;values[key]=value end
controller=dofile(LockOn_Options.script_path..'Systems/UFC_Controller.lua').new(get,put,function()end)
controller:open(__PAGE__,true)
function step(i) controller:update(.006) end
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    bench.MODULES = ('UFC_Controller',)
    cases = {page or 'closed': SETUP.replace('__PAGE__', json.dumps(page))
             for page in ['', 'NAV', 'AP', 'ALT', 'STORES', 'STPT', 'COM1']}
    cases['NAV_changing'] = cases['NAV'] + '''
function step(i) values.F22_TCN_CHANNEL=i%126+1;controller:update(.006) end
'''
    result = {'baseline': args.baseline, 'scope': 'Lua 5.1 UFC update; no DCS FPS measurement',
              'cases': {name: {version: bench.measure(setup, revision, 10000)
                               for version, revision in [('before', args.baseline), ('after', None)]}
                        for name, setup in cases.items()}}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
