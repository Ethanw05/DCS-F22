"""Bay door / trapeze / ejector state machine (Cockpit/Scripts/Systems/Bay_Sequencer.lua).

Runs the real Lua module under Lua 5.1 (lupa) with a 20 ms frame loop that mirrors
Weapon_System.lua: decide the request from the pre-step draw argument, then step
the actuator. Run: python tests/test_bay_sequencer.py  (or pytest).
"""
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
DT = 0.02


def load():
    lua = LuaRuntime(unpack_returned_tuples=True)
    source = (ROOT / "Cockpit/Scripts/Systems/Bay_Sequencer.lua").read_text(encoding="utf-8")
    module = lua.execute(source)
    return lua, module


class Side:
    """One side bay with the selected AIM-9, stepped like Weapon_System.update()."""

    def __init__(self, loal):
        self.lua, self.module = load()
        self.seq = self.module.new()
        self.arg, self.now, self.frame = 0.0, 100.0, 0
        self.input = self.lua.table(active=True, key=1, loal=loal, cue=False, launch=False,
                                    arg=0.0, locked=False, shots=0)
        self.open = self.release = self.uncage = self.pending = False
        self.exposed_at = self.closed_at = self.release_at = None

    def step(self, seconds=DT, **changes):
        for name, value in changes.items():
            self.input[name] = value
        for _ in range(max(1, round(seconds / DT))):
            self.input.arg = self.arg
            self.open, self.release, self.uncage, self.pending = self.seq.srm(self.seq, self.now, self.input)
            before = self.arg
            self.arg = self.module.step_side(self.arg, self.open, DT, True)
            self.frame += 1
            self.now = 100.0 + self.frame * DT
            if self.arg >= self.module.OPEN and before < self.module.OPEN:
                self.exposed_at = self.now
            if self.arg <= 0 and before > 0:
                self.closed_at = self.now
            if self.release and self.release_at is None:
                self.release_at = self.now

    def run_until(self, condition, limit=30.0):
        start = self.now
        while not condition():
            assert self.now - start < limit, "condition not reached"
            self.step()
        return self.now - start


def near(value, expected, tolerance=0.045):
    assert abs(value - expected) <= tolerance, (value, expected)


def test_actuator_sequences_door_then_trapeze():
    _, m = load()
    arg, t = 0.0, 0.0
    door_open = None
    while arg < 1:
        arg = m.step_side(arg, True, DT, True)
        t += DT
        if door_open is None and m.door(arg) >= 1:
            door_open = t
            assert m.trapeze(arg) < 0.05  # trapeze starts only once the door is open
    near(door_open, m.DOOR_SECONDS, 0.021)
    near(t, m.DOOR_SECONDS + m.TRAPEZE_SECONDS, 0.021)
    # Closing: the trapeze is in before the door moves.
    arg = m.step_side(1.0, False, m.TRAPEZE_SECONDS / 2, True)
    assert m.door(arg) == 1 and abs(m.trapeze(arg) - 0.5) < 1e-6
    arg = m.step_side(1.0, False, m.TRAPEZE_SECONDS + m.DOOR_SECONDS / 2, True)
    assert m.trapeze(arg) == 0 and abs(m.door(arg) - 0.5) < 1e-6
    assert m.step_side(0.3, True, DT, False) == 0.3  # unpowered actuators hold
    assert m.step(0.0, True, 2.5, DT, True) == 2.5 * DT  # main-bay linear door


def test_older_aim9_auto_doors_extend_lock_launch():
    bay = Side(loal=False)
    bay.step(1.0)
    assert bay.arg == 0 and not bay.open  # selected, no cue: door stays closed
    start = bay.now
    bay.step(cue=True)
    bay.run_until(lambda: bay.exposed_at is not None)
    near(bay.exposed_at - start, bay.module.DOOR_SECONDS + bay.module.TRAPEZE_SECONDS)
    assert not bay.release and not bay.uncage  # extended is not a launch
    bay.step(0.5, locked=True)
    assert not bay.release
    bay.step(launch=True)
    assert bay.release and not bay.pending
    # The launch press alone also opens the bay, but cannot release before exposure.
    cold = Side(loal=False)
    cold.step(0.5, launch=True)
    assert cold.open and not cold.release and cold.arg < cold.module.OPEN
    cold.step(0.6)
    assert cold.release


