"""Ground map page (MAP / GMT) of the game mod: request rules, request/reveal
sequencing, stored pictures, markers, moving-vehicle symbols and the page file.

Runs the real Lua modules under Lua 5.1 (lupa) with stubbed game functions and a
fake native side that follows SAR-CONTRACT.txt (map request, pixel query, vehicle
track request). Run: python tests/test_ag_map_page.py  (or pytest).
"""
import math
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = (ROOT / "Cockpit/Scripts").as_posix() + "/"
NM = 1852.0
DT = 0.05

TGT_FIELDS = ["VALID", "NORTH", "ALTITUDE", "EAST", "TIME", "SOURCE", "CE_M", "MOVING", "TRACK_ID", "VN", "VE",
              "X", "Y", "SHOW"]


def runtime():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute("""
        LockOn_Options = { script_path = ... }
        PARAMS, PUTS, ERRORS, RUNWAYS = {}, {}, {}, {}
        function GET(name) local v = PARAMS[name]; if v == nil then return 0 end; return v end
        function PUT(name, value) PARAMS[name] = value; PUTS[#PUTS + 1] = name end
        function get_param_handle(name)
            return { get = function() return GET(name) end, set = function(_, v) PARAMS[name] = v end }
        end
        MODEL_TIME = 0
        function get_model_time() return MODEL_TIME end
        LOGS = {}
        log = { ERROR = 1, INFO = 2, write = function(_, level, text)
            local events = level == log.ERROR and ERRORS or LOGS
            events[#events + 1] = tostring(text)
        end }
        -- Flat terrain at 100 m with the airfields the test puts in RUNWAYS.
        package.loaded.terrain = {
            GetHeight = function() return 100 end,
            GetTerrainConfig = function()
                local all = {}
                for i = 1, #RUNWAYS do all[i] = { roadnet = i, display_name = "FIELD " .. i } end
                return all
            end,
            getRunwayList = function(i) return { RUNWAYS[i] } end,
        }
        function module(name) return dofile(LockOn_Options.script_path .. "Systems/" .. name .. ".lua") end
    """, SCRIPTS)
    return lua


def table_list(lua, values):
    return lua.table_from(list(values))


# ---------------------------------------------------------------------------
# Fake native side (what the C++ files do with the contract params).
# ---------------------------------------------------------------------------
class Native:
    def __init__(self, lua):
        self.p = lua.globals().PARAMS
        self.seen_request = 0
        self.seen_cancel = 0
        self.seen_query = 0
        self.seen_track = 0
        self.job = None
        self.gather, self.build, self.fail = 0.4, 0.4, 0  # seconds, seconds, FAIL_REASON to end with
        self.stall = False  # never finish
        self.shadow = lambda u, v: False
        self.ground = 123.0
        self.movers = []  # dicts id, n, e, vn, ve
        self.tracks = {}  # id -> slot
        self.track_log = []  # (REQ_ID, DROP_ID) at each acted sequence edge
        self.request_log = []
        self.p["F22_SAR_NATIVE_READY"] = 1
        self.p["F22_AG_RADAR_NATIVE_READY"] = 1
        self.p["F22_AG_NATIVE_SCHEMA"] = 1
        self.p["F22_AG_NATIVE_SOURCE_EPOCH"] = 1
        self.p["F22_AG_NATIVE_SEQUENCE"] = 2
        self.p["F22_AG_GMT_SCHEMA"] = 2
        self.p["F22_AG_GMT_MDV"] = 2.5
        # Overview range table (NativeGroundVideo.cpp publish_geometry).
        self.p["F22_AG_GEOMETRY_SCHEMA"] = 1
        self.p["F22_AG_GEOMETRY_RANGE_MIN_NM"] = 5
        self.p["F22_AG_GEOMETRY_RANGE_MAX_NM_1"] = 160
        self.p["F22_AG_GEOMETRY_RANGE_MAX_NM_2"] = 40
        self.aircraft = (0.0, 0.0, 6000.0)

    def get(self, name):
        value = self.p[name]
        return 0 if value is None else value

    def finish(self, state, reason, now):
        job, self.job = self.job, None
        if state == 3:
            s = "F22_SAR_MAP_%d_" % job["slot"]
            self.p[s + "VALID"] = 0
            for key in ("N", "E", "SIZE_M", "RES_M", "LOOK_AZ", "RADAR_N", "RADAR_E", "RADAR_ALT"):
                self.p[s + key] = job[key]
            self.p[s + "TIME"] = now
            self.p[s + "SEQ"] = job["seq"]
            self.p[s + "VALID"] = 1
        self.p["F22_SAR_FAIL_REASON"] = reason
        self.p["F22_SAR_STATE"] = state
        self.p["F22_SAR_DONE_SEQ"] = job["seq"]

    def tick(self, now, mode=None):
        p = self.p
        # Ground packet the page's checked reader needs.
        p["F22_AG_GMT_READY"] = 1
        p["F22_AG_GMT_LAST_TIME"] = now
        mode = self.get("F22_AG_MODE") if mode is None else mode
        p["F22_AG_NATIVE_MAP"] = 1 if mode == 1 else 0
        shown = self.movers if mode == 2 else []
        p["F22_AG_GMT_COUNT"] = len(shown)
        for i, m in enumerate(shown, 1):
            q = "F22_AG_GMT_%d_" % i
            for key, value in (("ID", m["id"]), ("TIME", now), ("N", m["n"]), ("U", 100), ("E", m["e"]),
                               ("VN", m["vn"]), ("VU", 0), ("VE", m["ve"]), ("AZ", 0), ("RANGE", 0),
                               ("ASSOCIATION_VALID", 1)):
                p[q + key] = value
        # Vehicle track request: acts once per new sequence > 0.
        sequence = self.get("F22_AG_GMT_TRK_REQ_SEQ")
        if sequence != self.seen_track and sequence > 0:
            request, drop = self.get("F22_AG_GMT_TRK_REQ_ID"), self.get("F22_AG_GMT_TRK_DROP_ID")
            self.track_log.append((request, drop))
            if request == 0 and drop == 0:
                self.tracks = {}
            if drop > 0:
                self.tracks.pop(drop, None)
            if request > 0 and len(self.tracks) < 8 and any(m["id"] == request for m in self.movers):
                free = [t for t in range(1, 9) if t not in self.tracks.values()]
                self.tracks.setdefault(request, free[0])
        self.seen_track = sequence
        by_id = {m["id"]: m for m in self.movers}
        for t in range(1, 9):
            p["F22_AG_GMT_TRK_%d_VALID" % t] = 0
        for ident, t in list(self.tracks.items()):
            m = by_id.get(ident)
            if not m:
                del self.tracks[ident]
                continue
            q = "F22_AG_GMT_TRK_%d_" % t
            speed = math.hypot(m["vn"], m["ve"])
            for key, value in (("ID", ident), ("N", m["n"]), ("E", m["e"]), ("U", 100), ("VN", m["vn"]),
                               ("VE", m["ve"]), ("SPEED", speed), ("HDG", math.atan2(m["ve"], m["vn"]) % (2 * math.pi)),
                               ("AGE", m.get("age", 0)), ("QUALITY", m.get("quality", 1)), ("VALID", 1)):
                p[q + key] = value
        p["F22_AG_GMT_TRK_COUNT"] = len(self.tracks)
        # Map request state machine.
        cancel = self.get("F22_SAR_CANCEL_SEQ")
        if cancel != self.seen_cancel:
            self.seen_cancel = cancel
            if self.job:
                self.finish(4, 3, now)
        sequence = self.get("F22_SAR_REQ_SEQ")
        if sequence != self.seen_request:
            self.seen_request = sequence
            n, e = self.get("F22_SAR_REQ_N"), self.get("F22_SAR_REQ_E")
            self.job = {"seq": sequence, "slot": int(self.get("F22_SAR_REQ_SLOT")), "start": now, "N": n, "E": e,
                        "SIZE_M": self.get("F22_SAR_REQ_SIZE_M"), "RES_M": self.get("F22_SAR_REQ_RES_M"),
                        "LOOK_AZ": math.atan2(e - self.aircraft[1], n - self.aircraft[0]),
                        "RADAR_N": self.aircraft[0], "RADAR_E": self.aircraft[1], "RADAR_ALT": self.aircraft[2]}
            self.request_log.append(dict(self.job, runways=self.get("F22_SAR_RUNWAYS")))
            p["F22_SAR_STATE"], p["F22_SAR_PROGRESS"] = 1, 0
        if self.job and not self.stall:
            elapsed = now - self.job["start"]
            if elapsed >= self.gather + self.build:
                self.finish(4 if self.fail else 3, self.fail, now)
            elif elapsed >= self.gather:
                p["F22_SAR_STATE"] = 2
        # Pixel query (SarProtocol.h query()).
        sequence = self.get("F22_SAR_QRY_SEQ")
        if sequence != self.seen_query:
            self.seen_query = sequence
            s = "F22_SAR_MAP_%d_" % int(self.get("F22_SAR_QRY_SLOT"))
            u, v = self.get("F22_SAR_QRY_U"), self.get("F22_SAR_QRY_V")
            valid = self.get(s + "VALID") == 1 and 0 <= u <= 1 and 0 <= v <= 1
            if valid:
                az, size = self.get(s + "LOOK_AZ"), self.get(s + "SIZE_M")
                right, forward = (u - .5) * size, (.5 - v) * size
                p["F22_SAR_QRY_N"] = self.get(s + "N") + math.cos(az) * forward - math.sin(az) * right
                p["F22_SAR_QRY_E"] = self.get(s + "E") + math.sin(az) * forward + math.cos(az) * right
                p["F22_SAR_QRY_ALT"] = self.ground
                p["F22_SAR_QRY_SHADOW"] = 1 if self.shadow(u, v) else 0
            p["F22_SAR_QRY_VALID"] = 1 if valid else 0
            p["F22_SAR_QRY_DONE_SEQ"] = sequence


