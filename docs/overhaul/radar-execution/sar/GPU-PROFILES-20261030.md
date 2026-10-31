# GPU coherent range-profile synthesis experiment — 30 October 2026

## Result and scope

`tools/sar-research/RangeProfiles.cpp` and `RangeProfiles.hlsl` contain a standalone
D3D11 candidate for synthesizing complex range profiles from up to 262,144 complex
scatterers. Method 2 uses compact Kaiser gridding, FFT, deconvolution, and inverse
FFT. It reproduces the existing `SarCore` **rectangular 256-frequency waveform**;
the six-bin gridding support is not truncation of the final sinc/Dirichlet profile.
The full-scene comparison achieved 124.70 dB signal-to-error ratio (SER), with
maximum complex absolute error 1.37e-7 against the actual CPU core.

This is reusable algorithm research, not another runtime renderer or sensor
service. It does not establish native scene visibility, radar illumination,
operational SAR, DCS lifecycle safety, or real-time performance. No production
code, existing backprojection shader, installation, or DCS process was changed.

## Model and numerical construction

Inputs are local metre offsets (north/up/east) relative to a double precision
world reference, with complex voltage per scatterer. Positions are not already
rendered radar pixels. The software fixture uses first frequency 7.952 GHz,
frequency spacing 96 MHz / 255, 1,024 profile bins, and spherical monostatic range.
These are test parameters, not authenticated APG-77 specifications. The candidate
does not implement a bistatic model or introduce range attenuation; any modeled
attenuation must already be included in input voltage.

For local offset q, reference-to-phase-centre vector r, and R = |r|, range
difference is evaluated as `(2 r.q + q.q) / (|r+q| + R) + (R-reference_range)`.
This avoids subtracting two large world-coordinate ranges in float. Shader
Model 5 double arithmetic and one Newton correction of float sqrt provide the
local range precision. Carrier phase is reduced in double before float
trigonometry. A bounded quadrant reduction and sine/cosine polynomial preserve
small angles: native `sincos` on this adapter rounded sufficiently small sine
values to zero, causing a Dirichlet 0/0 for a point at bin 612.99998446026.

Method 2 centres the carrier at `first_frequency + 128*frequency_step`, spreads
each complex impulse over six bins with normalized Kaiser-Bessel kernel
`I0(16*sqrt(1-x*x/9))/I0(16)`, then transforms the 1,024-bin grid. It selects
frequency indices -128 through 127, divides by the analytical kernel transform,
inverse transforms, and restores the removed 128-bin modulation. Kernel values
are initialized at 1/2048-bin spacing and linearly interpolated. A second quad
handles support crossing either periodic profile boundary.