def test_timeout_retracts_and_deselect_retracts_at_once():
    bay = Side(loal=False)
    bay.step(2.0, cue=True)
    assert bay.arg == 1
    lost = bay.now
    bay.step(cue=False)
    bay.step(bay.module.SRM_HOLD_SECONDS - 0.2)
    assert bay.arg == 1  # still out inside the hold
    bay.run_until(lambda: bay.closed_at is not None)
    near(bay.closed_at - lost,
         bay.module.SRM_HOLD_SECONDS + bay.module.TRAPEZE_SECONDS + bay.module.DOOR_SECONDS, 0.07)
    # A new cue inside the hold restarts it.
    bay = Side(loal=False)
    bay.step(2.0, cue=True)
    bay.step(8.0, cue=False)
    bay.step(cue=True)
    bay.step(8.0, cue=False)
    assert bay.arg == 1
    # Deselect / master arm off: no hold.
    off = bay.now
    bay.step(active=False)
    bay.run_until(lambda: bay.arg == 0)
    near(bay.now - off, bay.module.TRAPEZE_SECONDS + bay.module.DOOR_SECONDS)
    # Changing the selected round also drops the hold.
    bay = Side(loal=False)
    bay.step(2.0, cue=True)
    bay.step(cue=False, key=2)
    assert not bay.open


def test_aim9x_block_ii_door_closed_until_launch_then_loal():
    bay = Side(loal=True)
    bay.step(3.0)
    assert bay.arg == 0 and not bay.open and not bay.release
    start = bay.now
    bay.step(launch=True)  # launch command, no seeker lock (door was closed)
    assert bay.open and bay.uncage and bay.pending and not bay.release
    bay.step(0.2, launch=False)  # a short press is enough: the command is latched
    assert bay.pending and not bay.release
    bay.run_until(lambda: bay.exposed_at is not None)
    near(bay.exposed_at - start, bay.module.DOOR_SECONDS + bay.module.TRAPEZE_SECONDS)
    bay.step(0.3)
    assert bay.uncage and not bay.release  # extended, acquiring
    bay.step(locked=True)
    assert bay.release  # lock after the launch command releases the round
    bay.step(shots=1)
    assert not bay.release and not bay.pending and not bay.open
    bay.run_until(lambda: bay.arg == 0, 2.0)
    # Held input is one command, not a second launch.
    bay.step(1.0, launch=True)
    assert bay.pending
    bay.step(shots=2)
    bay.step(1.0)
    assert not bay.pending and not bay.release


def test_aim9x_block_ii_no_acquisition_and_interlock_abort():
    bay = Side(loal=True)
    start = bay.now
    bay.step(launch=True)
    bay.step(launch=False)
    bay.run_until(lambda: not bay.pending)
    near(bay.now - start,
         bay.module.DOOR_SECONDS + bay.module.TRAPEZE_SECONDS + bay.module.LOAL_ACQUIRE_SECONDS, 0.07)
    assert not bay.release and bay.release_at is None
    bay.run_until(lambda: bay.arg == 0, 2.0)
    # Master arm off / deselect during the sequence cancels it.
    bay = Side(loal=True)
    bay.step(launch=True)
    bay.step(0.5)
    bay.step(active=False)
    assert not bay.pending and not bay.open and not bay.uncage
    bay.step(active=True, locked=True)  # input still held: no new command
    bay.step(1.5)
    assert not bay.pending and not bay.release and bay.arg == 0
    # An uncage press exposes a Block II round like the older missile (pre-launch lock).
    bay = Side(loal=True)
    bay.step(cue=True)
    bay.step(1.2, cue=False)
    assert bay.arg == 1 and not bay.uncage
    bay.step(locked=True, launch=True)
    assert bay.release