# ---------------------------------------------------------------------------
# The whole page controller flying straight north at 200 m/s.
# ---------------------------------------------------------------------------
class Rig:
    def __init__(self, native_ready=True, runways=()):
        self.lua = runtime()
        g = self.lua.globals()
        for i, r in enumerate(runways, 1):
            g.RUNWAYS[i] = self.lua.table(edge1x=r[0], edge1y=r[1], edge2x=r[2], edge2y=r[3],
                                          edge1name="A", edge2name="B")
        self.p = g.PARAMS
        self.native = Native(self.lua)
        self.p["F22_SAR_NATIVE_READY"] = 1 if native_ready else 0
        self.module = g.module("AG_Radar_System")
        self.commands = []
        self.ag = self.module.new(g.GET, g.PUT, lambda c: self.commands.append(c))
        self.now, self.north, self.east, self.heading, self.speed = 100.0, 0.0, 0.0, 0.0, 200.0
        self.powered = True
        self.step(1.0)

    def get(self, name):
        value = self.p[name]
        return 0 if value is None else value

    def pose(self):
        return self.lua.table(north=self.north, east=self.east, altitude=6000.0, heading=self.heading,
                              pitch=0.0, roll=0.0)

    def step(self, seconds=DT):
        for _ in range(max(1, round(seconds / DT))):
            self.now += DT
            self.north += self.speed * DT * math.cos(self.heading)
            self.east += self.speed * DT * math.sin(self.heading)
            self.lua.globals().MODEL_TIME = self.now
            self.native.aircraft = (self.north, self.east, 6000.0)
            self.native.tick(self.now)
            self.healthy = self.ag.update(self.ag, self.pose(), self.now, DT, self.powered, True)
            assert self.healthy, list(self.lua.globals().ERRORS.values())
        self.no_errors()

    def no_errors(self):
        assert len(self.lua.globals().ERRORS) == 0, list(self.lua.globals().ERRORS.values())

    def command(self, name, value=1):
        self.lua.globals().MODEL_TIME = self.now
        self.ag.command(self.ag, name, value, self.powered, self.now)
        self.no_errors()

    def cursor(self, bearing_deg, range_nm):
        """Overview cursor at a bearing off the nose and a ground range."""
        m = self.ag.model
        m.range_nm = 80 if range_nm > 36 else 40 if range_nm > 16 else 20
        m.cursor_az = math.radians(bearing_deg)
        m.cursor_fraction = range_nm / m.range_nm
        self.step()

    def until(self, condition, limit=60.0):
        start = self.now
        while not condition():
            assert self.now - start < limit, "condition not reached"
            self.step()
        return self.now - start

    def note(self):
        return self.get("F22_SAR_UI_NOTE") if self.get("F22_SAR_UI_NOTE_SHOW") == 1 else ""

    def make_picture(self, bearing=40, range_nm=10, level="map_exp3"):
        self.command("rws")
        self.cursor(bearing, range_nm)
        before = self.get("F22_SAR_REQ_SEQ")
        self.command(level)
        if self.get("F22_SAR_REQ_SEQ") == before:
            self.command("designate_begin")
            self.command("designate_end")
        self.step()
        assert self.get("F22_SAR_REQ_SEQ") == before + 1, self.note()
        self.until(lambda: self.get("F22_SAR_UI_BAR_SHOW") == 0)
        return int(self.get("F22_SAR_VIEW_SLOT"))

    def place_marker(self):
        self.command("designate")
        self.step(0.2)


def near(value, expected, tolerance=1e-6):
    assert abs(value - expected) <= tolerance, (value, expected)


# ---------------------------------------------------------------------------
# 1. Waiting time, the 8 degree rule and the TURN hint (AG_SAR_Collection.lua)
# ---------------------------------------------------------------------------
def sar_module():
    lua = runtime()
    return lua, lua.globals().module("AG_SAR_Collection")


def own(lua, heading=0.0, track=None, speed=200.0):
    return lua.table(north=0.0, east=0.0, heading=heading, track=heading if track is None else track, speed=speed)


def spot(lua, bearing_deg, range_m):
    a = math.radians(bearing_deg)
    return lua.table(north=range_m * math.cos(a), east=range_m * math.sin(a), altitude=100.0)


def test_waiting_time_formula_and_clamps():
    lua, sar = sar_module()
    # T = 0.03 * R / (2 * rho * v_cross) + 2
    near(sar.time(18520, 3.0, 100), 0.03 * 18520 / (2 * 3 * 100) + 2)
    near(sar.time(18520, 1.0, 100), 4.778)
    near(sar.time(74080, 0.3, 150), 0.03 * 74080 / (2 * .3 * 150) + 2)
    # Upper clamp 45 s, lower clamp 2 s, and no sideways speed at all.
    assert sar.time(74080, 0.3, 10) == 45
    assert sar.time(148160, 0.3, 50) == 45
    near(sar.time(5556, 3.0, 300), 2 + 0.03 * 5556 / 1800)
    assert sar.time(0, 3.0, 300) == 2
    assert sar.time(18520, 3.0, 0) == 45
    assert sar.time(float("nan"), 3.0, 100) == 45
    assert sar.time(18520, 0, 100) == 45
    # v_cross = ground speed * |sin(angle off the direction of travel)|.
    g = sar.geometry(own(lua, speed=200), spot(lua, 30, 18520))
    near(g.cross_speed, 100, 1e-6)
    near(g.range, 18520, 1e-6)
    g = sar.geometry(own(lua, speed=200), spot(lua, -30, 18520))
    near(g.cross_speed, 100, 1e-6)
    # The direction of travel, not the nose, sets it.
    g = sar.geometry(own(lua, heading=0, track=math.radians(10), speed=200), spot(lua, 40, 18520))
    near(g.cross_speed, 100, 1e-6)
    near(math.degrees(g.off_nose), 40, 1e-9)


def test_side_rule_and_turn_hint():
    lua, sar = sar_module()
    wide = sar.levels[1]

    def check(bearing, range_nm=10, level=wide, **kw):
        result = sar.check(sar.geometry(own(lua, **kw), spot(lua, bearing, range_nm * NM)), level)
        return "OK" if result is True else result[1]

    for bearing in (8, 10, 14.9, 45, 60, -8, -12, -60):
        assert check(bearing) == "OK", bearing
    for bearing in (0, 5, 7.9, -5, -7.9):
        assert check(bearing) == "BLIND ZONE", bearing
    assert check(61) == "TURN R" and check(-61) == "TURN L"
    assert check(25, track=math.radians(20)) == "BLIND ZONE"
    assert check(16, track=math.radians(20)) == "BLIND ZONE"
    assert check(29, track=math.radians(20)) == "OK"
    assert check(4, track=math.radians(20)) == "OK"
    assert check(30, 40) == "OK" and check(30, 40.1) == "MAX 40 NM"
    assert check(30, 40, sar.levels[2]) == "OK" and check(30, 41, sar.levels[2]) == "MAX 40 NM"
    assert check(30, 30, sar.levels[3]) == "OK" and check(30, 31, sar.levels[3]) == "MAX 30 NM"
    assert check(30, 2.9) == "MIN 3 NM" and check(30, 3.01) == "OK"
    slow = sar.geometry(own(lua), spot(lua, 9, 10 * NM))
    fast = sar.geometry(own(lua), spot(lua, 40, 10 * NM))
    assert sar.time(slow.range, 1, slow.cross_speed) > sar.time(fast.range, 1, fast.cross_speed)


def test_exp_dimensions_and_native_cap():
    _, sar = sar_module()
    for distance in (3 * NM, 10 * NM, 40 * NM):
        for level, angle in ((1, 22.5), (2, 6.3)):
            expected = min(40000, 2 * distance * math.tan(math.radians(angle)))
            spec = sar.spec(level, distance)
            near(spec.size_m, expected)
            near(spec.res_m, max(1, expected / 1024))
        spec = sar.spec(3, distance)
        assert spec.size_m == 2222
        near(spec.res_m, 2222 / 1024)
    assert sar.spec(1, 40 * NM).size_m == 40000
    assert (sar.spec(3, 5000, 1).size_m, sar.spec(3, 5000, 1).res_m) == (1200, 1)
    assert (sar.spec(3, 5000, 2).size_m, sar.spec(3, 5000, 2).res_m) == (400, .3)


# ---------------------------------------------------------------------------
# 2. Request / reveal sequencing against the fake native side
# ---------------------------------------------------------------------------
class Sequence:
    def __init__(self):
        self.lua = runtime()
        g = self.lua.globals()
        self.native = Native(self.lua)
        self.module = g.module("AG_SAR_Collection")
        self.sar = self.module.new(g.GET, g.PUT)
        self.now = 50.0
        self.own = own(self.lua, speed=200)
        self.emitting = True
        self.events = []

    def request(self, bearing=30, range_nm=10, level=1, slot=0):
        return self.sar.request(self.sar, self.now, spot(self.lua, bearing, range_nm * NM), level, slot, self.own)

    def run(self, seconds):
        for _ in range(round(seconds / DT)):
            self.now += DT
            self.native.tick(self.now, mode=1)
            result = self.sar.update(self.sar, self.now, self.own, self.emitting)
            if result:
                event, capture = result if isinstance(result, tuple) else (result, None)
                self.events.append((event, capture.slot if capture else None, round(self.now - 50.0, 2)))

    def text(self):
        return self.sar.status_text(self.sar, self.now)


def test_request_writes_the_contract_params_sequence_last():
    s = Sequence()
    g = s.lua.globals()
    before = len(g.PUTS)
    assert s.request(bearing=30, range_nm=10, level=2, slot=3)
    names = [g.PUTS[i] for i in range(before + 1, len(g.PUTS) + 1)]
    assert names[-1] == "F22_SAR_REQ_SEQ"
    assert set(names[:-1]) == {"F22_SAR_REQ_N", "F22_SAR_REQ_E", "F22_SAR_REQ_SIZE_M", "F22_SAR_REQ_RES_M",
                               "F22_SAR_REQ_SLOT"}
    p = g.PARAMS
    near(p.F22_SAR_REQ_N, 10 * NM * math.cos(math.radians(30)), 1e-6)
    near(p.F22_SAR_REQ_E, 10 * NM * math.sin(math.radians(30)), 1e-6)
    size = 2 * 10 * NM * math.tan(math.radians(6.3))
    near(p.F22_SAR_REQ_SIZE_M, size)
    near(p.F22_SAR_REQ_RES_M, size / 1024)
    assert (p.F22_SAR_REQ_SLOT, p.F22_SAR_REQ_SEQ) == (3, 1)
    # A second press while collecting is ignored.
    assert not s.request(bearing=40)
    assert p.F22_SAR_REQ_SEQ == 1


def test_native_ready_early_waits_for_the_collection_time():
    s = Sequence()
    s.native.gather, s.native.build = 0.2, 0.2
    assert s.request(bearing=30, range_nm=10, level=3)
    expected = 0.03 * 18520 / (2 * (2222 / 1024) * 100) + 2
    near(s.sar.active.seconds, expected)
    states = []
    for _ in range(12):
        s.run(DT)
        states.append(s.native.get("F22_SAR_STATE"))
    assert [x for i, x in enumerate(states) if i == 0 or states[i - 1] != x] == [1, 2, 3]
    s.run(1)
    assert s.native.get("F22_SAR_STATE") == 3 and s.events == []
    assert s.text().startswith("MAPPING ")
    fraction, _ = s.sar.progress(s.sar, s.now)
    near(fraction, (s.now - 50.0) / expected)
    s.run(3)
    assert len(s.events) == 1 and s.events[0][:2] == ("revealed", 0)
    assert expected - .01 <= s.events[0][2] <= expected + DT + .01
    assert s.sar.active is None and s.text() is None


