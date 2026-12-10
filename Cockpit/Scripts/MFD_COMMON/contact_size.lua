-- GPL-3.0-or-later. One size for air contact symbols on the tactical scope and
-- attack format, in page units. Everything attached to a contact scales with
-- `ratio` (relative to the original artwork size); text heights do not.
local M = { artwork = .145, symbol = .100, member = .088 }
M.ratio = M.symbol / M.artwork
M.member_ratio = M.member / M.artwork
-- Offset of an attachment from the contact centre: the symbol-relative part
-- shrinks with the symbol, the fixed part keeps text clear of it.
function M.offset(original, fixed)
    fixed = fixed or 0
    local sign = original < 0 and -1 or 1
    return sign * ((math.abs(original) - fixed) * M.ratio + fixed)
end
return M