class Main:
    """Main bay with AMRAAMs, stepped like Weapon_System.update()."""

    def __init__(self):
        self.lua, self.module = load()
        self.seq = self.module.new()
        self.arg, self.frame, self.now = 0.0, 0, 50.0
        self.held = False
        self.releases, self.min_arg_after_open = [], 1.0
        self.closed_at = None

    def step(self, seconds=DT):
        for _ in range(max(1, round(seconds / DT))):
            opening = self.seq.mrm_open(self.seq, self.now, self.held)
            before = self.arg
            self.arg = self.module.step(self.arg, opening, 2.5, DT, True)
            ready = self.seq.mrm_ready(self.seq, self.now, self.arg)
            if self.held and ready:  # native release; the input is then consumed
                self.seq.mrm_released(self.seq, self.now)
                self.releases.append(self.now)
                self.held = False
            if self.releases:
                self.min_arg_after_open = min(self.min_arg_after_open, self.arg) if self.closed_at is None else \
                    self.min_arg_after_open
            self.frame += 1
            self.now = 50.0 + self.frame * DT
            if self.arg <= 0 and before > 0:
                self.closed_at = self.now


def test_amraam_three_second_cycle():
    bay = Main()
    start = bay.now
    bay.held = True
    bay.step(0.3)
    assert not bay.releases  # doors still travelling
    bay.step(5.0)
    assert len(bay.releases) == 1
    near(bay.releases[0] - start, bay.module.DOOR_SECONDS + bay.module.EJECT_SECONDS)
    near(bay.closed_at - start, bay.module.MAIN_CYCLE_SECONDS, 0.07)
    # Releasing the input before the doors open closes them without a shot.
    bay = Main()
    bay.held = True
    bay.step(0.2)
    bay.held = False
    bay.step(1.0)
    assert not bay.releases and bay.arg == 0


def test_amraam_ripple_keeps_doors_open():
    bay = Main()
    start = bay.now
    bay.held = True
    bay.step(1.5)
    assert len(bay.releases) == 1
    bay.held = True  # second shot commanded inside the first cycle
    bay.step(DT)
    assert len(bay.releases) == 2  # doors already open: no new door travel
    near(bay.releases[1] - start, 1.5)
    bay.step(8.0)
    assert bay.min_arg_after_open >= bay.module.OPEN or bay.closed_at is not None
    near(bay.closed_at - start, 1.5 + bay.module.MAIN_DWELL_SECONDS + bay.module.DOOR_SECONDS, 0.07)
    # Doors never left open between the two shots.
    bay = Main()
    bay.held = True
    bay.step(1.5)
    bay.held = True
    low = 1.0
    for _ in range(100):
        bay.step(DT)
        low = min(low, bay.arg)
    assert low == 1.0


def test_block_ii_store_identity():
    lua, m = load()
    assert m.loal(lua.table(CLSID="{AIM9X-BLKII}"))
    assert m.loal(lua.table(CLSID="{LAU_115_2xAIM9X-II}"))
    assert not m.loal(lua.table(CLSID="{5CE2FF2A-645A-4197-B48D-8720AC69394F}"))  # stock AIM-9X
    assert not m.loal(lua.table(CLSID="{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}"))  # AIM-9M
    assert not m.loal(None)


def test_weapon_system_compiles_and_uses_sequencer():
    lua = LuaRuntime()
    source = (ROOT / "Cockpit/Scripts/Systems/Weapon_System.lua").read_text(encoding="utf-8-sig")
    lua.compile(source)  # also enforces Lua 5.1 local/upvalue limits
    for needle in ("Bay_Sequencer.lua", "bay:srm(", "bay:mrm_open(", "bay:mrm_ready(", "bay:mrm_released(",
                   "step_side("):
        assert needle in source, needle


if __name__ == "__main__":
    tests = [value for name, value in sorted(globals().items()) if name.startswith("test_")]
    for test in tests:
        test()
        print("ok", test.__name__)
    print(len(tests), "passed")