def test_native_ready_late_reveals_when_native_finishes():
    s = Sequence()
    s.native.gather, s.native.build = 4.0, 4.0
    assert s.request(bearing=30, range_nm=10, level=1, slot=2) 
    s.run(4)
    assert s.events == [] and s.text() == "PROCESSING"
    assert s.sar.progress(s.sar, s.now) == (1, 0)
    s.run(5)
    assert len(s.events) == 1 and s.events[0][:2] == ("revealed", 2)
    assert 8.0 <= s.events[0][2] <= 8.0 + 2 * DT


def test_native_never_answers_fails_after_the_grace_period():
    s = Sequence()
    s.native.stall = True
    assert s.request()
    wait = s.sar.active.seconds
    s.run(wait + s.module.native_grace - 0.5)
    assert s.events == []
    s.run(1)
    assert [e[0] for e in s.events] == ["failed"] and s.text() == "MAP FAIL"
    assert s.native.get("F22_SAR_CANCEL_SEQ") == 1
    s.run(4)
    assert s.text() is None  # the note is one-shot


def test_each_failure_code_has_its_text_and_reveals_nothing():
    for reason, text in ((1, "MAP N/A"), (2, "NO SCENE DATA"), (3, "MAP ABORT"), (4, "MAP FAIL"), (9, "MAP FAIL")):
        s = Sequence()
        s.native.fail = reason
        assert s.request()
        s.run(2)
        assert [e[0] for e in s.events] == ["failed"], reason
        assert s.text() == text
        assert s.native.get("F22_SAR_MAP_0_VALID") == 0
        # The next request works.
        s.native.fail = 0
        assert s.request()
        s.run(6)
        assert [e[0] for e in s.events] == ["failed", "revealed"]


def test_stale_done_sequence_is_not_taken_for_the_new_request():
    s = Sequence()
    assert s.request(slot=0)
    s.run(6)
    assert [e[0] for e in s.events] == ["revealed"]
    s.native.stall = True  # DONE_SEQ 1 / STATE 3 stay published
    assert s.request(slot=1)
    s.native.p["F22_SAR_STATE"] = 3
    s.run(10)
    assert [e[0] for e in s.events] == ["revealed"]


def test_cancel_and_abort():
    # Pilot cancel.
    s = Sequence()
    s.native.gather = 5.0
    assert s.request()
    s.run(1)
    assert s.sar.cancel(s.sar, s.now)
    assert s.native.get("F22_SAR_CANCEL_SEQ") == 1 and s.text() == "MAP ABORT"
    s.run(1)
    assert s.native.get("F22_SAR_STATE") == 4 and s.native.get("F22_SAR_FAIL_REASON") == 3
    assert s.events == [] and not s.sar.cancel(s.sar, s.now)
    # The spot moves inside the 8 degree zone during the wait.
    s = Sequence()
    assert s.request(bearing=20, level=3)
    s.run(1)
    s.own = own(s.lua, heading=math.radians(15), speed=200)
    s.run(DT)
    assert [e[0] for e in s.events] == ["failed"] and s.text() == "MAP ABORT"
    assert s.native.get("F22_SAR_CANCEL_SEQ") == 1
    # The nose and both range bounds are also rechecked.
    for change in ("nose", "near", "far"):
        s = Sequence()
        assert s.request(bearing=45, level=3)
        s.run(1)
        if change == "nose":
            s.own.heading = math.radians(-25)
        elif change == "near":
            s.own.north, s.own.east = 10 * NM / math.sqrt(2) - 1000, 10 * NM / math.sqrt(2) - 1000
        else:
            s.own.north, s.own.east = -25 * NM, -25 * NM
        s.run(DT)
        assert [e[0] for e in s.events] == ["failed"] and s.text() == "MAP ABORT", change
    # Sensor switched off / silenced.
    s = Sequence()
    assert s.request(level=3)
    s.run(1)
    s.emitting = False
    s.run(DT)
    assert [e[0] for e in s.events] == ["failed"] and s.text() == "MAP ABORT"
    # Native finished early, then the abort: nothing is revealed, and the picture
    # native already stored in the slot stays hidden until a later one replaces it.
    s = Sequence()
    maps = s.lua.globals().module("AG_SAR_Maps")
    get = s.lua.globals().GET
    s.native.gather, s.native.build = 0.1, 0.1
    assert s.request(level=3, slot=1)
    assert s.sar.hidden[1] is True and maps.viewable(get, 1, s.sar.hidden) is None
    s.run(3)
    assert s.native.get("F22_SAR_STATE") == 3 and s.native.get("F22_SAR_MAP_1_VALID") == 1
    assert maps.viewable(get, 1, s.sar.hidden) is None
    s.emitting = False
    s.run(12)
    assert [e[0] for e in s.events] == ["failed"]
    assert s.sar.hidden[1] == 1 and maps.viewable(get, 1, s.sar.hidden) is None
    assert maps.new().pick_slot(maps.new(), get, s.sar.hidden) == 0
    s.emitting = True
    assert s.request(level=1, slot=1)
    s.run(6)
    assert s.events[-1][:2] == ("revealed", 1) and s.sar.hidden[1] is None
    assert maps.viewable(get, 1, s.sar.hidden).sequence == 2


def test_request_refusals():
    s = Sequence()
    s.native.p["F22_SAR_NATIVE_READY"] = 0
    ok, note = s.request()
    assert not ok and note == "MAP N/A" and s.native.get("F22_SAR_REQ_SEQ") == 0
    s.native.p["F22_SAR_NATIVE_READY"] = 1
    ok, note = s.request(bearing=5)
    assert not ok and note == "BLIND ZONE" and s.text() == "BLIND ZONE"
    ok, note = s.request(bearing=30, range_nm=70, level=2)
    assert not ok and note == "MAX 40 NM"
    assert s.native.get("F22_SAR_REQ_SEQ") == 0 and s.sar.active is None


# ---------------------------------------------------------------------------
# 3. Stored pictures: four slots, viewer, world <-> picture transform
# ---------------------------------------------------------------------------
def maps_module():
    lua = runtime()
    return lua, lua.globals().module("AG_SAR_Maps"), lua.globals()


def store(g, slot, n=0.0, e=0.0, size=1200.0, res=1.0, az=0.0, time=10.0):
    p = "F22_SAR_MAP_%d_" % slot
    for key, value in (("N", n), ("E", e), ("SIZE_M", size), ("RES_M", res), ("LOOK_AZ", az), ("RADAR_N", 0),
                       ("RADAR_E", 0), ("RADAR_ALT", 6000), ("TIME", time), ("SEQ", slot + 1), ("VALID", 1)):
        g.PARAMS[p + key] = value


def test_four_picture_slots():
    lua, maps, g = maps_module()
    view = maps.new()
    assert maps.slots == 4
    for expected in range(4):
        assert view.pick_slot(view, g.GET) == expected
        store(g, expected, time=10.0 + expected)
    # All full: the oldest, but never the one on screen.
    assert view.pick_slot(view, g.GET) == 0
    view.show(view, 1)
    assert view.pick_slot(view, g.GET) == 1
    store(g, 1, time=99.0)
    assert view.pick_slot(view, g.GET) == 2
    # Step: overview -> 1 -> 2 -> 3 -> 4 -> overview, skipping empty and pending slots.
    view.show(view, 0)
    assert [view.step(view, g.GET) for _ in range(6)] == [1, 2, 3, 4, 0, 1]
    g.PARAMS["F22_SAR_MAP_1_VALID"] = 0
    assert [view.step(view, g.GET) for _ in range(4)] == [3, 4, 0, 1]
    view.show(view, 0)
    writing = lua.table_from({2: True})  # a running collection is overwriting slot 2 (MAP 3)
    assert [view.step(view, g.GET, writing) for _ in range(4)] == [1, 4, 0, 1]
    assert view.pick_slot(view, g.GET, writing) == 1
    # Nothing stored: stays on the overview.
    for s in range(4):
        g.PARAMS["F22_SAR_MAP_%d_VALID" % s] = 0
    view.show(view, 0)
    assert view.step(view, g.GET) == 0
    # A picture that disappears (overwritten / cleared) drops back to the overview.
    store(g, 2)
    view.show(view, 3)
    assert view.current(view, g.GET).slot == 2
    assert view.current(view, g.GET, lua.table_from({2: 9})).slot == 2  # another request's leftover
    assert view.current(view, g.GET, lua.table_from({2: 3})) is None and view.slot == 0  # SEQ of slot 2 is 3
    assert view.pick_slot(view, g.GET, lua.table_from({2: 3})) == 0
    # Bad metadata is not a picture.
    store(g, 3, size=0)
    assert maps.read(g.GET, 3) is None
    store(g, 3, az=float("nan"))
    assert maps.read(g.GET, 3) is None


def test_world_to_picture_transform_radar_at_bottom():
    lua, maps, g = maps_module()
    for az_deg in (0, 35, 90, 180, -120):
        az = math.radians(az_deg)
        store(g, 0, n=5000.0, e=-3000.0, size=1200.0, az=az)
        meta = maps.read(g.GET, 0)
        look = (math.cos(az), math.sin(az))  # north, east of radar -> patch
        right = (-math.sin(az), math.cos(az))
        # Centre, a point farther from the radar, a point to the right of the look direction.
        u, v = maps.world_to_uv(meta, 5000.0, -3000.0)
        near(u, .5), near(v, .5)
        u, v = maps.world_to_uv(meta, 5000.0 + 300 * look[0], -3000.0 + 300 * look[1])
        near(u, .5), near(v, .25)  # up the screen = away from the radar
        u, v = maps.world_to_uv(meta, 5000.0 - 600 * look[0], -3000.0 - 600 * look[1])
        near(u, .5), near(v, 1.0)  # bottom edge is the radar side
        u, v = maps.world_to_uv(meta, 5000.0 + 300 * right[0], -3000.0 + 300 * right[1])
        near(u, .75), near(v, .5)
        # Same mapping as the native pixel query (SarProtocol.h), both ways.
        for qu, qv in ((0, 0), (1, 0), (.2, .9), (.75, .1)):
            r, f = (qu - .5) * 1200, (.5 - qv) * 1200
            n = 5000.0 + math.cos(az) * f - math.sin(az) * r
            e = -3000.0 + math.sin(az) * f + math.cos(az) * r
            wn, we = maps.uv_to_world(meta, qu, qv)
            near(wn, n, 1e-6), near(we, e, 1e-6)
            bu, bv = maps.world_to_uv(meta, n, e)
            near(bu, qu, 1e-9), near(bv, qv, 1e-9)
        assert maps.contains(meta, 5000.0, -3000.0)
        assert not maps.contains(meta, 5000.0 + 601 * look[0], -3000.0 + 601 * look[1])
        # On the page: +x right, +y up; the radar side is the bottom of the plot.
        view = maps.new()
        view.show(view, 1)
        x, y, inside = view.project(view, meta, lua.table(north=5000.0 - 600 * look[0], east=-3000.0 - 600 * look[1]))
        near(x, 0), near(y, -maps.plot_half_height), None
        assert inside
        x, y, inside = view.project(view, meta, lua.table(north=5000.0 + 600 * right[0], east=-3000.0 + 600 * right[1]))
        near(x, maps.plot_half_width), near(y, 0)
        x, y, inside = view.project(view, meta, lua.table(north=5000.0 + 900 * look[0], east=-3000.0 + 900 * look[1]))
        assert not inside
        # North arrow: unit vector toward true north on the picture.
        nx, ny = maps.north_vector(meta)
        near(math.hypot(nx, ny), 1)
        px, py, _ = view.project(view, meta, lua.table(north=5100.0, east=-3000.0))
        assert px * nx + py * ny > 0 and abs(px * ny - py * nx) < 1e-9


