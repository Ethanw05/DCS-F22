-- GPL-3.0-or-later. Range/format-independent snapshot for tactical consumers.
local M = { sequence = 0, metadata = {} }
local metadata = dofile(LockOn_Options.script_path .. "Systems/Radar_Track_Metadata.lua")
local function source_epoch(generation)
    return type(generation) == "number"
            and generation == generation
            and generation >= 1
            and generation <= 16777215
            and generation % 1 == 0
            and generation
        or 0
end

local function contains(tracks, source)
    for _, track in ipairs(tracks) do
        if track.native_id == source then
            return true
        end
    end
    return false
end

local function reports(computer, ready, stt)
    local tracks = {}
    if ready then
        for _, track in pairs(computer.tracks) do
            if track.native_id and computer:quality(track) > 0 then
                tracks[#tracks + 1] = track
            end
        end
        if stt and stt.native_id then
            if not contains(tracks, stt.native_id) then
                tracks[#tracks + 1] = stt
            end
        end
    end
    table.sort(tracks, function(a, b)
        local a_selected = a.id == computer.selected or a.stt
        local b_selected = b.id == computer.selected or b.stt
        if not not a_selected ~= not not b_selected then
            return not not a_selected
        end
        return a.native_id < b.native_id
    end)
    return tracks
end

local function begin_packet(put, epoch)
    M.sequence = M.sequence >= 16777212 and 2 or M.sequence + 2
    put("F22_RADAR_TACTICAL_SEQUENCE", M.sequence - 1)
    put("F22_RADAR_TACTICAL_SCHEMA", 1)
    put("F22_RADAR_TACTICAL_SOURCE_EPOCH", epoch)
    if M.source_epoch ~= epoch then
        for i = 1, 64 do
            M.metadata[i] = nil
        end
        M.source_epoch = epoch
    end
end

local function publish_metadata(put, prefix, track, index)
    local cached = M.metadata[index]
    local source, time = track and track.native_id or 0, track and track.observed or 0
    if not cached or cached.source ~= source or cached.time ~= time then
        metadata.publish(put, prefix, track)
        M.metadata[index] = { source = source, time = time }
    end
end

local function publish_motion(put, prefix, track)
    put(prefix .. "ASSOCIATION_VALID", track and track.association_valid and 1 or 0)
    put(prefix .. "VELOCITY_VALID", track and track.velocity_valid and track.association_valid and 1 or 0)
end

local function publish_polar(put, prefix, track, clock)
    put(prefix .. "AGE", track and math.max(0, clock - (track.observed or clock)) or 999)
    put(prefix .. "AZ", track and (track.current_az or track.az) or 0)
    put(prefix .. "EL", track and (track.current_el or track.el) or 0)
    put(prefix .. "RANGE", track and (track.current_range or track.range) or 0)
end
local world_fields =
    { { "N", "north" }, { "U", "altitude" }, { "E", "east" }, { "VN", "vn" }, { "VU", "vu" }, { "VE", "ve" } }
local function publish_world(put, prefix, track)
    local measured = track and (track.measurement_source == 2 and track.measured_range or track.range)
    put(prefix .. "MEASURED_RANGE", measured or 0)
    -- Tactical consumers receive only the radar's own measured world observation.
    local world = track
        and type(track.north) == "number"
        and type(track.east) == "number"
        and type(track.altitude) == "number"
    put(prefix .. "POSITION_VALID", world and 1 or 0)
    for i = 1, #world_fields do
        local field = world_fields[i]
        put(prefix .. field[1], world and track[field[2]] or 0)
    end
end

local function publish_identity(put, prefix, track, clock)
    local stamp = track and track.ident_time
    local known = type(stamp) == "number" and stamp == stamp and stamp >= 0 and stamp <= clock
        and not (track and track.iff == 1 and track.iff_identity_unknown == true)
    put(prefix .. "IDENTITY_KNOWN", known and 1 or 0)
    put(prefix .. "IDENTITY_TIME", known and stamp or -100)
end

local function publish_selection(put, prefix, track, selected)
    put(prefix .. "FRIENDLY", track and track.iff == 1 and 1 or 0)
    put(prefix .. "HOSTILE", track and track.iff == 0 and 1 or 0)
    put(prefix .. "SELECTED", track and (track.id == selected or track.stt) and 1 or 0)
end

local function publish_row(computer, put, track, index)
    local prefix = string.format("F22_RADAR_TACTICAL_%02d_", index)
    put(prefix .. "VALID", track and 1 or 0)
    put(prefix .. "SOURCE", track and track.native_id or 0)
    put(prefix .. "MEASUREMENT_SOURCE", track and (track.measurement_source or 1) or 0)
    publish_metadata(put, prefix, track, index)
    publish_motion(put, prefix, track)
    publish_polar(put, prefix, track, computer.clock)
    publish_world(put, prefix, track)
    put(prefix .. "QUALITY", track and (track.hits and computer:quality(track) or 2) or 0)
    publish_identity(put, prefix, track, computer.clock)
    publish_selection(put, prefix, track, computer.selected)
end

function M.publish(computer, put, ready, stt, generation)
    local epoch = source_epoch(generation)
    local tracks = reports(computer, ready and epoch > 0, stt)
    begin_packet(put, epoch)
    for i = 1, 64 do
        publish_row(computer, put, tracks[i], i)
    end
    put("F22_RADAR_TACTICAL_TIME", computer.clock)
    put("F22_RADAR_TACTICAL_SEQUENCE", M.sequence)
end
return M
