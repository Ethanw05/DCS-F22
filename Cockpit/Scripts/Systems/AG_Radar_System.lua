-- GPL-3.0-or-later. Controller of the ground map page (game display logic).
-- MAP uses the simulator's live ground picture with optional expanded
-- pictures in four slots. GMT uses the independent vehicle plot.
local Model = dofile(LockOn_Options.script_path .. "Systems/AG_Radar_Computer.lua")
local Display = dofile(LockOn_Options.script_path .. "Systems/Radar_Display.lua")
local ground_format = dofile(LockOn_Options.script_path .. "Systems/Display_Routing.lua").pages.ground
local Modes = dofile(LockOn_Options.script_path .. "Systems/AG_Radar_Modes.lua")
local Collection = dofile(LockOn_Options.script_path .. "Systems/AG_Radar_Collection.lua")
local Protocol = dofile(LockOn_Options.script_path .. "Systems/AG_Radar_Protocol.lua")
local TargetSnapshot = dofile(LockOn_Options.script_path .. "Systems/AG_Target_Snapshot.lua")
local Targets = dofile(LockOn_Options.script_path .. "Systems/AG_Radar_Targets.lua")
local Capture = dofile(LockOn_Options.script_path .. "Systems/AG_Radar_Capture.lua")
local Sar = dofile(LockOn_Options.script_path .. "Systems/AG_SAR_Collection.lua")
local Maps = dofile(LockOn_Options.script_path .. "Systems/AG_SAR_Maps.lua")
local Overview = dofile(LockOn_Options.script_path .. "Systems/AG_SAR_Overview.lua")
local Gmt = dofile(LockOn_Options.script_path .. "Systems/AG_GMT_Display.lua")
-- F22_AG_STATUS: why the page is not live, most basic cause first.
-- The format shows one specific text per code instead of a generic label.
local status = { live = 0, radar_off = 1, radar_not_ready = 2, no_position = 3, sensor_not_ready = 4,
    image_not_ready = 5, frozen = 6, silent = 7 }
local M = { status = status,
    -- Seconds to wait for the answer to a picture pixel query.
    query_seconds = 2,
    -- Seconds an "acquire" press waits for the vehicle track to appear.
    follow_seconds = 6,
    -- Gameplay position-error estimates in metres for live-map and GMT markers.
    ce_track = 10, ce_cursor = 30,
    -- North arrow anchor / length, plot units.
    north_x = -.70, north_y = .58, north_length = .08 }
local command_body -- Unwrapped M.command; assigned where the public wrapper is defined.
local function next_sequence(value)
    return value % 16777215 + 1
end

local function copy(point)
    local q = {}
    for k, v in pairs(point or {}) do
        q[k] = v
    end
    return q
end

local function search_family(mode)
    if mode == 1 then
        return 1
    end
    return Modes.search(mode) and 2 or 0
end

local function matches_family(family, get)
    local map = get("F22_AG_NATIVE_MAP") == 1
    if family == 1 then
        return map
    end
    return family == 2 and not map
end

function M.new(get, put, native_command)
    local ok, terrain = pcall(require, "terrain")
    terrain = ok and terrain or nil
    local protocol = Protocol.new(get, put)
    put("F22_AG_MODE", 1)
    put("F22_AG_MAP_VIDEO_SHOW", 0)
    put("F22_AG_VIDEO_HOLD", 0)
    put("F22_AG_DESIGNATION_VALID", 0)
    put("F22_AG_DESIGNATION_SEQUENCE", 0)
    put("F22_AG_DESIGNATION_LIVE", 0)
    -- The native image and vehicle sources still read these; the single-track
    -- request, patch and option inputs are constants now.
    for _, n in ipairs({
        "TRACK_REQUEST_ACTIVE", "TRACK_REQUEST_ID", "TRACK_REQUEST_SEQUENCE",
        "INTERLEAVE", "FAST", "VIDEO_FROZEN", "SILENT", "ACTIVE", "ACTIVE_AVAILABLE", "DATA",
        "RANGE_AVAILABLE", "VIDEO_EXPANSION", "VIDEO_CENTER_M", "VIDEO_SPAN_M", "VIDEO_ANTENNA_DEG",
        "VIDEO_EPOCH", "VIDEO_STABILIZED", "VIDEO_PATCH_N", "VIDEO_PATCH_U", "VIDEO_PATCH_E",
        "VIDEO_PATCH_AZ", "VIDEO_PATCH_DISTANCE", "CURSOR_X", "CURSOR_Y", "CURSOR_SHOW", "MAP_TARGET_VALID",
    }) do
        put("F22_AG_" .. n, 0)
    end
    put("F22_AG_VIDEO_FAN", 1)
    put("F22_AG_GAIN_INDEX", 5)
    Targets.initialize(put)
    put("F22_AG_STATUS", status.radar_off)
    for _, n in ipairs({ "QRY_SLOT", "QRY_U", "QRY_V" }) do
        put("F22_SAR_" .. n, 0)
    end
    put("F22_SAR_RUNWAYS", "")
    local start = get("F22_SAR_QRY_SEQ")
    local self = setmetatable({
        get = protocol.get,
        put = put,
        protocol = protocol,
        native_command = native_command,
        model = Model.new(),
        terrain = terrain,
        capture = Capture.new(get, put, terrain),
        operating = false,
        video_gain = 0.5,
        video_erase = 1,
        designation_request = 0,
        targets = Targets.new(),
        emitters = {},
        detections = {},
        controls = Modes.new(),
        collection = Collection.new(get),
        sar = Sar.new(get, put),
        maps = Maps.new(),
        overview = Overview.new(put, terrain),
        gmt = Gmt.new(get, put),
        pictures = {},
        query_sequence = Sar.finite(start) and start >= 0 and math.floor(start) or 0,
    }, { __index = M })
    self:publish_page(nil, 0)
    self:publish_expansion(nil, nil, 0)
    return self
end

-- Own position, heading, ground track and ground speed. The track and speed
-- come from successive positions (the page has no velocity input).
function M:observe_motion(pose, now)
    if not pose then
        self.own = nil
        return
    end
    local last = self.motion_sample
    if not last or now < last.time or now - last.time > 2 then
        self.motion_sample = { north = pose.north, east = pose.east, time = now }
        if last then self.motion = nil end
    elseif now - last.time >= 0.2 then
        local dt = now - last.time
        local vn, ve = (pose.north - last.north) / dt, (pose.east - last.east) / dt
        local speed = math.sqrt(vn * vn + ve * ve)
        if speed < 1500 then
            self.motion = { speed = speed, track = speed > 20 and math.atan2(ve, vn) or nil }
        end
        self.motion_sample = { north = pose.north, east = pose.east, time = now }
    end
    local motion = self.motion
    self.own = { north = pose.north, east = pose.east, heading = pose.heading,
        track = motion and motion.track or pose.heading, speed = motion and motion.speed or 0 }
