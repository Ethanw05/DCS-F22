-- luacheck: globals GUI
-- GPL-3.0-or-later. Generic Lua selection is a stub; NativeRadios owns actual selection.
local Lifecycle = dofile(LockOn_Options.script_path .. "Systems/COM_Lifecycle.lua")
GUI = {}
Lifecycle.begin("F22_COM_INTERCOM_GENERATION")
need_to_be_closed = false
