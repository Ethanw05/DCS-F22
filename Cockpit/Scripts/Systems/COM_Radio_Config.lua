-- luacheck: globals GUI F22_COM_INDEX frequency_accuracy
-- GPL-3.0-or-later. Factory-owned clear AM receiver and transmitter.
-- DCS receiver policy: explicit 1000 Hz accuracy, as used by the installed
-- TF-51D AN_ARA8_params.lua receiver. ARC-210 scripts also declare this setting.
-- Matched by RadioRequests::receiver_accuracy_hz; not an F-22 specification.
frequency_accuracy = 1000.0
local dev = GetSelf()
local Lifecycle = dofile(LockOn_Options.script_path .. "Systems/COM_Lifecycle.lua")
GUI = { displayName = "F-22 COM" .. tostring(F22_COM_INDEX), AM = true, FM = false }
dev:push_frequency_range(118000000, 151975000, 25000)
dev:push_frequency_range(225000000, 399975000, 25000)
-- Constructor Lua runs before native communicator initialization. Only declare
-- ranges and lifetime here; the checked adapter waits for initialized parts.
Lifecycle.begin("F22_COM" .. tostring(F22_COM_INDEX) .. "_GENERATION")
-- This timer advances the native avBaseRadio receiver; no Lua sensor/update owner.
make_default_activity(.02)
need_to_be_closed = false