The general spread/FFT/diagonal-deconvolution construction follows established
[NUFFT literature](https://arxiv.org/abs/2001.09405). This code is a new bounded
prototype, not an implementation claimed to inherit that paper's error bounds.
For width w=6 and beta=16, the transform used here is
`w*sinh(sqrt(beta²-(pi*w*f)²))/(I0(beta)*sqrt(beta²-(pi*w*f)²))`.
Independent series-I0 and 32,769-point trapezoidal quadrature checks at five
frequencies across the retained band agree within 1.44e-13 relative error.

Each 2,048-scatterer draw owns a separate partial grid row; a compute pass sums
at most 128 rows before FFT. This improves accumulation error versus a single
shared row (121.87 dB full-scene SER), but concurrent-host measurements do not
demonstrate a speed advantage. No atomic retry loops are used.

## Measurements

Adapter: NVIDIA GeForce RTX 4070. `R32G32_FLOAT` support mask 49738747 includes
TEXTURE2D, RENDER_TARGET and BLENDABLE; double shader arithmetic is supported.
Both are checked before creating the candidate. Other adapters are unqualified.

The `partial-results.jsonl` run measured three repetitions per case while DCS
was independently active on the same computer. Values below are observations,
not worst-case execution guarantees. GPU timestamps cover prepare, bounded draw
batches, row reduction and FFTs. They exclude setup, target clear, upload of the
scene, and validator readback. CPU issue timing excludes GPU completion waits.
Cross-context scheduling may contribute to measured intervals.

| Scatterers | Profile SER, dB | Maximum complex error | Median GPU ms/pulse | Maximum GPU ms/pulse | Largest measured stage ms | Median CPU issue ms |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 126.84 | 2.65e-7 | 0.0338 | 0.0338 | 0.0195 | 0.0049 |
| 2 | 125.77 | 2.80e-7 | 0.0328 | 0.0338 | 0.0205 | 0.0083 |
| 256 | 125.39 | 1.20e-7 | 0.0358 | 0.0358 | 0.0205 | 0.0037 |
| 4,096 | 124.91 | 1.16e-7 | 0.0818 | 0.0869 | 0.0481 | 0.0043 |
| 65,536 | 124.77 | 1.13e-7 | 1.491 | 3.852 | 3.026 | 0.0105 |
| 262,144 | 124.70 | 1.37e-7 | 11.043 | 15.133 | 4.136 | 0.0257 |

Multiplying those full-scene median/max observations by 512 pulses gives
5.65/7.75 seconds of aggregate profile work, before backprojection or other
radar/rendering costs. This is an extrapolation, not a measured 512-pulse run.
One full profile is too expensive to assume it fits an arbitrary render callback
budget. Earlier single-row runs ranged from approximately 6 to 10.5 ms median
per full-scene pulse; neither those nor this run prove a hard budget.
The final repeat (`verified-results.jsonl`) preserved the same numerical result
but measured 14.416 ms median, 20.769 ms maximum and 5.380 ms largest stage for
the full rectangular case. Its 512-pulse aggregate extrapolation is 7.38/10.63
seconds. These variations reinforce the need for measured asynchronous staging.

Additional comparisons against the actual `SarCore` implementation:

- Fractional-bin one/two-point cases: 126.84/125.77 dB SER.
- Identical local scene translated 9,000,000 metres in the horizontal world
  axes: 125.39 dB SER, maximum error 1.21e-7. Altitude was not translated.
- Near periodic edges, requested centres 0.25 and 1022.75 bins: 123.67 and
  123.74 dB SER, maximum errors below 4.46e-7.
- Moving aperture: 32 physical phase centres spanning 60 metres, 64 scatterers,
  translated world coordinates, 65 by 65 image. Minimum profile SER 123.48 dB;
  CPU focusing of GPU profiles versus the CPU core's completed image gives
  127.12 dB image SER and maximum error 2.66e-7. This checks coherent profiles
  across an aperture; **image focusing in this comparison is CPU code**.
- Explicit equal/opposite complex scatterer cancellation is exercised in the
  final `verified-results.jsonl` run, including method 2: exact zero output.

Method 2 has executable gates of profile SER >=100 dB and maximum complex
error <1e-4; aperture profiles and focused-image comparisons have corresponding
gates. SER uses complex signal/error energy, not display brightness correlation.

The rejected baseline matters: full-support analytic rectangular Dirichlet
evaluation took 369.86 ms/pulse at full scene; its complex-response LUT took
180.72 ms. Truncating rectangular support to +/-16 or +/-64 bins yielded only
16.27 or 22.05 dB SER. Hann-apodized comparisons yield approximately 49.39 and
79.48 dB at those supports, but constitute a different waveform. Hann remains an
explicit research switch and does not replace the core's rectangular waveform.

## Bounded interface and integration requirements

Candidate buffers: scatterers 32 bytes each (8 MiB maximum), prepared response
16 bytes each (4 MiB), partial grid 1024x128 RG32F (1 MiB), output 1024x1 RG32F
(8 KiB), Kaiser table approximately 96 KiB, FFT twiddles 4 KiB, and deconvolution
coefficients 4 KiB per waveform. FFT group shared memory is 8 KiB. The standalone
validator also allocates comparison LUTs, CPU oracle buffers, timestamp queries,
and staging readback; those are not required for runtime method 2.

The 96-byte constant buffer has four uints at byte 0 (bins, frequencies, count,
support), double4 reference ray at byte 16 (xyz and norm), double4 waveform at
byte 48 (reference range difference, first Hz, step Hz, c), and four uints at
byte 80 (taper, first scatterer, method, padding). Candidate values are fixed to
1024 bins, 256 frequencies, support 3, method 2, rectangular taper 0. The shaders
are specialized to these values; changing only the constants is unsupported.

For method 2, bindings are scene t0, Kaiser table t1, partial grid t2,
deconvolution t3, FFT twiddle t4, prepared response t5, output profile u0,
prepared response u1, constants b0. Compile `prepare` as cs_5_0, `vs` as vs_5_0,
`ps` as ps_5_0, and `form` as cs_5_0 with `FORM_PROFILE=1` only for `form`.
Use additive ONE/ONE blending into RG32F, triangle list, culling off, 12 vertices
per instance, viewport 1024x128, no depth buffer, and at most 2,048 instances per
draw. Clear partial grid once per new pulse. Unbind RTV/SRV/UAV hazards between
stages. Fixed command count is one prepare dispatch, at most 128 draws, and one
form dispatch; FFT has ten stages each direction. The final summation reads at
most 131,072 complex grid cells. Prepare evaluates at most 262,144 range/phase
responses; spreading touches at most six retained bins per scatterer.

The owner integrating this candidate must validate finite local positions and
voltages, supported capacities, positive finite range/frequencies, bounded phase
for integer reduction, and scene extent inside the profile's unambiguous period.
Wrap tests cover support crossing a boundary, not arbitrary out-of-period input.
This harness generates valid bounded fixtures; the shader is not a general
untrusted-input validator. Snapshot identity, generation, RF token, physical
phase centre, observation/sample time, calibration and visibility remain the
existing SAR owner's responsibilities. Navigation phase compensation must retain
its separate ownership. A copied profile must not renew source age or consent.

Runtime integration must preserve borrowed host pipeline state, device/context
ownership, render-thread rules, cancellation and teardown; preallocate resources;
submit bounded stages asynchronously; and use nonblocking completion queries.
The standalone program owns its device and deliberately uses blocking Map for
numerical validation. Those waits must not enter a DCS callback. VR, host device
loss, stale source generations, capture visibility and lifetime are untested here.

## Reproduction and checks

External artifacts are in
`C:\Users\Ethans Desktop 2.0\Desktop\DCS MODDING\F22-Build\sar-gpu-profiles-20261030`.
`build.cmd` compiles the two owned source files through `RangeProfiles.cpp` and
the actual `EFM/source/SarCore.cpp`, using MSVC x64 `/std:c++latest /O2 /EHsc /MD
/W4 /WX /analyze /DNOMINMAX`, linking d3d11, dxgi and d3dcompiler. It changes no
production build configuration. Execute `range-profiles.exe` with the absolute
path of `tools/sar-research/RangeProfiles.hlsl` as its sole argument.

`partial-build.log`, `partial-shader.log`, `partial-results.jsonl` record the
table's exact run. `verified-build.log`, `verified-shader.log` and
`verified-results.jsonl` record the final source with the extra method-2
cancellation case. `kernel-transform-check.json` records independent quadrature.
`verified-manifest.json` records SHA256 identities for the new sources, shared
helper, actual CPU oracle, executable and cited result files.
Earlier analytic/LUT/single-row experiment files preserve measured limitations.
Compiler analysis and shader warnings-as-errors passed; no branch/decision
coverage or host callback/lifetime coverage is claimed. This standalone harness
uses bounded validation loops and allocations outside host callbacks; it is not
a production scheduling implementation.
