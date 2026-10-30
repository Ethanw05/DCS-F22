# Dense convoy ground measurements

The installed `F-22A_Convoy_Stress_40.miz` creates eight groups of five vehicles,
55 m apart along runtime DCS road paths, at 15/18/21/24/27/30/33/36 km/h. Initial
aircraft speed is 250 m/s at 9144 m. Road paths depend on terrain queries and the
offline reproduction does not claim to replay their precise geometry.

## Reproduced cause and correction

The ground owner used the airborne filter birth prior: unknown transverse
velocity sigma 500 m/s, centered on ownship transverse velocity. Five lateral
returns 55 m apart near 20 km horizontal distance remained tentative indefinitely
at .1/.2s revisits. At .75s, stale association expiry produced extra coasted
tokens. Radial separation did not reproduce the failure.

The existing shared filter now accepts a validated policy. Ground selects a
world-frame zero transverse-velocity mean and sigma `55 kt/sqrt(3)`, the uniform
component prior within its existing admitted speed bound. Absolute measured LOS
velocity comes from Doppler plus the radial own-motion correction. These are
simulation estimates, not APG-77 performance specifications. Unknown tangent
motion is not read from the raw target velocity. A single return still grants
no vector velocity authority. Existing process intensity100mÃ‚Â²/sÃ‚Â³ and all air
filter defaults remain unchanged.

Initial lateral returns separated by 55 m can still be ambiguous at 1.5 s revisit;
the model must not fabricate correspondence. Ground maintenance must revisit
tentative contacts promptly and fairly. Surface jobs now carry the issued owned
routine token through actual completion; changing the pending cue cannot relabel
an in-flight job. Discovery and direct-selection jobs carry no maintenance token.
The existing one-in-four maintenance quota and shared RF budget are unchanged.

## Verification

`radar_ground_tracks` now exercises all eight mission speeds on a 500 m-radius
arc with 55 m vehicle spacing, .75s revisit, and mission aircraft speed/altitude.
Five fresh measured tokens and valid velocities persist across 25 dwells; callback
private-ID permutation produces identical output. Existing crossing ambiguity,
impossible same-ID jump, queue bounds, rollback and source recovery cases pass.

`radar_model_filter` independently checks radial own-motion compensation,
unknown tangent prior, unchanged air covariance, policy retention on reset,
invalid-policy defaults, and single-return velocity invalidity. Its existing
720-observation convergence and covariance checks also pass.

`radar_model_service` exercises actual completed maintenance tokens across
in-flight cue replacement, no token on discovery/direct-selection, and unchanged
maintenance/discovery quota. All three targets compiled with `/W4 /WX /analyze`
and passed. Native callback, integration and DCS runtime acceptance remain
separate; the parent agent owns callback fairness and selection integration.

Local reproduction outputs: `F22-Build/parity-20261029/ground-convoy`, including
`mission-evidence.json`. No simulator process was launched for these checks.

## Integrated 40-vehicle schedule

`radar_ground_callbacks::scheduled_convoys` now links the actual `AesaRadar::Model`
and runs its completed surface beams through `pointing`, `sample`, and publication.
There are eight groups of five, 55 m spacing, the eight mission speeds, initial
20 km horizontal range, and ownship at 250 m/s and 9144 m. The synthetic road
segments span 63 degrees of azimuth. Flat clear terrain isolates scheduling;
this is not a replay of DCS road routing, terrain masking, or actual host timing.

With 5 ms callbacks over 30 simulated seconds, all 40 vehicles were discovered
by 9.95 seconds. Final state contained 40 fresh mature measured tracks without
duplicate retained tokens. During the final 10 seconds all retained associations
and measured velocities remained valid; maximum observation age was 1.375 seconds.
The minimum count younger than one second was 35, so this result does not claim
continuous subsecond freshness for all 40. There were 178 actual maintenance
grants and 2.649 complete-search equivalents; maintenance preserved discovery.
Assertions cover full discovery within 15 seconds, bounded established revisit
age of 1.5 seconds, final maturity/uniqueness and continued shared-array discovery.

The integrated callback target passed `/W4 /WX /analyze`, including prior owner,
selection, fairness, retirement, conversion, and publication failure cases.
No additional production change was required by this integrated reproduction.
