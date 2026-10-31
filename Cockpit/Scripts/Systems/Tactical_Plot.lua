-- GPL-3.0-or-later. Heading-up geometry; no sensor observations.
local M = {}
function M.finite(v)
    return type(v) == 'number' and v == v and math.abs(v) < 1e9
end
function M.project(n, e, own_n, own_e, heading, nm, radius, cy)
    local gain = radius / (nm * 1852)
    local dn, de = n - own_n, e - own_e
    return (-dn * math.sin(heading) + de * math.cos(heading)) * gain,
        (dn * math.cos(heading) + de * math.sin(heading)) * gain + cy
end
local function edge(p, q, first, last)
    if math.abs(p) < 1e-12 then return first, last, q >= 0 end
    if p < 0 then first = math.max(first, q / p) else last = math.min(last, q / p) end
    return first, last, first < last
end
-- Segment clipping to the scope circle and rectangular tactical aperture.
function M.clip(x, y, u, v, radius, cy)
    local dx, dy = u - x, v - y
    local a = dx * dx + dy * dy
    if a < 1e-16 then return end
    local b = 2 * (x * dx + (y - cy) * dy)
    local c = x*x + (y - cy)^2 - radius*radius
    local disc = b*b - 4*a*c
    if disc < 0 then return end
    local root = math.sqrt(disc)
    local first, last = math.max(0, (-b-root)/(2*a)), math.min(1, (-b+root)/(2*a))
    local valid
    first, last, valid = edge(-dx, x+.86, first, last)
    if not valid then return end
    first, last, valid = edge(dx, .86-x, first, last)
    if not valid then return end
    first, last, valid = edge(-dy, y+.84, first, last)
    if not valid then return end
    first, last, valid = edge(dy, .86-y, first, last)
    if not valid then return end
    return x+first*dx, y+first*dy, x+last*dx, y+last*dy
end
function M.inside(x, y, radius, cy, margin)
    margin = margin or 0
    return math.abs(x) <= .86-margin and y >= -.84+margin and y <= .86-margin
        and x*x + (y-cy)^2 <= (radius-margin)^2
end
return M
