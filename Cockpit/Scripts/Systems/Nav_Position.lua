-- GPL-3.0-or-later. Coherent selected-navigation position for avionics consumers.
local M = {}
local prefix = "F22_NAV_POSITION_"
local function finite(v, lo, hi)
    return type(v) == "number" and v == v and v >= lo and v <= hi
end
function M.new(put)
    local sequence = 0
    put(prefix .. "VALID", 0)
    return function(frame, ready, now, generation)
        put(prefix .. "VALID", 0)
        if sequence >= 16777214 then return end
        sequence = sequence + 2
        put(prefix .. "SEQUENCE", sequence - 1)
        put(prefix .. "N", frame.x or 0)
        put(prefix .. "U", frame.alt or 0)
        put(prefix .. "E", frame.y or 0)
        put(prefix .. "TIME", now or -100)
        put(prefix .. "GENERATION", generation or 0)
        put(prefix .. "SCHEMA", 1)
        put(prefix .. "VALID", ready and 1 or 0)
        put(prefix .. "SEQUENCE", sequence)
    end
end
function M.read(get, now)
    local sequence = get(prefix .. "SEQUENCE")
    if not finite(sequence, 2, 16777214) or sequence % 2 ~= 0 or get(prefix .. "SCHEMA") ~= 1
        or get(prefix .. "VALID") ~= 1 or get("MAIN_POWER") ~= 1 or get("EFM_PHYSICAL_VALID") ~= 1 then return end
    local p = { n=get(prefix .. "N"), u=get(prefix .. "U"), e=get(prefix .. "E"),
        time=get(prefix .. "TIME"), generation=get(prefix .. "GENERATION") }
    if not finite(now, 0, 1e9) or not finite(p.time, 0, now) or now - p.time > .25
        or not finite(p.n, -3e7, 3e7) or not finite(p.e, -3e7, 3e7) or not finite(p.u, -500, 100000)
        or not finite(p.generation, 1, 4294967295) or p.generation % 1 ~= 0
        or p.generation ~= get("EFM_PHYSICAL_GENERATION") then return end
    if get(prefix .. "SEQUENCE") ~= sequence or get(prefix .. "VALID") ~= 1
        or get(prefix .. "GENERATION") ~= p.generation then return end
    return p
end
return M
