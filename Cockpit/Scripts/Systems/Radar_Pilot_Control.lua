-- GPL-3.0-or-later. Pilot intents on the existing radar computer's track files.
-- No sensor, track filter or native acquisition service is owned here.
local M = {handles = {bug = true, stt_selected = true, return_search = true,
    next_track = true, previous_track = true, reject_selected = true}}
local acm = {BORE = true, VACQ = true, WIDE = true}
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e9
end
local function cursor_cost(c, t)
    if c.mode == "VSR" then return c.velocity_view:cost(c, t) end
    local az = t.scope_az or t.current_az or t.az
    local distance = t.scope_range or t.current_range or t.range
    if not finite(az) or not finite(distance) then return math.huge end
    local scale = c.cursor_display_range or c:range() / c.zoom_factor
    local dx = distance * math.sin(az) - c.cursor_range * math.sin(c.cursor_az)
    local dy = distance * math.cos(az) - c.cursor_range * math.cos(c.cursor_az)
    return (dx * dx + dy * dy) / (scale * .06) ^ 2
end
local function cursor_target(c)
    local best, score, count = nil, 1, 0
    for id, track in pairs(c.tracks) do
        count = count + 1
        if count > 64 then break end
        local cost = cursor_cost(c, track)
        if c:age(track) <= c:memory_time() and cost < score then best, score = id, cost end
    end
    return best
end
function M.return_search(c)
    M.reject_selected(c)
    c.mode, c.return_mode = c.search_mode, c.search_mode
end
function M.bug(c)
    local best = cursor_target(c)
    if not best then return false end
    local previous = c.selected
    c.acquire, c.acquire_id, c.locked = false, nil, false
    if acm[c.mode] then c.mode = c.search_mode end
    c.return_mode = c.mode
    if c.mode == "TWS" and previous ~= best then c.secondary = previous
    elseif c.mode ~= "TWS" then c.secondary = nil end
    if c.mode ~= "TWS" then
        for id, track in pairs(c.tracks) do track.designated = id == best end
    end
    c.selected, c.cursor_follow = best, true
    c.tracks[best].designated = true
    c.tracks[best].acm_rejected_at = nil
    return true
end
function M.stt_selected(c)
    local track = c.selected and c.tracks[c.selected]
    if not track or c:age(track) > c:memory_time() then return end
    if c.mode == "VSR" and not c.velocity_view:eligible(c, track) then return end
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
