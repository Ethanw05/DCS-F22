# Satellite/chart basemap: current-host contract investigation

The existing NAV route display remains the operational format. This investigation
did not establish a complete, display-only common Lua terrain-map path, so no
satellite/chart toggle, speculative native hook or incomplete map page was added.
This is an unresolved rendering contract, not an assertion that DCS lacks maps.

## Primary evidence

Read the installed `D:/DCS/Scripts/Aircrafts/_Common/Cockpit/KNEEBOARD/` device,
indicator, declaration and sample-chart scripts, and searched installed common
and aircraft Lua for ceMapDisplay, ccMap, avMovingMap, map/chart configuration.
The substantive common example is `ccKneeboard` paired with `avKneeboard`.
Its indicator calls `GetSelf():Add_Map_Page`; its device constructs `map_pages`
with chart index, center, rotation and scale. Chart choices differ with terrain
version and theatre. These chart indices do not document a satellite/chart mode
switch for a general MFD page.

Read-only IDA MCP13339 metadata was matched to the installed CockpitBase.dll:
SHA256 `fb0a09be70627c7790dea1527cedfee43082bb8b112484d5c85be1d99d33de95`,
image base0x180000000, size0x68e000. Qualified observations:

| Current address | Observation |
| --- | --- |
| 0x180485C80 | ccMovingMap constructor calls ccIndicatorPage constructor; this is a page subtype, not a ceMapDisplay Lua element. |
| 0x18034BA80 | avMovingMap constructs a Graphics camera mixin; it does not construct an avDevice here. |
| 0x180487480 | ccMovingMap reusable Lua state exposes create_chart, set_render_to_texture, get_render_to_texture and chart-item methods. |
| 0x180487080 | create_chart creates a bounded chart item and inserts it into the selected spatial tree. It does not itself acquire satellite/chart terrain imagery. |
| 0x180487660 | ccMovingMap renders the selected tree's caller-supplied chart elements using its owning indicator's camera. |
| 0x1804C9A60 | ccKneeboard:Add_Map_Page allocates and attaches the specialized page to kneeboard state. |
| 0x1804CA150 | ccKneeboard update selects its page from avKneeboard state and updates its specialized camera. |
| 0x1804CAD80 | Camera update reads the avMovingMap subobject at owner+152 and avKneeboard map selection, then selects native renderer conditions9/6. These values are not relabeled as validated satellite/chart modes. |
| 0x1803414D0 | avKneeboard initialization loads map_pages and associated native records from its own configuration. |
| 0x180340930 | avKneeboard camera point uses selected native map coordinates, or directly resolves ownship coordinates when its following flag is set. It does not consume this mod's GINS/Nav publication. |

Installed Caucasus and Mariana terrain directories contain RasterCharts archives
and map textures. Their existence does not establish a supported generic cockpit
texture selection/georeference/coverage contract. No proprietary resources were
copied into the mod.

Raw decompilations, exact function names, primary-script hashes and the repeatable
read-only query script are outside the repository under
`F22-Build/parity-20261029/flight/map-evidence` and `flight/inspect_map.py`.
Collected navigation evidence and the existing NAV page/publication/control
contracts were also reread; they do not establish the missing terrain renderer.

## Concrete remaining work

1. Qualify a terrain imagery/chart resource API, mode semantics and coverage on
   the supported host, including texture lifetime and terrain-change/reset.
2. Qualify a display-only camera/render-target adapter that consumes the existing
   selected NAV/GINS position, heading, validity, generation and scale. A separate
   avKneeboard following direct ownship would bypass that authority and could show
   a healthy basemap while the existing navigation source is unavailable.
3. Integrate the basemap behind existing route overlays with matched projection,
   clipping, range and heading orientation; prove renderer callbacks read one
   coherent snapshot and make no competing route/navigation decisions.
4. Only then expose satellite/chart selection and three supported scales through
   the existing NAV owner, test actual declarations/admission, inspect rendered
   output and qualify terrain loading and 2D/VR behavior in DCS.

No mock graphic is presented as proof of terrain rendering. No DCS operation,
new navigation owner, installed runtime change or map feature-completion claim
was made by this lane.
