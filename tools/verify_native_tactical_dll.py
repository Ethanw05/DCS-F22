"""Exercise actual f22.dll command/lifecycle exports with independent host ABI ports."""
import argparse
import ctypes as ct
import json
from pathlib import Path

from verify_native_tactical import scene, equivalent


def configure(library, name, result, *arguments):
    function = getattr(library, name)
    function.restype, function.argtypes = result, list(arguments)
    return function


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build', type=Path, required=True)
    parser.add_argument('--test-library', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--aircraft', type=Path)
    parser.add_argument('--scripts', type=Path)
    args = parser.parse_args()
    cockpit = ct.CDLL(str((args.build / 'flight/Release/CockpitBase.dll').resolve()))
    world = ct.CDLL(str((args.build / 'flight/Release/World.dll').resolve()))
    aircraft_path = args.aircraft or args.build / 'artifacts/Release/f22.dll'
    aircraft = ct.CDLL(str(aircraft_path.resolve()))
    put = configure(cockpit, 'flight_set_number', None, ct.c_char_p, ct.c_double)
    get = configure(cockpit, 'flight_get_number', ct.c_double, ct.c_char_p)
    conversion = configure(cockpit, 'flight_set_conversion', None, ct.c_char_p, ct.c_bool)
    clock = configure(world, 'flight_set_model_time', None, ct.c_double)
    command = configure(aircraft, 'ed_fm_set_command', None, ct.c_int, ct.c_float)
    start = configure(aircraft, 'ed_fm_hot_start_in_air', None)
    release = configure(aircraft, 'ed_fm_release', None)
    old, new, native = scene(args.test_library, '7e55e1e', 64, True)
    native.close()
    new.env.native_command = lambda value: command(10853, value)
    if args.scripts:
        # Run the exact installed bridge, while the old side remains an oracle.
        from benchmark_tactical_publication import workload
        new.env.LockOn_Options.script_path = args.scripts.as_posix() + '/'
        new.execute(workload(64, True))
    # Build the bounded publication-name list from the standalone ABI fixture.
    from verify_native_tactical import Native
    reference = Native(args.test_library)
    keys = list(reference.outputs())
    reference.close()
    def feed():
        for key, value in new.env['values'].items():
            if isinstance(value, (int, float)):
                put(key.encode(), value)
    def outputs():
        return {key: get(key.encode()) for key in keys if not key.startswith('F22_TACTICAL_NATIVE_')}
    start()
    try:
        # Existing combat owner resolves the shared World-clock adapter.
        clock(100)
        command(10850, .05)
        for frame in range(1, 101):
            now = 100 + frame * .05
            old.env.step(frame)
            new.env.step(frame)
            feed()
            clock(now)
            command(10852, 0)
            assert get(b'F22_TACTICAL_NATIVE_READY') == 1, 'Native tactical boundary unavailable'
            result = outputs()
            differences = equivalent(dict(old.env['values']), result, allow_cluster_reordering=True)
            assert not differences, (frame, differences[:12])
            for key, value in result.items():
                if value == value:
                    new.env['values'][key] = value
            for suffix in ('READY', 'TIME', 'GENERATION'):
                key = 'F22_TACTICAL_NATIVE_' + suffix
                new.env['values'][key] = get(key.encode())
        command(10853, 10908)
        new.env.step(101); feed(); clock(105.05); command(10852, 0)
        assert get(b'F22_DEFENSIVE_DETAIL') == 1
        conversion(b'F22_TACTICAL_INPUT_TIME', False)
        command(10852, 0)
        assert get(b'F22_TACTICAL_NATIVE_READY') == 0
        assert get(b'F22_TSD_VALID') == 0
        conversion(b'F22_TACTICAL_INPUT_TIME', True)
        new.env.step(102); feed(); clock(105.1); command(10852, 0)
        assert get(b'F22_TACTICAL_NATIVE_READY') == 1
        clock(float('nan')); command(10852, 0)
        assert get(b'F22_TACTICAL_NATIVE_READY') == 0 and get(b'F22_DEF_OV_VALID') == 0
        clock(105.1)
        release()
        put(b'F22_TACTICAL_NATIVE_READY', 0)
        command(10852, 0)
        assert get(b'F22_TACTICAL_NATIVE_READY') == 0, 'Released owner processed late callback'
        start(); clock(106); command(10850, .05)
        new.env.picture.reset(new.env.picture)
        new.env.step(120); feed(); command(10852, 0)
        assert get(b'F22_TACTICAL_NATIVE_READY') == 1, 'New cockpit context failed to reacquire'
    finally:
        release()
    record = {'matched_busy_updates': 100, 'actual_dll_exports': True,
              'command_conversion_clock_release_restart': 'pass', 'dcs_flight': False,
              'aircraft': str(aircraft_path.resolve()), 'scripts': str(args.scripts or 'source')}
    args.output.write_text(json.dumps(record, indent=2) + '\n')
    print(json.dumps(record, indent=2))


if __name__ == '__main__':
    main()