end

-- Overview cursor ground point (terrain height under the cursor); nil while a
-- picture is on screen or the sensor is not operating.
function M:cursor_point(now)
    if self.maps.slot == 0 and self.operating and self.pose
        and Model.fresh(now, self.update_time, Model.snapshot_seconds) then
        return self.model:point(self.pose, self.terrain)
    end
end

function M:drop_designation()
    if self.get("F22_AG_DESIGNATION_VALID") > 0.5 then
        self.put("F22_AG_DESIGNATION_VALID", 0)
        self.put("F22_AG_DESIGNATION_LIVE", 0)
        self.model.sequence = next_sequence(self.model.sequence)
        self.put("F22_AG_DESIGNATION_SEQUENCE", self.model.sequence)
    end
    self.designation_kind = nil
end

function M:designate_point(point, now, kind)
    local put, m = self.put, self.model
    if
        not Model.finite(now)
        or now < 0
        or not TargetSnapshot.valid_geometry(point.north, point.altitude, point.east)
        or self.protocol.epoch < 1
    then
        return false
    end
    put("F22_AG_DESIGNATION_NORTH", point.north)
    put("F22_AG_DESIGNATION_ALTITUDE", point.altitude)
    put("F22_AG_DESIGNATION_EAST", point.east)
    put("F22_AG_DESIGNATION_SCHEMA", 1)
    put("F22_AG_DESIGNATION_TIME", now)
    put("F22_AG_DESIGNATION_EPOCH", self.protocol.epoch)
    put("F22_AG_DESIGNATION_REQUEST", self.designation_request)
    put("F22_AG_DESIGNATION_TYPE", kind or 3)
    -- A fixed coordinate is never live; a followed vehicle is.
    put("F22_AG_DESIGNATION_LIVE", (kind or 3) ~= 3 and 1 or 0)
    put("F22_AG_DESIGNATION_VALID", 1)
    m.sequence = next_sequence(m.sequence)
    put("F22_AG_DESIGNATION_SEQUENCE", m.sequence)
    self.designation_kind = kind or 3
    self.designation_time = now
    return true
end

-- Put a stored marker on the weapon designation (F22_AG_DESIGNATION_*).
function M:select_target(point, now)
    if not point then
        return false
    end
    if point.moving then
        return self:designate_point(point, point.time, 2)
    end
    return self:designate_point(point, now, 3)
end

-- A marker that follows a tracked vehicle.
function M:mark_track(track, now)
    -- One marker per vehicle: a second press selects the existing one.
    for slot = 1, Targets.slots do
        local point = self.targets.points[slot]
        if point and point.moving and point.track_id == track.id then
            if self.targets.active ~= slot then
                self.targets.active = slot
                self.targets:changed()
            end
            return self:designate_point(point, point.time, 2)
        end
    end
    if self:designate_point(track, track.time, 2) then
        self.targets:store(track, track.time, Targets.source_track,
            { ce = M.ce_track, track_id = track.id, vn = track.vn, ve = track.ve })
        return true
    end
    return false
end

-- Marker, emitter marker or waypoint under the overview cursor.
function M:snap(candidate)
    local project = self.project
    if not project then
        return candidate, false
    end
    local x, y = project(candidate)
    local emitter = Targets.under(self.emitters, project, x, y)
    if emitter then
        return emitter, true
    end
    local marker = Targets.under(self.targets.points, project, x, y)
    if marker then
        return marker, false
    end
    local waypoint = self.waypoint and Targets.under({ self.waypoint }, project, x, y)
    return waypoint or candidate, false
end

function M:current_picture()
    local active = self.sar.active
    return self.maps:current(self.get, self.sar.hidden, active and active.refresh and active.slot or nil)
end

-- Recalls can still show a picture from an older runtime without EXP metadata.
function M:picture_details(meta)
    local details = meta and self.pictures[meta.slot]
    return details and details.sequence == meta.sequence and details or nil
end

-- The game's terrain-only fallback is still a completed image. Keep that
-- distinction with the slot, since the diagnostic counters reset on request.
function M:remember_picture(capture)
    local get = self.get
    local tiles = get("F22_SAR_DIAG_TILES_OK")
    capture.terrain_only = get("F22_SAR_DIAG_GRAPHICS") == 3 and tiles == 0
    local surface = get("F22_SAR_DIAG_SURFACE_TILES")
    capture.surface_only = type(surface) == "number" and surface > 0
    local previous = self.pictures[capture.slot]
    self.pictures[capture.slot] = capture
    if capture.refresh and previous and previous.terrain_only == capture.terrain_only
        and previous.surface_only == capture.surface_only then return end
    if log and log.write then
        -- Hidden materials can bind lazily. Check the rendered result once
        -- the first frame has actually spent some time on the display.
        self.check_display_slot = capture.slot
        self.check_display_after = nil
        log.write("F22_SAR", log.INFO, string.format(
            "EXP%d slot=%d seq=%d tiles=%s frames=%s rejected=%s copy=%s uploads=%s verified=%s bind_error=%s"
                .. " invalid=%s wrong_view=%s bad_depth=%s empty_color=%s surface_tiles=%s",
            capture.level, capture.slot + 1, capture.sequence, tostring(tiles),
            tostring(get("F22_SAR_DIAG_FRAMES_OK")), tostring(get("F22_SAR_DIAG_FRAMES_REJECTED")),
            tostring(get("F22_SAR_DIAG_COPY_REFUSAL")), tostring(get("F22_SAR_DIAG_UPLOADS")),
            tostring(get("F22_SAR_DIAG_VERIFIED")), tostring(get("F22_SAR_DIAG_BIND_FAILURE")),
            tostring(get("F22_SAR_DIAG_INVALID")), tostring(get("F22_SAR_DIAG_WRONG_VIEW")),
            tostring(get("F22_SAR_DIAG_BAD_DEPTH")), tostring(get("F22_SAR_DIAG_EMPTY_COLOR")), tostring(surface)))
    end
end

function M:stop_picture(now)
    local _, retained = self.sar:cancel(now, nil, true)
    if retained then self:remember_picture(retained) end
end

function M:cancel_picture(now)
    self.armed, self.repeat_picture = nil, nil
    self.query = nil
    self:stop_picture(now)
end

