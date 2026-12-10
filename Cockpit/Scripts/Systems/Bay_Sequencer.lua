-- GPL-3.0-or-later. Weapon-bay door, side-bay trapeze and main-bay ejector
-- sequencing. Pure logic: no DCS globals, so it runs under a bare Lua 5.1 host.
--
-- Public sources for the behaviour (timings not published are marked ESTIMATE):
--   * AIM-9 on the LAU-141/A trapeze, one per side bay. "Auto-doors": the side
--     door opens and the trapeze swings the missile out so its seeker can see;
--     if it is not launched the trapeze retracts and the door closes.
--   * AIM-9X Block II is lock-on-after-launch capable, so the side door can stay
--     closed until the launch command.
--   * AIM-120 on the LAU-142/A AVEL vertical ejector: ejection in under 0.1 s,
--     whole bay open-to-close cycle about 3 s.
--
-- Model animation (Shapes/F-22A.EDM, side bays): draw args 601 (left) and 602
-- (right) rotate the door over 0..0.6 and the missile rail with its front/back
-- arms over 0.6..1. One argument therefore carries both stages; there is no
-- separate trapeze argument. The main bay (arg 600) has doors only.
local M = {}

M.DOOR_TRAVEL = 0.6 -- side-bay argument value at which the door is fully open
M.DOOR_SECONDS = 0.4 -- airborne door travel time (the mod's existing 2.5/s rate)
M.TRAPEZE_SECONDS = 0.5 -- ESTIMATE: LAU-141/A extend or retract time
M.OPEN = 0.98 -- argument threshold: store exposed / main doors open
M.SRM_HOLD_SECONDS = 10 -- retract this long after the last cue without a launch
M.LOAL_ACQUIRE_SECONDS = 3 -- ESTIMATE: Block II acquisition window once extended
M.EJECT_SECONDS = 0.1 -- LAU-142/A stroke after the main doors reach open
M.MAIN_CYCLE_SECONDS = 3 -- main bay, doors start opening to doors closed
-- Doors stay open this long after a main-bay release so one shot's cycle,
-- open + eject + dwell + close, lasts MAIN_CYCLE_SECONDS.
M.MAIN_DWELL_SECONDS = M.MAIN_CYCLE_SECONDS - 2 * M.DOOR_SECONDS - M.EJECT_SECONDS

-- The mod's AIM-9X Block II stores. The stock AIM-9X (Block I) and AIM-9M are
-- lock-before-launch and use the auto-door path.
M.loal_ids = { ["{AIM9X-BLKII}"] = true, ["{LAU_115_2xAIM9X-II}"] = true, ["{LAU_115_2xAIM9X-II}}"] = true }
function M.loal(info)
    return type(info) == "table" and M.loal_ids[info.CLSID or info.clsid or ""] == true
end

local function clamp(value)
    if type(value) ~= "number" or value ~= value then
        return 0
    end
    return math.max(0, math.min(1, value))
end

-- Linear actuator [normalized travel/second]; dt already includes hydraulic authority.
function M.step(current, open, rate, dt, powered)
    current = clamp(current)
    if not powered then
        return current
    end
    local maximum = rate * dt
    local target = open and 1 or 0
    return clamp(current + math.max(-maximum, math.min(maximum, target - current)))
end

-- Side-bay actuator on the shared door/trapeze argument. Opening moves the
-- door first and then the trapeze; closing retracts the trapeze first.
function M.step_side(current, open, dt, powered)
    current = clamp(current)
    if not powered or type(dt) ~= "number" or not (dt > 0) then
        return current
    end
    local door_rate = M.DOOR_TRAVEL / M.DOOR_SECONDS
    local trapeze_rate = (1 - M.DOOR_TRAVEL) / M.TRAPEZE_SECONDS
    if open then
        if current < M.DOOR_TRAVEL then
            local need = (M.DOOR_TRAVEL - current) / door_rate
            if need >= dt then
                return current + door_rate * dt
            end
            dt, current = dt - need, M.DOOR_TRAVEL
        end
        return math.min(1, current + trapeze_rate * dt)
    end
    if current > M.DOOR_TRAVEL then
        local need = (current - M.DOOR_TRAVEL) / trapeze_rate
        if need >= dt then
            return current - trapeze_rate * dt
        end
        dt, current = dt - need, M.DOOR_TRAVEL
    end
    return math.max(0, current - door_rate * dt)
end

function M.door(argument)
    return math.min(1, clamp(argument) / M.DOOR_TRAVEL)
end
function M.trapeze(argument)
    return math.max(0, (clamp(argument) - M.DOOR_TRAVEL) / (1 - M.DOOR_TRAVEL))
end

local function valid_time(now)
    return type(now) == "number" and now == now and math.abs(now) < 1e9
end

function M.new()
    local sequencer = { side = {}, main = { clear_until = -math.huge } }

    local function reset_srm(key)
        sequencer.side = { key = key, hold_until = -math.huge, command = false, was_launch = false }
        return sequencer.side
    end
    reset_srm(nil)

    -- Selected side-bay AIM-9. input:
    --   active  interlocks satisfied (airborne, mission power, master arm, SRM in a side bay)
    --   key     identity of the selected round; a change retracts and restarts
    --   loal    AIM-9X Block II profile
    --   cue     target inside the envelope, seeker lock, air override or an uncage press
    --   launch  the gated release input is held
    --   arg     side-bay draw argument of the selected side
    --   locked  seeker lock
    --   shots   IR launch counter
    -- Returns open, release, uncage, pending:
    --   open     door + trapeze request for the selected side
    --   release  IR release request (rises only once the seeker can launch)
    --   uncage   Block II launch in progress: free the seeker to acquire
    --   pending  Block II launch command latched and not yet resolved
    function sequencer:srm(now, input)
        local s = self.side
        if not valid_time(now) or (s.clock and now < s.clock) or s.key ~= input.key then
            s = reset_srm(input.key)
        end
        if not valid_time(now) then
            return false, false, false, false
        end
        s.clock = now
        if not input.active then
            -- Deselect or a lost interlock: retract immediately and drop any command.
            s.hold_until, s.command, s.was_launch = -math.huge, false, input.launch and true or false
            return false, false, false, false
        end
        local exposed = clamp(input.arg) >= M.OPEN
        local launch = input.launch and true or false
        if input.cue or (launch and not input.loal) then
            s.hold_until = now + M.SRM_HOLD_SECONDS
        end
        local open = now < s.hold_until
        local release, uncage = false, false
        if input.loal then
            if launch and not s.was_launch and not s.command then
                s.command, s.shots, s.deadline = true, input.shots, nil
                -- Bounds a jammed door; the acquisition window starts at exposure.
                s.abort = now + M.DOOR_SECONDS + M.TRAPEZE_SECONDS + M.LOAL_ACQUIRE_SECONDS + 1
            end
            if s.command then
                if input.shots ~= s.shots then
                    s.command = false -- The round left.
                else
                    if exposed and not s.deadline then
                        s.deadline = now + M.LOAL_ACQUIRE_SECONDS
                    end
                    if now >= (s.deadline or s.abort) then
                        s.command = false -- No acquisition: retract and close.
                    end
                end
            end
            if s.command then
                open, uncage = true, true
                -- Raised only with lock, so the native launch edge sees a tracking seeker.
                release = exposed and input.locked and true or false
            end
        else
            s.command = false
            release = launch and exposed
        end
        s.was_launch = launch
        return open, release, uncage, s.command
    end

    local function mrm_state(now)
        local m = sequencer.main
        if not valid_time(now) or (m.clock and now < m.clock) then
            m.clear_until, m.opened = -math.huge, nil
        end
        m.clock = valid_time(now) and now or nil
        return m
    end

    -- Main-bay door request. command: release input held with interlocks satisfied.
    function sequencer:mrm_open(now, command)
        local m = mrm_state(now)
        return (command and true or false) or (valid_time(now) and now < m.clear_until)
    end

    -- LAU-142/A: true once the main doors have been open for the ejector stroke.
    function sequencer:mrm_ready(now, argument)
        local m = mrm_state(now)
        if not valid_time(now) or clamp(argument) < M.OPEN then
            m.opened = nil
            return false
        end
        m.opened = m.opened or now
        return now - m.opened >= M.EJECT_SECONDS - 1e-9
    end

    -- A main-bay release was commanded: keep the doors open for the rest of the
    -- cycle. A further release inside the cycle (ripple) extends it.
    function sequencer:mrm_released(now)
        if valid_time(now) then
            self.main.clear_until = math.max(self.main.clear_until, now + M.MAIN_DWELL_SECONDS)
        end
    end

    function sequencer:reset()
        reset_srm(nil)
        self.main = { clear_until = -math.huge }
    end

    return sequencer
end

return M
