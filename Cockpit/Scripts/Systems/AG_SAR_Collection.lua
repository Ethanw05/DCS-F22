-- GPL-3.0-or-later. Map-picture request rules and request/reveal sequencing.
-- GAME MODEL: every number here (detail levels, range limits, the side-angle
-- rule and the waiting time) is invented or estimated for gameplay. None of it
-- is a published figure for any real sensor.
--
-- Params (SAR-CONTRACT.txt): Lua -> native F22_SAR_REQ_{SEQ,N,E,SIZE_M,RES_M,SLOT},
-- F22_SAR_CANCEL_SEQ; native -> Lua F22_SAR_{STATE,PROGRESS,DONE_SEQ,FAIL_REASON,
-- NATIVE_READY}. This module owns the geometry gate and the waiting time: the
-- picture is revealed only when native reports ready AND the wait has elapsed.
local M = {
    nm = 1852,
    -- Game tuning for this mod. The cockpit interaction follows DCS module
    -- conventions; these dimensions, range limits, and wait are gameplay values.
    levels = {
        { name = "EXP1", half_angle = math.rad(22.5), max_nm = 40 },
        { name = "EXP2", half_angle = math.rad(6.3), max_nm = 40 },
        { name = "EXP3", size_m = 2222, max_nm = 30 },
    },
    refinements = {
        { size_m = 1200, res_m = 1 },
        { size_m = 400, res_m = 0.3 },
    },
    -- SarScene.h caps the displayed square at 40 km, including for EXP1.
    maximum_size_m = 40000,
    min_nm = 3,
    side_limit = math.rad(8),
    nose_limit = math.rad(60),
    -- Wait T = time_k * R / (2 * res * v_cross) + time_pad, clamped.
    time_k = 0.03,
    time_pad = 2,
    time_min = 2,
    time_max = 45,
    -- Native must answer within this long after the wait, or the request fails.
    native_grace = 20,
    -- Seconds a one-shot status note stays on the page.
    note_seconds = 3,
    fail_text = { [1] = "MAP N/A", [2] = "NO SCENE DATA", [3] = "MAP ABORT", [4] = "MAP FAIL" },
}
M.__index = M

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e9
end
M.finite = finite

