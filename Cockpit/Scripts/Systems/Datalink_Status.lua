-- GPL-3.0-or-later. Current terminal state; ON is not a remote delivery receipt.
local M = {}
local function clock(value)
    return type(value) == 'number' and value >= 0 and value < 1e9
end
function M.read(get, now, powered)
    if not powered or get('F22_DATALINK_ENABLE') ~= 1 then return 0 end
    local sequence = get('F22_DL_RX_SEQUENCE')
    local epoch, stamp = get('F22_DL_RX_EPOCH'), get('F22_DL_RX_TIME')
    if type(sequence) ~= 'number' or sequence <= 0 or sequence % 1 ~= 0
        or type(epoch) ~= 'number' or epoch <= 0 or epoch % 1 ~= 0
        or not clock(stamp) or not clock(now)
        or now - stamp < -.05 or now - stamp > .5
        or get('F22_DL_RX_SCHEMA') ~= 2 then return 1 end
    local ready, enabled = get('F22_DATALINK_NATIVE_READY'), get('F22_LINK16_TX_ENABLED')
    if sequence ~= get('F22_DL_RX_SEQUENCE') or epoch ~= get('F22_DL_RX_EPOCH')
        or stamp ~= get('F22_DL_RX_TIME') or ready ~= 1 then return 1 end
    return enabled == 1 and 3 or 2
end
return M