function M:request_map(point, level, now, options)
    if self.controls.silent then
        self.sar:set_note("SILENT", now)
        return false
    end
    if not self.operating or self.sar.active or self.sar.cancel_pending then return false end
    options = options or {}
    local geometry = Sar.geometry(self.own, point)
    local ok, note = Sar.check(geometry, Sar.levels[level])
    if not ok then
        if not options.corral then self.sar:set_note(note, now) end
        return false
    end
    local spec = options.spec or Sar.spec(level, geometry.range, options.refinement)
    local slot = options.slot or self.maps:pick_slot(self.get, self.sar.hidden)
    self.put("F22_SAR_RUNWAYS", self.overview:runway_text(point, spec.size_m))
    return self.sar:request(now, point, level, slot, self.own, {
        spec = spec, refinement = options.refinement, refresh = options.refresh,
        availability = self.maps.slot, cue = options.cue,
    })
end

-- Corral uses the same world point for preview and for the actual request.
function M:corral_point(now, meta)
    if meta then
        local n, e = Maps.uv_to_world(meta, self.maps.u, self.maps.v)
        return { north = n, east = e }
    end
    local point = self:cursor_point(now)
    if point then return self:snap(point) end
end

function M:select_expansion(level, now)
    if self.model.mode ~= 1 or not self.sar:native_ready() then return end
    local active, meta = self.sar.active, self:current_picture()
    local picture = self:picture_details(meta)
    local selected = self.armed or (active and active.level) or (picture and picture.level)
    if selected == level then
        self:cancel_picture(now)
        self.maps:show(0)
        self:hold_image(self.controls.silent and not self.controls.active)
        return
    end
    if self.controls.silent then
        self.sar:set_note("SILENT", now)
        return
    end
    self:cancel_picture(now)
    self:hold_image(false)
    self.armed = level
    -- A different EXP selected over a picture always gets a movable corral.
    local marker = not meta and not active and self.targets:current()
    if marker and self:request_map(marker, level, now) then
        self.armed = nil
    end
end

function M:advance_picture(now)
    local get = self.get
    if self.repeat_picture and get("F22_MFD_LAYOUT_READY") == 1
        and (get("F22_PMFD_PRESENTED_FORMAT") ~= ground_format or get("F22_PMFD_VIEW") ~= 0) then
        self.repeat_picture = nil
        self:stop_picture(now)
    end
    local emitting = self.operating and self:emitting()
    local event, capture = self.sar:update(now, self.own, emitting and not self.controls.silent)
    if event == "failed" then
        self.repeat_picture = nil
    elseif event == "revealed" then
        self:remember_picture(capture)
        self.repeat_picture = nil
        if not capture.refresh then
            if self.maps.slot ~= capture.availability and self.maps.slot ~= 0 then
                self.sar:set_note(string.format("MAP %d READY", capture.slot + 1), now)
                return
            end
            self.maps:show(capture.slot + 1)
        end
        if capture.level < 3 and not capture.terrain_only then
            -- Leave the finished frame on screen for the update interval.
            -- A new request reuses this slot, so never reset pan or zoom here.
            capture.refresh_after = now + capture.seconds
            self.repeat_picture = capture
        end
    elseif not self.sar.active and self.repeat_picture and not self.video_frozen then
        local pending = self.repeat_picture
        if self.maps.slot ~= pending.slot + 1 or not emitting or self.controls.silent
            or not Sar.check(Sar.geometry(self.own, pending.point), Sar.levels[pending.level]) then
            self.repeat_picture = nil
        elseif now >= pending.refresh_after and not self.sar.cancel_pending and not self.query then
            if not self:request_map(pending.point, pending.level, now, {
                slot = pending.slot, spec = pending.spec, refresh = true,
            }) then
                self.repeat_picture = nil
            end
        end
    end
end

-- Ask native what is under the picture cursor (SAR-CONTRACT.txt pixel query).
function M:query_pixel(meta, now)
    if self.query and now >= self.query.time and now - self.query.time <= M.query_seconds then
        return
    end
    local put = self.put
    self.query_sequence = next_sequence(self.query_sequence)
    self.query = { sequence = self.query_sequence, time = now, ce = Maps.ce(meta.res),
        slot = meta.slot, picture_sequence = meta.sequence }
    put("F22_SAR_QRY_SLOT", meta.slot)
    put("F22_SAR_QRY_U", self.maps.u)
    put("F22_SAR_QRY_V", self.maps.v)
    put("F22_SAR_QRY_SEQ", self.query_sequence)
end

function M:poll_query(now)
    local q, get = self.query, self.get
    if not q then
        return
    end
    if get("F22_SAR_QRY_DONE_SEQ") == q.sequence then
        self.query = nil
        local point = { north = get("F22_SAR_QRY_N"), altitude = get("F22_SAR_QRY_ALT"), east = get("F22_SAR_QRY_E") }
        local meta = Maps.read(get, q.slot)
        local usable = meta and meta.sequence == q.picture_sequence
            and get("F22_SAR_QRY_VALID") == 1 and get("F22_SAR_QRY_SHADOW") ~= 1
            and TargetSnapshot.valid_geometry(point.north, point.altitude, point.east)
        -- A shadow pixel holds no picture data: no marker.
        if usable and self:designate_point(point, now, 3) then
            self.targets:store(point, now, Targets.source_map, { ce = q.ce })
        else
            self.sar:set_note("NO RETURN", now)
        end
    elseif now < q.time or now - q.time > M.query_seconds then
        self.query = nil
        self.sar:set_note("NO RETURN", now)
    end
end

-- TDC press / acquire: what it does depends on what is under the cursor.
function M:press(now, acquire)
    local m = self.model
    local meta = self:current_picture()
    if Modes.search(m.mode) then
        local cursor = self.cursor_plot
        local item, tracked
        if cursor then
            item, tracked = self.gmt:under(cursor.x, cursor.y)
        end
        if item and tracked then
            self:mark_track(item, now)
            return
        elseif item then
            local followed = {}
            for _, point in pairs(self.targets.points) do
                if point.moving then followed[point.track_id] = true end
            end
            self.gmt:request(item.id, Gmt.spare(self.tracks or {}, followed))
            -- "Acquire" also drops a following marker once the track exists.
            self.follow = acquire and { id = item.id, time = now } or nil
            return
        end
    end
    if self.armed and m.mode == 1 then
        local point, cue = self:corral_point(now, meta)
        if self:request_map(point, self.armed, now, { cue = cue, corral = true }) then self.armed = nil end
        return
    end
    if meta then
        self:query_pixel(meta, now)
        return
    end
    if Modes.search(m.mode) or self.sar.active or self.maps.slot ~= 0 then
        return
    end
    local candidate = self:cursor_point(now)
    if not candidate then
        return
    end
    -- An unarmed live-map press stores the terrain point under the cursor.
    if self:designate_point(candidate, now, 3) then
        self.targets:store(candidate, now, Targets.source_map, { ce = M.ce_cursor })
    end
