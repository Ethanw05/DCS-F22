-- GPL-3.0-or-later. Overview (heading-up, own aircraft at the bottom) geometry and cursor.
-- Shared display/selection geometry and declared common-backend policies.
-- These are not recovered APG-77 performance specifications.
local Modes=dofile(LockOn_Options.script_path .. "Systems/AG_Radar_Modes.lua")
local M = { cursor_half_width = .025, cursor_half_height = .025,
    snapshot_seconds = .5, scan_azimuth_limit = Modes.scan_azimuth_limit, renderer_clearance_m = 30,
    plot_half_width = Modes.plot_half_width, plot_half_height = Modes.plot_half_height,
    plot_x_scale = Modes.plot_x_scale, plot_y_scale = Modes.plot_y_scale }
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e8)
local function clamp(v, a, b)
	return math.max(a, math.min(b, v))
end
M.finite = finite
function M.video_pose(pose)
	if not pose then return end
	-- The core terrain/shadow renderer includes our opaque aircraft mesh.
	-- Moving-flight A/B/A remained blocked at12m and recovered at30m.
	-- Earlier active-pause-only clearance measurements were insufficient.
	-- This is a renderer clearance, not an APG-77 antenna/performance claim.
	local pitch=pose.pitch or 0
	local horizontal=M.renderer_clearance_m*math.cos(pitch)
	return {north=pose.north+horizontal*math.cos(pose.heading),east=pose.east+horizontal*math.sin(pose.heading),
		altitude=pose.altitude+M.renderer_clearance_m*math.sin(pitch),heading=pose.heading,
		pitch=pitch,roll=pose.roll or 0,time=pose.time}
end
function M.fresh(now, stamp, lifetime)
	return finite(now) and finite(stamp) and now - stamp >= -.05 and now - stamp <= lifetime
end
function M.new()
	return setmetatable({
		range_nm = 20,
		width = 90,
		cursor_az = 0,
		cursor_fraction = 0.5,
		slew_x = 0,
		slew_y = 0,
		sequence = 0,
		clock = -1,
		mode = 1,
	}, { __index = M })
end
function M:point(pose, terrain)
	if not pose or not terrain or type(terrain.GetHeight) ~= "function" then
		return nil
	end
	local r = self.range_nm * 1852 * self.cursor_fraction
	local heading = pose.heading + self.cursor_az
	local n, e = pose.north + r * math.cos(heading), pose.east + r * math.sin(heading)
	local ok, u = pcall(terrain.GetHeight, n, e)
	if not ok or not finite(u) then
		return nil
	end
	return { north = n, altitude = u, east = e }
end
function M:project(p, pose)
	local n, e = p.north - pose.north, p.east - pose.east
	local f = n * math.cos(pose.heading) + e * math.sin(pose.heading)
	local r = -n * math.sin(pose.heading) + e * math.cos(pose.heading)
	return r / (self.range_nm * 1852) * M.plot_x_scale, -M.plot_half_height + f / (self.range_nm * 1852) * M.plot_y_scale
end
function M:scan_plan(azimuth)
	local limit = M.scan_azimuth_limit
	local half = math.min(limit, math.rad(self.width) / 2)
	return { az = clamp(azimuth, -limit + half, limit - half), half_az = half }
end
function M:slew(dt)
	if not finite(dt) or dt < 0 or dt > .25 then
		self.slew_x, self.slew_y = 0, 0
		return
	end
	self.cursor_az = clamp(self.cursor_az + self.slew_x * dt * 0.45, -math.rad(55), math.rad(55))
	self.cursor_fraction = clamp(self.cursor_fraction + self.slew_y * dt * 0.3, 0.05, 0.95)
	local limit = math.asin(math.min(1, 0.80 / (M.plot_x_scale * self.cursor_fraction)))
	self.cursor_az = clamp(self.cursor_az, -limit, limit)
end
-- Whether a plot position is on the overview plot.
function M.in_plot(x, y)
	return finite(x) and finite(y) and math.abs(x) <= M.plot_half_width and math.abs(y) <= M.plot_half_height
end
return M