def test_viewer_zoom_pan_and_readouts():
    lua, maps, g = maps_module()
    store(g, 0, size=1200.0)
    meta = maps.read(g.GET, 0)
    view = maps.new()
    view.show(view, 1)
    assert view.scale_bar(view, meta) == 300
    assert [view.step_zoom(view, 1) for _ in range(3)] == [2, 4, 4]
    assert view.scale_bar(view, meta) == 75
    assert [view.step_zoom(view, -1) for _ in range(3)] == [2, 1, 1]
    assert [view.step_zoom(view, "cycle") for _ in range(3)] == [2, 4, 1]
    view.step_zoom(view, 1)
    assert view.step_zoom(view, 0) == 1
    # x4, cursor pushed right: it reaches the edge zone, then the picture pans
    # until the picture edge; the cursor never leaves the visible window.
    view.step_zoom(view, 1), view.step_zoom(view, 1)
    centres = []
    for _ in range(80):
        view.move(view, .04, 0)
        x, y, inside = view.plot(view, view.u, view.v)
        assert inside and 0 <= view.u <= 1
        centres.append(view.cu)
    assert centres[0] == .5 and centres[-1] == 1 - .5 / 4 and view.u == 1  # the picture edge is reachable
    assert centres == sorted(centres)
    view.move(view, 0, .04)
    assert view.v < .5  # up the screen is smaller v
    # The quad is drawn about the picture centre.
    x, y, _ = view.image_offset(view)
    near(x, (.5 - view.cu) * 4 * maps.plot_x_scale), near(y, -(.5 - view.cv) * 4 * maps.plot_y_scale)
    assert maps.age_text(42) == "0:42" and maps.age_text(125.9) == "2:05" and maps.age_text(-1) == "-:--"
    assert maps.res_text(1.0) == "1 M" and maps.res_text(3.0) == "3 M" and maps.res_text(.3) == "0.3 M"
    assert (maps.ce(3.0), maps.ce(1.0), maps.ce(.3)) == (7, 3, 2)


# ---------------------------------------------------------------------------
# 4. The whole page: make a picture, markers, vehicles, no map-picture path
# ---------------------------------------------------------------------------
def test_make_a_map_picture_end_to_end():
    r = Rig()
    assert r.get("F22_SAR_UI_TITLE") == "MAP" and r.get("F22_SAR_VIEW_SLOT") == 0
    assert r.get("F22_AG_CURSOR_SHOW") == 1 and r.get("F22_AG_MAP_VIDEO_SHOW") == 1
    r.cursor(40, 10)
    r.command("map_exp2")
    r.step()
    assert r.get("F22_SAR_UI_LEVEL") == 2 and r.get("F22_SAR_CORRAL_SHOW") == 1
    assert r.get("F22_SAR_REQ_SEQ") == 0
    before = r.get("F22_SAR_CORRAL_1_X1")
    r.command("cursor_right")
    r.step()
    assert before != r.get("F22_SAR_CORRAL_1_X1")
    r.command("designate_begin")
    assert r.get("F22_SAR_REQ_SEQ") == 0
    r.command("designate_end")
    assert r.get("F22_SAR_REQ_SEQ") == 1 and r.get("F22_SAR_REQ_SLOT") == 0
    size = r.get("F22_SAR_REQ_SIZE_M")
    near(size, 2 * 10 * NM * math.tan(math.radians(6.3)), 10)
    near(r.get("F22_SAR_REQ_RES_M"), size / 1024)
    r.step()
    assert r.get("F22_SAR_STATE") == 1 and r.get("F22_AG_MAP_VIDEO_SHOW") == 0
    assert r.get("F22_SAR_UI_BAR_SHOW") == 1 and r.note().startswith("MAPPING ")
    r.until(lambda: r.get("F22_SAR_STATE") == 2)
    assert r.get("F22_AG_MAP_VIDEO_SHOW") == 1
    r.until(lambda: r.get("F22_SAR_VIEW_SLOT") == 1)
    assert r.get("F22_SAR_UI_TITLE").startswith("EXP2  ")
    assert r.get("F22_SAR_UI_STORED") == 1 and r.get("F22_AG_MAP_VIDEO_SHOW") == 0
    r.command("map_exp2")
    r.step()
    assert r.get("F22_SAR_VIEW_SLOT") == 0 and r.get("F22_AG_MAP_VIDEO_SHOW") == 1
    r.command("map_step")
    r.step()
    assert r.get("F22_SAR_VIEW_SLOT") == 1
    r.command("rws")
    r.step()
    assert r.get("F22_SAR_VIEW_SLOT") == 0

def test_blind_wedge_tracks_drift_and_invalid_corral_refuses():
    r = Rig()
    assert r.p["F22_SAR_BLIND_SHOW"] == 1
    left, right = "F22_SAR_BLIND_PMFD_LEFT", "F22_SAR_BLIND_PMFD_RIGHT"
    near(r.get(left), -r.get(right))
    # A sub-degree change must be visible between samples, without a snap.
    initial = r.get(left)
    r.ag.motion.track = math.radians(.35)
    r.ag.motion_sample.time = r.now
    r.step()
    first = r.get(left)
    r.step()
    assert initial > first > r.get(left)
    r.ag.motion.track = math.radians(20)
    r.ag.motion_sample.time = r.now
    r.step()
    r.cursor(20, 10)
    r.command("map_exp1")
    r.step()
    assert r.get("F22_SAR_CORRAL_SHOW") == 1
    assert r.get("F22_SAR_CORRAL_X_1_SHOW") == 1 and r.note() == "BLIND ZONE"
    r.command("designate")
    assert r.get("F22_SAR_REQ_SEQ") == 0
    r.cursor(35, 2)
    r.step(4)
    assert r.note() == "MIN 3 NM" and r.get("F22_SAR_CORRAL_X_2_SHOW") == 1
    r.cursor(30, 45)
    r.command("map_exp3")
    r.step()
    assert r.note() == "MAX 30 NM"
    r.command("designate")
    assert r.get("F22_SAR_REQ_SEQ") == 0
    # The aircraft turns relative to the last native video reference.
    r.cursor(45, 10)
    r.p["F22_AG_VIDEO_REFERENCE_VALID"] = 1
    r.p["F22_AG_VIDEO_REFERENCE_NORTH"] = r.north
    r.p["F22_AG_VIDEO_REFERENCE_EAST"] = r.east
    r.p["F22_AG_VIDEO_REFERENCE_ALTITUDE"] = 6000
    r.p["F22_AG_VIDEO_REFERENCE_HEADING"] = math.radians(25)
    r.step(4)
    assert r.note() == "TURN R"
    r.p["F22_AG_VIDEO_REFERENCE_VALID"] = 0
    r.cursor(20, 10)
    r.step(4)
    assert r.get("F22_SAR_CORRAL_X_1_SHOW") == 0
    r.command("designate_begin")
    r.command("designate_end")
    assert r.get("F22_SAR_REQ_SEQ") == 1

def test_abort_on_the_page():
    r = Rig()
    r.cursor(30, 10)
    r.command("map_exp3")
    r.command("designate")
    r.step(1)
    assert r.note().startswith("MAPPING ")
    r.command("silent")
    r.step()
    assert r.note() == "MAP ABORT" and r.get("F22_SAR_CANCEL_SEQ") == 1 and r.get("F22_SAR_UI_BAR_SHOW") == 0
    r.command("map_exp3")
    r.step()
    assert r.note() == "SILENT" and r.get("F22_SAR_REQ_SEQ") == 1
    r.command("silent")
    r.command("map_exp3")
    r.command("designate")
    r.step(1)
    assert r.get("F22_SAR_REQ_SEQ") == 2
    r.command("undesignate")
    r.step()
    assert r.note() == "MAP ABORT" and r.get("F22_SAR_CANCEL_SEQ") == 2
    r.cursor(20, 10)
    r.command("map_exp3")
    r.command("designate")
    r.step(.5)
    r.heading = math.radians(15)
    r.step(1)
    assert r.note() == "MAP ABORT" and r.get("F22_SAR_CANCEL_SEQ") == 3
    r.step(20)
    assert r.get("F22_SAR_VIEW_SLOT") == 0 and r.get("F22_SAR_UI_STORED") == 0