end

function M:command(name, value, powered, now)
    local m = self.model
    if not Model.finite(value) then
        return
    end
    if name == "axis_x" then
        m.slew_x = value
        return
    end
    if name == "axis_y" then
        m.slew_y = value
        return
    end
    if value <= 0 or not name then
        return
    end
    if name == "preview_cancel" then
        self.pressed = nil
        return
    end
    if self:control_command(name, powered, now) then
        return
    end
    if name == "designate_begin" or name == "acquire_begin" then
        self.pressed = powered and name or nil
        return
    end
    if name == "designate_end" then
        local armed = self.pressed == "designate_begin"
        self.pressed = nil
        if armed and powered then
            self:press(now, false)
        end
        return
    end
    local picture = self.maps.slot ~= 0
    local scale_change = name == "range_up" or name == "range_down" or name == "range_cycle" or name == "azimuth"
    if scale_change then
        if picture then return end
        self:hold_image(self.controls.silent and not self.controls.active)
    end
    if name == "swap_targets" then
        -- Step the weapon designation through the stored markers.
        if powered then
            self:select_target(self.targets:step(), now)
        end
        return
    end
    if name == "elevation_up" then
        self.controls.antenna = math.min(45, self.controls.antenna + 1)
    elseif name == "elevation_down" then
        self.controls.antenna = math.max(-45, self.controls.antenna - 1)
    elseif name == "recenter" then
        if picture then
            self.maps:show(self.maps.slot)
        else
            m.cursor_az = 0
            m.cursor_fraction = 0.5
        end
    elseif picture and ({ cursor_left = true, cursor_right = true, cursor_up = true, cursor_down = true })[name] then
        self.maps:move(name == "cursor_right" and Maps.key_step or name == "cursor_left" and -Maps.key_step or 0,
            name == "cursor_up" and Maps.key_step or name == "cursor_down" and -Maps.key_step or 0)
        return
    elseif name == "cursor_left" then
        m.cursor_az = m.cursor_az - math.rad(2)
    elseif name == "cursor_right" then
        m.cursor_az = m.cursor_az + math.rad(2)
    elseif name == "cursor_up" then
        m.cursor_fraction = math.min(0.95, m.cursor_fraction + 0.025)
    elseif name == "cursor_down" then
        m.cursor_fraction = math.max(0.05, m.cursor_fraction - 0.025)
    elseif name == "range_cycle" then
        m.range_nm = Modes.range_step(m.mode, m.range_nm, 1, true)
    elseif name == "range_up" then
        m.range_nm = Modes.range_step(m.mode, m.range_nm, 1)
    elseif name == "range_down" then
        m.range_nm = Modes.range_step(m.mode, m.range_nm, -1)
    elseif name == "azimuth" then
        local widths = Modes.widths(m.mode)
        local next_index = 1
        for i, w in ipairs(widths) do
            if m.width == w then
                next_index = i % #widths + 1
            end
        end
        m.width = widths[next_index]
    end
    if name == "recenter" or name:find("^cursor_") or name:find("^range_") or name == "azimuth" then
        m:slew(0)
    end
    if not powered then
        return
    end
    if name == "clear_secondary" then
        -- Drops the stored markers that are not the current designation.
        self.targets:clear_inactive()
    elseif name == "undesignate" then
        -- While a picture is being collected this press only cancels that.
        if self.sar.active or self.armed then
            self:cancel_picture(now)
            return
        end
        self.targets:clear()
        self.follow, self.query = nil, nil
        self.gmt:drop_all()
        self:drop_designation()
    elseif name == "designate" or name == "acquire" then
        -- A command can still arrive when the activity callback has stopped.
        -- Read an independent clock, never renew age from the cached model clock.
        if now == nil and type(get_model_time) == "function" then
            local ok, value = pcall(get_model_time)
            if ok then
                now = value
            end
        end
        self.pressed = nil
        self:press(now, name == "acquire")
    end
end

