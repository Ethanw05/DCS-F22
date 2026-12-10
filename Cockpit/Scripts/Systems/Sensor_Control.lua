-- GPL-3.0-or-later. Focused-format applicability, without sensor side effects.
local M = {}
local legacy_pages = {
	[2] = {key = "primary_page", default = 1},
	[3] = {key = "left_page", default = 1},
	[4] = {key = "right_page", default = 3},
	[5] = {key = "center_page", default = 5},
}
function M.page(context, focus)
	if context.common_formats then return context.common_formats[focus] or 0 end
	local page = legacy_pages[focus]
	if page then return context[page.key] or page.default end
	return 0
end
function M.is_radar(context,focus)
	-- TSD (1) and the Attack format (15) present the same radar scope.
	if context.common_formats then local page=M.page(context,focus);return page==1 or page==15 end
	return focus==2 and M.page(context,focus)==1
end
-- Range steps use the focused format's existing scale owner. Zoom on NAV
-- changes map scale; radar zoom remains distinct from radar range selection.
function M.scale(context, focus, name)
	local page = M.page(context, focus)
	local nav = focus >= 2 and (context.common_formats and page == 7
		or not context.common_formats and (focus == 2 and page == 7 or focus >= 3 and page == 8))
	if not nav then return end
	if name == "range_up" or name == "zoom_out" then return "nav_range_out" end
	if name == "range_down" or name == "zoom_in" or name == "expand" then return "nav_zoom" end
end
return M