local function wrap(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end
M.wrap = wrap

local function next_sequence(value)
    return value % 16777215 + 1
end

-- own = { north, east, heading, track, speed } (radians true, m/s ground speed).
function M.geometry(own, point)
    if not own or not finite(own.north) or not finite(own.east) or not finite(own.heading)
        or not point or not finite(point.north) or not finite(point.east) then
        return
    end
    local dn, de = point.north - own.north, point.east - own.east
    local bearing = math.atan2(de, dn)
    local track = finite(own.track) and own.track or own.heading
    local off_track = wrap(bearing - track)
    return {
        range = math.sqrt(dn * dn + de * de),
        bearing = bearing,
        off_nose = wrap(bearing - own.heading),
        off_track = off_track,
        cross_speed = math.max(0, finite(own.speed) and own.speed or 0) * math.abs(math.sin(off_track)),
    }
end

-- Width is determined from the requested centre's ground range. The native
-- four-by-four tile planner chooses the achieved resolution independently.
function M.spec(level_index, range, refinement)
    local level = M.levels[level_index]
    if not level or not finite(range) or range <= 0 then return end
    local finer = level_index == 3 and M.refinements[refinement]
    local size = finer and finer.size_m or level.size_m
        or math.min(M.maximum_size_m, 2 * range * math.tan(level.half_angle))
    return {
        size_m = size,
        res_m = finer and finer.res_m or math.max(1, size / 1024),
        max_nm = level.max_nm,
    }
end

function M.side_ok(geometry)
    return math.abs(geometry.off_track) >= M.side_limit - 1e-8
end

function M.check(geometry, level)
    if not geometry or not level then
        return false, "NO POSITION"
    end
    if geometry.range > level.max_nm * M.nm + 1e-6 then
        return false, string.format("MAX %d NM", level.max_nm)
    end
    if geometry.range < M.min_nm * M.nm - 1e-6 then
        return false, string.format("MIN %d NM", M.min_nm)
    end
    if math.abs(geometry.off_nose) > M.nose_limit + 1e-8 then
        return false, geometry.off_nose < 0 and "TURN L" or "TURN R"
    end
    if not M.side_ok(geometry) then
        return false, "BLIND ZONE"
    end
    return true
end

function M.time(range_m, res_m, cross_speed)
    local seconds = M.time_max
    if finite(range_m) and finite(res_m) and finite(cross_speed) and res_m > 0 and cross_speed > 1e-3 then
        seconds = M.time_k * range_m / (2 * res_m * cross_speed) + M.time_pad
    end
    return math.max(M.time_min, math.min(M.time_max, seconds))
end

function M.new(get, put)
    local start = get("F22_SAR_REQ_SEQ")
    local cancel = get("F22_SAR_CANCEL_SEQ")
    return setmetatable({
        get = get,
        put = put,
        sequence = finite(start) and start >= 0 and math.floor(start) or 0,
        cancel_sequence = finite(cancel) and cancel >= 0 and math.floor(cancel) or 0,
        -- Slots whose native picture must not be shown (AG_SAR_Maps.viewable):
        -- true while a collection is writing it, its request sequence after
        -- that collection ended without a reveal.
        hidden = {},
    }, M)
end

function M:native_ready()
    return self.get("F22_SAR_NATIVE_READY") == 1
end

function M:set_note(text, now)
    self.note, self.note_until = text, (now or 0) + M.note_seconds
end

function M:current_note(now)
    if self.note and finite(now) and now <= self.note_until and now >= self.note_until - M.note_seconds - 1 then
        return self.note
    end
    self.note = nil
end

-- Start one collection. Returns true, or false and the refusal note.
function M:request(now, point, level_index, slot, own, options)
    options = options or {}
    local geometry = M.geometry(own, point)
    local level = M.levels[level_index]
    local spec = options.spec or (geometry and M.spec(level_index, geometry.range, options.refinement))
    local note
    if self.active or self.cancel_pending then
        return false
    end
    if not self:native_ready() then
        note = "MAP N/A"
    elseif not finite(now) or not level or not finite(slot) or slot % 1 ~= 0 or slot < 0 or slot > 3 then
        note = "MAP FAIL"
    else
        local ok, reason = M.check(geometry, level)
        if not ok then
            note = reason
        end
    end
    if note then
        self:set_note(note, now)
        return false, note
    end
    self.sequence = next_sequence(self.sequence)
    self.active = {
        sequence = self.sequence,
        slot = slot,
        level = level_index,
        refinement = options.refinement,
        refresh = options.refresh,
        spec = spec,
        availability = options.availability,
        point = { north = point.north, east = point.east, altitude = point.altitude },
        start = now,
        seconds = M.time(geometry.range, spec.res_m, geometry.cross_speed),
        cue = options.cue == true,
        native_done = false,
    }
    local previous = self.hidden[slot]
    local current = self.get("F22_SAR_MAP_" .. slot .. "_SEQ")
    if previous == current or type(previous) == "table" and (previous.prior == current or previous.latest == current) then
        self.active.prior_hidden = current
    end
    self.hidden[slot] = options.refresh and self.sequence or true
    local put = self.put
    put("F22_SAR_REQ_N", point.north)
    put("F22_SAR_REQ_E", point.east)
    put("F22_SAR_REQ_SIZE_M", spec.size_m)
    put("F22_SAR_REQ_RES_M", spec.res_m)
    put("F22_SAR_REQ_SLOT", slot)
    -- Last, so native never pairs a new sequence with the previous request.
    put("F22_SAR_REQ_SEQ", self.sequence)
    self.note = nil
    return true
end

-- The collection ended. Without a reveal its picture stays hidden even when
-- native had already stored it (the wait is part of the game rule).
local function finish(self, revealed)
    local a = self.active
    self.active = nil
    if revealed then
        self.hidden[a.slot] = nil
    else
        local prior = a.prior_hidden
        self.hidden[a.slot] = prior and { prior = prior, latest = a.sequence } or a.sequence
    end
end

local function native_collecting(get)
    local state = get("F22_SAR_STATE")
    return state == 1 or state == 2
end

local function send_cancel(self)
    self.cancel_sequence = next_sequence(self.cancel_sequence)
    self.put("F22_SAR_CANCEL_SEQ", self.cancel_sequence)
end

local function drain_cancel(self, now)
    local pending = self.cancel_pending
    if not pending then return end
    local get = self.get
    if get("F22_SAR_DONE_SEQ") == pending.sequence or not finite(now)
        or now >= pending.expires then
        self.cancel_pending = nil
    elseif not pending.sent_busy and native_collecting(get) then
        -- Cancel and request can arrive in the same native tick. In that case
        -- the native side processes the cancel before it sees the new request.
        send_cancel(self)
        pending.sent_busy = true
    end
end

-- Abort the running collection (pilot cancel, geometry, sensor off).
function M:cancel(now, note, retain_refresh)
    if not self.active then
        return false
    end
    local active = self.active
    local get = self.get
    if retain_refresh and active.refresh and get("F22_SAR_DONE_SEQ") == active.sequence
        and get("F22_SAR_STATE") == 3 and get("F22_SAR_MAP_" .. active.slot .. "_VALID") == 1
        and get("F22_SAR_MAP_" .. active.slot .. "_SEQ") == active.sequence then
        -- The single native texture for this slot already contains this frame.
        -- Preserve the completed frame when the pilot stops continuous refresh.
        finish(self, true)
        return true, active
    end
    finish(self, false)
    if get("F22_SAR_DONE_SEQ") ~= active.sequence and finite(now) then
        self.cancel_pending = {sequence = active.sequence, expires = now + M.native_grace,
            sent_busy = native_collecting(get)}
    end
    send_cancel(self)
    if not (retain_refresh and active.refresh) then
        self:set_note(note or "MAP ABORT", now)
    end
    return true
end

-- Forget everything without telling native (mission clock rollback).
function M:reset()
    self.cancel_pending = nil
    if self.active then
        finish(self, false)
    end
    self.note = nil
end

-- Returns "revealed", collection when a picture becomes viewable; "failed" on
-- failure or abort; nil otherwise. `emitting` is false while the sensor is
-- off or silenced.
function M:update(now, own, emitting)
    drain_cancel(self, now)
    local a = self.active
    if not a then
        return
    end
    if not finite(now) or now < a.start then
        self:cancel(now)
        return "failed"
    end
    if not emitting then
        self:cancel(now)
        return "failed"
    end
    local geometry = M.geometry(own, a.point)
    if not M.check(geometry, M.levels[a.level]) then
        self:cancel(now)
        return "failed"
    end
    local get = self.get
    if not a.native_done and get("F22_SAR_DONE_SEQ") == a.sequence then
        local state = get("F22_SAR_STATE")
        if state == 3 then
            a.native_done = true
        elseif state == 4 then
            local reason = get("F22_SAR_FAIL_REASON")
            finish(self, false)
            self:set_note(M.fail_text[reason] or "MAP FAIL", now)
            return "failed"
        end
    end
    local elapsed = now - a.start
    -- Background frames have already waited on the displayed picture. Publish
    -- them as soon as the game swaps that slot's texture and metadata.
    if a.native_done and (a.refresh or elapsed >= a.seconds) then
        local stored = get("F22_SAR_MAP_" .. a.slot .. "_VALID") == 1
        finish(self, stored)
        if not stored then
            self:set_note("MAP FAIL", now)
            return "failed"
        end
        return "revealed", a
    end
    if not a.native_done and elapsed > a.seconds + M.native_grace then
        self:cancel(now, "MAP FAIL")
        return "failed"
    end
end

-- fraction 0..1 of the wait, whole seconds remaining.
function M:progress(now)
    local a = self.active
    if not a or a.refresh or not finite(now) then
        return 0, 0
    end
    local elapsed = math.max(0, now - a.start)
    return math.min(1, elapsed / a.seconds), math.max(0, math.ceil(a.seconds - elapsed))
end

function M:status_text(now)
    local a = self.active
    if a and not a.refresh then
        local _, remaining = self:progress(now)
        local head = a.cue and "CUE " or ""
        if remaining <= 0 then
            return head .. "PROCESSING"
        end
        return string.format("%sMAPPING %d S", head, remaining)
    end
    return self:current_note(now)
end

return M