function M:update(pose, now, dt, powered, ready)
    local get, put, m = self.get, self.put, self.model
    local live_pose = Model.video_pose(pose)
    local map_pose = live_pose
    self.update_time = now
    if now < m.clock then
        m.sequence = 0
        put("F22_AG_DESIGNATION_SEQUENCE", 0)
        put("F22_AG_DESIGNATION_VALID", 0)
        self.designation_kind = nil
        self.video_erase = self.video_erase + 1
        self.video_frozen, self.video_frame, self.frozen_pose = false, nil, nil
        self.targets:clear()
        self.controls = Modes.new()
        self.sar:reset()
        self.armed, self.repeat_picture, self.pictures = nil, nil, {}
        self.check_display_slot, self.check_display_after = nil, nil
        self.maps:show(0)
        self.follow, self.query, self.motion, self.motion_sample, self.pressed = nil, nil, nil, nil, nil
        self.detections = {}
    end
    m.clock = now
    local gathering = get("F22_SAR_STATE") == 1
    if m.mode == 1 and map_pose then
        -- Use the same reference as the live video. During tile gathering the
        -- live video is hidden and its reference may point at an unrelated tile.
        if not gathering and get("F22_AG_VIDEO_REFERENCE_VALID") > 0.5 then
            map_pose = {
                north = get("F22_AG_VIDEO_REFERENCE_NORTH"),
                altitude = get("F22_AG_VIDEO_REFERENCE_ALTITUDE"),
                east = get("F22_AG_VIDEO_REFERENCE_EAST"),
                heading = get("F22_AG_VIDEO_REFERENCE_HEADING"),
                pitch = 0,
                roll = 0,
            }
        end
        map_pose = (self.video_frozen and self.frozen_pose) or map_pose
    end
    self.pose = map_pose
    self:observe_motion(pose, now)
    put("F22_AG_RADAR_PAGE", 1)
    put("F22_AG_RADAR_RANGE_NM", m.range_nm)
    put("F22_AG_RADAR_WIDTH_DEG", m.width)
    local operating = powered
        and ready
        and self.protocol.ready
        and get("F22_AG_RADAR_NATIVE_READY") > 0.5
        and pose ~= nil
    self.operating = operating
    if not operating then
        self.controls.active = false
        self.controls.active_end = nil
        self.pressed = nil
    end
    put("F22_AG_RADAR_OPERATING", operating and 1 or 0)
    if not self.sar:native_ready() then
        -- Nothing can be collected or shown without the map-picture path.
        self.sar:cancel(now, "MAP N/A")
        self.armed, self.repeat_picture = nil, nil
    end
    local reason = status.live
    if not powered then
        reason = status.radar_off
    elseif not ready then
        reason = status.radar_not_ready
    elseif pose == nil then
        reason = status.no_position
    elseif not operating then
        reason = status.sensor_not_ready
    elseif self.controls.silent and not self.controls.active then
        reason = status.silent
    elseif m.mode == 1 and self.video_frozen then
        reason = status.frozen
    elseif m.mode == 1 and self.maps.slot == 0 and not gathering
        and get("F22_AG_VIDEO_SOURCE_PRESENT") > 0.5 and get("F22_AG_VIDEO_READY") < 0.5 then
        reason = status.image_not_ready
    end
    put("F22_AG_STATUS", reason)
    for _, n in ipairs({
        "F22_RADAR_STT_VALID",
        "F22_RADAR_SELECTED_VALID",
        "F22_RADAR_DESIGNATION_VALID",
        "F22_TWS_ACTIVE",
        "F22_RADAR_SUPPORT_ENABLED",
        "F22_TWS_TARGET_ID",
        "F22_RADAR_WEAPON_TARGET_ID",
    }) do
        put(n, 0)
    end
    -- Keep the shared payload observer available; disable airborne responder
    -- selection/support through its real publication protocol, not its API gate.
    put("F22_RADAR_FC_ENABLE", 1)
    local mode = get("F22N_RADAR_MODE")
    if mode == 3 then
        self.native_command(509)
    elseif mode == 2 then
        self.native_command(510)
    end
    local emitting = operating and self:emitting()
    self:advance_picture(now)
    local meta = self:current_picture()
    if meta then
        if Model.finite(dt) and dt >= 0 and dt <= .25 then
            self.maps:move(m.slew_x * dt * Maps.slew_rate, m.slew_y * dt * Maps.slew_rate)
        end
    elseif self.maps.slot == 0 then
        m:slew(dt)
    end
    local project
    if meta then
        project = function(p)
            return self.maps:project(meta, p)
        end
    elseif self.maps.slot == 0 and map_pose then
        project = function(p)
            local x, y = m:project(p, map_pose)
            return x, y, Model.in_plot(x, y)
        end
    end
    self.project = project
    local cursor_world = self.maps.slot == 0 and map_pose and m:point(map_pose, self.terrain) or nil
    local cursor_plot
    if meta then
        local x, y = self.maps:plot(self.maps.u, self.maps.v)
        cursor_plot = { x = x, y = y }
    elseif cursor_world then
        local x, y = m:project(cursor_world, map_pose)
        cursor_plot = { x = x, y = y }
    end
    self.cursor_plot = cursor_plot
    put("F22_AG_CURSOR_X", cursor_plot and cursor_plot.x or 0)
    put("F22_AG_CURSOR_Y", cursor_plot and cursor_plot.y or 0)
    put("F22_AG_CURSOR_SHOW", cursor_plot and (meta or operating) and 1 or 0)
    -- Moving vehicles: detections through the checked packet, tracks direct.
    local family = search_family(m.mode)
    if emitting and get("F22_AG_GMT_READY") > 0.5 and matches_family(family, get) then
        local raw = {}
        for i = 1, math.min(64, get("F22_AG_GMT_COUNT")) do
            local p = "F22_AG_GMT_" .. i .. "_"
            raw[#raw + 1] = {
                id = get(p .. "ID"),
                north = get(p .. "N"),
                altitude = get(p .. "U"),
                east = get(p .. "E"),
                vn = get(p .. "VN"),
                ve = get(p .. "VE"),
                stamp = get(p .. "TIME"),
                association_valid = get(p .. "ASSOCIATION_VALID") == 1,
            }
        end
        self.detections = Gmt.detections_from(raw, now)
    elseif not operating or family ~= 2 then
        self.detections = {}
    end
    local tracks, by_id = {}, {}
    if operating then
        tracks, by_id = Gmt.read_tracks(get, now)
    end
    self.tracks = tracks
    if Modes.search(m.mode) and operating and project then
        self.gmt:publish(self.detections, tracks, by_id, project, cursor_plot)
        self.gmt_drawn = true
    elseif self.gmt_drawn then
        self.gmt:clear()
        self.gmt_drawn = false
    end
    -- Markers that follow a vehicle, and the designation that follows them.
    if self.follow then
        local track = by_id[self.follow.id]
        if track then
            self:mark_track(track, now)
            self.follow = nil
        elseif now < self.follow.time or now - self.follow.time > M.follow_seconds then
            self.follow = nil
        end
    end
    local moved = self.targets:follow(by_id)
    local designated = get("F22_AG_DESIGNATION_VALID") > 0.5 and self.targets.active > 0
    if designated and moved then
        if not self.designation_time or moved.time - self.designation_time >= 0.2 then
            self:designate_point(moved, moved.time, 2)
        end
    elseif designated and self.designation_kind == 2 then
        -- The vehicle track ended: keep its last position as a fixed point.
        local current = self.targets:current()
        if current then
            self:designate_point(current, now, 3)
        end
    end
    self:poll_query(now)
    -- The native live render also feeds the existing DIAG capture.
    local scan = m:scan_plan(0)
    local video_scan = scan
    if cursor_world and pose then
        local _, az = Display.body_observation(cursor_world, pose, 0)
        if az then scan = m:scan_plan(az) end
    end
    put("F22_AG_RADAR_SCAN_CENTER_AZ_DEG", math.deg(video_scan.az))
    put("F22_AG_RADAR_SCAN_AZ_DEG", math.deg(scan.half_az * 2))
    -- Preserve accumulated video; only a range or operating-state change erases.
    local hold = self.video_frozen and true or false
    local video_key = tostring(m.range_nm) .. ":" .. tostring(m.width) .. ":" .. tostring(m.mode)
        .. ":" .. tostring(self.controls.epoch or 0)
    if self.video_key ~= video_key or self.video_operating ~= operating then
        self.video_operating = operating
        self.video_key = video_key
        self.video_erase = self.video_erase + 1
        self.video_frame = nil
        if not operating then
            self.video_frozen = false
            self.frozen_pose = nil
        end
    end
    local elevation
    if pose then
        -- Image hold retains its frame while the independent AESA still senses.
        local credit = self.collection:sample(now)
        elevation = self.collection.elevation
        if operating then
            local c = self.controls
            if Modes.advance(c, not c.silent or c.active, credit) then
                c.active = false
                c.active_end = nil
                self.video_frozen = true
                self.frozen_pose = map_pose
                hold = true
            end
        end
        local angle = math.deg(self.get("F22_AESA_SURFACE_AZ"))
        local progress = math.max(0, math.min(1, (angle - math.deg(video_scan.az)) / m.width + 0.5))
        put("F22_AG_VIDEO_COLLECTION", self.controls.units)
        local frame = self.video_frame
        if not hold or not frame then
            frame = {
                north = live_pose.north,
                altitude = live_pose.altitude,
                east = live_pose.east,
                heading = live_pose.heading,
                fraction = progress,
            }
            self.video_frame = frame
        end
        for _, key in ipairs({ "north", "altitude", "east", "heading" }) do
            put("F22_AG_VIDEO_" .. string.upper(key), frame[key])
        end
        put("F22_AG_VIDEO_SCAN_FRACTION", math.max(0, math.min(1, frame.fraction)))
    end
    put("F22_AG_VIDEO_TIME", now)
    put("F22_AG_VIDEO_ENABLE", operating and 1 or 0)
    put("F22_AG_MAP_VIDEO_SHOW", m.mode == 1 and self.maps.slot == 0 and not gathering and 1 or 0)
    put("F22_AG_VIDEO_FOV_DEG", m.width)
    put("F22_AG_ANTENNA_VALID", operating and elevation ~= nil and 1 or 0)
    put("F22_AG_ANTENNA_DEG", operating and elevation and math.deg(elevation) or 0)
    self:publish_controls(operating)
    self.video_gain = self.controls.gain / 10
    put("F22_AG_VIDEO_GAIN", self.video_gain)
    -- The picture textures ignore element opacity: the page lays a black layer
    -- of this opacity over them, so they dim with the MFD brightness (night).
    local brightness = math.max(0, math.min(1, tonumber(get("MFD_OPACITY")) or 1))
    put("F22_AG_VIDEO_DIM", 1 - brightness ^ 0.75)
    put("F22_AG_VIDEO_FROZEN", self.video_frozen and 1 or 0)
    put("F22_AG_VIDEO_HOLD", hold and 1 or 0)
    put("F22_AG_VIDEO_ERASE_SEQUENCE", self.video_erase)
    put("F22_AG_MODE", m.mode)
    self:publish_overview(map_pose, now)
    self:publish_expansion(meta, map_pose, now)
    self:publish_page(meta, now)