def test_marker_from_a_picture_pixel_and_shadow_rejection():
    r = Rig()
    assert r.make_picture() == 1
    r.command("zoom_in")
    r.until(lambda: r.get("F22_SAR_VIEW_SLOT") == 2)
    slot = "F22_SAR_MAP_1_"
    r.command("cursor_right"), r.command("cursor_right"), r.command("cursor_up")
    r.step()
    u, v = r.ag.maps.u, r.ag.maps.v
    near(u, .58), near(v, .46)
    r.command("designate")
    assert (r.get("F22_SAR_QRY_SEQ"), r.get("F22_SAR_QRY_SLOT")) == (1, 1)
    near(r.get("F22_SAR_QRY_U"), u), near(r.get("F22_SAR_QRY_V"), v)
    assert r.get("F22_AG_TGT_COUNT") == 0
    r.step(0.2)
    az, size = r.get(slot + "LOOK_AZ"), r.get(slot + "SIZE_M")
    n = r.get(slot + "N") + math.cos(az) * (.5 - v) * size - math.sin(az) * (u - .5) * size
    e = r.get(slot + "E") + math.sin(az) * (.5 - v) * size + math.cos(az) * (u - .5) * size
    assert r.get("F22_AG_TGT_COUNT") == 1 and r.get("F22_AG_TGT_ACTIVE") == 1
    near(r.get("F22_AG_TGT_1_NORTH"), n, 1e-6), near(r.get("F22_AG_TGT_1_EAST"), e, 1e-6)
    assert r.get("F22_AG_TGT_1_ALTITUDE") == 123.0  # the picture's own height, not the terrain lookup (100)
    assert (r.get("F22_AG_TGT_1_SOURCE"), r.get("F22_AG_TGT_1_CE_M"), r.get("F22_AG_TGT_1_MOVING")) == (1, 3, 0)
    assert r.get("F22_AG_TGT_1_SHOW") == 1
    near(r.get("F22_AG_TGT_1_X"), r.get("F22_AG_CURSOR_X"), 1e-9)
    near(r.get("F22_AG_TGT_1_Y"), r.get("F22_AG_CURSOR_Y"), 1e-9)
    assert r.get("F22_SAR_UI_TGT") == "TGT 1  CE 3 M" and r.note() == ""
    # The selected marker is the designation the rest of the mod reads.
    assert r.get("F22_AG_DESIGNATION_VALID") == 1 and r.get("F22_AG_DESIGNATION_TYPE") == 3
    assert r.get("F22_AG_DESIGNATION_LIVE") == 0 and r.get("F22_AG_DESIGNATION_SCHEMA") == 1
    near(r.get("F22_AG_DESIGNATION_NORTH"), n, 1e-6), near(r.get("F22_AG_DESIGNATION_EAST"), e, 1e-6)
    assert r.get("F22_AG_DESIGNATION_ALTITUDE") == 123.0 and r.get("F22_AG_DESIGNATION_EPOCH") == 1
    assert r.get("F22_AG_MAP_TARGET_VALID") in (0, 1)
    # SHADOW: no picture data there - "NO RETURN", no marker, designation untouched.
    sequence = r.get("F22_AG_DESIGNATION_SEQUENCE")
    r.native.shadow = lambda u, v: True
    r.command("cursor_down"), r.command("cursor_down")
    r.place_marker()
    assert r.get("F22_SAR_QRY_SEQ") == 2 and r.get("F22_SAR_QRY_SHADOW") == 1
    assert r.note() == "NO RETURN" and r.get("F22_AG_TGT_COUNT") == 1
    assert r.get("F22_AG_DESIGNATION_SEQUENCE") == sequence
    near(r.get("F22_AG_DESIGNATION_NORTH"), n, 1e-6)
    r.step(4)
    assert r.note() == ""
    # Native never answers: the same note after the timeout, and a later answer is ignored.
    r.native.shadow = lambda u, v: False
    r.native.seen_query = 3
    r.command("designate")
    r.step(1.5)
    assert r.note() == "" and r.get("F22_AG_TGT_COUNT") == 1
    r.step(1)
    assert r.note() == "NO RETURN"
    r.native.seen_query = 2
    r.step(1)
    assert r.get("F22_AG_TGT_COUNT") == 1
    # Detail level sets the stored position error.
    r.step(4)
    r.command("zoom_in")
    r.until(lambda: r.get("F22_SAR_VIEW_SLOT") == 3)
    r.place_marker()
    assert r.get("F22_AG_TGT_COUNT") == 2 and r.get("F22_AG_TGT_2_CE_M") == 2
    assert r.get("F22_SAR_UI_TGT") == "TGT 2  CE 2 M"


def test_four_markers_step_clear_and_published_fields():
    r = Rig()
    r.make_picture()
    module = r.lua.globals().module("AG_Radar_Targets")
    assert list(module.fields.values()) == TGT_FIELDS and module.slots == 4
    points = []
    for i in range(4):
        r.command("cursor_right")
        r.place_marker()
        assert r.get("F22_AG_TGT_COUNT") == i + 1 and r.get("F22_AG_TGT_ACTIVE") == i + 1
        points.append((r.get("F22_AG_TGT_%d_NORTH" % (i + 1)), r.get("F22_AG_TGT_%d_EAST" % (i + 1))))
    assert len(set(points)) == 4
    assert r.get("F22_AG_TGT_SCHEMA") == 2
    ce = math.ceil(1 + 2 * r.get("F22_SAR_MAP_0_RES_M") - 1e-9)
    for i in range(1, 5):
        for field in TGT_FIELDS:
            assert r.p["F22_AG_TGT_%d_%s" % (i, field)] is not None
        assert r.get("F22_AG_TGT_%d_VALID" % i) == 1 and r.get("F22_AG_TGT_%d_CE_M" % i) == ce
        assert r.get("F22_AG_TGT_%d_TIME" % i) > 100
    assert r.p["F22_AG_TGT_5_VALID"] is None

    def designation():
        return (r.get("F22_AG_DESIGNATION_NORTH"), r.get("F22_AG_DESIGNATION_EAST"))

    assert designation() == points[3]
    # Step: 4 -> 1 -> 2 -> 3 -> 4; the designation follows the selected marker.
    for expected in (1, 2, 3, 4, 1):
        before = r.get("F22_AG_TGT_SEQUENCE")
        r.command("swap_targets")
        r.step()
        assert r.get("F22_AG_TGT_ACTIVE") == expected and r.get("F22_AG_TGT_SEQUENCE") != before
        assert designation() == points[expected - 1] and r.get("F22_AG_DESIGNATION_VALID") == 1
        assert r.get("F22_SAR_UI_TGT") == f"TGT {expected}  CE {ce} M"
    # A fifth marker replaces the selected one (1).
    r.command("cursor_up"), r.command("cursor_up")
    r.place_marker()
    assert r.get("F22_AG_TGT_COUNT") == 4 and r.get("F22_AG_TGT_ACTIVE") == 1
    assert (r.get("F22_AG_TGT_1_NORTH"), r.get("F22_AG_TGT_1_EAST")) != points[0]
    assert (r.get("F22_AG_TGT_2_NORTH"), r.get("F22_AG_TGT_2_EAST")) == points[1]
    # Markers are drawn on the overview too.
    r.command("return_search")
    r.ag.model.range_nm = 20
    r.step()
    assert all(r.get("F22_AG_TGT_%d_SHOW" % i) == 1 for i in range(1, 5))
    assert abs(r.get("F22_AG_TGT_1_X")) <= .825 and abs(r.get("F22_AG_TGT_1_Y")) <= .76
    # Clear the others: only the selected marker stays.
    r.command("swap_targets")
    r.command("clear_secondary")
    r.step()
    assert r.get("F22_AG_TGT_COUNT") == 1 and r.get("F22_AG_TGT_ACTIVE") == 2
    assert [r.get("F22_AG_TGT_%d_VALID" % i) for i in range(1, 5)] == [0, 1, 0, 0]
    assert designation() == points[1]
    r.command("swap_targets")
    r.step()
    assert r.get("F22_AG_TGT_ACTIVE") == 2  # nothing else to step to
    # The next marker goes into the first free slot.
    r.command("map_step")
    r.step()
    r.place_marker()
    assert r.get("F22_AG_TGT_COUNT") == 2 and r.get("F22_AG_TGT_ACTIVE") == 1
    # Clear all.
    r.command("undesignate")
    r.step()
    assert r.get("F22_AG_TGT_COUNT") == 0 and r.get("F22_AG_TGT_ACTIVE") == 0
    assert r.get("F22_AG_DESIGNATION_VALID") == 0 and r.get("F22_SAR_UI_TGT") == ""
    for i in range(1, 5):
        assert all(r.get("F22_AG_TGT_%d_%s" % (i, f)) == 0 for f in TGT_FIELDS)


def mover(ident, n, e, vn=0.0, ve=10.0, **extra):
    return dict(id=ident, n=n, e=e, vn=vn, ve=ve, **extra)


def test_vehicle_symbols_on_the_overview_and_on_a_picture():
    r = Rig()
    r.make_picture()
    cn, ce, az = r.get("F22_SAR_MAP_0_N"), r.get("F22_SAR_MAP_0_E"), r.get("F22_SAR_MAP_0_LOOK_AZ")
    look, right = (math.cos(az), math.sin(az)), (-math.sin(az), math.cos(az))
    # One vehicle 1000 m beyond the centre driving to the right, one 500 m right
    # of it driving toward the radar, one outside the picture.
    r.native.movers = [
        mover(11, cn + 1000 * look[0], ce + 1000 * look[1], 15 * right[0], 15 * right[1]),
        mover(12, cn + 500 * right[0], ce + 500 * right[1], -31 * look[0], -31 * look[1]),
        mover(13, cn + 9000 * look[0], ce + 9000 * look[1]),
    ]
    assert r.get("F22_SAR_UI_MDV") == ""
    r.command("tws")
    r.step(0.2)
    assert r.get("F22_AG_MODE") == 2 and r.get("F22_SAR_UI_TITLE") == "GMT"
    assert r.get("F22_AG_MAP_VIDEO_SHOW") == 0
    r.command("map_step")
    r.step(0.2)
    assert r.get("F22_SAR_UI_TITLE").startswith("GMT  EXP3")
    assert r.get("F22_SAR_UI_MDV") == "MDV 5 KT"
    shown = [i for i in range(1, 65) if r.get("F22_AG_GMT_DISPLAY_%d_VALID" % i) == 1]
    assert shown == [1, 2]
    # Picture pixels -> plot: half the plot spans half of the EXP3 picture.
    near(r.get("F22_AG_GMT_DISPLAY_1_X"), 0, 1e-6)
    near(r.get("F22_AG_GMT_DISPLAY_1_Y"), 1000 / 2222 * 1.52, 1e-6)
    near(r.get("F22_AG_GMT_DISPLAY_2_X"), 500 / 2222 * 1.65, 1e-6)
    near(r.get("F22_AG_GMT_DISPLAY_2_Y"), 0, 1e-6)
    # Direction line: to the right for the first, down (toward the radar) and longer for the faster second.
    dx1 = r.get("F22_AG_GMT_DISPLAY_1_VX") - r.get("F22_AG_GMT_DISPLAY_1_X")
    dy1 = r.get("F22_AG_GMT_DISPLAY_1_VY") - r.get("F22_AG_GMT_DISPLAY_1_Y")
    dx2 = r.get("F22_AG_GMT_DISPLAY_2_VX") - r.get("F22_AG_GMT_DISPLAY_2_X")
    dy2 = r.get("F22_AG_GMT_DISPLAY_2_VY") - r.get("F22_AG_GMT_DISPLAY_2_Y")
    assert dx1 > .03 and abs(dy1) < 1e-9 and dy2 < -.03 and abs(dx2) < 1e-9
    assert math.hypot(dx2, dy2) > math.hypot(dx1, dy1)
    near(math.hypot(dx2, dy2), .09, 1e-9)  # 60 kt and above is the full length
    # Same vehicles on the overview (heading-up, own aircraft at the bottom centre).
    r.command("return_search")
    r.ag.model.range_nm = 20
    r.step(0.2)
    assert [i for i in range(1, 65) if r.get("F22_AG_GMT_DISPLAY_%d_VALID" % i) == 1] == [1, 2, 3]
    m = r.native.movers[0]
    ahead, side = m["n"] - r.north, m["e"] - r.east  # heading north
    near(r.get("F22_AG_GMT_DISPLAY_1_X"), side / (20 * NM) * 1.65, 2e-3)
    near(r.get("F22_AG_GMT_DISPLAY_1_Y"), -.76 + ahead / (20 * NM) * 1.52, 2e-3)
    # Leaving GMT removes the symbols.
    r.command("rws")
    r.step()
    assert not any(r.get("F22_AG_GMT_DISPLAY_%d_VALID" % i) == 1 for i in range(1, 65))
    assert r.get("F22_SAR_UI_MDV") == ""


