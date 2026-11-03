# Retired Lua tactical reference

These owners moved to C++ in November 2026. They are retained only for offline
differential tests and historical requirement cases. No runtime loader points here.
`Tactical_Picture.lua` is the pre-migration owner from `7e55e1e`; its dependencies
are the unmodified implementations at migration. Shared active modules still load
from the cockpit source tree. Native acceptance uses the compiled pipeline, not
these references. `Host.tactical_reference()` explicitly selects the old picture.
