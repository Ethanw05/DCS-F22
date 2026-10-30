-- GPL-3.0-or-later. Native plane interpolation for estimated guided LAR only.
local M = { radius = 50 }
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e8
end
local function valid(point)
    return finite(point.n) and finite(point.u) and finite(point.e)
        and finite(point.t) and point.t > 0 and point.t <= 120
end
local function endpoint(get, prefix)
    return { n = get(prefix .. "N"), u = get(prefix .. "U"),
        e = get(prefix .. "E"), t = get(prefix .. "T") }
end
local function contains(low, middle, high, height)
    return valid(low) and valid(high) and low.u <= middle.u and high.u >= middle.u
        and middle.u - low.u <= M.radius + .01 and high.u - middle.u <= M.radius + .01
        and low.t >= middle.t and high.t <= middle.t and height >= low.u and height <= high.u
end
function M.adjust(get, point, fall, requested_height, current_height)
    local middle = { n = point.n, u = point.u, e = point.e, t = fall }
    if not valid(middle) or not finite(requested_height) or not finite(current_height)
        or math.abs(middle.u - requested_height) > .01 then return end
    if current_height == requested_height then return point, fall end
    if get("F22_AG_BOMB_HEIGHT_ENVELOPE_VALID") ~= 1
        or get("F22_AG_BOMB_HEIGHT_ENVELOPE_SEQUENCE") ~= get("F22_AG_BOMB_RESPONSE_SEQUENCE") then return end
    local low = endpoint(get, "F22_AG_BOMB_LOW_")
    local high = endpoint(get, "F22_AG_BOMB_HIGH_")
    if not contains(low, middle, high, current_height) then return end
    local first, last = low, middle
    if current_height > middle.u then first, last = middle, high end
    local span = last.u - first.u
    if span <= 0 then return end
    local fraction = (current_height - first.u) / span
    local result = { u = current_height }
    for _, axis in ipairs({ "n", "e", "t" }) do
        result[axis] = first[axis] + (last[axis] - first[axis]) * fraction
    end
    if valid(result) then return result, result.t end
end
return M