def put_cursor_on_picture(r, n, e):
    meta = r.ag.maps.current(r.ag.maps, r.lua.globals().GET)
    maps = r.lua.globals().module("AG_SAR_Maps")
    r.ag.maps.u, r.ag.maps.v = maps.world_to_uv(meta, n, e)
    r.step()


def test_follow_a_vehicle_track_request_and_moving_marker():
    r = Rig()
    r.make_picture()
    cn, ce = r.get("F22_SAR_MAP_0_N"), r.get("F22_SAR_MAP_0_E")
    r.native.movers = [mover(21, cn + 400, ce, 0.0, 10.0), mover(22, cn - 800, ce - 500, 5.0, 0.0)]
    r.command("tws")
    r.command("map_step")
    r.step(0.2)
    assert r.get("F22_AG_GMT_TRK_REQ_SEQ") == 0 and r.native.track_log == []
    put_cursor_on_picture(r, cn + 400, ce + 2)
    g = r.lua.globals()
    before = len(g.PUTS)
    r.command("designate")
    names = [g.PUTS[i] for i in range(before + 1, len(g.PUTS) + 1)]
    wanted = ["F22_AG_GMT_TRK_REQ_ID", "F22_AG_GMT_TRK_DROP_ID", "F22_AG_GMT_TRK_REQ_SEQ"]
    assert [n for n in names if n in wanted] == wanted  # ids first, the sequence last
    assert (r.get("F22_AG_GMT_TRK_REQ_ID"), r.get("F22_AG_GMT_TRK_DROP_ID"), r.get("F22_AG_GMT_TRK_REQ_SEQ")) == (21, 0, 1)
    assert r.get("F22_SAR_QRY_SEQ") == 0 and r.get("F22_AG_TGT_COUNT") == 0  # a symbol press is not a marker
    r.step(0.2)
    assert r.native.track_log == [(21, 0)]
    # Tracked: boxed symbol, no plain dot for it, speed/heading text under the cursor.
    assert r.get("F22_AG_GMT_TRKSYM_1_SHOW") == 1
    assert [i for i in range(1, 65) if r.get("F22_AG_GMT_DISPLAY_%d_VALID" % i) == 1] == [1]
    assert r.get("F22_AG_GMT_HOVER_SHOW") == 1 and r.get("F22_AG_GMT_HOVER_TEXT") == "19 KT 090"
    # Press on the tracked vehicle: a marker that follows it.
    r.command("designate")
    r.step()
    assert r.native.track_log == [(21, 0)]
    assert r.get("F22_AG_TGT_COUNT") == 1 and r.get("F22_AG_TGT_ACTIVE") == 1
    assert (r.get("F22_AG_TGT_1_MOVING"), r.get("F22_AG_TGT_1_TRACK_ID"), r.get("F22_AG_TGT_1_SOURCE")) == (1, 21, 3)
    assert (r.get("F22_AG_TGT_1_VN"), r.get("F22_AG_TGT_1_VE")) == (0.0, 10.0)
    assert r.get("F22_SAR_UI_TGT") == "TGT 1 MOV  CE 10 M"
    assert r.get("F22_AG_DESIGNATION_VALID") == 1 and r.get("F22_AG_DESIGNATION_TYPE") == 2
    assert r.get("F22_AG_DESIGNATION_LIVE") == 1
    sequence = r.get("F22_AG_TGT_SEQUENCE")
    for _ in range(20):
        r.native.movers[0]["e"] += 10.0 * DT
        r.step()
    near(r.get("F22_AG_TGT_1_EAST"), r.native.movers[0]["e"], 1e-6)
    near(r.get("F22_AG_DESIGNATION_EAST"), r.native.movers[0]["e"], 3.0)
    assert r.get("F22_AG_TGT_SEQUENCE") == sequence  # following does not count as a change
    near(r.get("F22_AG_TGT_1_TIME"), r.now, 1e-6)
    # Pressing it again makes no second marker.
    put_cursor_on_picture(r, r.native.movers[0]["n"], r.native.movers[0]["e"])
    r.command("designate")
    r.step()
    assert r.get("F22_AG_TGT_COUNT") == 1
    # "Acquire" on an untracked vehicle: request, then the marker by itself.
    put_cursor_on_picture(r, cn - 800, ce - 500)
    r.command("acquire")
    r.step(0.3)
    assert r.native.track_log == [(21, 0), (22, 0)]
    assert r.get("F22_AG_TGT_COUNT") == 2 and r.get("F22_AG_TGT_2_TRACK_ID") == 22 and r.get("F22_AG_TGT_2_MOVING") == 1
    # The track ends: the marker stays where it was as a fixed point.
    last = r.get("F22_AG_TGT_2_NORTH")
    del r.native.movers[1]
    r.step(0.2)
    assert (r.get("F22_AG_TGT_2_VALID"), r.get("F22_AG_TGT_2_MOVING"), r.get("F22_AG_TGT_2_TRACK_ID")) == (1, 0, 0)
    assert r.get("F22_AG_TGT_2_NORTH") == last and r.get("F22_AG_TGT_SEQUENCE") != sequence
    assert r.get("F22_AG_DESIGNATION_TYPE") == 3 and r.get("F22_AG_DESIGNATION_LIVE") == 0
    # Clear all: markers gone and one "drop all" request (both ids 0).
    r.command("undesignate")
    r.step(0.2)
    assert r.native.track_log[-1] == (0, 0) and r.native.tracks == {}
    assert r.get("F22_AG_TGT_COUNT") == 0 and r.get("F22_AG_GMT_TRKSYM_1_SHOW") == 0


