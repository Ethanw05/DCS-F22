# Convoy retest: slow movers and cascading association loss

Flight evidence: closed `Saved Games/DCS/Logs/dcs.log`, 29 October 2026 local,
mission elapsed time approximately 10 to 208 seconds. Compact parsed scan and
contact tables are in `F22-Build/convoy-retest-20261029` beside log SHA identity.

## What the flight showed

At t20.553 the search had rejected all 55 ground callbacks by the slow-speed
predicate. At t31.586, 210 of 236 ground callbacks were speed rejected. Native
motion reads succeeded, the array issued roughly 29 to 33 surface queries per
second, and first-lock terrain/object/RCS rejects were zero. Thus the original
40-vehicle fixture's continuously moving vehicles did not model this flight's
actual search admission conditions. A slow-speed rejection proves only the
native sample was below the configured threshold, not that an AI vehicle should
have moved faster or that the threshold models APG-77 performance.

The mission spawns followers forward along the route from its first vehicle.
DCS then owns formation movement. Stopping/reordering/compression is plausible;
constant 55 m runtime spacing cannot be inferred from initial placement alone.

A second pattern appears around the first lock. Close contacts 4/5, approximately
16 m apart in the noisy published positions, stop updating at t32.615/32.310.
Neighbor 6 freezes at t34.655, then selected 3 at t36.340. Five ground callbacks
per query continue without visibility rejection. Published contact geometry is
measured data, not raw vehicle truth; the log does not include the full ground
innovation/covariance history needed to identify every individual failed match.

## Reproduced association defect

A separate actual `GroundMovingTargets::Measurements` case starts with five
55 m-spaced vehicles and lets the last close to 3 m from its neighbor. The pair
becomes ambiguous, as it should. Under NIS-only ranking, its growing coast
covariance then makes distant returns increasingly inexpensive competitors.
The ambiguity spreads to three otherwise separable neighbors, freezing them in
sequence. No callback identities or scene truth are used for matching.

Ground matching now gates on the unchanged normalized innovation limit of 36,
then ranks qualified candidates by Gaussian negative twice log likelihood:
`NIS + log(det(S))`, omitting only the common dimension constant. The covariance
volume penalty prevents uncertain coasts from becoming artificially attractive.
The full correlated Cartesian innovation determinant is recovered through the
existing whitening and sequential correction steps, plus conditional Doppler
innovation variance. Assignment remains mutual and requires the existing score
separation of 9; indistinguishable alternatives still coast. Airborne matching
continues to use its prior NIS path. Process noise was not reduced for this fix.

## Checks and limits

The new compressed-convoy test preserves three distinct neighbors within 150 ms
observation age for 21 seconds, including selected-token request ownership and
private-ID permutation. The merged original pair remains ambiguous without
renewed measurement timestamps. An isolated rejected noisy observation remains
possible; continuous perfect association is not claimed.

An independent analytic test checks the exact likelihood determinant for a
zero-residual axis-aligned birth, unchanged filter state, increasing uncertainty
cost, and separate innovation gating. Existing crossing, impossible jump,
rollback, capacity, air convergence and integrated 40-vehicle scheduler/callback
cases pass. Targets `radar_ground_tracks`, `radar_model_filter`,
`radar_model_service`, and `radar_ground_callbacks` compiled with
`/W4 /WX /analyze` and passed. No DCS process was started, and this does not prove
that the retest's every lost lock has the same cause. Search motion admission,
mission formation and native selected-track presentation are coordinated by the
parent agent. No commit or installation was performed by this lane.
