"""One-press link of map markers to the selected guided stores (game mod UI rule).

Runs the real AG_Stores.lua and AG_Marker_Assign.lua under Lua 5.1 (lupa) with
stubbed game functions. Run: python tests/test_ag_marker_assign.py  (or pytest).
"""
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = (ROOT / "Cockpit/Scripts").as_posix() + "/"
SMALL, LARGE = "{F22_BRU61_4X_GBU39}", "{GBU_32_V_2B}"


def runtime():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute("""
        LockOn_Options = { script_path = ... }
        PARAMS = {}
        function get_param_handle(name)
            return { get = function() return PARAMS[name] or 0 end, set = function(_, v) PARAMS[name] = v end }
        end
        function get_model_time() return 0 end
        stores = dofile(LockOn_Options.script_path .. "Systems/AG_Stores.lua").new()
        assign = dofile(LockOn_Options.script_path .. "Systems/AG_Marker_Assign.lua").new()
        LOAD, MARKERS = {}, {}
        function load(station, clsid, count)
            LOAD[station] = { CLSID = clsid, count = count, weapon = { level1 = 4, level2 = 5, level3 = 36, level4 = 1 } }
        end
        function refresh() stores:refresh(LOAD) end
        function marker(i, n, e, u, moving) MARKERS[i] = { valid = true, n = n, e = e, u = u or 100, moving = moving } end
        function unmark(i) MARKERS[i] = { valid = false, n = 0, e = 0, u = 0 } end
        for i = 1, 4 do unmark(i) end
        function press(now) return assign:assign(stores, MARKERS, now or 0) end
        function clear(now) return assign:clear(stores, now or 0) end
        function tick() refresh(); return assign:update(stores, MARKERS) end
        function north(station) local t = stores:target(station); return t and t.n or nil end
        function counts() local c, nxt = assign:remaining(stores); return c[1], c[2], c[3], c[4], nxt end
        function text(now)
            assign:publish(function(n, v) PARAMS[n] = v end, stores, MARKERS, now or 0)
            return PARAMS.F22_AG_ASGN_TEXT
        end
        function drop(station, n) LOAD[station].count = LOAD[station].count - (n or 1) end
    """, SCRIPTS)
    return lua


def g(lua, name):
    return lua.globals()[name]


def markers(lua, n):
    for i in range(1, n + 1):
        g(lua, "marker")(i, 1000.0 * i, 50.0 * i)


def eight_small(lua):
    g(lua, "load")(4, SMALL, 4)
    g(lua, "load")(6, SMALL, 4)
    g(lua, "refresh")()


def test_eight_small_two_per_marker():
    lua = runtime()
    eight_small(lua)
    markers(lua, 4)
    assert g(lua, "press")()
    assert g(lua, "counts")() == (2, 2, 2, 2, 1)
    assert g(lua, "north")(4) == 1000 and g(lua, "north")(6) == 3000
    assert g(lua, "text")() == "T1 X2  T2 X2  T3 X2  T4 X2"


def test_station_steps_to_next_marker_after_two_are_gone():
    lua = runtime()
    eight_small(lua)
    markers(lua, 4)
    g(lua, "press")()
    g(lua, "drop")(4, 1)
    g(lua, "tick")()
    assert g(lua, "north")(4) == 1000 and g(lua, "counts")() == (1, 2, 2, 2, 1)
    g(lua, "drop")(4, 1)
    assert g(lua, "tick")()
    assert g(lua, "north")(4) == 2000 and g(lua, "counts")() == (0, 2, 2, 2, 2)
    g(lua, "drop")(4, 2)
    g(lua, "tick")()
    assert g(lua, "north")(4) is None and g(lua, "counts")() == (0, 0, 2, 2, 3)
    g(lua, "drop")(6, 4)
    g(lua, "tick")()
    assert g(lua, "counts")() == (0, 0, 0, 0, 0)
    assert g(lua, "text")() == ""
    assert lua.eval("assign.plan") is None


def test_no_step_while_a_release_is_running():
    lua = runtime()
    eight_small(lua)
    markers(lua, 4)
    g(lua, "press")()
    lua.execute("stores.program = { remaining = 1 }")
    g(lua, "drop")(4, 2)
    assert not g(lua, "tick")()
    assert g(lua, "north")(4) == 1000
    assert not g(lua, "press")(10) and g(lua, "text")(10) == "ASGN BUSY"
    lua.execute("stores.program = nil")
    assert g(lua, "tick")()
    assert g(lua, "north")(4) == 2000


