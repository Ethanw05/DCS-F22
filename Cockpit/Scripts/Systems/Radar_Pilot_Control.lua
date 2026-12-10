-- GPL-3.0-or-later. Pilot intents on the existing radar computer's track files.
-- No sensor, track filter or native acquisition service is owned here.
local M = {handles = {bug = true, bug_boresight = true, stt_selected = true, return_search = true,
    next_track = true, previous_track = true, reject_selected = true}}
local acm = {BORE = true, VACQ = true, WIDE = true}
-- HUD bug gate: the nearest file to the boresight inside this cone (HUD field of view).
M.boresight_limit = math.rad(15)
local function cursor_target(c)
    local best, score, count = nil, 1, 0
    for id, track in pairs(c.tracks) do
        count = count + 1
        if count > 64 then break end
        local cost = c:cursor_cost(track)
        if c:age(track) <= c:memory_time() and cost < score then best, score = id, cost end
    end
    return best
end
local function boresight_target(c)
    local best, score, count = nil, M.boresight_limit, 0
    for id, track in pairs(c.tracks) do
        count = count + 1
        if count > 64 then break end
        local az, el = track.current_az or track.az, track.current_el or track.el
        if c:age(track) <= c:memory_time() and type(az) == "number" and type(el) == "number" then
            local off = math.sqrt(az * az + el * el)
            if off < score then best, score = id, off end
        end
    end
    return best
end
-- Make best the soft-designated primary; the previous primary becomes secondary
-- in the multiple-target modes (AUTO, MTT, CUED, RAID).
local function promote(c, best)
    if not best then return false end
    local previous = c.selected
    c.acquire, c.acquire_id, c.locked = false, nil, false
    if acm[c.mode] then c.mode = c.search_mode end
    c.return_mode = c.mode
    if c:multi_target() and previous ~= best then c.secondary = previous
    elseif not c:multi_target() then c.secondary = nil end
    if c.secondary == best then c.secondary = nil end
    -- Only the primary carries the designation; earlier bugs do not accumulate.
    for id, track in pairs(c.tracks) do track.designated = id == best end
    c.selected, c.cursor_follow = best, true
    c.tracks[best].acm_rejected_at = nil
    return true
end
function M.bug(c) return promote(c, cursor_target(c)) end
-- HUD as SOI: TMS up bugs the file nearest the boresight.
function M.bug_boresight(c) return promote(c, boresight_target(c)) end
function M.stt_selected(c)
    local track = c.selected and c.tracks[c.selected]
    if not track or c:age(track) > c:memory_time() then return end
    if c.mode == "VRS" and not c.velocity_view:eligible(c, track) then return end
    track.acm_rejected_at = nil
    c:command("stt") -- Existing native acquisition chain; never a cursor fallback.
end
function M.reject_selected(c)
    local rejected = c.selected or c.acquire_id
    local track = rejected and c.tracks[rejected]
    if track then track.designated, track.acm_rejected_at = false, c.clock end
    c.acquire, c.acquire_id, c.locked = false, nil, false
    c.selected, c.secondary = c.secondary, nil
    c.cursor_follow = c.selected ~= nil
    c.mode = c.return_mode
    return true -- Retire native acquisition even before its status is published.
end
-- TMS down. In STT/ACQ: break the lock back to the search, keeping the primary.
-- Otherwise: drop the primary, promote the secondary and take the next
-- un-shot shoot-list file as the new secondary.
function M.return_search(c)
    c.mode, c.return_mode = c.search_mode, c.search_mode
    if c.locked or c.acquire then
        c.acquire, c.acquire_id, c.locked = false, nil, false
        c.cursor_follow = c.selected ~= nil
        return true
    end
    local dropped = c.selected
    local track = dropped and c.tracks[dropped]
    if track then track.designated, track.acm_rejected_at = false, c.clock end
    c.acquire, c.acquire_id, c.locked = false, nil, false
    local promoted = c.secondary and c.tracks[c.secondary] and c.secondary or nil
    c.selected, c.secondary = promoted, nil
    if promoted then
        c.tracks[promoted].designated = true
        if c.mode ~= "VRS" then c.secondary = c:ranked(promoted, dropped, true) end
    end
    c.cursor_follow = promoted ~= nil
    return true
end
-- An AMRAAM left the rail. In AUTO/MTT/CUED/RAID, move the primary to the best un-shot
-- hostile/unknown file and the secondary to the next one. A single-target
-- fight (no other un-shot file) keeps its primary.
function M.advance_after_launch(c)
    if not c:multi_target() or c.locked or c.acquire then return false end
    local primary = c:ranked(nil, nil, true)
    if not primary then return false end
    local previous = c.selected
    for id, track in pairs(c.tracks) do track.designated = id == primary end
    c.selected, c.cursor_follow = primary, true
    c.secondary = c:ranked(primary, nil, true)
    return primary ~= previous
end
function M.reset_rejections(c)
    for _, track in pairs(c.tracks) do track.acm_rejected_at = nil end
end
local function step(c, name)
    local previous = c.selected
    c:command(name)
    if c.selected == previous then return false end
    c.acquire, c.acquire_id, c.locked = false, nil, false
    if acm[c.mode] then c.mode = c.search_mode end
    c.return_mode = c.mode
    return true
end
function M.next_track(c) return step(c, "next_track") end
function M.previous_track(c) return step(c, "previous_track") end
return M
