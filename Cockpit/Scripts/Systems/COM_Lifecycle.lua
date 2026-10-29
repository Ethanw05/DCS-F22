-- GPL-3.0-or-later. Constructor-issued generation; never wrap into a previous lifetime.
local M = {}
function M.begin(name)
    local handle = get_param_handle(name)
    local value = handle:get()
    if value == -1 then return 0 end
    if type(value) ~= "number" or value ~= value or value < 0 or value % 1 ~= 0 then value = 0 end
    local next_value = value < 4294967295 and value + 1 or 0
    handle:set(next_value == 0 and -1 or next_value)
    return next_value
end
return M