end

function M:emitting()
    return not self.controls.silent or self.controls.active
end

function M:hold_image(value)
    self.video_frozen = value
    self.frozen_pose = value and (self.frozen_pose or self.pose and copy(self.pose)) or nil
end

function M:switch_mode(mode)
    local c, m = self.controls, self.model
    m.mode = mode
    local ranges = Modes.ranges(mode)
    m.range_nm = math.min(m.range_nm, ranges[#ranges])
    if mode == 2 and m.width == 120 then
        m.width = 90
    end
    c.epoch = (c.epoch or 0) + 1
end

-- Zoom-in on EXP3 asks for the next captured detail level at the cursor.
-- Other pictures retain the ordinary viewer magnification controls.
function M:step_zoom(direction, now)
    local meta = self:current_picture()
    if not meta then return end
    local detail = self:picture_details(meta)
    local refinement = detail and (detail.refinement or 0) + 1
    if direction == 1 and detail and detail.level == 3 and Sar.refinements[refinement] then
        if self.armed or self.sar.active then return end
        self:request_map(self:corral_point(now, meta), 3, now, { refinement = refinement })
    else
        self.maps:step_zoom(direction)
    end
end

function M:control_command(name, powered, now)
    local c, m = self.controls, self.model
    if name == "return_search" then
        if powered then
            self.pressed = nil
            self:cancel_picture(now)
            self.maps:show(0)
        end
        return true
    end
    -- The shared RS/MTT inputs arrive here as "rws"/"tws" (MAP / GMT).
    local requested
    for _, entry in ipairs(Modes.list) do
        if entry.command == name then
            requested = entry.id
        end
    end
    if requested or name == "toggle" or name == "search_toggle" then
        if powered then
            local mode = requested or Modes.next_mode(m.mode)
            if mode == 1 or mode ~= m.mode then
                self:cancel_picture(now)
                self.maps:show(0)
            end
            if mode ~= m.mode then self:switch_mode(mode) end
            self:hold_image(c.silent and not c.active)
        end
        return true
    end
    if name == "silent" then
        if powered then
            c.silent = not c.silent
            c.active = false
            c.active_end = nil
            self.pressed = nil
            if c.silent then self:stop_picture(now) end
            self:hold_image(c.silent)
        end
        return true
    elseif name == "vertical_span" then
        if powered and self.operating and (m.mode == 1 or self.maps.slot ~= 0) and not c.silent then
            self:hold_image(not self.video_frozen)
            if self.video_frozen then self:stop_picture(now) end
        end
        return true
    elseif name == "active" then
        if powered and c.silent and not c.active then
            c.active = true
            c.active_end = c.units + 1
            self:hold_image(false)
        end
        return true
    elseif name == "data" then
        -- Sent by the display manager when the DATA view opens or closes.
        if powered then
            c.data = not c.data
        end
        return true
    elseif name == "gain_up" or name == "gain_down" then
        if powered then
            c.gain = math.max(1, math.min(9, c.gain + (name == "gain_up" and 1 or -1)))
        end
        return true
    elseif name == "reset" then
        if powered then
            self:cancel_picture(now)
            self.pressed, self.follow, self.query = nil, nil, nil
            local quiet = c.silent
            self.controls = Modes.new()
            self.controls.silent = quiet
            self.controls.data = c.data
            local ranges = Modes.ranges(m.mode)
            m.range_nm = math.min(40, ranges[#ranges])
            m.width = 90
            m.cursor_az = 0
            m.cursor_fraction = 0.5
            self.maps:show(0)
            self.video_erase = self.video_erase + 1
            self.video_frame = nil
            self:hold_image(quiet)
        end
        return true
    elseif name == "map_step" then
        if powered then
            self.armed, self.repeat_picture, self.query = nil, nil, nil
            if self.sar.active and self.sar.active.refresh then self:stop_picture(now) end
            self.maps:step(self.get, self.sar.hidden)
        end
        return true
    end
    local level = ({ map_exp1 = 1, map_exp2 = 2, map_exp3 = 3 })[name]
    if level then
        if powered then self:select_expansion(level, now) end
        return true
    end
    local zoom = ({ zoom_in = 1, zoom_out = -1, zoom_normal = 0, expand = "cycle" })[name]
    if zoom then
        if powered then
            self:step_zoom(zoom, now)
        end
        return true
    end
    return false
end

function M:publish_controls(operating)
    local c = self.controls
    local put = self.put
    local tx = operating and self:emitting()
    put("F22_AG_RADAR_EMITTING", tx and 1 or 0)
    put("F22_AG_SILENT", c.silent and 1 or 0)
    put("F22_AG_ACTIVE", c.active and 1 or 0)
    put("F22_AG_ACTIVE_AVAILABLE", operating and c.silent and not c.active and 1 or 0)
    put("F22_AG_DATA", c.data and 1 or 0)
    put("F22_AG_VIDEO_EPOCH", c.epoch or 0)
    put("F22_AG_VIDEO_ANTENNA_DEG", c.antenna)
    put("F22_AG_VIDEO_FAN", 1)
    put("F22_AG_GAIN_INDEX", c.gain)
    -- The overview range scale; meaningless while a picture is on screen.
    put("F22_AG_RANGE_AVAILABLE", operating and self.maps.slot == 0 and 1 or 0)
end

-- Runways, stored-picture outlines and the waypoint on the overview.
function M:publish_overview(map_pose, now)
    local get, m = self.get, self.model
    self.waypoint = nil
    if self.maps.slot ~= 0 or not map_pose then
        if self.overview_drawn then
            self.overview:clear()
            self.overview_drawn = false
        end
        return
    end
    local n, e = get("F22_NAV_TARGET_N"), get("F22_NAV_TARGET_E")
    if get("F22_NAV_VALID") > 0.5 and Model.finite(n) and Model.finite(e) and self.terrain then
        local ok, u = pcall(self.terrain.GetHeight, n, e)
        if ok and Model.finite(u) then
            self.waypoint = { north = n, altitude = u, east = e }
        end
    end
    local footprints, hidden = {}, self.sar.hidden
    for s = 0, Maps.slots - 1 do
        local stored = Maps.viewable(get, s, hidden)
        footprints[s + 1] = stored and Maps.corners(stored) or false
    end
    local range_m = m.range_nm * Modes.nm
    self.overview:publish(function(p)
        return m:project(p, map_pose)
    end, map_pose, now, range_m, range_m / Model.plot_y_scale, footprints, self.waypoint)
    self.overview_drawn = true
end

-- A plot unit has a different size along each axis. Project both edges
-- separately so the cut follows the grid on every display.
local layout = dofile(LockOn_Options.script_path .. "MFD_COMMON/display_layout.lua")
local mask_panels = {}
for panel in pairs(layout.profiles) do
    local plot = layout.for_display(panel).ground_plot
    local prefix = "F22_SAR_BLIND_" .. panel
    mask_panels[#mask_panels + 1] = {
        aspect = plot.half_width / plot.half_height,
        left = prefix .. "_LEFT", right = prefix .. "_RIGHT",
    }
end

function M:publish_mask(track, now)
    local visible = track and math.abs(track) < Sar.nose_limit + Sar.side_limit
    self.put("F22_SAR_BLIND_SHOW", visible and 1 or 0)
    if not visible then
        self.mask_time = nil
        return
    end
    -- Motion samples arrive less often than the indicator updates. Ease only
    -- the artwork, using model time so pauses and frame rate do not affect it.
    local elapsed = self.mask_time and now - self.mask_time
    if elapsed and elapsed >= 0 and elapsed < .5 then
        local weight = 1 - math.exp(-elapsed / .10)
        track = self.mask_angle + (track - self.mask_angle) * weight
    end
    self.mask_angle, self.mask_time = track, now
    local left = math.tan(track - Sar.side_limit)
    local right = math.tan(track + Sar.side_limit)
    for _, panel in ipairs(mask_panels) do
        self.put(panel.left, -math.atan(left * panel.aspect))
        self.put(panel.right, -math.atan(right * panel.aspect))
    end
end

function M:publish_expansion(meta, map_pose, now)
    local map = self.model.mode == 1 and self.operating
    local track = map and self.maps.slot == 0 and map_pose and self.own
        and Sar.wrap(self.own.track - map_pose.heading)
    self:publish_mask(track, now)
    local point = map and self.armed and self:corral_point(now, meta)
    local geometry = Sar.geometry(self.own, point)
    local spec = geometry and Sar.spec(self.armed, geometry.range)
    local allowed, note = Sar.check(geometry, self.armed and Sar.levels[self.armed])
    self.overview:publish_corral(self.project, point, geometry, spec, allowed)
    self.corral_note = point and not allowed and note or nil
end

-- Page state the format and the bezel read (all F22_SAR_UI_* / F22_SAR_VIEW_*).
function M:publish_page(meta, now)
    local get, put, m = self.get, self.put, self.model
    local gmt = Modes.search(m.mode)
    local native = self.sar:native_ready()
    put("F22_SAR_VIEW_SLOT", meta and self.maps.slot or 0)
    put("F22_SAR_VIEW_ZOOM", meta and self.maps.zoom or 1)
    local stored, hidden = 0, self.sar.hidden
    for s = 0, Maps.slots - 1 do
        if Maps.viewable(get, s, hidden) then
            stored = stored + 1
        end
    end
    put("F22_SAR_UI_STORED", stored)
    local detail = self:picture_details(meta)
    local active = self.sar.active
    put("F22_SAR_UI_LEVEL", self.armed or (active and active.level) or (detail and detail.level) or 0)
    put("F22_SAR_UI_REFINE", detail and detail.level == 3 and (detail.refinement or 0) < #Sar.refinements and 1 or 0)
    put("F22_SAR_UI_NA", native and 0 or 1)
    local title
    if meta then
        if self.check_display_slot == meta.slot then
            self.check_display_after = self.check_display_after or now + 2
            if now >= self.check_display_after then
                self.check_display_slot = nil
                log.write("F22_SAR", log.INFO, string.format(
                    "display slot=%d uploads=%s verified=%s bind_error=%s", meta.slot + 1,
                    tostring(get("F22_SAR_DIAG_UPLOADS")), tostring(get("F22_SAR_DIAG_VERIFIED")),
                    tostring(get("F22_SAR_DIAG_BIND_FAILURE"))))
            end
        end
        local x, y = self.maps:image_offset()
        put("F22_SAR_VIEW_IMG_X", x)
        put("F22_SAR_VIEW_IMG_Y", y)
        local nx, ny = Maps.north_vector(meta)
        put("F22_SAR_VIEW_NORTH_X1", M.north_x - nx * M.north_length / 2)
        put("F22_SAR_VIEW_NORTH_Y1", M.north_y - ny * M.north_length / 2)
        put("F22_SAR_VIEW_NORTH_X2", M.north_x + nx * M.north_length / 2)
        put("F22_SAR_VIEW_NORTH_Y2", M.north_y + ny * M.north_length / 2)
        put("F22_SAR_VIEW_NORTH_LX", M.north_x + nx * (M.north_length / 2 + .04))
        put("F22_SAR_VIEW_NORTH_LY", M.north_y + ny * (M.north_length / 2 + .04))
        put("F22_SAR_VIEW_SCALE", string.format("%.0f M", self.maps:scale_bar(meta)))
        local name = detail and Sar.levels[detail.level].name or ("MAP " .. self.maps.slot)
        if detail and detail.refinement then name = string.format("%s %.0f M", name, meta.size) end
        title = string.format("%s%s  %s  %s", gmt and "GMT  " or "", name, Maps.res_text(meta.res),
            Maps.age_text(meta.time and now - meta.time or nil))
    else
        title = gmt and "GMT" or "MAP"
    end
    put("F22_SAR_UI_TITLE", title)
    local quality = ""
    if detail and detail.terrain_only then quality = "TERRAIN ONLY"
    elseif detail and detail.surface_only then quality = "2D SURFACE" end
    put("F22_SAR_UI_QUALITY", quality)
    put("F22_SAR_UI_MDV", gmt and Gmt.mdv_text(get) or "")
    local note = self.sar:status_text(now)
    if self.corral_note and not self.sar.active and note ~= "SILENT" then
        note = self.corral_note
    end
    put("F22_SAR_UI_NOTE", note or "")
    put("F22_SAR_UI_NOTE_SHOW", note and 1 or 0)
    local fraction = self.sar:progress(now)
    put("F22_SAR_UI_BAR_SHOW", active and not active.refresh and 1 or 0)
    put("F22_SAR_UI_BAR_X", Maps.bar_left + (Maps.bar_right - Maps.bar_left) * fraction)
    put("F22_SAR_UI_BAR_Y", Maps.bar_y)
    local active = self.targets:current()
    local designated = active and get("F22_AG_DESIGNATION_VALID") > 0.5
    put("F22_SAR_UI_TGT", designated and string.format("TGT %d%s  CE %.0f M", self.targets.active,
        active.moving and " MOV" or "", active.ce) or "")
    -- "CUE": the press would map the emitter marker under the overview cursor.
    local cue = false
    if native and self.armed and not meta and not gmt and self.cursor_plot and self.project and #self.emitters > 0 then
        cue = Targets.under(self.emitters, self.project, self.cursor_plot.x, self.cursor_plot.y) ~= nil
    end
    put("F22_SAR_UI_CUE", cue and 1 or 0)
end

-- The page is no longer shown (master mode left): stop what needs the page.
function M:leave()
    local c = self.controls
    c.active, c.active_end = false, nil
    self.pressed, self.follow = nil, nil
    self:cancel_picture(self.update_time)
    self:hold_image(c.silent)
    self:publish_page(nil, self.update_time or 0)
end

function M:source_transition()
    if not self.protocol.coherent or self.native_epoch == self.protocol.epoch then
        return
    end
    local changed = self.native_epoch ~= nil
    self.native_epoch = self.protocol.epoch
    if not changed then
        return
    end
    self.detections = {}
    self.follow, self.query, self.pressed = nil, nil, nil
    self.controls.active = false
    self.controls.active_end = nil
    self.collection.generation = nil
    self:cancel_picture(self.update_time)
    -- Designations are bound to the native source epoch; so are the stored markers.
    self.targets:clear()
    self.put("F22_AG_DESIGNATION_VALID", 0)
    self.put("F22_AG_DESIGNATION_LIVE", 0)
    self.model.sequence = next_sequence(self.model.sequence)
    self.put("F22_AG_DESIGNATION_SEQUENCE", self.model.sequence)
    self.designation_kind = nil
end

command_body = M.command
local update_body = M.update
local function run_packet(self, operation, now, ...)
    self.protocol:read(now)
    self:source_transition()
    return operation(self, ...)
end

local function invoke(self, operation, now, ...)
    if not self.protocol:begin(now) then
        return false
    end
    local valid = Protocol.finite(now) and now >= 0
    local ok, reason = false, "invalid source clock"
    if valid then
        ok, reason = pcall(run_packet, self, operation, now, ...)
    end
    if not ok then
        self.model.slew_x, self.model.slew_y = 0, 0
        self.pressed, self.follow, self.query = nil, nil, nil
        self.project, self.cursor_plot = nil, nil
        self.controls.active = false
        self.controls.active_end = nil
        if not self.reported_protocol_failure and log and log.write then
            log.write("F22_AG_PACKET", log.ERROR or log.INFO, tostring(reason))
            self.reported_protocol_failure = true
        end
    end
    self.protocol:finish(ok)
    return ok
end

function M:command(name, value, powered, now)
    if now == nil and type(get_model_time) == "function" then
        local ok, time = pcall(get_model_time)
        if ok then
            now = time
        end
    end
    return invoke(self, command_body, now, name, value, powered, now)
end

-- White cross on the marker that is the current weapon designation.
function M:publish_mark(now, healthy)
    local target = healthy and TargetSnapshot.read(self.get, now)
    local x, y, inside
    if target and self.project then
        x, y, inside = self.project({ north = target.n, east = target.e })
    end
    local valid = inside and Model.finite(x) and Model.finite(y)
    self.put("F22_AG_MAP_TARGET_X", valid and x or 0)
    self.put("F22_AG_MAP_TARGET_Y", valid and y or 0)
    self.put("F22_AG_MAP_TARGET_VALID", valid and 1 or 0)
end

-- Numbered markers and emitter markers on whatever is on screen.
function M:publish_targets(healthy)
    local operating = healthy and self.operating
    self.emitters = operating and self.model.mode == 1 and Targets.emitters(self.get, self.terrain) or {}
    local designated = healthy and self.get("F22_AG_DESIGNATION_VALID") > 0.5
    self.targets:publish(self.put, healthy and self.project or nil, designated, self.emitters)
end

function M:update(pose, now, dt, powered, ready)
    local healthy = invoke(self, update_body, now, pose, now, dt, powered, ready)
    -- Protected: nothing drawn here may take the page down.
    pcall(self.publish_mark, self, now, healthy)
    pcall(self.publish_targets, self, healthy)
    self.capture:update()
    return healthy
end

-- DIAG keybinds: opt-in render-target capture; no radar state is changed here.
function M:diagnostic_capture(sweep)
    local ok, cursor = pcall(self.cursor_point, self, self.update_time)
    self.capture:request(sweep, ok and cursor or nil)
end

return M
