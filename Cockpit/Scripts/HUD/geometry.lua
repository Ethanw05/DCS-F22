-- Unanchored HUD indicator plane, in cockpit metres. Cover the complete glass
-- projected from the nominal eye; the glass mesh remains the visible aperture.
-- The former .14 x .12 plane forced off-screen cues into the centre of the HUD.
local optics = dofile(LockOn_Options.script_path..'HUD/optics.lua')
return {width = .24, height = .36, focal_length = optics.distance_factor[1]}