def test_ninth_track_request_swaps_the_weakest_unfollowed_track():
    r = Rig()
    r.command("tws")
    r.ag.model.range_nm = 20
    base_n, base_e = r.north + 12000, 3000.0
    r.native.movers = [mover(30 + i, base_n + 900 * (i // 3), base_e + 900 * (i % 3), quality=1.0) for i in range(9)]
    r.native.movers[2]["quality"] = 0.2
    r.native.movers[4]["quality"] = 0.1
    r.step(0.2)
    project = r.ag.project

    def press(index, command="designate"):
        m = r.native.movers[index]
        x, y, _ = project(r.lua.table(north=m["n"], east=m["e"]))
        r.ag.cursor_plot = r.lua.table(x=x, y=y)
        r.ag.press(r.ag, r.now, command == "acquire")
        r.step(0.2)

    for i in range(8):
        press(i)
    assert r.native.track_log == [(30 + i, 0) for i in range(8)] and len(r.native.tracks) == 8
    press(4)  # a marker follows the weakest one
    assert r.get("F22_AG_TGT_1_TRACK_ID") == 34
    press(8)
    assert r.native.track_log[-1] == (38, 32)  # the weakest that no marker follows is given up
    assert set(r.native.tracks) == {30, 31, 33, 34, 35, 36, 37, 38}


def test_emitter_marker_cue():
    r = Rig()
    r.cursor(40, 10)
    # One geolocated ground emitter 10 NM away at 40 degrees, slightly off the cursor.
    en, ee = r.north + 10 * NM * math.cos(math.radians(40.5)), r.east + 10 * NM * math.sin(math.radians(40.5))
    for key, value in (("F22_TACTICAL_INPUT_SEQUENCE", 2), ("F22_TACTICAL_INPUT_RF_COUNT", 1),
                       ("F22_TACTICAL_INPUT_RF_01_GEO_VALID", 1), ("F22_TACTICAL_INPUT_RF_01_GEO_N", en),
                       ("F22_TACTICAL_INPUT_RF_01_GEO_U", 110), ("F22_TACTICAL_INPUT_RF_01_GEO_E", ee)):
        r.p[key] = value
    r.cursor(40, 10)
    r.step()
    r.command("map_exp3")
    r.step()
    assert r.get("F22_AG_EMITTER_1_SHOW") == 1 and r.get("F22_SAR_UI_CUE") == 1
    r.command("designate")
    assert r.get("F22_SAR_REQ_SEQ") == 1
    near(r.get("F22_SAR_REQ_N"), en, 1e-6), near(r.get("F22_SAR_REQ_E"), ee, 1e-6)
    r.step()
    assert r.note().startswith("CUE MAPPING ")
    r.cursor(-40, 10)
    assert r.get("F22_SAR_UI_CUE") == 0


def test_runway_text_is_written_before_the_request():
    # Two parallel strips near the spot, one airfield far away. Edges as the game gives them (x north, y east).
    r = Rig(runways=[(18000.0, 14000.0, 20000.0, 15000.0), (18000.0, 14300.0, 20000.0, 15300.0),
                     (90000.0, 0.0, 93000.0, 0.0)])
    overview = r.ag.overview
    assert len(overview.list) == 3
    text = overview.runway_text(overview, r.lua.table(north=19000.0, east=14500.0), 4000)
    assert text == "19000,14500,26.6,2236,46;19000,14800,26.6,2236,46"
    assert overview.runway_text(overview, r.lua.table(north=19000.0, east=14500.0), 400) == text
    assert overview.runway_text(overview, r.lua.table(north=40000.0, east=14500.0), 4000) == ""
    assert overview.runway_text(overview, None, 4000) == ""
    # Format the native parser accepts: 5 plain numbers, "," and ";" only, <= 8 entries, <= 500 characters.
    many = [(1000.0 * i, 0.0, 1000.0 * i + 3000.0, 100.0 * i) for i in range(12)]
    crowded = Rig(runways=many)
    long_text = crowded.ag.overview.runway_text(crowded.ag.overview, crowded.lua.table(north=5000.0, east=0.0), 4000)
    entries = long_text.split(";")
    assert len(entries) == 8 and len(long_text) <= 500 and " " not in long_text
    for entry in entries:
        n, e, heading, length, width = (float(x) for x in entry.split(","))
        assert 0 <= heading < 360 and 50 <= length <= 10000 and 5 <= width <= 200
    distances = [abs(float(entry.split(",")[0]) - 5000.0) for entry in entries]
    assert distances == sorted(distances)  # nearest the patch centre first
    # On the page: runway outlines on the overview, and the text is in place when native takes the request.
    r.ag.model.range_nm = 20
    r.step(2.5)
    assert any(r.get("F22_SAR_RWY_1_%d_SHOW" % edge) == 1 for edge in range(1, 5))
    bearing = math.degrees(math.atan2(14500.0 - r.east, 19000.0 - r.north))
    distance = math.hypot(14500.0 - r.east, 19000.0 - r.north) / NM
    r.cursor(bearing, distance)
    r.command("map_exp3")
    g = r.lua.globals()
    before = len(g.PUTS)
    r.command("designate")
    names = [g.PUTS[i] for i in range(before + 1, len(g.PUTS) + 1)]
    assert names.index("F22_SAR_RUNWAYS") < names.index("F22_SAR_REQ_SEQ")
    r.step()
    assert r.native.request_log[-1]["runways"] == text


def test_page_survives_without_the_map_picture_path():
    r = Rig(native_ready=False)
    assert r.get("F22_SAR_UI_NA") == 1 and r.get("F22_AG_MAP_VIDEO_SHOW") == 1
    names = [c for c in r.lua.globals().module("Radar_Commands")]
    extra = ["designate_begin", "designate_end", "preview_cancel", "acquire_begin", "nonsense"]
    for name in names + extra:
        if name in ("silent", "power"):
            continue
        r.command(name)
        r.step()
        assert r.get("F22_SAR_REQ_SEQ") == 0 and r.get("F22_SAR_QRY_SEQ") == 0
        assert r.get("F22_SAR_VIEW_SLOT") == 0
        assert r.get("F22_AG_MAP_VIDEO_SHOW") == (r.get("F22_AG_MODE") == 1)
    r.command("rws")
    r.command("undesignate")
    r.cursor(30, 10)
    r.command("designate")
    r.step()
    assert r.get("F22_AG_TGT_COUNT") == 1 and r.get("F22_AG_TGT_1_CE_M") == 30
    assert r.get("F22_AG_TGT_1_ALTITUDE") == 100 and r.get("F22_AG_DESIGNATION_VALID") == 1
    r.p["F22_SAR_NATIVE_READY"] = 1
    r.step()
    assert r.get("F22_AG_MAP_VIDEO_SHOW") == 1 and r.get("F22_SAR_UI_NA") == 0
    r.command("map_exp3")
    r.step(1)
    assert r.get("F22_SAR_REQ_SEQ") == 1
    r.p["F22_SAR_NATIVE_READY"] = 0
    r.step()
    assert r.note() == "MAP N/A" and r.get("F22_SAR_UI_BAR_SHOW") == 0 and r.get("F22_SAR_CANCEL_SEQ") == 1
    # Garbage from native, no position, power off, clock rollback: status text, never an error.
    for name in ("F22_SAR_STATE", "F22_SAR_DONE_SEQ", "F22_SAR_FAIL_REASON", "F22_SAR_MAP_0_VALID", "F22_SAR_MAP_0_N",
                 "F22_SAR_QRY_DONE_SEQ", "F22_AG_GMT_MDV", "F22_AG_GMT_TRK_1_VALID", "F22_AG_GMT_TRK_1_ID"):
        for value in (float("nan"), float("inf"), -1, "text", 1):
            r.p[name] = value
            r.step()
            r.command("designate")
            r.command("map_step")
    r.powered = False
    r.step(0.5)
    assert r.get("F22_AG_STATUS") == 1
    r.powered = True
    r.lua.globals().MODEL_TIME = r.now
    assert r.ag.update(r.ag, None, r.now, DT, True, True)
    assert r.get("F22_AG_STATUS") == 3 and r.get("F22_AG_CURSOR_SHOW") == 0
    r.now = 5.0
    r.step(1)
    r.no_errors()


def test_failed_request_shows_status_text_on_the_page():
    r = Rig()
    for reason, text in ((1, "MAP N/A"), (2, "NO SCENE DATA"), (4, "MAP FAIL")):
        r.native.fail = reason
        r.cursor(30, 10)
        r.command("map_exp3")
        r.command("designate")
        r.step()
        assert r.get("F22_SAR_UI_BAR_SHOW") == 1
        r.until(lambda: r.get("F22_SAR_UI_BAR_SHOW") == 0)
        assert r.note() == text and r.get("F22_SAR_VIEW_SLOT") == 0 and r.get("F22_SAR_UI_STORED") == 0
        r.step(4)
        assert r.note() == ""


def test_retired_fields_are_gone_from_the_checked_packet():
    lua = runtime()
    protocol = lua.globals().module("AG_Radar_Protocol").new(lua.globals().GET, lua.globals().PUT)
    names = set(protocol.fields.values())
    assert "F22_AG_NATIVE_MAP" in names and "F22_AG_GMT_COUNT" in names
    for retired in ("F22_AG_NATIVE_SEA", "F22_AG_AGR_VALID", "F22_AG_AGR_RANGE_FT", "F22_AG_AGR_VELOCITY_KT"):
        assert retired not in names
    source = "".join((ROOT / "Cockpit/Scripts/Systems" / f).read_text(encoding="utf-8")
                     for f in ("AG_Radar_Protocol.lua", "AG_Radar_System.lua", "AG_Radar_Modes.lua"))
    for retired in ("NATIVE_SEA", "F22_AG_AGR_", "CURSOR_PREVIEW", "EXP_PENDING", "SCAN_LIMITED", "CURSOR_AZ_COVERED"):
        assert retired not in source, retired


def buttons(r, view=0):
    controls = r.lua.globals().module("MFD_Controls")
    r.p["HUD_MODE"] = 7
    layout = controls.for_page(16, view, r.lua.globals().GET)
    return {int(k): (v.label, v.command, bool(v.selected)) for k, v in layout.items()}


def test_button_layout_follows_what_is_on_screen():
    r = Rig()
    b = buttons(r)
    assert b[1] == ("MAP", 10601, True) and b[2] == ("GMT", 10602, False)
    assert [b[i] for i in (3, 4, 5)] == [("EXP1", 10646, False), ("EXP2", 10647, False), ("EXP3", 10648, False)]
    assert b[13][0] == "MENU" and b[14][:2] == ("RNG+", 10607) and b[15][:2] == ("RNG-", 10608)
    assert b[17][0] == "DATA" and b[18] == ("FRZ", 10623, False)
    assert buttons(r, view=2)[14][:2] == ("EL UP", 10614)
    assert buttons(r, view=2)[18][:2] == ("GAIN+", 10641)
    r.command("map_exp3")
    r.step()
    assert buttons(r)[5][2] and not buttons(r)[1][2]
    r.make_picture()
    b = buttons(r)
    assert b[9] == ("MAP 1", 10672, True) and b[20][:2] == ("ZM+", 10658)
    assert 14 not in b and b[5][2]
    r.place_marker()
    assert buttons(r)[19][:2] == ("TGT 1", 10629)
    r.p["F22_AG_ASGN_AVAILABLE"] = 1
    r.p["F22_AG_ASGN_ACTIVE"] = 1
    b = buttons(r)
    assert b[11] == ("ASGN", 10991, True) and b[12][:2] == ("ASGN CLR", 10992)
    assert b[17][0] == "DATA" and b[18][0] == "FRZ"
    r.command("tws")
    r.step()
    b = buttons(r)
    assert b[2][2] and 3 not in b and b[20][:2] == ("AZ 90", 10616)
    n = Rig(native_ready=False)
    b = buttons(n)
    assert 9 not in b and 3 not in b and b[17][0] == "DATA" and b[18][0] == "FRZ"

def test_new_picture_while_another_is_on_screen():
    r = Rig()
    assert r.make_picture() == 1
    # Request from the overview, then look at MAP 1 while the second one is collected.
    r.command("return_search")
    r.command("map_exp3")
    r.cursor(30, 10)
    r.command("designate")
    r.step()
    assert r.get("F22_SAR_REQ_SEQ") == 2 and r.get("F22_SAR_REQ_SLOT") == 1
    r.command("map_step")
    r.step()
    assert r.get("F22_SAR_VIEW_SLOT") == 1 and r.get("F22_SAR_UI_STORED") == 1
    r.command("map_step")  # MAP 2 is not offered before its reveal
    r.step()
    assert r.get("F22_SAR_VIEW_SLOT") == 0
    r.command("map_step")
    r.until(lambda: r.get("F22_SAR_UI_BAR_SHOW") == 0)
    assert r.get("F22_SAR_VIEW_SLOT") == 1 and r.note() == "MAP 2 READY" and r.get("F22_SAR_UI_STORED") == 2
    r.command("map_step")
    r.step()
    assert r.get("F22_SAR_VIEW_SLOT") == 2 and r.get("F22_SAR_UI_TITLE").startswith("EXP3")
    # Four slots fill in order; the fifth picture replaces the oldest (MAP 1).
    for expected in (2, 3):
        r.step(3.5)
        r.command("return_search")
        r.command("map_exp3")
        r.cursor(35, 10)
        r.command("designate")
        r.step()
        assert r.get("F22_SAR_REQ_SLOT") == expected, r.note()
        r.until(lambda: r.get("F22_SAR_UI_BAR_SHOW") == 0)
    assert r.get("F22_SAR_UI_STORED") == 4
    first = r.get("F22_SAR_MAP_0_TIME")
    r.command("return_search")
    r.cursor(35, 10)
    r.command("map_exp3")
    r.command("designate")
    r.step()
    assert r.get("F22_SAR_REQ_SLOT") == 0 and r.get("F22_SAR_UI_STORED") == 3
    r.until(lambda: r.get("F22_SAR_UI_BAR_SHOW") == 0)
    assert r.get("F22_SAR_VIEW_SLOT") == 1 and r.get("F22_SAR_MAP_0_TIME") > first


# ---------------------------------------------------------------------------
# 5. The page file itself
# ---------------------------------------------------------------------------
def test_map_frz_and_sil_leave_controls_available():
    r = Rig()
    r.command("vertical_span")
    r.step()
    assert r.get("F22_AG_VIDEO_HOLD") == 1 and buttons(r)[18][2]
    r.command("range_up")
    r.step()
    assert r.get("F22_AG_RADAR_RANGE_NM") == 40 and not buttons(r)[18][2]
    r.command("silent")
    r.step()
    assert r.get("F22_AG_RADAR_EMITTING") == 0 and buttons(r)[18][2]
    assert buttons(r)[8][:2] == ("ACTIVE", 10639)
    for key, value in {"READY": 1, "SEQUENCE": 2, "GENERATION": 1, "TIME": r.now,
                       "SURFACE_DISCOVERY_SEQUENCE": 0, "SURFACE_DISCOVERY_WORK": 0}.items():
        r.p["F22_AESA_" + key] = value
    r.command("active")
    r.step()
    assert r.get("F22_AG_RADAR_EMITTING") == 1 and not buttons(r)[18][2]
    r.p["F22_AESA_SURFACE_DISCOVERY_SEQUENCE"] = 1
    r.p["F22_AESA_SURFACE_DISCOVERY_WORK"] = 1
    r.step()
    assert r.get("F22_AG_RADAR_EMITTING") == 0 and buttons(r)[18][2]
    r.command("azimuth")
    r.step()
    assert r.get("F22_AG_RADAR_WIDTH_DEG") == 45
    r.command("tws")
    r.step()
    assert r.get("F22_AG_MODE") == 2 and r.get("F22_AG_MAP_VIDEO_SHOW") == 0
    r.command("silent")
    r.command("rws")
    r.step()
    assert r.get("F22_AG_VIDEO_HOLD") == 0 and r.get("F22_AG_MAP_VIDEO_SHOW") == 1
    r.ag.controls.antenna = 0
    r.command("elevation_up")
    r.command("gain_up")
    r.step()
    assert r.get("F22_AG_GAIN_INDEX") == 6 and r.get("F22_AG_VIDEO_ANTENNA_DEG") == 1


def test_exp_from_marker_picture_and_refine_at_cursor():
    r = Rig()
    r.cursor(40, 10)
    r.place_marker()
    assert r.get("F22_SAR_REQ_SEQ") == 0 and r.get("F22_AG_TGT_1_VALID") == 1
    n, e = r.get("F22_AG_TGT_1_NORTH"), r.get("F22_AG_TGT_1_EAST")
    r.cursor(25, 8)
    r.command("map_exp2")
    assert r.get("F22_SAR_REQ_SEQ") == 1
    assert (r.get("F22_SAR_REQ_N"), r.get("F22_SAR_REQ_E")) == (n, e)
    r.until(lambda: r.get("F22_SAR_VIEW_SLOT") == 1)
    r.command("map_exp3")
    r.step()
    assert r.get("F22_SAR_REQ_SEQ") == 1 and r.get("F22_SAR_CORRAL_SHOW") == 1
    r.command("cursor_right")
    r.command("designate_begin")
    r.command("designate_end")
    assert r.get("F22_SAR_REQ_SEQ") == 2 and r.get("F22_SAR_REQ_SIZE_M") == 2222
    r.until(lambda: r.get("F22_SAR_VIEW_SLOT") == 2)
    for slot, size, resolution in ((3, 1200, 1), (4, 400, .3)):
        r.command("cursor_right")
        r.step()
        meta = r.ag.current_picture(r.ag)
        maps = r.lua.globals().module("AG_SAR_Maps")
        n, e = maps.uv_to_world(meta, r.ag.maps.u, r.ag.maps.v)
        r.command("zoom_in")
        assert r.get("F22_SAR_REQ_SIZE_M") == size and r.get("F22_SAR_REQ_RES_M") == resolution
        near(r.get("F22_SAR_REQ_N"), n)
        near(r.get("F22_SAR_REQ_E"), e)
        r.until(lambda: r.get("F22_SAR_VIEW_SLOT") == slot)
        assert r.get("F22_SAR_UI_TITLE").startswith(f"EXP3 {size} M")
    before = r.get("F22_SAR_REQ_SEQ")
    r.step(10)
    assert r.get("F22_SAR_REQ_SEQ") == before
    r.command("rws")
    r.step()
    assert r.get("F22_SAR_VIEW_SLOT") == 0 and r.get("F22_AG_MAP_VIDEO_SHOW") == 1


def test_live_map_press_keeps_selected_scale_and_cursor():
    for fraction in (.15, .9):
        r = Rig()
        m = r.ag.model
        m.range_nm, m.cursor_fraction, m.cursor_az = 20, fraction, math.radians(15)
        r.step()
        before = m.range_nm, m.cursor_fraction, m.cursor_az
        r.command("designate_begin")
        r.command("designate_end")
        r.step()
        assert (m.range_nm, m.cursor_fraction, m.cursor_az) == before
        assert r.get("F22_AG_RADAR_RANGE_NM") == 20


def test_background_picture_stays_visible_and_reports_missing_tiles():
    r = Rig()
    r.p["F22_SAR_DIAG_GRAPHICS"] = 3
    r.p["F22_SAR_DIAG_TILES_OK"] = 4
    assert r.make_picture(level="map_exp2") == 1
    r.step(1)
    assert r.get("F22_SAR_REQ_SEQ") == 1
    assert r.get("F22_SAR_UI_QUALITY") == ""
    r.until(lambda: r.get("F22_SAR_REQ_SEQ") == 2)
    r.p["F22_SAR_DIAG_TILES_OK"] = 0
    for _ in range(30):
        r.step()
        assert r.get("F22_SAR_VIEW_SLOT") == 1
        assert r.get("F22_SAR_UI_BAR_SHOW") == 0 and not r.note()
    assert r.get("F22_SAR_UI_QUALITY") == "TERRAIN ONLY"
    assert any("tiles=0" in line for line in r.lua.globals().LOGS.values())
    r.step(10)
    assert r.get("F22_SAR_REQ_SEQ") == 2
    r.command("rws")
    r.step()
    assert r.get("F22_SAR_UI_QUALITY") == ""


def test_exp1_exp2_refresh_same_slot_and_stop():
    for level in ("map_exp1", "map_exp2"):
        for action in ("vertical_span", "map_step", "range_limit", "rws", "leave_display"):
            r = Rig()
            r.make_picture(level=level)
            n, e, size, slot = (r.get("F22_SAR_REQ_" + k) for k in ("N", "E", "SIZE_M", "SLOT"))
            r.until(lambda: r.get("F22_SAR_REQ_SEQ") == 2)
            assert tuple(r.get("F22_SAR_REQ_" + k) for k in ("N", "E", "SIZE_M", "SLOT")) == (n, e, size, slot)
            if action == "range_limit":
                r.north = n - 150 * NM
            elif action == "leave_display":
                r.p["F22_MFD_LAYOUT_READY"] = 1
                r.p["F22_PMFD_PRESENTED_FORMAT"] = 0
            else:
                r.command(action)
            r.step(5)
            assert r.get("F22_SAR_REQ_SEQ") == 2 and r.get("F22_SAR_UI_BAR_SHOW") == 0
            if action == "vertical_span":
                assert r.get("F22_SAR_VIEW_SLOT") == 1 and buttons(r)[18][2]
            if action in ("rws", "map_step"):
                assert r.get("F22_SAR_VIEW_SLOT") == 0


def build_page():
    lua = runtime()
    lua.execute("""
        ELEMENTS, MATERIALS = {}, {}
        FOV = 1
        h_clip_relations = { COMPARE = 1, NULL = 0, REWRITE_LEVEL = 2, INCREASE_LEVEL = 3, DECREASE_LEVEL = 4 }
        function SetScale() end
        function GetScale() return 1 end
        function GetAspect() return 1 end
        function MakeMaterial(texture, color) local m = { texture = texture }; MATERIALS[#MATERIALS + 1] = m; return m end
        function MakeFont() return {} end
        local definitions = {}
        function CreateElement(kind)
            local fields = { kind = kind }
            local element = setmetatable({}, {
                __index = function(_, key) error("Cannot read native element property: " .. key) end,
                __newindex = function(_, key, value) fields[key] = value end,
            })
            definitions[element] = fields
            return element
        end
        function Add(e) ELEMENTS[#ELEMENTS + 1] = assert(definitions[e]) end
        local real = dofile
        function dofile(path)
            if path:find("definitions.lua", 1, true) or path:find("fonts.lua", 1, true) then return end
            return real(path)
        end
        real(LockOn_Options.script_path .. "PMFD_CENTER/ag_radar_format.lua")("PMFD_RDR_PAGE", "T_", "F22_PMFD_VIEW")
    """)
    return lua, [dict(e.items()) for e in lua.globals().ELEMENTS.values()]


def params_up_the_tree(elements, element):
    by_name = {e["name"]: e for e in elements}
    names = []
    while element:
        names += list((element.get("element_params") or {}).values()) if element.get("element_params") else []
        element = by_name.get(element.get("parent_element"))
    return names


def test_page_file_materials_and_live_video_gate():
    lua, elements = build_page()
    textured = [e for e in elements if e["kind"] == "ceTexPoly" and isinstance(e.get("material"), str)]
    used = sorted({e["material"] for e in textured})
    assert used == ["F22SAR0", "F22SAR1", "F22SAR2", "F22SAR3"]
    assert len(textured) == 12
    for e in textured:
        assert e["controllers"][1][1] == "change_color_when_parameter_equal_to_number"
        slot = int(e["material"][-1]) + 1
        gates = params_up_the_tree(elements, e)
        assert "F22_SAR_VIEW_SLOT" in gates and "F22_SAR_VIEW_ZOOM" in gates
        parent = next(x for x in elements if x["name"] == "T_F22_AG_PICTURE_SLOT_%d" % slot)
        low, high = parent["controllers"][1][3], parent["controllers"][1][4]
        assert low < slot < high and high - low < 1
        # "Sensor at the bottom": texture v = 1 on the bottom edge, u left to right.
        corners = [tuple(c.values()) for c in e["vertices"].values()]
        tex = [tuple(c.values()) for c in e["tex_coords"].values()]
        for (x, y), (u, v) in zip(corners, tex):
            assert (u == 1) == (x > 0) and (v == 1) == (y < 0)
    # The host picture "mfd8" exists once and only behind the live MAP gate on the overview.
    host = [m for m in lua.globals().MATERIALS.values() if m.texture == "mfd8"]
    assert len(host) == 1
    video = [e for e in elements if getattr(e.get("material"), "texture", None) == "mfd8"]
    assert len(video) == 1
    gates = params_up_the_tree(elements, video[0])
    assert "F22_AG_MAP_VIDEO_SHOW" in gates and "F22_SAR_VIEW_SLOT" in gates
    # Two continuously rotating halves share a pivot with the fixed corner cuts.
    cuts = [e for e in elements if e.get("parent_element") == "T_F22_AG_VIDEO_CUTS"]
    pivot = next(e for e in cuts if e["name"] == "T_F22_AG_NOSE_PIVOT")
    assert len(cuts) == 3
    x, y, z = pivot["init_pos"].values()
    assert x == z == 0 and y == video[0]["vertices"][1][2]
    for cut in cuts:
        if cut is not pivot:
            assert tuple(cut["vertices"][1].values()) == (x, y)
    halves = [e for e in elements if e.get("parent_element") == pivot["name"]]
    assert len(halves) == 2
    for half in halves:
        assert tuple(half["vertices"][1].values()) == (0, 0)
        assert half["controllers"][1][1] == "rotate_using_parameter"
        assert half["element_params"][1].startswith("F22_SAR_BLIND_PMFD_")
    # Every published position the page draws exists in what the controller writes.
    r = Rig()
    r.step()
    written = {name for name in r.p}
    read = set()
    for e in elements:
        if e.get("element_params"):
            read.update(e["element_params"].values())
    ours = {n for n in read if n.startswith(("F22_SAR_", "F22_AG_TGT_", "F22_AG_GMT_", "F22_AG_CURSOR_",
                                             "F22_AG_EMITTER_", "F22_AG_MAP_"))}
    missing = sorted(n for n in ours if n not in written)
    # Positions are only written while the thing is shown; SHOW/VALID flags and texts always are.
    never = [n for n in missing if n.endswith(("SHOW", "VALID", "TEXT", "TITLE", "NOTE", "MDV", "TGT", "ZOOM",
                                               "SLOT", "NA", "CUE"))]
    assert never == [], never


def test_old_wrapper_file_is_gone():
    assert not (ROOT / "Cockpit/Scripts/PMFD_CENTER/radar_page.lua").exists()


if __name__ == "__main__":
    import sys
    import traceback

    failed = 0
    for name, function in list(globals().items()):
        if name.startswith("test_") and callable(function):
            try:
                function()
                print("ok  ", name)
            except Exception:
                failed += 1
                print("FAIL", name)
                traceback.print_exc()
    print("%d failed" % failed if failed else "all passed")
    sys.exit(1 if failed else 0)
