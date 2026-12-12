-- GPL-3.0-or-later. Shared numeric validity check. Each caller keeps its own magnitude bound.
local M = {}

-- True for a number that is not NaN and whose magnitude is strictly below bound
-- (default math.huge, which only rejects infinities). Strings are not converted.
function M.finite(value, bound)
    return type(value) == 'number' and value == value and math.abs(value) < (bound or math.huge)
end

-- One-argument check with a fixed bound, for modules that keep a local finite(value).
function M.below(bound)
    local finite = M.finite
    return function(value) return finite(value, bound) end
end

return M
