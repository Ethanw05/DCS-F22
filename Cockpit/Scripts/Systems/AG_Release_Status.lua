-- GPL-3.0-or-later. Reports existing gates; never grants release authority.
local M = {}
local gates = { "input", "native", "power", "airborne", "armed", "store", "consent",
    "program", "target", "bay", "solution", "envelope", "backend", "cache" }
local labels = { "RELEASE UP", "WEAPON UNAVAILABLE", "NO MISSION POWER",
    "ON GROUND", "MASTER SAFE", "NO READY STORE", "CONSENT LOST", "NO PROGRAM", "NO TARGET",
    "OPENING BAY", "WAIT SOLUTION", "OUTSIDE LAR", "GUIDANCE UNAVAILABLE", "WAIT GUIDANCE", "NAV UNAVAILABLE" }
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e9
end
function M.new(get, put)
    put("F22_AG_RELEASE_INHIBIT_REASON", 1)
    return setmetatable({ get = get, put = put, next_log = 0, clock = nil, active = false }, { __index = M })
end
function M.label(reason)
    return labels[reason]
end
function M.input(now, command, value, held, consumed)
    if not finite(now) or not log or not log.write then return end
    log.write("F22_RELEASE_INPUT", log.INFO, string.format(
        "t=%.3f command=%.0f value=%s held=%d consumed=%d", now, command,
        tostring(value), held and 1 or 0, consumed and 1 or 0))
end
function M:sample(now, checks)
    local reason = 0
    for index = 1, #gates do
        if not checks[gates[index]] then reason = index; break end
    end
    if checks.navigation == false and (reason == 0 or reason >= 11) then reason = 15 end
    self.put("F22_AG_RELEASE_INHIBIT_REASON", reason)
    if not finite(now) then return end
    if self.clock and now < self.clock then self.next_log = 0 end
    self.clock = now
    local active = checks.input or self.active
    self.active = checks.input
    if not active or now < self.next_log or not log or not log.write then return end
    self.next_log = now + .25
    local get = self.get
    log.write("F22_AG_RELEASE_GATE", log.INFO, string.format(
        "t=%.3f reason=%d label=%s station=%.0f bay=%.3f solution=%.0f age=%.3f auto=%.0f "
        .. "cache=%.0f cache_match=%d backend=%.0f target=%.0f sequence=%.0f request=%.0f epoch=%.0f pending=%.0f",
        now, reason, labels[reason] or "PERMITTED", get("F22_WEAPON_STATION"), get("BAY_C_ARG"),
        get("F22_AG_SOLUTION_VALID"), now - get("F22_AG_SOLUTION_TIME"), get("F22_AG_AUTO_RELEASE"),
        get("F22_AG_GUIDANCE_CACHE_VALID"), checks.cache and 1 or 0, get("F22_AG_GUIDANCE_BACKEND_READY"),
        get("F22_AG_DELIVERY_TARGET_VALID"), get("F22_AG_DELIVERY_TARGET_SEQUENCE"),
        get("F22_AG_DELIVERY_TARGET_SOURCE_REQUEST"), get("F22_AG_DELIVERY_TARGET_SOURCE_EPOCH"),
        get("F22_SMS_RELEASE_PENDING")))
end
return M
