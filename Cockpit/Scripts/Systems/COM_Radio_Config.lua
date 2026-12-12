-- luacheck: globals GUI F22_COM_INDEX frequency_accuracy
-- GPL-3.0-or-later. Factory-owned clear AM receiver and transmitter.
-- DCS receiver policy: explicit 1000 Hz accuracy, as used by the installed
-- TF-51D AN_ARA8_params.lua receiver. ARC-210 scripts also declare this setting.
-- Not an F-22 specification. The AM table is owned by RadioRequests.h; this
-- constructor runs before the native side publishes it, so it declares the
-- same values from CNI_Preload's fallback copy.
local Channels = dofile(LockOn_Options.script_path .. "Systems/CNI_Preload.lua").fallback_com
frequency_accuracy = Channels.accuracy_hz
local dev = GetSelf()
local Lifecycle = dofile(LockOn_Options.script_path .. "Systems/COM_Lifecycle.lua")
GUI = { displayName = "F-22 COM" .. tostring(F22_COM_INDEX), AM = true, FM = false }
for _, band in ipairs(Channels.bands) do
    dev:push_frequency_range(band[1], band[2], Channels.spacing_hz)
end
-- Constructor Lua runs before native communicator initialization. Only declare
-- ranges and lifetime here; the checked adapter waits for initialized parts.
Lifecycle.begin("F22_COM" .. tostring(F22_COM_INDEX) .. "_GENERATION")
-- This timer advances the native avBaseRadio receiver; no Lua sensor/update owner.
make_default_activity(.02)
need_to_be_closed = false