def test_two_large_one_per_marker_at_most_two():
    lua = runtime()
    g(lua, "load")(4, LARGE, 1)
    g(lua, "load")(6, LARGE, 1)
    g(lua, "refresh")()
    markers(lua, 4)
    assert g(lua, "press")()
    assert g(lua, "counts")() == (1, 1, 0, 0, 1)
    assert g(lua, "north")(4) == 1000 and g(lua, "north")(6) == 2000


def test_partial_loads_and_fewer_markers():
    lua = runtime()
    g(lua, "load")(4, SMALL, 3)
    g(lua, "load")(6, SMALL, 2)
    g(lua, "refresh")()
    markers(lua, 4)
    g(lua, "press")()
    assert g(lua, "counts")() == (2, 2, 1, 0, 1)  # station 4: 2+1, station 6: 1+1
    lua2 = runtime()
    eight_small(lua2)
    markers(lua2, 1)
    g(lua2, "press")()
    assert g(lua2, "counts")() == (2, 0, 0, 0, 1)
    assert g(lua2, "north")(6) is None  # leftover stores stay unlinked


def test_moving_marker_is_skipped():
    lua = runtime()
    eight_small(lua)
    markers(lua, 3)
    g(lua, "marker")(2, 2000.0, 100.0, 100, True)
    g(lua, "press")()
    assert g(lua, "counts")() == (2, 0, 2, 0, 1)


def test_marker_moved_and_cleared_follow():
    lua = runtime()
    eight_small(lua)
    markers(lua, 4)
    g(lua, "press")()
    g(lua, "marker")(1, 1234.0, 50.0)
    assert g(lua, "tick")()
    assert g(lua, "north")(4) == 1234
    g(lua, "unmark")(3)
    assert g(lua, "tick")()
    assert g(lua, "north")(6) is None and g(lua, "counts")() == (2, 2, 0, 2, 1)
    g(lua, "marker")(3, 3333.0, 1.0)
    assert g(lua, "tick")()
    assert g(lua, "north")(6) == 3333 and g(lua, "counts")() == (2, 2, 2, 2, 1)


def test_clear_restores_earlier_state_and_reassign_is_idempotent():
    lua = runtime()
    eight_small(lua)
    lua.execute("stores:save_mission(4, 1, { n = 77, u = 5, e = 88 }); stores:select_mission(4, 1)")
    assert g(lua, "north")(4) == 77
    markers(lua, 4)
    g(lua, "press")()
    g(lua, "press")()
    assert g(lua, "counts")() == (2, 2, 2, 2, 1) and g(lua, "north")(4) == 1000
    assert g(lua, "clear")()
    assert g(lua, "north")(4) == 77 and g(lua, "north")(6) is None
    assert lua.eval("stores:mission_mode(6)") == 1 and lua.eval("stores:mission(4, 2)") is None
    assert g(lua, "counts")() == (0, 0, 0, 0, 0)


def test_no_markers_or_no_stores_only_gives_a_note():
    lua = runtime()
    eight_small(lua)
    assert not g(lua, "press")(0) and g(lua, "text")(1) == "NO MARKER"
    assert g(lua, "text")(10) == ""
    lua2 = runtime()
    g(lua2, "refresh")()
    markers(lua2, 2)
    assert not g(lua2, "press")(0) and g(lua2, "text")(1) == "NO ASGN STORE"
    assert lua2.eval("PARAMS.F22_AG_ASGN_AVAILABLE") == 0 and lua.eval("PARAMS.F22_AG_ASGN_AVAILABLE") == 0
    markers(lua, 1)
    g(lua, "text")()
    assert lua.eval("PARAMS.F22_AG_ASGN_AVAILABLE") == 1


def test_rearm_drops_the_links():
    lua = runtime()
    eight_small(lua)
    markers(lua, 4)
    g(lua, "press")()
    lua.execute("stores:service(true)")
    g(lua, "tick")()
    assert lua.eval("assign.plan") is None and g(lua, "counts")() == (0, 0, 0, 0, 0)


def test_page_button_and_weapon_script_wiring():
    controls = (ROOT / "Cockpit/Scripts/Systems/MFD_Controls.lua").read_text(encoding="utf-8")
    weapon = (ROOT / "Cockpit/Scripts/Systems/Weapon_System.lua").read_text(encoding="utf-8")
    page = (ROOT / "Cockpit/Scripts/PMFD_CENTER/ag_radar_format.lua").read_text(encoding="utf-8")
    assert "command=10991" in controls and "command=10992" in controls
    assert "dev:listen_command(10991)" in weapon and "dev:listen_command(10992)" in weapon
    assert "F22_AG_ASGN_TEXT" in page


if __name__ == "__main__":
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            fn()
            print("ok", name)
    print("all passed")
