"""Offline prototype of the synthetic-aperture-radar style ground picture (game art tool).

Turns a top-down height map + surface class map (+ object boxes) into a grayscale
picture that looks like published SAR example imagery.  It is an image-domain
simulation built from textbook descriptions and from looking at openly published
example pictures; nothing here is a real radar processor.  The point is to tune the
LOOK in numpy before the same passes are ported to C++ for the in-game cockpit
display.

Conventions (dev entry)
-----------------------
H[i, j]  float32 bare-earth height (m).  i = north index, j = east index, spacing
         `gsd`.  Sample (i, j) sits at north = (i-(Nn-1)/2)*gsd, east =
         (j-(Ne-1)/2)*gsd, i.e. the origin is the patch centre.  H may also contain
         buildings / canopy (legacy mode) - then steps in H produce walls.
C[i, j]  uint8 class: 0 water, 1 paved (asphalt), 2 grass/soil, 3 forest,
         4 desert/sand, 5 structure roof, 6 vehicle / metal object (the game's
         classes), and dev-only / derived 7 concrete (apron), 8 gravel shoulder.
radar_pos = (north, east, altitude) of the radar in the same frame / datum.
boxes    list of object dicts (see OBJECT KINDS), rendered procedurally.
trees    list of dict(n, e, height, radius) or (n, e, height, radius) tuples.
tracks   list of dict(points=[(n, e), ...], width=2.2, strength=0.5): faint
         vehicle tracks / dirt roads over natural ground.
movers   list of dict(n, e, vn, ve, length, width, height, rcs).

OBJECT KINDS (box = dict(n, e, length, width, height, yaw_deg, kind, ...))
--------------------------------------------------------------------------
building / tower / shelter  solid box, roof='flat'|'gable'|'arch' (+ridge=),
             roof_mat='metal'|'rough' (default: picked per object).  Gets wall-base
             double-bounce dots, eave / parapet dots, roof ribs, vents, ridge line,
             arch specular line; all with aspect lobes (flash when a wall or the
             ribs are square to the look direction).
tank         vertical cylinder (length = diameter): near-base arc, rim arc and the
             far inside-wall / floating-roof arc.
aircraft     length (nose-tail), width (span), height (fin tip): procedural
             fuselage / wing / tail height shape (dark, smooth) for the shadow and
             a cluster of point scatterers (nose, gear, wing roots, inlets,
             exhausts, engines, tips) plus leading-edge / fuselage flashes.
vehicle      small solid box + corner / side / top scatterers.  'metal' is the
             same, or a single point when smaller than 1.5 m.
light        single small point return (runway / taxiway edge lights).
fence / wall / powerline   LINE objects (length along yaw_deg): never rasterised
             into the height grid, so no staircase.  Dotted post returns, mesh /
             wire flash when square to the look direction, analytic shadow strip.
Every object's random detail is seeded from its own geometry, not from `seed`, so
an object looks the same in every frame; `seed` only drives speckle and the ground
texture fields.

Two entries, one pipeline
-------------------------
render_game_view(scene, res_m)   GAME ENTRY - the path to port to C++.  Reads only
    what SarScene::SarSceneData holds: look-aligned float height grid, float
    range-compensated intensity grid, uint8 class grid 0..6, sample distance, frame
    axes, radar position, object records (position, yaw, box, type text, class,
    moving flag / velocity).  Returns the 1024 x 1024 uint8 picture (radar at the
    bottom) + shadow mask + ground height per pixel.
sar_intensity / sar_image        DEV ENTRY: north-east grids with classes 0..8 and rich
    object / tree / track lists.  It only adds a rotation in front (stage 1) and
    optional side inputs; stages 2..10 are the same functions.

Stages (function -> porting note).  No FFT anywhere; "SEQUENTIAL" marks the only
loops that carry state along a range line (lines are independent of each other).
 1  stage1_frame_from_scene      adopt the game grids; tone = tone_gain * ln(intensity /
                                 nominal[class]) (3x3 smoothed); bright pavement ->
                                 concrete.  boxes_from_objects: type text / class /
                                 proportions -> signature kind (+ typical size of known
                                 models).  lift_painted_objects: undo the painted boxes
                                 (ring minimum) so stage 2 can build its own solids.
                                 [per pixel; per object window]
    (stage1_frame_from_north_east: DEV rotation / resampling instead)
 2a stage2a_pavement_details     shoulder strip (running-sum dilation), edge lights every
                                 60 m along pavement edges (per rim pixel), paving
                                 direction (structure tensor of the outline).
 2  stage2_objects               solids burned into the grid with walls snapped to their
                                 exact ground range (no staircase); procedural point
                                 scatterers per object, seeded by the object's geometry.
                                 [per object, small windows]
 3  stage3_canopy                crowns from class 3 (hashed tree per 6 m ground cell) as
                                 top / bottom fields; march towards the radar (<= 64
                                 steps) for foliage path length -> soft shadows, bright
                                 radar side.  [per pixel march; parallel]
 4  stage4_shadow                prefix max of the elevation tangent.  [SEQUENTIAL per line]
 5  stage5_facets                sigma0(class, incidence) * area * lit * texture.  Texture =
                                 hashed-lattice value noise octaves (ground-fixed), streaks,
                                 paving lanes / slab joints, game tone.  [per pixel]
 6  stage6_layover               facet power spread over its slant-range interval: signed
                                 scatter-add + running sum [SEQUENTIAL per line]; crown
                                 volume returns scattered at their own slant range.
 7  stage7_points                point channel (no speckle): step double bounce, glints,
                                 object scatterers; shadow test; bilinear scatter-add.
 8  stage8_movers                displaced, textured streak; the body keeps its shadow.
 9  stage9_impulse_response_speckle   per look: 2 real white-noise fields * sqrt(power),
                                 separable FIR (2*ceil(2 rho/px)+1 taps, 5..9 typical),
                                 squared, averaged.  Points: separable power-PSF FIR +
                                 one-pole flare tails [SEQUENTIAL, 8 passes] + block-mean
                                 haze.  Costliest stage: ~looks * 4 FIR passes.
10  stage10_ground_projection    slant -> ground range, one lerp per pixel.
11  stage11_picture              crop the displayed square, exact area resample (running
                                 sums) to 1024 px, soft-knee display anchored to nominal
                                 grass, shadow mask + height picture.
Per-level tuning lives in GAME_LEVELS (looks, display knee, noise floor); everything
else in DEFAULTS / GAME_PARAMS and the per-class tables.

If rho < 1.4 * pixel the grid cannot carry the requested resolution: the impulse
response is widened to 1.4 pixels and info['effective_rho'] reports it; the dev entry
takes upsample=2.. to work on a finer internal grid.

Run `python tools/sar_proto/render_contact_sheet.py` for the demo images.
"""
from __future__ import annotations

import json
import math
import time
from pathlib import Path

import numpy as np

WATER, PAVED, GRASS, FOREST, DESERT, ROOF, METAL, CONCRETE, GRAVEL = range(9)
_WALL, _AIRFRAME, _ROOF_ROUGH = 9, 10, 11   # internal pseudo-classes

# sigma0(theta) = A * cos(theta)^P + S * exp(-(theta / W)^2), theta = local incidence.
#                    A       P     S     W(deg)
SIGMA_TABLE = np.array([
    [0.0020, 3.0, 0.60, 5.0],   # water (calm): nearly black, mirror flash near nadir
    [0.0100, 2.0, 0.80, 5.0],   # paved (asphalt): smooth, forward-scatters away
    [0.1000, 1.2, 0.00, 1.0],   # grass / soil: rough, cos-power law
    [0.2000, 0.5, 0.00, 1.0],   # forest canopy as a surface (legacy, forest_height = 0)
    [0.0400, 1.3, 0.00, 1.0],   # desert / sand
    [0.0300, 1.0, 2.00, 7.0],   # roof (sheet metal): dark unless the facet faces the radar
    [0.1500, 0.5, 2.00, 10.0],  # vehicle / metal clutter
    [0.0420, 1.8, 0.80, 5.0],   # concrete apron: clearly rougher (brighter) than asphalt
    [0.0550, 1.3, 0.00, 1.0],   # gravel / graded shoulder
    [0.0400, 1.0, 1.50, 10.0],  # wall face (smooth: mostly mirrors away)
    [0.0090, 1.5, 3.00, 6.0],   # airframe skin: smooth metal mirrors away -> as dark as pavement
    [0.1100, 1.0, 0.50, 7.0],   # rough (gravel / built-up) roof
], dtype=np.float64)

# log-normal texture strengths per class: fine fractal, large tonal patches
TEXTURE_STRENGTH = np.array([0.08, 0.10, 0.20, 0.35, 0.22, 0.20, 0.40, 0.10, 0.22, 0.30, 0.20, 0.30])
TEXTURE_STREAK = np.array([0.0, 0.0, 0.10, 0.0, 0.06, 0.45, 0.0, 0.0, 0.06, 0.0, 0.0, 0.0])   # mowing / drainage lines
TEXTURE_LARGE = np.array([0.05, 0.04, 0.24, 0.20, 0.28, 0.00, 0.00, 0.04, 0.15, 0.00, 0.00, 0.10])
# flat-surface value of the game's range-compensated intensity channel per class (SarScene.h)
GAME_NOMINAL = np.array([0.0, 0.02, 0.55, 0.87, 0.69, 3.0, 3.0, 0.02, 0.55, 0.0, 0.0, 0.0], dtype=np.float32)
# double bounce: smoothness of the ground in front of the wall, per class
DIHEDRAL_GROUND = np.array([1.2, 1.0, 0.45, 0.10, 0.60, 0.8, 0.8, 1.0, 0.6, 0.8, 0.8, 0.8])
# double bounce: wall material, indexed by the class on top of the step
DIHEDRAL_WALL = np.array([0.0, 0.0, 0.0, 0.03, 0.0, 1.0, 1.4, 0.0, 0.0, 1.0, 1.4, 1.0])
_IS_STRUCT = np.array([0, 0, 0, 0, 0, 1, 1, 0, 0, 1, 0, 1], dtype=bool)   # steep facets -> wall
_IS_PAVED = np.array([0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0], dtype=bool)
_IS_NATURAL = np.array([0, 0, 1, 1, 1, 0, 0, 0, 1, 0, 0, 0], dtype=bool)

DEFAULTS = dict(
    nesz_db=-33.0,          # thermal noise floor at the patch centre, sigma0-equivalent
    noise_range_power=3.0,  # noise-equivalent sigma0 grows with slant range ^ this
    beam_el_deg=None,       # elevation beamwidth; None = 2x the patch's angular extent
    beam_az_deg=None,       # azimuth beamwidth; None = 2x the patch's angular extent
    shading_residual=0.30,  # fraction (in dB) of the two-way pattern left uncorrected
    mnr_db=-24.0,           # multiplicative noise (sidelobe / ambiguity haze) vs local mean
    banding=0.0,            # optional radiometric range banding amplitude (0 = off)
    banding_period_m=180.0,
    flare_db=-29.0,         # cross-shaped flare tails of strong points (energy vs main lobe)
    dihedral_gain=0.25,     # m^2 of RCS per metre of wall width per metre of height
    dihedral_lobe_deg=12.0, # squareness lobe half width
    dihedral_floor=0.05,    # off-lobe residual (rough corners, clutter at the wall base)
    edge_rcs=0.03,          # eave / parapet dots, m^2 per metre
    rib_rcs=0.007,          # roof rib dots, m^2 each (before the aspect lobe)
    glint_density=(0.0, 0.0, 0.0, 0.0, 0.0, 0.012, 0.10, 0.0, 0.0, 0.0, 0.0, 0.0),
    glint_rcs=(0.0, 0.0, 0.0, 0.0, 0.0, 0.6, 2.5, 0.0, 0.0, 0.0, 0.0, 0.0),
    forest_height=0.0,      # > 0: class-3 areas are bare earth; crowns are generated
    forest_cell_m=6.0,      # mean tree spacing of generated forest
    forest_density=0.93,    # fraction of forest cells that hold a tree
    canopy_gamma=1.50,      # crown volume backscatter: sigma0 = gamma * sin(depression)^1.7 (steep looks
                            # lay the crown over a longer strip, so it needs more to stay bright)
    canopy_kappa=0.80,      # two-way power attenuation per metre of path in foliage (shadow)
    canopy_floor=0.02,      # least ground transmission under foliage (leaf gaps)
    canopy_self_kappa=0.25, # the same for the crown's own scatterers (lit from above)
    pavement_heading_deg=0.0,   # direction of paving lanes / slab joints / mowing lines;
                                # None = estimate it from the pavement outline
    auto_shoulder_m=0.0,    # > 0: natural ground this close to pavement becomes graded shoulder
    auto_light_spacing_m=0.0,   # > 0: edge-light point returns along pavement edges
    light_rcs=0.30,         # m^2 of one edge light (+- 50 %)
    tone_gain=0.8,          # how strongly the game intensity modulates ground / pavement tone
    concrete_ratio=1.45,    # game intensity / asphalt nominal above which pavement is concrete
    slab_m=6.0,             # concrete slab size
    lane_m=3.8,             # asphalt paving lane width
    pavement_edge=0.05,    # sigma0 of the rough lip along pavement edges
    wavelength=0.03,
    platform_speed=250.0,
    look_side=1.0,
)
# what the game entry switches on (the class grid carries no shoulders / lights / headings / crowns)
GAME_PARAMS = dict(pavement_heading_deg=None, auto_shoulder_m=3.0, auto_light_spacing_m=60.0, forest_height=12.0)


# --------------------------------------------------------------------------- helpers

def radar_pos_from(look_az_deg, depression_deg, slant_range_m, ref_height=0.0):
    """Radar (north, east, alt) that looks along bearing `look_az_deg` (direction the
    beam travels, 0 = towards north) onto the patch centre."""
    az = math.radians(look_az_deg)
    dep = math.radians(depression_deg)
    g = slant_range_m * math.cos(dep)
    return (-g * math.cos(az), -g * math.sin(az), ref_height + slant_range_m * math.sin(dep))


def fill_size(size_m, look_az_deg):
    """Side (m) of the look-aligned square that frame='fill' renders from a square
    input of side `size_m`; generate / crop the scene at size_out * (|cos|+|sin|)."""
    az = math.radians(look_az_deg)
    return size_m / (abs(math.cos(az)) + abs(math.sin(az)))


def _axes(shape, gsd):
    nn = (np.arange(shape[0]) - (shape[0] - 1) / 2.0) * gsd
    ee = (np.arange(shape[1]) - (shape[1] - 1) / 2.0) * gsd
    return nn, ee


_LINE_KINDS = ("fence", "wall", "powerline")


def rasterize_boxes(H, C, boxes, gsd, mask=None):
    """Burn solid objects into a north/east grid H (max) and C, in place.

    Only used for reference pictures and for callers that want a plain height map;
    sar_intensity() burns objects into its own radar grid instead.  Lights and line
    objects are skipped, tanks are cylinders, aircraft are plain boxes.
    box = dict(n, e, length, width, height, yaw_deg=0, kind='building', roof='flat',
               ridge=0, base=None, follow_terrain=False, cls=None).
    `mask`, if given (bool array), is set True on the footprints."""
    nn, ee = _axes(H.shape, gsd)
    for b in boxes or ():
        kind = b.get("kind", "building")
        if kind in _LINE_KINDS or kind == "light":
            continue
        L = max(float(b["length"]), 1.5 * gsd)
        W = max(float(b.get("width", b["length"])), 1.5 * gsd)
        yaw = math.radians(b.get("yaw_deg", 0.0))
        rad = 0.5 * math.hypot(L, W) + gsd
        i0, i1 = np.searchsorted(nn, [b["n"] - rad, b["n"] + rad])
        j0, j1 = np.searchsorted(ee, [b["e"] - rad, b["e"] + rad])
        if i0 >= i1 or j0 >= j1:
            continue
        dn = (nn[i0:i1] - b["n"])[:, None]
        de = (ee[j0:j1] - b["e"])[None, :]
        along = dn * math.cos(yaw) + de * math.sin(yaw)
        across = -dn * math.sin(yaw) + de * math.cos(yaw)
        if kind == "tank":
            inside = (along * along + across * across) <= (L / 2) ** 2
        else:
            inside = (np.abs(along) <= L / 2) & (np.abs(across) <= W / 2)
        if not inside.any():
            continue
        base = b.get("base")
        if base is None:
            ic = min(max(int(round(b["n"] / gsd + (H.shape[0] - 1) / 2.0)), 0), H.shape[0] - 1)
            jc = min(max(int(round(b["e"] / gsd + (H.shape[1] - 1) / 2.0)), 0), H.shape[1] - 1)
            base = float(H[ic, jc])
        top = np.full(inside.shape, float(b["height"]))
        roof = b.get("roof", "flat")
        ridge = float(b.get("ridge", 0.0))
        if roof == "gable":
            top = top + ridge * (1.0 - np.abs(across) / (W / 2))
        elif roof == "arch":
            top = top + ridge * np.sqrt(np.clip(1.0 - (across / (W / 2)) ** 2, 0.0, 1.0))
        cls = b.get("cls")
        if cls is None:
            cls = ROOF if kind in ("building", "tower", "shelter", "tank") else METAL
        sub_h = H[i0:i1, j0:j1]
        sub_c = C[i0:i1, j0:j1]
        if b.get("follow_terrain"):
            new = (sub_h + top).astype(H.dtype)
        else:
            new = (base + top).astype(H.dtype)
        upd = inside & (new > sub_h)
        sub_h[upd] = new[upd]
        sub_c[upd] = cls
        if mask is not None:
            mask[i0:i1, j0:j1] |= inside
    return H, C


_NOISE_TABLES = {}


def _noise_table(seed):
    """256 x 256 lattice of unit normals for the value noise (any integer hash in the port)."""
    t = _NOISE_TABLES.get(seed)
    if t is None:
        if len(_NOISE_TABLES) > 8:
            _NOISE_TABLES.clear()
        t = np.random.default_rng([int(seed), 4242]).standard_normal((256, 256), dtype=np.float32)
        _NOISE_TABLES[seed] = t
    return t


def _value_noise(n, e, lam, table, k):
    """Smoothstep-interpolated lattice noise of wavelength `lam` at world points (n, e)."""
    u = n / lam + 17.3 * k
    v = e / lam + 41.7 * k
    iu = np.floor(u)
    iv = np.floor(v)
    fu = (u - iu).astype(np.float32)
    fv = (v - iv).astype(np.float32)
    fu = fu * fu * (3.0 - 2.0 * fu)
    fv = fv * fv * (3.0 - 2.0 * fv)
    a = iu.astype(np.int64) & 255
    b = iv.astype(np.int64) & 255
    a1 = (a + 1) & 255
    b1 = (b + 1) & 255
    return (1 - fu) * ((1 - fv) * table[a, b] + fv * table[a, b1]) + fu * ((1 - fv) * table[a1, b] + fv * table[a1, b1])


def _upsample(low, s, ny, nx):
    """Bilinear upsample by the integer factor s (rows, then columns)."""
    fy = np.arange(ny) / s
    y0 = fy.astype(np.int64)
    wy = (fy - y0).astype(np.float32)[:, None]
    tmp = low[y0] * (1 - wy) + low[y0 + 1] * wy
    fx = np.arange(nx) / s
    x0 = fx.astype(np.int64)
    wx = (fx - x0).astype(np.float32)[None, :]
    return tmp[:, x0] * (1 - wx) + tmp[:, x0 + 1] * wx


def _fractal(S, lam_lo, lam_hi, beta, salt):
    """Ground-fixed fractal noise field on the radar grid (about unit variance): octaves
    of value noise from lam_hi down to lam_lo, variance per octave ~ lam^(beta - 2).
    Octaves finer than 2.5 pixels are dropped; long octaves are evaluated on a
    decimated grid and upsampled.  [per pixel: 4 lattice reads + lerps per octave]"""
    table = _noise_table(S.seed)
    lams = []
    lam = float(lam_hi)
    while lam >= lam_lo * 0.999:
        lams.append(lam)
        lam *= 0.5
    var = [l ** (beta - 2.0) for l in lams]
    tot = sum(var)
    out = np.zeros((S.Ny, S.Nx), dtype=np.float32)
    for k, (lam, v) in enumerate(zip(lams, var)):
        if lam < 2.5 * S.d:
            continue
        s = int(min(max(lam / (4.0 * S.d), 1.0), 64.0))
        yy = ((np.arange(0, S.Ny + s, s) - (S.Ny - 1) / 2.0) * S.d)[:, None]
        xx = ((np.arange(0, S.Nx + s, s) - (S.Nx - 1) / 2.0) * S.d)[None, :]
        low = _value_noise(S.cn + yy * S.rhat[0] + xx * S.uhat[0], S.ce + yy * S.rhat[1] + xx * S.uhat[1],
                           lam, table, salt * 16 + k) * np.float32(math.sqrt(v / tot) / 0.69)
        out += low[:S.Ny, :S.Nx] if s == 1 else _upsample(low, s, S.Ny, S.Nx)
    return out


def _smooth3(a):
    """Separable [1 2 1]/4 twice (about sigma 1 px) with edge clamp."""
    for _ in range(2):
        p = np.pad(a, ((1, 1), (0, 0)), mode="edge")
        a = 0.25 * p[:-2] + 0.5 * p[1:-1] + 0.25 * p[2:]
        p = np.pad(a, ((0, 0), (1, 1)), mode="edge")
        a = 0.25 * p[:, :-2] + 0.5 * p[:, 1:-1] + 0.25 * p[:, 2:]
    return a


def _hash01(a, b, k):
    """Deterministic uniform [0, 1) hash of two integer arrays and a small salt
    (integer mix; the same recipe works in a shader)."""
    h = (np.asarray(a, dtype=np.int64).astype(np.uint64) * np.uint64(0x9E3779B97F4A7C15)
         + np.asarray(b, dtype=np.int64).astype(np.uint64) * np.uint64(0xC2B2AE3D27D4EB4F)
         + np.uint64((int(k) * 0x165667B19E3779F9) & 0xFFFFFFFFFFFFFFFF))
    h ^= h >> np.uint64(29)
    h *= np.uint64(0xBF58476D1CE4E5B9)
    h ^= h >> np.uint64(32)
    return (h >> np.uint64(11)).astype(np.float64) * (1.0 / 9007199254740992.0)


def _obj_rng(b, salt=0):
    """Generator seeded from the object's own geometry (same object -> same detail)."""
    key = [int(round(float(b.get(k, 0.0)) * 20.0)) & 0xFFFFFFFF
           for k in ("n", "e", "length", "width", "height", "yaw_deg")]
    return np.random.default_rng(key + [int(salt)])


def _edge_dots(rng, length, lo, hi):
    """Irregularly spaced positions along an edge of `length` (centred) + their spacing."""
    n = int(length / lo) + 2
    sp = rng.uniform(lo, hi, n)
    t = np.cumsum(sp) - sp[0] * rng.uniform(0.2, 1.0)
    keep = t < length
    return t[keep] - length / 2.0, sp[keep]


def _lognorm(rng, n, sigma):
    """Unit-mean log-normal amplitudes."""
    return np.exp(rng.normal(0.0, sigma, n) - 0.5 * sigma * sigma)


# --------------------------------------------------------------------------- object scatterers
# Each generator returns a list of (a, c, z, rcs, ground_bounce) in the object frame:
# a along `length`, c across, z above the object's base.

def _roof_z(b, c):
    h = float(b["height"])
    W = max(float(b.get("width", b["length"])), 1e-3)
    ridge = float(b.get("ridge", 0.0))
    roof = b.get("roof", "flat")
    if roof == "gable":
        return h + ridge * (1.0 - np.minimum(np.abs(c) / (W / 2), 1.0))
    if roof == "arch":
        return h + ridge * np.sqrt(np.clip(1.0 - (c / (W / 2)) ** 2, 0.0, 1.0))
    return np.full(np.shape(c), h)


def _roof_material(b, rng=None):
    mat = b.get("roof_mat")
    if mat is None:
        rng = rng or _obj_rng(b, 5)
        flat = b.get("roof", "flat") == "flat"
        mat = "rough" if (flat and _obj_rng(b, 5).random() < 0.5) else "metal"
    return mat


def _box_points(b, la, lc, tan_dep, P, metal=False):
    """Wall-base double-bounce dots, eave / parapet dots, roof ribs, vents, ridge and
    arch highlights of a solid box.  (la, lc) = look direction in the box frame."""
    rng = _obj_rng(b, 1)
    L = float(b["length"])
    W = float(b.get("width", L))
    h = float(b["height"])
    roof = b.get("roof", "flat")
    out = []
    lobe_w = math.radians(P["dihedral_lobe_deg"])
    gain = P["dihedral_gain"] * (1.4 if metal else 1.0)
    for na, nc, half, wl in ((1, 0, L / 2, W), (-1, 0, L / 2, W), (0, 1, W / 2, L), (0, -1, W / 2, L)):
        cosphi = -(na * la + nc * lc)
        phi = math.acos(min(1.0, abs(cosphi)))
        lobe = math.exp(-(phi / lobe_w) ** 2) + P["dihedral_floor"] * cosphi * cosphi
        elobe = 1.0 + 8.0 * math.exp(-(phi / math.radians(8.0)) ** 2)
        t, sp = _edge_dots(rng, wl, 0.7, 2.4)
        t2, sp2 = _edge_dots(rng, wl, 0.6, 1.5)
        if cosphi > 0.03:                                  # radar-facing wall
            rcs = gain * h * sp * lobe * _lognorm(rng, t.size, 1.0)
            rcs = np.where(rng.random(t.size) < 0.12, rcs * 5.0, rcs)      # doors, pipes, columns
            off = np.full(t.size, half + 0.2)
            a, c = (na * off, t) if na else (t, nc * off)
            out.append((a, c, np.zeros(t.size), rcs, True))
            k = 2.0
        else:                                              # far parapet seen across the roof
            k = 1.0 if roof == "flat" else 0.3
        rcs2 = k * P["edge_rcs"] * (1.4 if metal else 1.0) * sp2 * elobe * _lognorm(rng, t2.size, 0.9)
        off2 = np.full(t2.size, half - 0.25)
        a, c = (na * off2, t2) if na else (t2, nc * off2)
        out.append((a, c, _roof_z(b, c) + 0.15, rcs2, False))
    area = L * W
    mat = "metal" if metal else _roof_material(b)
    if not metal and mat == "metal" and min(L, W) > 6.0:   # roof ribs / purlins
        pitch = rng.uniform(1.5, 4.5)
        along_len = roof != "flat" or rng.random() < 0.5
        span, run, cosn = (W, L, abs(lc)) if along_len else (L, W, abs(la))
        lines = np.arange(-span / 2 + pitch * 0.5, span / 2 - 0.3, pitch)
        dots = np.arange(-run / 2 + 0.5, run / 2 - 0.3, 0.9)
        if lines.size and dots.size:
            lg, dg = np.meshgrid(lines, dots, indexing="ij")
            dg = dg + rng.uniform(-0.2, 0.2, dg.shape)
            rl = 1.0 + 14.0 * math.exp(-(math.acos(min(1.0, cosn)) / math.radians(10.0)) ** 2)
            rcs = P["rib_rcs"] * rl * _lognorm(rng, lg.size, 1.1) * (rng.random(lg.size) < 0.65)
            a, c = (dg.ravel(), lg.ravel()) if along_len else (lg.ravel(), dg.ravel())
            out.append((a, c, _roof_z(b, c) + 0.05, rcs, False))
    if metal:
        nv = 2 + int(area / 8.0)
        med, sig, zup = 0.5, 1.0, 0.1
    else:
        nv = 1 + rng.poisson(area / (55.0 if mat == "rough" else 140.0))
        med, sig, zup = 0.7, 1.1, 0.8
    m = min(1.0, 0.25 * min(L, W))
    a = rng.uniform(-L / 2 + m, L / 2 - m, nv)
    c = rng.uniform(-W / 2 + m, W / 2 - m, nv)
    out.append((a, c, _roof_z(b, c) + zup, med * np.exp(rng.normal(0.0, sig, nv)), False))
    if roof == "gable":
        t, sp = _edge_dots(rng, L, 0.6, 1.4)
        rl = 1.0 + 10.0 * math.exp(-(math.acos(min(1.0, abs(lc))) / math.radians(8.0)) ** 2)
        out.append((t, np.zeros(t.size), _roof_z(b, np.zeros(t.size)) + 0.1,
                    0.05 * sp * rl * _lognorm(rng, t.size, 0.8), False))
    elif roof == "arch" and float(b.get("ridge", 0.0)) > 0.0:
        # a cylinder mirrors back only when the look direction is square to its axis
        s = lc / max(tan_dep, 1e-3)
        q = s * (W / 2) / float(b["ridge"])
        u = -q / math.sqrt(1.0 + q * q)
        t, sp = _edge_dots(rng, L, 0.5, 1.2)
        flash = math.exp(-(math.asin(min(1.0, abs(la))) / math.radians(8.0)) ** 2)
        rcs = 0.4 * sp * (25.0 * flash + 0.12) * _lognorm(rng, t.size, 0.6)
        c = np.full(t.size, u * W / 2)
        out.append((t, c, _roof_z(b, c) + 0.05, rcs, False))
    return out


def _tank_points(b, la, lc, P):
    """Vertical cylinder: near-base double-bounce arc, near rim arc, far inside-wall arc.
    Angles are measured in the object frame from the direction towards the radar."""
    rng = _obj_rng(b, 2)
    R = float(b["length"]) / 2.0
    h = float(b["height"])
    th0 = math.atan2(-lc, -la)
    out = []
    n = 14
    dth = rng.normal(0.0, math.radians(5.0), n)
    rcs = P["dihedral_gain"] * h * 1.4 * (0.35 * math.sqrt(R)) / n * 6.0 * _lognorm(rng, n, 0.7)
    out.append(((R + 0.2) * np.cos(th0 + dth), (R + 0.2) * np.sin(th0 + dth), np.zeros(n), rcs, True))
    arc = np.arange(-1.1, 1.1, 0.8 / R) + rng.uniform(0, 0.3 / R)
    rcs = 0.04 * (1.0 + 6.0 * np.exp(-(arc / math.radians(10.0)) ** 2)) * _lognorm(rng, arc.size, 0.8)
    out.append(((R - 0.1) * np.cos(th0 + arc), (R - 0.1) * np.sin(th0 + arc), np.full(arc.size, h + 0.1), rcs, False))
    hr = _tank_roof(b)
    arc = np.arange(-1.0, 1.0, 0.7 / R) + rng.uniform(0, 0.3 / R)
    rcs = 0.5 * np.exp(-(arc / math.radians(32.0)) ** 2) * _lognorm(rng, arc.size, 0.8)
    out.append(((R - 0.6) * np.cos(th0 + math.pi + arc), (R - 0.6) * np.sin(th0 + math.pi + arc),
                np.full(arc.size, hr + 0.1), rcs, False))
    k = 4
    th = th0 + rng.uniform(-1.3, 1.3, k)
    out.append(((R + 0.4) * np.cos(th), (R + 0.4) * np.sin(th), rng.uniform(0.0, h, k),
                1.5 * np.exp(rng.normal(0.0, 0.9, k)), False))
    return out


def _tank_roof(b):
    """Height of the (floating) roof inside the tank shell."""
    return float(b["height"]) * float(b.get("fill", 0.55 + 0.4 * _obj_rng(b, 3).random()))


def _aircraft_shape(b):
    """Proportions of the procedural airframe from (length, span, fin height)."""
    L = float(b["length"])
    S = float(b.get("width", L))
    Ht = float(b["height"])
    fighter = S / L < 0.85
    if fighter:
        g = dict(fus_w=max(0.14 * L, 1.4), fus_h=0.46 * Ht, wing_h=0.30 * Ht, root_le=0.10, root_te=-0.30,
                 tip_le=-0.20, tip_te=-0.31, tail_a0=-0.50, tail_a1=-0.36, tail_span=0.30 * S,
                 tail_h=0.30 * Ht, fin_c=0.085 * S, fin_a0=-0.47, fin_a1=-0.30)
    else:
        g = dict(fus_w=max(0.11 * L, 1.6), fus_h=0.42 * Ht, wing_h=0.36 * Ht, root_le=0.16, root_te=0.00,
                 tip_le=0.09, tip_te=0.02, tail_a0=-0.50, tail_a1=-0.40, tail_span=0.20 * S,
                 tail_h=0.45 * Ht, fin_c=0.0, fin_a0=-0.50, fin_a1=-0.34)
    g.update(L=L, S=S, Ht=Ht, fighter=fighter)
    return g


def _aircraft_height(b, a, c, min_w):
    """Height above the base of the airframe solid at object-frame points (a, c); 0 outside."""
    g = _aircraft_shape(b)
    L, S = g["L"], g["S"]
    ac = np.abs(c)
    hw = g["fus_w"] / 2
    nose = np.clip((L / 2 - a) / (0.22 * L), 0.0, 1.0) ** 0.5          # nose taper
    wloc = hw * np.minimum(nose, np.clip((a + L / 2) / (0.3 * L) + 0.35, 0.0, 1.0))
    fus = (np.abs(a) <= L / 2) & (ac <= np.maximum(wloc, 0.5 * min_w))
    top = np.where(fus, g["fus_h"] * (0.6 + 0.4 * np.sqrt(np.clip(1.0 - (ac / np.maximum(wloc, 1e-3)) ** 2, 0, 1))), 0.0)
    f = np.clip(ac / (S / 2), 0.0, 1.0)
    le = (g["root_le"] + (g["tip_le"] - g["root_le"]) * f) * L
    te = (g["root_te"] + (g["tip_te"] - g["root_te"]) * f) * L
    top = np.maximum(top, np.where((ac <= S / 2) & (a <= le) & (a >= te), g["wing_h"], 0.0))
    tail = (ac <= g["tail_span"]) & (a >= g["tail_a0"] * L) & (a <= g["tail_a1"] * L - 0.35 * ac)
    top = np.maximum(top, np.where(tail, g["tail_h"], 0.0))
    fin = (np.abs(ac - g["fin_c"]) <= max(0.3, 0.5 * min_w)) & (a >= g["fin_a0"] * L) & (a <= g["fin_a1"] * L)
    top = np.maximum(top, np.where(fin, g["Ht"] * np.clip((g["fin_a1"] * L - a) / (0.08 * L) + 0.35, 0, 1), 0.0))
    return top


def _aircraft_points(b, la, lc, P, cell=0.5):
    """Parked aircraft = a messy cluster of point returns, not a drawing: the main
    reflectors (nose, gear, wing roots, inlets / exhausts or engines, tail) each with a
    few satellites, delayed multi-bounce echoes trailing away from the radar behind
    the strong ones, propeller / fan smears in cross-range, skin clutter, ground
    equipment beside the airframe, and leading-edge / fuselage flashes at the right
    aspect.  Tuples may carry a 6th element: extra slant delay in metres."""
    rng = _obj_rng(b, 4)
    g = _aircraft_shape(b)
    L, S, Ht = g["L"], g["S"], g["Ht"]
    hw = g["fus_w"] / 2
    front = max(0.0, -la)             # radar ahead of the nose
    rear = max(0.0, la)
    pts = [(0.5, 0.0, 0.5 * g["fus_h"], 3.0, 0), (0.33, 0.0, 0.0, 5.0, 1),          # nose, nose gear
           (0.27, 0.0, g["fus_h"], 2.0, 0),                                             # canopy frame
           (-0.42, g["fin_c"], Ht, 2.0, 0), (-0.38, g["fin_c"], g["tail_h"], 2.5, 0),   # fin tip / root
           (-0.44, g["tail_span"], g["tail_h"], 1.0, 0)]
    if g["fighter"]:
        gear_c = hw + 0.06 * S
        pts += [(-0.06, gear_c, 0.0, 7.0, 1), (0.03, hw, g["wing_h"], 3.0, 0),
                (0.20, 0.8 * hw, 0.5 * g["fus_h"], 1.0 + 12.0 * front * front, 0),      # inlets
                (-0.49, 0.5 * hw, 0.5 * g["fus_h"], 1.0 + 10.0 * rear * rear, 0),       # exhausts
                (-0.25, S / 2, g["wing_h"], 1.5, 0), (-0.10, 0.27 * S, 0.7 * g["wing_h"], 2.5, 0),
                (-0.16, 0.39 * S, 0.7 * g["wing_h"], 2.0, 0)]
        spinners = []
    else:
        gear_c = hw + 0.4
        pts += [(0.04, gear_c, 0.0, 9.0, 1), (0.10, hw, g["wing_h"], 4.0, 0),
                (0.06, S / 2, g["wing_h"], 1.5, 0),
                (0.19, 0.17 * S, 0.8 * g["wing_h"], 4.0 + 10.0 * front, 0),             # engines / props
                (0.16, 0.33 * S, 0.8 * g["wing_h"], 4.0 + 10.0 * front, 0),
                (-0.05, 0.17 * S, 0.8 * g["wing_h"], 2.0 + 4.0 * rear, 0),
                (-0.05, 0.33 * S, 0.8 * g["wing_h"], 2.0 + 4.0 * rear, 0)]
        spinners = [(0.19, 0.17 * S), (0.19, -0.17 * S), (0.16, 0.33 * S), (0.16, -0.33 * S)]
    a, c, z, r, gb = [], [], [], [], []
    for pa, pc, pz, prcs, pgb in pts:
        for sgn in ((1.0, -1.0) if pc > 1e-6 else (1.0,)):
            a.append(pa * L); c.append(sgn * pc); z.append(pz); r.append(prcs); gb.append(bool(pgb))
    a, c, z, gb = np.array(a), np.array(c), np.array(z), np.array(gb)
    a = a + rng.normal(0.0, 0.02 * L, a.size)          # no two airframes line up the same way
    c = c + rng.normal(0.0, 0.25, c.size)
    r = 0.25 * np.array(r) * np.exp(rng.normal(0.0, 1.4, len(r)))
    out = [(a, c, z, r, gb)]
    # satellites: every reflector is really a small group (struts, doors, pylons, probes)
    k = 3
    out.append((np.repeat(a, k) + rng.normal(0.0, 0.55, a.size * k), np.repeat(c, k) + rng.normal(0.0, 0.55, a.size * k),
                np.maximum(np.repeat(z, k) + rng.normal(0.0, 0.3, a.size * k), 0.0),
                np.repeat(r, k) * 0.10 * np.exp(rng.normal(0.0, 1.7, a.size * k)), np.repeat(gb, k)))
    # delayed multi-bounce echoes (airframe - ground - airframe): short ragged streaks down-range
    strong = np.nonzero(r > np.median(r))[0]
    ta, tc, tz, tr, tg, td = [], [], [], [], [], []
    step = max(cell, 0.3)
    for i in strong:
        nt = int(rng.integers(3, 9))
        dl = np.cumsum(rng.uniform(0.6, 1.5, nt)) * step
        ta.append(np.full(nt, a[i]) + rng.normal(0.0, 0.12, nt)); tc.append(np.full(nt, c[i]) + rng.normal(0.0, 0.12, nt))
        tz.append(np.full(nt, z[i])); tg.append(np.full(nt, gb[i]))
        tr.append(r[i] * 0.30 * np.exp(-dl / 1.8) * _lognorm(rng, nt, 1.2)); td.append(dl)
    if ta:
        out.append(tuple(np.concatenate(v) for v in (ta, tc, tz, tr, tg, td)))
    # propeller / fan modulation: smear in cross-range (object-frame cross-range axis = (-lc, la))
    for pa, pc in spinners:
        ns = int(rng.integers(6, 12))
        t = rng.normal(0.0, 2.2, ns)
        out.append((pa * L - lc * t, pc + la * t, np.full(ns, 0.8 * g["wing_h"]),
                    (0.3 + 1.2 * front) * np.exp(-np.abs(t) / 2.5) * _lognorm(rng, ns, 1.3), False))
    # fuselage: dense faint-to-bright returns, each smeared a little down-range
    nf = int(3.0 * L)
    fa = rng.uniform(-0.48, 0.5, nf) * L
    out.append((fa, rng.uniform(-1.0, 1.0, nf) * hw, np.full(nf, 0.8 * g["fus_h"]),
                0.035 * np.exp(rng.normal(0.0, 1.7, nf)), False, rng.exponential(0.7, nf)))
    for pa, pc in spinners:                            # nacelles
        nn_ = 10
        out.append((pa * L + rng.uniform(-2.5, 1.0, nn_), pc + rng.normal(0.0, 0.6, nn_), np.full(nn_, 0.8 * g["wing_h"]),
                    0.25 * np.exp(rng.normal(0.0, 1.4, nn_)), False, rng.exponential(1.0, nn_)))
    # skin clutter: panel edges, antennas, pylons, stores
    nc = 10 + int(L * S / 14.0)
    ca = rng.uniform(-0.5, 0.5, nc) * L
    cc = rng.uniform(-1.0, 1.0, nc) * np.where(rng.random(nc) < 0.5, hw, S / 2)
    hh = _aircraft_height(b, ca, cc, 0.5)
    keep = hh > 0
    out.append((ca[keep], cc[keep], hh[keep], 0.05 * np.exp(rng.normal(0.0, 1.8, int(keep.sum()))), False))
    # fuselage spine / panel lines
    t, sp = _edge_dots(rng, 0.9 * L, 0.5, 1.6)
    out.append((t, rng.uniform(-0.3, 0.3, t.size) * hw, np.full(t.size, g["fus_h"]),
                0.04 * sp * _lognorm(rng, t.size, 1.6), False))
    # ground equipment beside the airframe: chocks, carts, extinguishers, tow bars
    ne_ = int(rng.integers(2, 6))
    ea = rng.uniform(-0.45, 0.55, ne_) * L
    ec = rng.choice([-1.0, 1.0], ne_) * rng.uniform(hw + 1.0, 0.5 * S + 2.0, ne_)
    out.append((ea, ec, rng.uniform(0.2, 1.2, ne_), 0.3 * np.exp(rng.normal(0.0, 1.3, ne_)), True))
    # fuselage / ground double bounce: flashes when broadside
    t, sp = _edge_dots(rng, 0.8 * L, 0.6, 1.5)
    side = -1.0 if lc > 0 else 1.0
    fl = math.exp(-(math.asin(min(1.0, abs(la))) / math.radians(9.0)) ** 2)
    out.append((t - 0.05 * L, np.full(t.size, side * (hw + 0.2)) + rng.normal(0.0, 0.15, t.size), np.zeros(t.size),
                0.04 * sp * (45.0 * fl + 0.5) * _lognorm(rng, t.size, 1.5), True))
    # wing leading edges: flash when the look direction is square to the edge
    for sgn in (1.0, -1.0):
        ea = (g["tip_le"] - g["root_le"]) * L
        ec = sgn * S / 2
        el = math.hypot(ea, ec)
        na_, nc_ = ec / el, -ea / el                       # edge normal, pointing forward
        if na_ < 0:
            na_, nc_ = -na_, -nc_
        cosn = -(na_ * la + nc_ * lc)
        fl = math.exp(-(math.acos(min(1.0, abs(cosn))) / math.radians(6.0)) ** 2) if cosn > 0 else 0.0
        t, sp = _edge_dots(rng, el, 0.7, 2.2)
        f = (t + el / 2) / el
        out.append((g["root_le"] * L + ea * f, ec * f, np.full(t.size, g["wing_h"]),
                    0.008 * sp * (110.0 * fl + 0.4) * _lognorm(rng, t.size, 1.6), False))
    return out


def _vehicle_height(b, along, across):
    """Cab + body profile of a vehicle (so it is not a miniature building)."""
    L, h = float(b["length"]), float(b["height"])
    rng = _obj_rng(b, 10)
    cab, low = rng.uniform(0.22, 0.36), rng.uniform(0.55, 0.85)
    cab_high = rng.random() < 0.45
    is_cab = along > (0.5 - cab) * L
    return np.where(is_cab, h * (1.0 if cab_high else low), h * (low if cab_high else 1.0))


def _vehicle_points(b, la, lc, P):
    """A handful of lumpy returns: the corners nearest the radar, wheels along the
    radar-facing side, the cab / body step, top clutter; a flash when square-on."""
    rng = _obj_rng(b, 11)
    L, W, h = float(b["length"]), float(b.get("width", b["length"])), float(b["height"])
    out = []
    sa, sc = (-1.0 if la > 0 else 1.0), (-1.0 if lc > 0 else 1.0)       # signs of the radar-facing sides
    square = max(math.exp(-(math.acos(min(1.0, abs(la))) / math.radians(10.0)) ** 2),
                 math.exp(-(math.acos(min(1.0, abs(lc))) / math.radians(10.0)) ** 2))
    ca = np.array([sa, sa, -sa]) * (L / 2 + 0.1)
    cc = np.array([sc, -sc, sc]) * (W / 2 + 0.1)
    out.append((ca, cc, np.zeros(3), np.array([1.6, 0.6, 0.6]) * np.exp(rng.normal(0.0, 0.9, 3)), True))
    nw = 2 + int(L / 3.0)
    out.append((rng.uniform(-0.42, 0.42, nw) * L, np.full(nw, sc * (W / 2 + 0.1)), np.zeros(nw),
                (0.5 + 5.0 * square) * np.exp(rng.normal(0.0, 0.9, nw)), True))
    step = (0.5 - _obj_rng(b, 10).uniform(0.22, 0.36)) * L
    out.append((np.full(2, step), rng.uniform(-0.3, 0.3, 2) * W, np.full(2, 0.8 * h), 1.8 * np.exp(rng.normal(0.0, 0.9, 2)), False))
    nt = 3 + int(L * W / 5.0)
    out.append((rng.uniform(-0.48, 0.48, nt) * L, rng.uniform(-0.45, 0.45, nt) * W, np.full(nt, h + 0.1),
                0.4 * np.exp(rng.normal(0.0, 1.1, nt)), False))
    return out


def _line_points(b, la, lc, P):
    """Fence / wall / power line: dotted posts + mesh or wire flash, in the object frame."""
    rng = _obj_rng(b, 6)
    kind = b.get("kind")
    L = float(b["length"])
    h = float(b["height"])
    phi = math.acos(min(1.0, abs(lc)))                    # 0 = line square to the look direction
    out = []
    if kind == "powerline":
        sp_post = float(b.get("post_spacing", 45.0))
        tp = np.arange(-L / 2, L / 2 + 1e-6, sp_post)
        out.append((tp, np.zeros(tp.size), np.zeros(tp.size), 6.0 * np.exp(rng.normal(0, 0.6, tp.size)), True))
        out.append((tp, np.zeros(tp.size), np.full(tp.size, h), 2.0 * np.exp(rng.normal(0, 0.8, tp.size)), False))
        t = np.arange(-L / 2, L / 2, 1.0)
        fl = math.exp(-(phi / math.radians(1.5)) ** 2)
        sag = 1.0 - 0.12 * np.sin(np.pi * ((t + L / 2) % sp_post) / sp_post)
        out.append((t, np.zeros(t.size), h * sag, 0.15 * fl * _lognorm(rng, t.size, 0.8), False))
        return out
    if kind == "wall":
        cosphi = abs(lc)
        lobe = math.exp(-(phi / math.radians(P["dihedral_lobe_deg"])) ** 2) + P["dihedral_floor"] * cosphi * cosphi
        t, sp = _edge_dots(rng, L, 0.5, 1.6)
        out.append((t, np.zeros(t.size), np.zeros(t.size),
                    P["dihedral_gain"] * h * sp * lobe * _lognorm(rng, t.size, 1.0), True))
        t, sp = _edge_dots(rng, L, 0.6, 1.5)
        out.append((t, np.zeros(t.size), np.full(t.size, h), P["edge_rcs"] * sp * _lognorm(rng, t.size, 0.9), False))
        return out
    sp_post = float(b.get("post_spacing", 3.0))
    tp = np.arange(-L / 2, L / 2 + 1e-6, sp_post)
    out.append((tp, np.zeros(tp.size), np.zeros(tp.size), 1.2 * np.exp(rng.normal(0, 0.7, tp.size)), True))
    t = np.arange(-L / 2, L / 2, 0.5) + rng.uniform(0, 0.5)
    fl = 1.0 + 40.0 * math.exp(-(phi / math.radians(5.0)) ** 2)
    out.append((t, np.zeros(t.size), rng.uniform(0.2, h, t.size), 0.03 * fl * _lognorm(rng, t.size, 0.9), False))
    return out


# --------------------------------------------------------------------------- canopy

def _tree_phase(n, e, k):
    x = math.sin(n * 12.9898 + e * 78.233 + k * 37.719) * 43758.5453
    return (x - math.floor(x)) * 2.0 * math.pi


def _crown(top, bot, win, q, ht):
    """Merge an ellipsoidal crown (q = normalised radius^2 < 1) into the canopy fields."""
    s = np.sqrt(np.clip(1.0 - q, 0.0, 1.0))
    inside = q < 1.0
    nt = ht * (0.55 + 0.45 * s)
    nb = ht * (0.55 - 0.45 * s)
    t_sub, b_sub = top[win], bot[win]
    had = t_sub > 0
    b_sub[inside] = np.where(had, np.minimum(b_sub, nb), nb)[inside]
    t_sub[inside] = np.maximum(t_sub, nt)[inside]


def _canopy_tau(top, bot, queries, tan_row, d, max_steps=64):
    """Path length (m) through foliage of the ray from the radar to a point `z` above
    the ground at every sample, for each z field in `queries`.  March towards the
    radar: s samples nearer, the ray is s*d*tan(dep) higher.  [GPU: per-pixel loop]"""
    Ny, Nx = top.shape
    dec = 2 if Ny * Nx > 600_000 else 1
    T = top[::dec, ::dec]
    B = bot[::dec, ::dec]
    cols = np.nonzero(T.max(axis=0) > 0)[0]
    res = [np.zeros(top.shape, dtype=np.float32) for _ in queries]
    if cols.size == 0:
        return res
    T = np.ascontiguousarray(T[:, cols])
    B = np.ascontiguousarray(B[:, cols])
    tr = tan_row[::dec].astype(np.float32)
    dd = d * dec
    steps = int(math.ceil(float(T.max()) / (dd * float(tr.min())))) + 1
    stride = max(1, int(math.ceil(steps / max_steps)))
    path = (stride * dd * np.sqrt(1.0 + tr * tr))[:, None]
    for qi, z in enumerate(queries):
        Z = np.ascontiguousarray(z[::dec, ::dec][:, cols]).astype(np.float32)
        tau = np.zeros(T.shape, dtype=np.float32)
        for s in range(1, min(steps, T.shape[0] - 1) + 1, stride):
            zr = Z[s:] + (s * dd) * tr[s:, None]
            tau[s:] += (B[:-s] < zr) & (zr < T[:-s])
        tau *= path
        full = np.zeros(top[::dec, ::dec].shape, dtype=np.float32)
        full[:, cols] = tau
        if dec > 1:
            full = np.repeat(np.repeat(full, dec, axis=0), dec, axis=1)[:Ny, :Nx]
            if full.shape != (Ny, Nx):
                full = np.pad(full, ((0, Ny - full.shape[0]), (0, Nx - full.shape[1])), mode="edge")
        res[qi] = full
    return res


def _blur_low(a, block=8):
    """Cheap wide blur: block mean, [1 2 1] smoothing, bilinear upsample."""
    ny, nx = a.shape
    by, bx = max(1, ny // block), max(1, nx // block)
    low = a[:by * block, :bx * block].reshape(by, block, bx, block).mean(axis=(1, 3))
    low = _smooth3(_smooth3(low))
    fy = np.clip((np.arange(ny) + 0.5) / block - 0.5, 0, by - 1)
    fx = np.clip((np.arange(nx) + 0.5) / block - 0.5, 0, bx - 1)
    y0 = np.minimum(fy.astype(np.int64), max(by - 2, 0))
    x0 = np.minimum(fx.astype(np.int64), max(bx - 2, 0))
    y1 = np.minimum(y0 + 1, by - 1)
    x1 = np.minimum(x0 + 1, bx - 1)
    wy = (fy - y0).astype(np.float32)[:, None]
    wx = (fx - x0).astype(np.float32)[None, :]
    return ((1 - wy) * (1 - wx) * low[y0][:, x0] + (1 - wy) * wx * low[y0][:, x1]
            + wy * (1 - wx) * low[y1][:, x0] + wy * wx * low[y1][:, x1]).astype(np.float32)


# --------------------------------------------------------------------------- core

class _Ctx:
    """Working state handed from stage to stage (one plain struct in the C++ port)."""

    def local(self, n, e):
        """World (north, east) -> (ground-range offset, cross-range) about the grid centre."""
        dn, de = n - self.cn, e - self.ce
        return dn * self.rhat[0] + de * self.rhat[1], dn * self.uhat[0] + de * self.uhat[1]

    def index(self, yl, xl):
        i = min(max(int(round(yl / self.d + (self.Ny - 1) / 2.0)), 0), self.Ny - 1)
        j = min(max(int(round(xl / self.d + (self.Nx - 1) / 2.0)), 0), self.Nx - 1)
        return i, j

    def window(self, yc, xc, rad):
        d, Ny, Nx = self.d, self.Ny, self.Nx
        a0 = max(0, int(math.floor((yc - rad) / d + (Ny - 1) / 2.0)))
        a1 = min(Ny, int(math.ceil((yc + rad) / d + (Ny - 1) / 2.0)) + 1)
        b0 = max(0, int(math.floor((xc - rad) / d + (Nx - 1) / 2.0)))
        b1 = min(Nx, int(math.ceil((xc + rad) / d + (Nx - 1) / 2.0)) + 1)
        return a0, a1, b0, b1


def _new_ctx(params, seed, timings):
    S = _Ctx()
    S.P = dict(DEFAULTS)
    S.P.update(params or {})
    S.seed = int(seed)
    S.rng = np.random.default_rng(seed)
    S.tm = timings if timings is not None else {}
    S.tone = None
    S.pts = []                      # (y, x, z, rcs, ground_bounce, extra slant delay) arrays, local metres
    S.cn = S.ce = 0.0
    return S


def _tick(S, name, t0):
    S.tm[name] = S.tm.get(name, 0.0) + time.perf_counter() - t0
    return time.perf_counter()


def _finish_frame(S):
    """Reference height, depression and slant-bin constants (end of stage 1)."""
    if not S.valid.any():
        raise ValueError("the radar grid does not overlap the input")
    S.href = float(np.median(S.Hr[S.valid]))
    if S.alt - S.href <= 0:
        raise ValueError("radar must be above the terrain")
    if S.G0 + S.y[0] <= 0:
        raise ValueError("radar is inside the patch footprint")
    S.dep0 = math.atan2(S.alt - S.href, S.G0)
    S.tan_dep = math.tan(S.dep0)
    S.dr = S.d * math.cos(S.dep0)             # slant bin size (ground-projected ~ pixel)
    S.R0 = math.hypot(S.G0, S.alt - S.href)
    # per-pixel white fields (any per-pixel hash in the port)
    shape = (S.Ny, S.Nx)
    S.whiter = S.rng.random(shape, dtype=np.float32)
    S.white2r = S.rng.random(shape, dtype=np.float32)
    S.beadr = S.rng.standard_normal(shape, dtype=np.float32)
    S.bead2r = S.rng.standard_normal(shape, dtype=np.float32)


def stage1_frame_from_north_east(S, H, C, radar_pos, gsd, frame="patch", north_up=False, upsample=1):
    """DEV INPUT.  Rotate / resample a north-east height + class grid onto the radar grid
    (rows = ground range, row 0 nearest the radar; columns = cross-range).  The game
    delivers this grid directly (stage1_frame_from_scene).  [bilinear / nearest gather]"""
    H = np.asarray(H, dtype=np.float32)
    C = np.asarray(C, dtype=np.uint8)
    if H.shape != C.shape:
        raise ValueError("H and C must have the same shape")
    ss = max(1, int(upsample))
    d = float(gsd) / ss
    Nn, Ne = H.shape
    rn_, re_, alt = (float(v) for v in radar_pos)
    G0 = math.hypot(rn_, re_)
    if G0 < 1e-3:
        raise ValueError("radar must not be directly overhead")
    rhat = (-rn_ / G0, -re_ / G0)          # range axis (north, east), away from the radar
    uhat = (-rhat[1], rhat[0])             # cross-range axis, to the right of the look direction
    Sn, Se = Nn * float(gsd), Ne * float(gsd)
    if north_up or frame == "cover":
        Ny = int(math.ceil((Sn * abs(rhat[0]) + Se * abs(rhat[1])) / d - 1e-6))
        Nx = int(math.ceil((Sn * abs(uhat[0]) + Se * abs(uhat[1])) / d - 1e-6))
    elif frame == "fill":
        Ny = Nx = int(math.floor(min(Sn, Se) / (abs(rhat[0]) + abs(rhat[1])) / d + 1e-6))
    elif frame == "patch":
        Ny = Nx = max(Nn, Ne) * ss
    else:
        raise ValueError("frame must be 'patch', 'fill' or 'cover'")
    y = (np.arange(Ny) - (Ny - 1) / 2.0) * d
    x = (np.arange(Nx) - (Nx - 1) / 2.0) * d
    g_inv = 1.0 / float(gsd)
    fi = (y[:, None] * rhat[0] + x[None, :] * uhat[0]) * g_inv + (Nn - 1) / 2.0
    fj = (y[:, None] * rhat[1] + x[None, :] * uhat[1]) * g_inv + (Ne - 1) / 2.0
    valid = (fi >= -0.5) & (fi <= Nn - 0.5) & (fj >= -0.5) & (fj <= Ne - 0.5)
    fic = np.clip(fi, 0, Nn - 1)
    fjc = np.clip(fj, 0, Ne - 1)
    i0 = np.minimum(fic.astype(np.int32), Nn - 2) if Nn > 1 else np.zeros_like(fic, dtype=np.int32)
    j0 = np.minimum(fjc.astype(np.int32), Ne - 2) if Ne > 1 else np.zeros_like(fjc, dtype=np.int32)
    wi = (fic - i0).astype(np.float32)
    wj = (fjc - j0).astype(np.float32)
    S.Hr = ((1 - wi) * (1 - wj) * H[i0, j0] + (1 - wi) * wj * H[i0, j0 + 1]
            + wi * (1 - wj) * H[i0 + 1, j0] + wi * wj * H[i0 + 1, j0 + 1]).astype(np.float32)
    S.Cr = C[np.rint(fic).astype(np.int32), np.rint(fjc).astype(np.int32)]
    S.valid = valid
    S.d, S.Ny, S.Nx, S.y, S.x = d, Ny, Nx, y, x
    S.rhat, S.uhat, S.G0, S.alt = rhat, uhat, G0, alt
    S.north_east = (Nn, Ne, ss)
    _finish_frame(S)


def stage1_frame_from_scene(S, height, intensity, cls, gsd, ground_range, radar_alt,
                            range_axis=(1.0, 0.0), cross_axis=(0.0, 1.0), centre=(0.0, 0.0)):
    """GAME INPUT.  Adopt the look-aligned grids as they are: sample (row, col) is
    `gsd` apart, row 0 nearest the radar, column 0 leftmost; `ground_range` = radar ->
    grid centre along the range axis.  `intensity` (range-compensated game value) only
    modulates the tone of natural ground / pavement:
    tone = tone_gain * ln(clamp(intensity / nominal[class], 1/4, 4)), 3x3 smoothed.
    Pavement that is clearly brighter than asphalt is treated as concrete.  [per pixel]"""
    Hr = np.array(height, dtype=np.float32)
    n = int(round(math.sqrt(Hr.size)))
    S.Hr = Hr.reshape(n, n)
    S.Cr = np.array(cls, dtype=np.uint8).reshape(n, n)
    if S.Cr.max() > METAL:
        raise ValueError("game class grid must hold classes 0..6")
    S.valid = np.ones((n, n), dtype=bool)
    S.d, S.Ny, S.Nx = float(gsd), n, n
    S.y = (np.arange(n) - (n - 1) / 2.0) * S.d
    S.x = S.y.copy()
    S.rhat, S.uhat = tuple(float(v) for v in range_axis), tuple(float(v) for v in cross_axis)
    S.cn, S.ce = float(centre[0]), float(centre[1])
    S.G0, S.alt = float(ground_range), float(radar_alt)
    S.north_east = None
    if intensity is not None:
        raw = np.asarray(intensity, dtype=np.float32).reshape(n, n)
        nominal = GAME_NOMINAL[S.Cr]
        ok = (raw > 0) & (nominal > 0) & (S.Cr <= DESERT)
        ratio = np.where(ok, raw / np.where(nominal > 0, nominal, 1.0), 1.0).astype(np.float32)
        concrete = (S.Cr == PAVED) & (_smooth3(ratio) > S.P["concrete_ratio"])
        tone = S.P["tone_gain"] * np.log(np.clip(ratio, 0.25, 4.0))
        tone[concrete] = 0.0
        S.tone = _smooth3(tone).astype(np.float32)
        S.Cr[concrete] = CONCRETE
    _finish_frame(S)


def lift_painted_objects(S, boxes):
    """GAME INPUT helper.  The scene assembler paints every object box into the height
    and class grids (flat top, class 5 / 6).  The procedural objects of stage 2 need the
    ground below, so each footprint is reset to the lowest height / most common ground
    class of a ring around it, and that height becomes the object's base.
    [per object, small window]"""
    d = S.d
    for b in boxes:
        if b.get("kind") in _LINE_KINDS or b.get("kind") == "light":
            continue
        L = float(b.get("paint_length", b["length"]))
        W = float(b.get("paint_width", b.get("width", b["length"])))
        yaw = math.radians(b.get("yaw_deg", 0.0))
        cs, sn = math.cos(yaw), math.sin(yaw)
        la, lc = cs * S.rhat[0] + sn * S.rhat[1], -sn * S.rhat[0] + cs * S.rhat[1]
        yc, xc = S.local(b["n"], b["e"])
        a0, a1, b0, b1 = S.window(yc, xc, 0.5 * math.hypot(L, W) + 6 * d + 1.0)
        if a0 >= a1 or b0 >= b1:
            continue
        dy = (S.y[a0:a1] - yc)[:, None]
        dx = (S.x[b0:b1] - xc)[None, :]
        along = np.abs(dy * la + dx * (cs * S.uhat[0] + sn * S.uhat[1]))
        across = np.abs(dy * lc + dx * (-sn * S.uhat[0] + cs * S.uhat[1]))
        inside = (along <= L / 2 + 1.5 * d) & (across <= W / 2 + 1.5 * d)
        ring = ~inside & (along <= L / 2 + 5 * d + 1.0) & (across <= W / 2 + 5 * d + 1.0)
        sub_h, sub_c = S.Hr[a0:a1, b0:b1], S.Cr[a0:a1, b0:b1]
        ring &= (sub_c != ROOF) & (sub_c != METAL)
        if not ring.any() or not inside.any():
            continue
        base = float(sub_h[ring].min())
        ground = int(np.bincount(sub_c[ring], minlength=9).argmax())
        painted = inside & ((sub_c == ROOF) | (sub_c == METAL))
        sub_h[painted] = np.minimum(sub_h[painted], base)
        sub_c[painted] = ground
        if S.tone is not None:
            S.tone[a0:a1, b0:b1][painted] = 0.0
        b["base"] = base


def _dilate(mask, k):
    """Square dilation by k pixels (two running-sum passes)."""
    for axis in (0, 1):
        pad = [(k, k + 1) if a == axis else (0, 0) for a in (0, 1)]
        cs_ = np.cumsum(np.pad(mask, pad).astype(np.int32), axis=axis)
        n_ax = mask.shape[axis]
        mask = (np.take(cs_, np.arange(2 * k + 1, 2 * k + 1 + n_ax), axis=axis)
                - np.take(cs_, np.arange(0, n_ax), axis=axis)) > 0
    return mask


def stage2a_pavement_details(S):
    """Derive what a plain class grid does not carry (all optional, params):
    graded shoulder strip beside pavement (`auto_shoulder_m`), edge lights as weak
    point returns every `auto_light_spacing_m` along pavement edges, and the paving
    direction (structure tensor of the pavement outline) when
    `pavement_heading_deg` is None.  [per pixel + two 1-D running sums]"""
    P, d = S.P, S.d
    paved = _IS_PAVED[S.Cr]
    S.pave_dir = None
    if not paved.any():
        return
    need_dir = P["pavement_heading_deg"] is None
    if need_dir or P["auto_light_spacing_m"] > 0:
        m = _smooth3(_smooth3(paved.astype(np.float32)))
        gy, gx = np.gradient(m)
        pp = np.pad(paved, 1, mode="edge")
        rim = paved & ~(pp[:-2, 1:-1] & pp[2:, 1:-1] & pp[1:-1, :-2] & pp[1:-1, 2:])
        if need_dir and rim.any():
            # dominant edge direction: tangent t = (-gx, gy) in (row, col); doubled-angle mean
            ty, tx = -gx[rim], gy[rim]
            ang = 0.5 * math.atan2(float(np.sum(2.0 * ty * tx)), float(np.sum(ty * ty - tx * tx)))
            S.pave_dir = (math.cos(ang), math.sin(ang))          # unit vector (row, col)
        L = float(P["auto_light_spacing_m"])
        if L > 0 and rim.any():
            iy, ix = np.nonzero(rim)
            ty, tx = -gx[iy, ix], gy[iy, ix]
            tn_ = ty * S.rhat[0] + tx * S.uhat[0]                 # tangent in world axes
            te_ = ty * S.rhat[1] + tx * S.uhat[1]
            wn = S.cn + S.y[iy] * S.rhat[0] + S.x[ix] * S.uhat[0]
            we = S.ce + S.y[iy] * S.rhat[1] + S.x[ix] * S.uhat[1]
            use_n = np.abs(tn_) >= np.abs(te_)
            q = np.where(use_n, wn, we)
            norm = np.hypot(tn_, te_) + 1e-9
            step = d * np.maximum(np.abs(tn_), np.abs(te_)) / norm   # advance of q per rim pixel
            hit = (q / L - np.floor(q / L)) * L < step
            iy, ix = iy[hit], ix[hit]
            if iy.size:
                rcs = P["light_rcs"] * (0.5 + _hash01(iy, ix, 3))
                S.pts.append((S.y[iy], S.x[ix], S.Hr[iy, ix].astype(np.float64) + 0.4, rcs,
                              np.ones(iy.size, dtype=bool), np.zeros(iy.size)))
    k = int(round(P["auto_shoulder_m"] / d)) if P["auto_shoulder_m"] > 0 else 0
    if P["auto_shoulder_m"] > 0:
        k = max(k, 1)
        near = _dilate(paved, k) & ~paved & (_IS_NATURAL[S.Cr]) & (S.Cr != FOREST)
        S.Cr[near] = GRAVEL


def stage2_objects(S, boxes, movers):
    """Burn solid objects into the radar grid (walls snapped to their exact ground
    range) and collect their procedural point scatterers.  [per object, small windows]"""
    P, d, Ny, Nx, y, x, rhat, uhat = S.P, S.d, S.Ny, S.Nx, S.y, S.x, S.rhat, S.uhat
    Hr, Cr = S.Hr, S.Cr
    S.Cr0 = Cr.copy()                       # surface classes under the objects
    off = np.zeros((Ny, Nx), dtype=np.float32)
    boxed = np.zeros((Ny, Nx), dtype=bool)
    mov_r = np.zeros((Ny, Nx), dtype=bool) if movers else None
    S.atten = None

    def ground_h(n, e):
        return float(Hr[S.index(*S.local(n, e))])

    def add_points(b, base, cs, sn, plist):
        for item in plist:
            a, c, z, r, gb = item[:5]
            a = np.asarray(a, dtype=np.float64)
            c = np.asarray(c, dtype=np.float64)
            yl, xl = S.local(b["n"] + a * cs - c * sn, b["e"] + a * sn + c * cs)
            delay = np.asarray(item[5], dtype=np.float64) if len(item) > 5 else np.zeros(a.shape)
            S.pts.append((yl, xl, base + np.asarray(z, dtype=np.float64), np.asarray(r, dtype=np.float64),
                          np.broadcast_to(np.asarray(gb, dtype=bool), a.shape), delay))

    def burn(b, base, cs, sn, la, lc, kind, is_mover=False):
        L = max(float(b["length"]), 1.5 * d)
        W = max(float(b.get("width", b["length"])), 1.5 * d)
        yc, xc = S.local(b["n"], b["e"])
        a0, a1, b0, b1 = S.window(yc, xc, 0.5 * math.hypot(L, W) + 2 * d)
        if a0 >= a1 or b0 >= b1:
            return
        dy = (y[a0:a1] - yc)[:, None]
        dx = (x[b0:b1] - xc)[None, :]
        ax_ = cs * uhat[0] + sn * uhat[1]
        cx_ = -sn * uhat[0] + cs * uhat[1]
        along = dy * la + dx * ax_
        across = dy * lc + dx * cx_
        t_in = t_out = None
        if kind == "tank":
            R = L / 2.0
            rr2 = dy * dy + dx * dx
            inside = rr2 <= R * R
            top = np.where(rr2 <= (R - 0.5) ** 2, _tank_roof(b), float(b["height"]))
            half = np.sqrt(np.maximum(R * R - dx * dx, 0.0))
            t_in, t_out = dy + half, half - dy
            cls = ROOF
        elif kind == "aircraft":
            # slightly warped outline: the shadow of a real airframe is never a clean drawing
            ph = _obj_rng(b, 8).uniform(0.0, 2.0 * math.pi, 4)
            wa = along + 0.30 * np.sin(across * 1.9 + ph[0]) + 0.18 * np.sin(along * 3.1 + ph[1])
            wc = across + 0.30 * np.sin(along * 1.7 + ph[2]) + 0.18 * np.sin(across * 2.9 + ph[3])
            top = _aircraft_height(b, wa, wc, 1.5 * d)
            inside = top > 0
            cls = _AIRFRAME
        elif kind == "vehicle" and min(L, W) >= 3.0 * d:
            inside = (np.abs(along) <= L / 2) & (np.abs(across) <= W / 2)
            top = _vehicle_height(b, along, across)
            cls = METAL
        else:
            inside = (np.abs(along) <= L / 2) & (np.abs(across) <= W / 2)
            top = _roof_z(dict(b, width=W), across)
            if min(L, W) >= 3.0 * d:
                sa, sc = (1.0 if la >= 0 else -1.0), (1.0 if lc >= 0 else -1.0)
                ia, ic_ = 1.0 / max(abs(la), 1e-6), 1.0 / max(abs(lc), 1e-6)
                t_in = np.minimum((along * sa + L / 2) * ia, (across * sc + W / 2) * ic_)
                t_out = np.minimum((L / 2 - along * sa) * ia, (W / 2 - across * sc) * ic_)
            if b.get("cls") is not None:
                cls = int(b["cls"])
            elif kind in ("building", "tower", "shelter"):
                cls = _ROOF_ROUGH if _roof_material(b) == "rough" else ROOF
            else:
                cls = METAL
        if not inside.any():
            return
        sub_h = Hr[a0:a1, b0:b1]
        new = ((sub_h if b.get("follow_terrain") else base) + top).astype(np.float32)
        upd = inside & (new > sub_h + 0.05)
        if t_in is not None:
            sub_off = off[a0:a1, b0:b1]
            chord = (t_in + t_out) >= 2.0 * d
            ent = upd & (t_in < d) & (t_in >= 0) & chord
            ent[1:] &= ~inside[:-1]
            ent[0] = False
            ext = upd & (t_out < d) & (t_out >= 0) & chord & ~ent
            ext[:-1] &= ~inside[1:]
            ext[-1] = False
            sub_off[ent] = -t_in[ent]
            sub_off[:-1][ent[1:]] = (d - t_in[1:] - 0.03 * d)[ent[1:]]
            sub_off[ext] = t_out[ext]
            sub_off[1:][ext[:-1]] = (-(d - t_out[:-1]) + 0.03 * d)[ext[:-1]]
        sub_h[upd] = new[upd]
        Cr[a0:a1, b0:b1][upd] = cls
        boxed[a0:a1, b0:b1] |= upd
        if is_mover:
            mov_r[a0:a1, b0:b1] |= inside

    def shadow_strip(b, base, cs, sn, opacity):
        hl = float(b["length"]) / 2.0
        (y0, x0), (y1, x1) = [S.local(b["n"] + s * hl * cs, b["e"] + s * hl * sn) for s in (-1.0, 1.0)]
        if abs(x1 - x0) < d:
            return
        ls = float(b["height"]) / S.tan_dep
        ia0 = max(0, int(math.floor(min(y0, y1) / d + (Ny - 1) / 2.0)) - 1)
        ia1 = min(Ny, int(math.ceil((max(y0, y1) + ls) / d + (Ny - 1) / 2.0)) + 2)
        ib0 = max(0, int(math.floor(min(x0, x1) / d + (Nx - 1) / 2.0)) - 1)
        ib1 = min(Nx, int(math.ceil(max(x0, x1) / d + (Nx - 1) / 2.0)) + 2)
        if ia0 >= ia1 or ib0 >= ib1:
            return
        if S.atten is None:
            S.atten = np.ones((Ny, Nx), dtype=np.float32)
        u = (x[ib0:ib1] - x0) / (x1 - x0)
        s = y[ia0:ia1, None] - (y0 + u * (y1 - y0))[None, :]
        cov = (np.clip(s / d + 0.5, 0, 1) * np.clip((ls - s) / d + 0.5, 0, 1)
               * (np.clip(u * abs(x1 - x0) / d + 0.5, 0, 1) * np.clip((1 - u) * abs(x1 - x0) / d + 0.5, 0, 1))[None, :])
        S.atten[ia0:ia1, ib0:ib1] *= (1.0 - opacity * cov).astype(np.float32)

    for b in boxes or ():
        kind = b.get("kind", "building")
        yaw = math.radians(b.get("yaw_deg", 0.0))
        cs, sn = math.cos(yaw), math.sin(yaw)
        la = cs * rhat[0] + sn * rhat[1]           # look direction in the object frame
        lc = -sn * rhat[0] + cs * rhat[1]
        base = b.get("base")
        base = ground_h(b["n"], b["e"]) if base is None else float(base)
        if kind == "light":
            add_points(b, base, cs, sn, [(np.zeros(1), np.zeros(1), np.full(1, 0.4),
                                          P["light_rcs"] * (0.5 + _hash01(np.array([int(b["n"] * 8)]), np.array([int(b["e"] * 8)]), 3)),
                                          True)])
            continue
        if kind in _LINE_KINDS:
            add_points(b, base, cs, sn, _line_points(b, la, lc, P))
            opacity = b.get("opacity", {"wall": 1.0, "fence": 0.45, "powerline": 0.0}[kind])
            if opacity > 0:
                shadow_strip(b, base, cs, sn, opacity)
            continue
        if kind == "metal" and max(float(b["length"]), float(b.get("width", b["length"]))) < 1.5:
            add_points(b, base, cs, sn, [(np.zeros(1), np.zeros(1), np.full(1, float(b["height"])), np.full(1, 0.6), True)])
            continue
        burn(b, base, cs, sn, la, lc, kind)
        if kind == "tank":
            add_points(b, base, cs, sn, _tank_points(b, la, lc, P))
        elif kind == "aircraft":
            add_points(b, base, cs, sn, _aircraft_points(b, la, lc, P, max(d, 0.3)))
        elif kind == "vehicle":
            add_points(b, base, cs, sn, _vehicle_points(b, la, lc, P))
        else:
            add_points(b, base, cs, sn, _box_points(b, la, lc, S.tan_dep, P, metal=kind not in ("building", "tower", "shelter")))
    S.mover_boxes = []
    for m in movers or ():
        yaw = m.get("yaw_deg")
        if yaw is None:
            yaw = math.degrees(math.atan2(m.get("ve", 0.0), m.get("vn", 0.0)))
        mb = dict(n=m["n"], e=m["e"], length=m.get("length", 6.0), width=m.get("width", 2.5),
                  height=m.get("height", 2.5), yaw_deg=yaw, kind="vehicle")
        cs, sn = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        base = m.get("base")
        mb["base"] = ground_h(m["n"], m["e"]) if base is None else float(base)
        burn(mb, mb["base"], cs, sn, cs * rhat[0] + sn * rhat[1], -sn * rhat[0] + cs * rhat[1],
             "mover", is_mover=True)
        S.mover_boxes.append(mb)
    S.off, S.boxed, S.mov_r = off, boxed, mov_r


def stage3_canopy(S, trees):
    """Tree crowns as a volume layer (crown top / bottom fields): generated per ground
    cell from class 3 when params['forest_height'] > 0, plus optional explicit trees
    (dev input).  A short march towards the radar gives the foliage path length for the
    ground (soft, ragged, partly transparent shadow) and for the crown scatterers
    (bright on the radar side).  [per pixel march, <= 64 steps; parallel]"""
    P, d, Ny, Nx, y, x, rhat, uhat = S.P, S.d, S.Ny, S.Nx, S.y, S.x, S.rhat, S.uhat
    Cr = S.Cr
    S.tab = SIGMA_TABLE
    S.ctop = S.cbot = S.Tg = S.Tc = S.zc = None
    ctop = cbot = None
    forest = (Cr == FOREST) if P["forest_height"] > 0 else None
    if (forest is not None and forest.any()) or trees:
        ctop = np.zeros((Ny, Nx), dtype=np.float32)
        cbot = np.zeros((Ny, Nx), dtype=np.float32)
    if forest is not None and forest.any():
        S.tab = SIGMA_TABLE.copy()
        S.tab[FOREST] = (0.07, 1.2, 0.0, 1.0)             # forest floor (litter, undergrowth)
        cell = float(P["forest_cell_m"])
        near = _dilate(forest, int(math.ceil(cell / d)))  # crowns overhang by up to one spacing
        iy, ix = np.nonzero(near)
        pn_ = S.cn + y[iy] * rhat[0] + x[ix] * uhat[0]    # world metres: the trees are ground-fixed
        pe_ = S.ce + y[iy] * rhat[1] + x[ix] * uhat[1]
        ci = np.floor(pn_ / cell).astype(np.int64)
        cj = np.floor(pe_ / cell).astype(np.int64)
        t1 = np.zeros(iy.size, dtype=np.float32)
        b1 = np.zeros(iy.size, dtype=np.float32)
        for da in (-1, 0, 1):
            for db in (-1, 0, 1):
                ki, kj = ci + da, cj + db
                tn_ = (ki + 0.15 + 0.7 * _hash01(ki, kj, 1)) * cell
                te_ = (kj + 0.15 + 0.7 * _hash01(ki, kj, 2)) * cell
                rad = cell * (0.50 + 0.40 * _hash01(ki, kj, 3))
                ht = P["forest_height"] * (0.65 + 0.6 * _hash01(ki, kj, 4))
                yl = (tn_ - S.cn) * rhat[0] + (te_ - S.ce) * rhat[1]
                xl = (tn_ - S.cn) * uhat[0] + (te_ - S.ce) * uhat[1]
                gi = np.clip(np.rint(yl / d + (Ny - 1) / 2.0), 0, Ny - 1).astype(np.int64)
                gj = np.clip(np.rint(xl / d + (Nx - 1) / 2.0), 0, Nx - 1).astype(np.int64)
                dn_, de_ = pn_ - tn_, pe_ - te_
                ang = np.arctan2(de_, dn_)
                ph = 6.2832 * _hash01(ki, kj, 6)
                rad = rad * (1.0 + 0.18 * np.cos(2 * ang + ph) + 0.12 * np.cos(3 * ang + 2.3 * ph) + 0.08 * np.cos(5 * ang + 4.1 * ph))
                q = (dn_ * dn_ + de_ * de_) / (rad * rad)
                ins = (q < 1.0) & forest[gi, gj] & (_hash01(ki, kj, 5) < P["forest_density"])
                s = np.sqrt(np.clip(1.0 - q, 0.0, 1.0))
                nt = (ht * (0.55 + 0.45 * s)).astype(np.float32)
                nb_ = (ht * (0.55 - 0.45 * s)).astype(np.float32)
                b1 = np.where(ins, np.where(t1 > 0, np.minimum(b1, nb_), nb_), b1)
                t1 = np.where(ins, np.maximum(t1, nt), t1)
        ctop[iy, ix] = t1
        cbot[iy, ix] = b1
    look_az = math.atan2(rhat[1], rhat[0])
    for t in trees or ():
        if isinstance(t, dict):
            tn, te, th, trad = t["n"], t["e"], t["height"], t["radius"]
        else:
            tn, te, th, trad = t
        yc, xc = S.local(tn, te)
        a0, a1, b0, b1_ = S.window(yc, xc, 1.4 * trad + d)
        if a0 >= a1 or b0 >= b1_:
            continue
        dy = (y[a0:a1] - yc)[:, None]
        dx = (x[b0:b1_] - xc)[None, :]
        ang = np.arctan2(dx, dy) + look_az              # world bearing: outline is ground-fixed
        rth = trad * (1.0 + 0.16 * np.cos(2 * ang + _tree_phase(tn, te, 1)) + 0.12 * np.cos(3 * ang + _tree_phase(tn, te, 2))
                      + 0.09 * np.cos(5 * ang + _tree_phase(tn, te, 3)))
        _crown(ctop, cbot, (slice(a0, a1), slice(b0, b1_)), (dy * dy + dx * dx) / (rth * rth), th)
    if ctop is None:
        return
    canopy = (ctop > 0) & ~S.boxed
    ctop *= canopy
    cbot *= canopy
    bump = 1.0 + 0.30 * (S.whiter - 0.5)                # leafy, uneven crown surface
    thick = (ctop - cbot) * bump
    ctop = cbot + thick
    S.zc = (cbot + thick * (0.5 + 0.5 * S.white2r)).astype(np.float32)   # crown scatterer height
    tau_g, tau_c = _canopy_tau(ctop, cbot, [np.zeros((Ny, Nx), np.float32), S.zc],
                               (S.alt - S.href) / (S.G0 + y), d)
    gaps = np.exp(0.5 * S.beadr)                        # foliage density varies: ragged edges
    S.Tg = np.maximum(np.exp(-P["canopy_kappa"] * tau_g * gaps), P["canopy_floor"]).astype(np.float32)
    S.Tc = np.exp(-P["canopy_self_kappa"] * tau_c * gaps).astype(np.float32)
    S.ctop, S.cbot = ctop, cbot


def stage4_shadow(S):
    """Radar shadow: prefix max of the elevation tangent along each range line (solid
    surfaces only).  [per-line SEQUENTIAL scan; lines independent]"""
    S.G = (S.G0 + S.y)[:, None] + S.off.astype(np.float64)     # per-sample ground range (snapped walls)
    S.dz = S.alt - S.Hr.astype(np.float64)
    tan_el = -S.dz / S.G
    S.M = np.maximum.accumulate(tan_el, axis=0)
    S.lit = tan_el >= S.M - 1e-9


def _ground_texture(S, cls):
    """ln of the ground-fixed clutter texture per facet: value-noise octaves (fine +
    large tonal patches), mowing / paving streaks, pavement lanes and slab joints,
    game tone, dev-only track polylines.  [per pixel; value noise = hashed lattice +
    smoothstep interpolation, evaluated on a decimated grid for the long octaves]"""
    P, d, Ny, Nx, y, x, rhat, uhat = S.P, S.d, S.Ny, S.Nx, S.y, S.x, S.rhat, S.uhat
    Cr, Cr0 = S.Cr, S.Cr0
    present = np.unique(Cr)
    logtex = np.zeros((Ny - 1, Nx), dtype=np.float32)
    if np.any(TEXTURE_STRENGTH[present] > 0):
        logtex += TEXTURE_STRENGTH[cls] * _fractal(S, 2.0, 48.0, 1.7, 1)[1:]
    if np.any(TEXTURE_LARGE[present] > 0):
        logtex += TEXTURE_LARGE[cls] * _fractal(S, 96.0, 1536.0, 2.6, 2)[1:]
    if S.pave_dir is not None:
        pr, pc = S.pave_dir
    else:
        hd = math.radians(P["pavement_heading_deg"] or 0.0)
        pr = rhat[0] * math.cos(hd) + rhat[1] * math.sin(hd)
        pc = uhat[0] * math.cos(hd) + uhat[1] * math.sin(hd)
    if np.any(TEXTURE_STREAK[present] > 0):
        # streaks along the paving / mowing direction: 1-D noise across it
        vv = (y[1:, None] * -pc + x[None, :] * pr).astype(np.float32)
        srng = np.random.default_rng([S.seed, 77])
        half = 0.75 * (Ny + Nx) * d + 4.0
        ns_ = int(2 * half / 0.5) + 8
        line = srng.standard_normal(ns_ + 8)
        line = 0.6 * np.convolve(line, np.ones(3) / 3.0, mode="same") * 1.7 + 0.8 * np.convolve(line[::-1], np.ones(9) / 9.0, mode="same") * 3.0
        logtex += TEXTURE_STREAK[cls] * line[np.clip(((vv + half) * 2.0).astype(np.int32), 0, ns_)].astype(np.float32)
    edge = None
    paved0 = _IS_PAVED[Cr0]
    if paved0.any():
        # paving lanes / tar seams (asphalt) and slabs + joints (concrete)
        iy, ix = np.nonzero(paved0 & _IS_PAVED[Cr])
        u = y[iy] * pr + x[ix] * pc
        v = -y[iy] * pc + x[ix] * pr
        conc = Cr[iy, ix] == CONCRETE
        cu = np.where(conc, P["slab_m"], 45.0)
        cv = np.where(conc, P["slab_m"], P["lane_m"])
        ku, kv = np.floor(u / cu), np.floor(v / cv)
        tone = np.where(conc, 0.50, 0.36) * (_hash01(ku, kv, 11) - 0.5) + 0.30 * (_hash01(np.zeros_like(kv), kv, 12) - 0.5)
        jw = max(0.12, 0.35 * d)                          # joint half width (sub-pixel -> scaled down)
        ja = min(1.0, 0.12 / jw) * 0.55
        fu, fv = u - ku * cu, v - kv * cv
        joint = (np.minimum(fv, cv - fv) < jw) | (conc & (np.minimum(fu, cu - fu) < jw))
        pav = np.zeros((Ny, Nx), dtype=np.float32)
        pav[iy, ix] = (tone + ja * joint) * min(1.0, 1.2 / d)   # lanes fade when a pixel spans several
        pp = np.pad(paved0, 1, mode="edge")
        edge = paved0 & ~(pp[:-2, 1:-1] & pp[2:, 1:-1] & pp[1:-1, :-2] & pp[1:-1, 2:]) & _IS_PAVED[Cr]
        logtex += pav[1:]
    if S.tone is not None:
        logtex += S.tone[1:]
    if S.tracks:
        dist = np.full((Ny, Nx), 1e6, dtype=np.float32)
        for tr in S.tracks:
            pts = [S.local(n, e) for n, e in tr["points"]]
            wdt = float(tr.get("width", 2.2))
            for (ya, xa), (yb, xb) in zip(pts[:-1], pts[1:]):
                a0, a1, b0, b1_ = S.window(0.5 * (ya + yb), 0.5 * (xa + xb), 0.5 * math.hypot(yb - ya, xb - xa) + wdt + 3.0)
                if a0 >= a1 or b0 >= b1_:
                    continue
                yy = y[a0:a1, None]
                xx = x[None, b0:b1_]
                vy, vx = yb - ya, xb - xa
                tpar = np.clip(((yy - ya) * vy + (xx - xa) * vx) / max(vy * vy + vx * vx, 1e-9), 0.0, 1.0)
                dd_ = np.hypot(yy - (ya + tpar * vy), xx - (xa + tpar * vx)).astype(np.float32)
                sub = dist[a0:a1, b0:b1_]
                np.minimum(sub, dd_ - wdt / 2.0, out=sub)
        st = float(np.mean([t.get("strength", 0.5) for t in S.tracks]))
        # compacted, smoother wheel band (darker) with a brighter berm / disturbed strip beside it
        trk = (-st * np.clip(0.5 - dist / max(1.0, 2.0 * d), 0.0, 1.0)
               + 0.6 * st * np.exp(-((dist - 0.8) / max(0.8, d)) ** 2)).astype(np.float32)
        logtex += trk[1:] * _IS_NATURAL[cls]
    return logtex, edge


def stage5_facets(S):
    """Backscattered power of every facet (segment between consecutive range samples):
    sigma0(class, local incidence) * area * lit * texture * canopy transmission.
    [parallel per pixel]"""
    P, d, Ny, Nx = S.P, S.d, S.Ny, S.Nx
    Hr, Cr, G, dz, lit, valid = S.Hr, S.Cr, S.G, S.dz, S.lit, S.valid
    tab = S.tab
    r = np.sqrt(G * G + dz * dz)
    S.rmin = float(r.min()) - 2.0 * S.dr - (float(S.ctop.max()) if S.ctop is not None else 0.0)
    S.nb = int(math.ceil((float(r.max()) - S.rmin) / S.dr)) + 4
    hs = _smooth3(Hr)
    gu_s = np.gradient(hs, d, axis=1)
    gv_s = np.gradient(hs, d, axis=0)
    gu_raw = np.gradient(Hr, d, axis=1)
    del hs
    dh = (Hr[1:] - Hr[:-1]).astype(np.float64)
    dg = np.maximum(G[1:] - G[:-1], 0.01 * d)
    hv = dh / dg
    gus = 0.5 * (np.abs(gu_s[1:]) + np.abs(gu_s[:-1]))
    gvs = 0.5 * (gv_s[1:] + gv_s[:-1])
    del gu_s, gv_s
    steep = np.abs(hv) > 1.5
    tanphi = np.clip(gus / np.maximum(np.abs(gvs), 1e-3), 0.0, 4.0)
    hu = np.where(steep, hv * tanphi, np.clip(0.5 * (gu_raw[1:] + gu_raw[:-1]), -8.0, 8.0))
    del gu_raw, tanphi
    norm = np.sqrt(1.0 + hu * hu + hv * hv)
    del hu
    rmid = 0.5 * (r[1:] + r[:-1])
    gmid = 0.5 * (G[1:] + G[:-1])
    cosd = gmid / rmid
    sind = 0.5 * (dz[1:] + dz[:-1]) / rmid
    cosi = np.clip((hv * cosd + sind) / norm, 0.0, 1.0)
    del gmid, rmid, sind
    cls = np.where(dh > 0, Cr[1:], Cr[:-1]).astype(np.int64)
    cls_s = np.where(steep & _IS_STRUCT[cls], _WALL, cls)
    theta = np.degrees(np.arccos(cosi))
    sig = tab[cls_s, 0] * np.power(cosi, tab[cls_s, 1]) + tab[cls_s, 2] * np.exp(-(theta / tab[cls_s, 3]) ** 2)
    del theta, cls_s
    logtex, edge = _ground_texture(S, cls)
    if edge is not None:                                  # thin rough lip along pavement edges
        sig += (edge[1:] | edge[:-1]) * (P["pavement_edge"] * min(1.0, 0.6 / d)) * np.exp(1.2 * S.beadr[1:] - 0.7)
    sig *= np.exp(logtex)
    del logtex
    seg_ok = valid[1:] & valid[:-1]
    power = sig * (d * dg) * norm * (0.5 * (lit[1:].astype(np.float32) + lit[:-1])) * seg_ok * (cosi > 0)
    if S.mov_r is not None:
        power *= ~(S.mov_r[1:] | S.mov_r[:-1])
    if S.Tg is not None:
        power *= 0.5 * (S.Tg[1:] + S.Tg[:-1])
    if S.atten is not None:
        power *= np.minimum(S.atten[1:], S.atten[:-1])
    S.r, S.power, S.dh, S.hv, S.gus, S.gvs, S.cosd, S.seg_ok = r, power, dh, hv, gus, gvs, cosd, seg_ok


def _splat(S, target, pos, colf, w):
    """Bilinear scatter-add of weights w at (slant bin pos, column colf)."""
    nb, Nx = S.nb, S.Nx
    size = (nb + 2) * Nx
    k = np.floor(pos).astype(np.int64)
    f = pos - k
    c = np.floor(colf).astype(np.int64)
    g_ = colf - c
    ok = (k >= 0) & (k < nb) & (c >= 0) & (c < Nx - 1)
    k, f, c, g_, w = k[ok], f[ok], c[ok], g_[ok], w[ok]
    for kk, ww in ((k, 1 - f), (k + 1, f)):
        target += np.bincount(kk * Nx + c, weights=w * ww * (1 - g_), minlength=size)[:size]
        target += np.bincount(kk * Nx + c + 1, weights=w * ww * g_, minlength=size)[:size]


def stage6_layover(S):
    """Slant-range image of the diffuse returns: each facet's power is spread over the
    slant-range interval of its end points (signed scatter-add + running sum per
    line); crown volume returns are deposited at the slant range of a random height
    inside the crown.  [scatter per line; running sum per-line SEQUENTIAL]"""
    P, d, Ny, Nx, nb, dr, rmin, r = S.P, S.d, S.Ny, S.Nx, S.nb, S.dr, S.rmin, S.r
    cols = np.broadcast_to(np.arange(Nx, dtype=np.int64)[None, :], (Ny - 1, Nx))
    a = (r[:-1] - rmin) / dr
    b = (r[1:] - rmin) / dr
    lo = np.minimum(a, b)
    hi = np.maximum(a, b)
    narrow = (hi - lo) < 1.0
    mid = 0.5 * (lo + hi)
    lo = np.where(narrow, mid - 0.5, lo)
    hi = np.where(narrow, mid + 0.5, hi)
    dens = S.power / (hi - lo)
    del mid, narrow, b
    S.power = None
    size = (nb + 2) * Nx
    E = np.zeros(size)
    for edge_, sign in ((lo, 1.0), (hi, -1.0)):
        k = np.floor(edge_).astype(np.int64)
        f = edge_ - k
        flat = (k * Nx + cols).ravel()
        E += np.bincount(flat, weights=(sign * dens * (1.0 - f)).ravel(), minlength=size)[:size]
        E += np.bincount(flat + Nx, weights=(sign * dens * f).ravel(), minlength=size)[:size]
    del lo, hi, dens, k, f, flat, cols
    diffuse = np.cumsum(E.reshape(nb + 2, Nx), axis=0)[:nb]   # per-line sequential
    np.maximum(diffuse, 0.0, out=diffuse)
    del E
    if S.ctop is not None:
        iy, ix = np.nonzero((S.ctop > 0) & S.valid)
        if iy.size:
            thick = S.ctop[iy, ix] - S.cbot[iy, ix]
            hz = S.Hr[iy, ix] + S.zc[iy, ix]
            rc = np.sqrt(S.G[iy, ix] ** 2 + (S.alt - hz) ** 2)
            # leaf clumps: strongly textured crown (white + ~1.5 m clumps)
            clump = _fractal(S, 1.2, 4.8, 2.0, 3)[iy, ix]
            pw = (P["canopy_gamma"] * math.sin(S.dep0) ** 1.7 * d * d * (1.0 - np.exp(-0.45 * thick)) * S.Tc[iy, ix]
                  * np.exp(0.7 * S.bead2r[iy, ix] + 0.6 * clump - 0.43))
            vol = np.zeros(size)
            _splat(S, vol, (rc - rmin) / dr, ix.astype(np.float64), pw)
            diffuse += vol.reshape(nb + 2, Nx)[:nb]
    S.diffuse, S.seg_a = diffuse, a


def stage7_points(S):
    """Point channel (does not speckle): double bounce at radar-facing steps of plain
    height-map structures, glints, and every procedural object scatterer, each tested
    against the shadow map and splatted at the slant range of its own height.
    [parallel + scatter]"""
    P, d, Ny, Nx, nb, dr, rmin = S.P, S.d, S.Ny, S.Nx, S.nb, S.dr, S.rmin
    Cr, lit, valid, boxed = S.Cr, S.lit, S.valid, S.boxed
    spec = np.zeros((nb + 2) * Nx)
    wall = (S.dh > 0.3) & (S.hv > 1.5) & lit[:-1] & S.seg_ok & ~boxed[1:]
    if wall.any():
        wi_, wj_ = np.nonzero(wall)
        phi = np.arctan2(S.gus[wi_, wj_], np.maximum(S.gvs[wi_, wj_], 1e-6))
        lobe = np.exp(-(phi / math.radians(P["dihedral_lobe_deg"])) ** 2) + P["dihedral_floor"] * np.cos(phi) ** 2
        cb = Cr[wi_, wj_]
        ct = Cr[wi_ + 1, wj_]
        pdb = (P["dihedral_gain"] * d * S.dh[wi_, wj_] * DIHEDRAL_GROUND[cb] * DIHEDRAL_WALL[ct] * lobe
               * np.exp(1.0 * S.beadr[wi_, wj_] - 0.5) * S.cosd[wi_, wj_])
        _splat(S, spec, S.seg_a[wi_, wj_], wj_.astype(np.float64), pdb)     # at the slant bin of the wall base
    dens_g = np.asarray(P["glint_density"])[Cr] * (d * d)
    gl = (S.whiter < dens_g) & lit & valid & ~boxed
    if gl.any():
        gi, gj = np.nonzero(gl)
        pr_ = np.asarray(P["glint_rcs"])[Cr[gi, gj]] * np.exp(0.9 * S.beadr[gi, gj])
        _splat(S, spec, (S.r[gi, gj] - rmin) / dr, gj.astype(np.float64), pr_)
    S.n_points = 0
    if S.pts:
        yp, xp, qz, qr, qg, qd = (np.concatenate([p[k] for p in S.pts]) for k in range(6))
        rowf = yp / d + (Ny - 1) / 2.0
        colf = xp / d + (Nx - 1) / 2.0
        ok = (rowf >= 0) & (rowf <= Ny - 1) & (colf >= 0) & (colf <= Nx - 1)
        yp, rowf, colf, qz, qr, qg, qd = yp[ok], rowf[ok], colf[ok], qz[ok], qr[ok], qg[ok], qd[ok]
        ri = np.floor(rowf).astype(np.int64)
        cj_ = np.rint(colf).astype(np.int64)
        gp = S.G0 + yp
        tol = (0.4 + 2.0 * d * S.tan_dep) / S.G0
        vis = ((qz - S.alt) / gp >= S.M[ri, cj_] - tol) & (qz >= S.Hr[ri, cj_] - 1.0) & valid[ri, cj_]
        if S.mov_r is not None:
            vis &= ~S.mov_r[ri, cj_]
        w = qr * np.where(qg, DIHEDRAL_GROUND[S.Cr0[ri, cj_]], 1.0) * vis
        if S.Tg is not None:
            w = w * S.Tg[ri, cj_]
        _splat(S, spec, (np.sqrt(gp * gp + (S.alt - qz) ** 2) + qd - rmin) / dr, colf, w)
        S.n_points = int(vis.sum())
    S.spec = spec
    S.M = S.dh = S.hv = S.gus = S.gvs = S.cosd = S.seg_a = None


def stage8_movers(S, movers, rho):
    """Moving objects: the body stays in the height grid (its shadow is at the true
    spot, its own return removed); the return is a narrow textured streak displaced
    in cross-range by R * v_radial / v_platform.  [per mover]"""
    P, d = S.P, S.d
    S.mover_info = []
    for m, mb in zip(movers or (), S.mover_boxes):
        yn, xn = S.local(m["n"], m["e"])
        gm = S.G0 + yn
        hm = mb["base"] + 0.5 * mb["height"]
        R = math.hypot(gm, S.alt - hm)
        vn, ve = m.get("vn", 0.0), m.get("ve", 0.0)
        v_rad = (vn * S.rhat[0] + ve * S.rhat[1]) * gm / R
        v_along = vn * S.uhat[0] + ve * S.uhat[1]
        shift = -P["look_side"] * R * v_rad / P["platform_speed"]
        l_sa = P["wavelength"] * R / (2.0 * max(rho, 1e-3))
        smear_a = max(rho, d) + 2.0 * abs(v_along) / P["platform_speed"] * l_sa + 0.5 * mb["length"]
        smear_r = max(rho, d) + abs(v_rad) * l_sa / P["platform_speed"]
        mrng = _obj_rng(mb, 9)
        ns = max(3, int(math.ceil(smear_a / (0.5 * d))))
        uu = (np.arange(ns) + 0.5) / ns
        env = np.sin(np.pi * uu) ** 0.7
        mod = np.convolve(np.exp(mrng.normal(0.0, 0.9, ns + 4)), np.ones(5) / 5.0, mode="valid")   # streak texture
        wgt = env * mod
        wgt *= m.get("rcs", 20.0) / wgt.sum()
        colf = (xn + shift + (uu - 0.5) * smear_a) / d + (S.Nx - 1) / 2.0
        pos = (R + (uu - 0.5) * (smear_r - max(rho, d)) - S.rmin) / S.dr
        _splat(S, S.spec, pos, colf, wgt)
        S.mover_info.append(dict(shift_m=shift, smear_az_m=smear_a, smear_rg_m=smear_r, slant_range=R))


def _impulse_taps(rho, spacing, weighted=True):
    """Amplitude impulse response sampled every `spacing`: Hamming-weighted band
    1.30 / rho (-3 dB width = rho), truncated at +-2 rho (unweighted: 0.886 / rho,
    +-8 rho, i.e. with sidelobes).  sum(h^2) = 1.  A single 1 when the grid cannot
    carry the band."""
    band = (1.30 if weighted else 0.886) / max(rho, 1e-6)
    if band >= 1.0 / spacing:
        return np.ones(1, dtype=np.float32)
    K = int(math.ceil((2.0 if weighted else 8.0) * rho / spacing))
    t = np.arange(-K, K + 1) * spacing * band
    h = (0.54 * np.sinc(t) + 0.23 * (np.sinc(t - 1.0) + np.sinc(t + 1.0))) if weighted else np.sinc(t)
    return (h / math.sqrt(float(np.sum(h * h)))).astype(np.float32)


def _fir(a, taps, axis):
    """1-D FIR along `axis` with edge clamp (taps symmetric)."""
    K = (len(taps) - 1) // 2
    if K == 0:
        return a * taps[0]
    pad = [(K, K) if ax == axis else (0, 0) for ax in (0, 1)]
    p = np.pad(a, pad, mode="edge")
    n = a.shape[axis]
    out = np.zeros_like(a)
    for k, t in enumerate(taps):
        out += (p[k:k + n] if axis == 0 else p[:, k:k + n]) * t
    return out


def _two_sided_decay(a, length, axis):
    """sum over x != 0 of a(shifted by x) * exp(-|x| / length): forward + backward
    one-pole recursion along `axis`.  [per-line SEQUENTIAL, 2 passes]"""
    q = np.float32(math.exp(-1.0 / max(length, 1e-3)))
    v = np.ascontiguousarray(a if axis == 0 else a.T)
    fwd = np.zeros_like(v)
    bwd = np.zeros_like(v)
    for i in range(1, v.shape[0]):
        fwd[i] = q * (fwd[i - 1] + v[i - 1])
    for i in range(v.shape[0] - 2, -1, -1):
        bwd[i] = q * (bwd[i + 1] + v[i + 1])
    fwd += bwd
    return fwd if axis == 0 else np.ascontiguousarray(fwd.T)


def stage9_impulse_response_speckle(S, rho, looks, sidelobes=False):
    """Slant-range picture = speckled diffuse channel + point channel + noise.
    Diffuse: `looks` independent coherent looks, each sqrt(power * shading + noise)
    times complex white Gaussian, low-passed with the separable impulse response
    (2 * ceil(2 rho / pixel) + 1 taps per axis), detected and averaged, so the
    speckle grain is exactly one resolution cell.  Points: separable convolution with
    the power response plus short cross-shaped exponential flare tails.  The noise
    floor rises with range^3 and towards the beam edges; a weak block-mean haze
    (multiplicative noise) fills shadows.  [separable FIR; no FFT]"""
    P, d, dr, nb, Nx, rmin = S.P, S.d, S.dr, S.nb, S.Nx, S.rmin
    cell = d * dr
    noise0 = 10.0 ** (P["nesz_db"] / 10.0)
    S.rho_eff = rho = max(float(rho), 1.4 * d)       # same grain on both axes; never finer than the grid
    rb = rmin + np.arange(nb) * dr                       # slant range of every bin
    dep_b = np.arcsin(np.clip((S.alt - S.href) / rb, -1.0, 1.0))
    ext_el = abs(float(dep_b[0] - dep_b[-1]))
    bw_el = math.radians(P["beam_el_deg"]) if P["beam_el_deg"] else max(2.0 * ext_el, math.radians(0.3))
    ang_az = (np.arange(Nx) - (Nx - 1) / 2.0) * d / S.R0
    bw_az = math.radians(P["beam_az_deg"]) if P["beam_az_deg"] else max(2.0 * Nx * d / S.R0, math.radians(0.3))
    pat_r = np.exp(-2.0 * 2.7726 * ((dep_b - S.dep0) / bw_el) ** 2)      # two-way pattern, elevation
    pat_c = np.exp(-2.0 * 2.7726 * (ang_az / bw_az) ** 2)                # two-way pattern, azimuth
    res = float(P["shading_residual"])
    shade_r = pat_r ** res
    if P["banding"]:
        shade_r = shade_r * (1.0 + P["banding"] * np.sin(2.0 * math.pi * rb / P["banding_period_m"] + 1.3))
    shade_c = pat_c ** res
    noise_r = noise0 * (rb / S.R0) ** P["noise_range_power"] / pat_r ** (1.0 - res)
    noise_c = 1.0 / pat_c ** (1.0 - res)
    shade = (shade_r[:, None] * shade_c[None, :]).astype(np.float32)
    amp = S.diffuse.astype(np.float32)
    S.diffuse = None
    amp *= shade / np.float32(cell)
    amp += (noise_r[:, None] * noise_c[None, :]).astype(np.float32)
    np.sqrt(amp, out=amp)
    amp *= np.float32(math.sqrt(0.5))
    h_r = _impulse_taps(rho, dr)
    h_c = _impulse_taps(rho, d)
    acc = np.zeros((nb, Nx), dtype=np.float32)
    looks = max(1, int(looks))
    for _ in range(looks):
        for _part in range(2):                           # real and imaginary parts
            z = S.rng.standard_normal((nb, Nx), dtype=np.float32)
            z *= amp
            z = _fir(_fir(z, h_r, 0), h_c, 1)
            z *= z
            acc += z
    acc /= looks
    del amp
    spec = S.spec.reshape(nb + 2, Nx)[:nb]
    S.spec = None
    if spec.any():
        p_r = _impulse_taps(rho, dr, weighted=not sidelobes) ** 2
        p_c = _impulse_taps(rho, d, weighted=not sidelobes) ** 2
        sp = _fir(_fir(spec.astype(np.float32) * (shade / np.float32(cell)), p_r / p_r.sum(), 0), p_c / p_c.sum(), 1)
        flare = 10.0 ** ((P["flare_db"] + (6.0 if sidelobes else 0.0)) / 10.0)
        if flare > 0:
            wr, wc = max(rho / dr, 1.0), max(rho / d, 1.0)
            tails = np.zeros_like(sp)
            for share, reach in ((0.8, 1.5), (0.2, 12.0)):
                tails += (0.6 * share / wr) * _two_sided_decay(sp, reach * wr, 0)
                tails += (share / wc) * _two_sided_decay(sp, reach * wc, 1)
            sp += np.float32(0.5 * flare) * tails
        acc += sp
        del sp
    if P["mnr_db"] is not None and P["mnr_db"] > -80:
        acc += np.float32(10.0 ** (P["mnr_db"] / 10.0)) * _blur_low(acc, block=max(2, int(round(6.0 * S.rho_eff / d))))
    S.slant = acc
    S.noise0 = noise0


def stage10_ground_projection(S, geometry="ground", north_up=False):
    """Slant range -> ground range on the flat reference plane (one linear
    interpolation per range line), then the output orientation: radar at the bottom
    (row 0 = far range) or, dev only, north-up.  [parallel]"""
    d, Ny, Nx, nb, dr, rmin = S.d, S.Ny, S.Nx, S.nb, S.dr, S.rmin
    r_ref = np.sqrt((S.G0 + S.y) ** 2 + (S.alt - S.href) ** 2)
    if geometry == "slant":
        r_ref = np.linspace(r_ref[0], r_ref[-1], Ny)
    elif geometry != "ground":
        raise ValueError("geometry must be 'ground' or 'slant'")
    pos = np.clip((r_ref - rmin) / dr, 0, nb - 1.001)
    k = pos.astype(np.int64)
    f = (pos - k).astype(np.float32)[:, None]
    img = S.slant[k] * (1 - f) + S.slant[k + 1] * f          # rows: near -> far
    S.slant = None
    if geometry == "ground" and not S.valid.all():
        img = np.where(S.valid, img, 0.0)
    if not north_up:
        return img[::-1]                                  # far range at the top, radar at the bottom
    Nn, Ne, ss = S.north_east
    nn, ee = _axes((Nn * ss, Ne * ss), d)
    yy = nn[:, None] * S.rhat[0] + ee[None, :] * S.rhat[1]
    xx = nn[:, None] * S.uhat[0] + ee[None, :] * S.uhat[1]
    if geometry == "slant":
        yy = (np.sqrt((S.G0 + yy) ** 2 + (S.alt - S.href) ** 2) - r_ref[0]) / (r_ref[-1] - r_ref[0]) * (Ny - 1) * d \
             - (Ny - 1) / 2.0 * d
    fy = np.clip(yy / d + (Ny - 1) / 2.0, 0, Ny - 1)
    fx = np.clip(xx / d + (Nx - 1) / 2.0, 0, Nx - 1)
    y0 = np.clip(fy.astype(np.int64), 0, Ny - 2)
    x0 = np.clip(fx.astype(np.int64), 0, Nx - 2)
    wy = (fy - y0).astype(np.float32)
    wx = (fx - x0).astype(np.float32)
    out = ((1 - wy) * (1 - wx) * img[y0, x0] + (1 - wy) * wx * img[y0, x0 + 1]
           + wy * (1 - wx) * img[y0 + 1, x0] + wy * wx * img[y0 + 1, x0 + 1])
    return out[::-1]                                      # north at the top


def _run_stages(S, boxes, movers, trees, tracks, rho, looks, geometry, north_up, sidelobes):
    """Stages 2..10 on a prepared radar grid.  Returns (intensity, info)."""
    t0 = time.perf_counter()
    S.tracks = tracks
    stage2a_pavement_details(S)
    stage2_objects(S, boxes, movers)
    t0 = _tick(S, "2_objects", t0)
    stage3_canopy(S, trees)
    t0 = _tick(S, "3_canopy", t0)
    stage4_shadow(S)
    t0 = _tick(S, "4_shadow", t0)
    stage5_facets(S)
    t0 = _tick(S, "5_facets", t0)
    stage6_layover(S)
    t0 = _tick(S, "6_layover", t0)
    stage7_points(S)
    t0 = _tick(S, "7_points", t0)
    stage8_movers(S, movers, rho)
    t0 = _tick(S, "8_movers", t0)
    stage9_impulse_response_speckle(S, rho, looks, sidelobes)
    t0 = _tick(S, "9_impulse_speckle", t0)
    out = stage10_ground_projection(S, geometry, north_up)
    _tick(S, "10_projection", t0)
    info = dict(look_az_deg=math.degrees(math.atan2(S.rhat[1], S.rhat[0])) % 360.0,
                depression_deg=math.degrees(S.dep0), slant_range_m=S.R0,
                ground_range_m=S.G0, slant_bin_m=S.dr, slant_bins=S.nb, ref_height=S.href,
                rhat=S.rhat, uhat=S.uhat, movers=S.mover_info, noise_floor=S.noise0,
                pixel_m=S.d, effective_rho=S.rho_eff, grid_limited=bool(rho < 1.4 * S.d),
                frame="north_up" if north_up else "radar", size_m=(S.Ny * S.d, S.Nx * S.d), points=S.n_points)
    return np.ascontiguousarray(out, dtype=np.float32), info


def sar_intensity(H, C, radar_pos, gsd, rho=1.0, looks=1, seed=0, *, boxes=None, movers=None,
                  trees=None, tracks=None, geometry="ground", north_up=False, frame="patch",
                  upsample=1, sidelobes=False, params=None, timings=None):
    """DEV ENTRY (north-east grids + rich object lists).  Float32 calibrated intensity
    image (sigma0-like, linear power).

    geometry='ground' (default) or 'slant'.  Radar-geometry outputs have the radar at
    the BOTTOM of the image (row 0 = far range).
    frame='patch': the whole (square) input, look-aligned -> no-data corners.
    frame='fill' : the largest look-aligned square fully covered by the input
                   (side = fill_size(input side, look azimuth)); no no-data pixels.
    north_up=True: re-projected onto the input grid, north at the top, frame filled.
    upsample=k   : work on a grid of gsd/k (output pixel = gsd/k).
    Returns (image, info dict); info['effective_rho'] is the resolution the grid
    really carries (>= 1.3 pixels)."""
    S = _new_ctx(params, seed, timings)
    t0 = time.perf_counter()
    stage1_frame_from_north_east(S, H, C, radar_pos, gsd, frame, north_up, upsample)
    _tick(S, "1_frame", t0)
    img, info = _run_stages(S, boxes, movers, trees, tracks, rho, looks, geometry, north_up, sidelobes)
    if not north_up:
        info["frame"] = frame
    return img, info


def to_display(intensity, mode="sar", clip=(1.0, 99.5), gamma=0.80, mean_clip=3.2, ref=None, knee=0.40):
    """SAR-product style 8-bit mapping.

    mode='sar': soft-knee amplitude mapping matched to published fine-resolution
                pictures: v = 1 - exp(-knee * a / ref), ref = 60th percentile of
                the amplitude (the clutter level).  Grass sits near 1/3 grey,
                pavement dark but above black, shadows show the noise floor, and
                strong points approach white without large clipped blobs.
    mode='amp': sqrt(intensity); black at 0, white at min(upper percentile,
                mean_clip * mean amplitude) - the hard-clipped quick-look scaling.
    mode='log': dB, clipped between the two percentiles.
    `ref` fixes the scaling (amp / sar: reference amplitude; log: (lo, hi) dB) so
    successive frames in the game do not pump in brightness."""
    img = np.asarray(intensity, dtype=np.float32)
    data = img[img > 0]
    if data.size == 0:
        return np.zeros(img.shape, dtype=np.uint8)
    if mode == "sar":
        a = np.sqrt(img)
        if ref is None:
            ref = float(np.sqrt(np.percentile(data[::max(1, data.size // 400_000)], 60.0)))
        v = 1.0 - np.exp(-knee * a / max(ref, 1e-12))
        return (np.clip(v, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
    if mode == "amp":
        a = np.sqrt(img)
        if ref is None:
            da = np.sqrt(data)
            ref = min(float(np.percentile(da, clip[1])), mean_clip * float(da.mean()))
        v = a / max(ref, 1e-12)
    elif mode == "log":
        db = 10.0 * np.log10(np.maximum(img, 1e-12))
        if ref is None:
            ref = np.percentile(10.0 * np.log10(data), clip)
        v = (db - ref[0]) / max(ref[1] - ref[0], 1e-6)
        v = np.where(img > 0, np.clip(v, 0.0, 1.0) ** 1.8, 0.0)   # keep clutter mid-gray in dB too
    else:
        raise ValueError("mode must be 'sar', 'amp' or 'log'")
    v = np.clip(v, 0.0, 1.0) ** gamma
    return (v * 255.0 + 0.5).astype(np.uint8)


def sar_image(H, C, radar_pos, gsd, rho=1.0, looks=1, seed=0, *, boxes=None, movers=None, trees=None,
              tracks=None, geometry="ground", north_up=False, frame="patch", upsample=1, sidelobes=False,
              display="sar", gamma=0.80, clip=(1.0, 99.5), display_ref=None, params=None, timings=None):
    """DEV ENTRY: uint8 grayscale SAR-style image of the height map H / class map C.
    See module doc.  Deterministic for a given seed and inputs."""
    img, _ = sar_intensity(H, C, radar_pos, gsd, rho, looks, seed, boxes=boxes, movers=movers, trees=trees,
                           tracks=tracks, geometry=geometry, north_up=north_up, frame=frame,
                           upsample=upsample, sidelobes=sidelobes, params=params, timings=timings)
    t0 = time.perf_counter()
    out = to_display(img, mode=display, clip=clip, gamma=gamma, ref=display_ref)
    if timings is not None:
        timings["11_display"] = time.perf_counter() - t0
    return out


# --------------------------------------------------------------------------- game entry

# Per-level tuning of the three stored-map sizes the cockpit uses.  `looks` = coherent
# looks averaged before the 2:1 area resampling to the 1024 px picture (which roughly
# doubles the equivalent number of looks again); `knee` = display soft knee.
GAME_LEVELS = (
    #  res >=   name    looks  knee   nesz_db
    (2.0, "WIDE", 6, 0.50, -36.0),
    (0.7, "MED", 4, 0.46, -35.0),
    (0.0, "FINE", 3, 0.42, -34.0),
)

# model-name keyword -> (kind, length, span / width, height); the game only supplies
# per-category default boxes, so known models get a better size.
_TYPE_TABLE = (
    (("c-130", "c130", "hercules"), ("aircraft", 30.0, 40.0, 11.6)),
    (("c-17", "il-76", "il76", "kc-135", "kc135", "e-3", "a-50", "b-52", "tu-", "an-", "c-5", "kc-10", "boeing", "airbus"),
     ("aircraft", 46.0, 44.0, 14.0)),
    (("l-39", "l39", "tf-51", "p-51", "yak-52", "c-101", "mb-339", "hawk", "t-45", "christen"), ("aircraft", 12.0, 10.0, 4.2)),
    (("f-1", "f-2", "f-3", "f-4", "f-5", "f/a", "fa-18", "mig", "su-", "a-10", "m-2000", "mirage", "jf-17", "j-11",
      "tornado", "av8", "av-8", "f-", "aircraft", "plane", "jet"), ("aircraft", 18.0, 12.5, 5.0)),
    (("uh-", "ah-", "ch-", "mi-", "ka-", "sa342", "oh-", "sh-", "heli"), ("aircraft", 16.0, 3.0, 4.5)),
    (("shelter",), ("shelter", 32.0, 22.0, 9.0)),
    (("hangar",), ("hangar", 46.0, 34.0, 14.0)),
    (("fuel tank", "oil tank", "tank 2", "tank 3", "cistern", "silo", "reservoir"), ("tank", 16.0, 16.0, 10.0)),
    (("tower", "mast", "antenna"), ("tower", 7.0, 7.0, 30.0)),
)


def boxes_from_objects(objects):
    """GAME INPUT helper: SarScene::Object records (n, e, yaw in rad, length, width,
    height, kind = class 5 / 6, type text, moving, vn, ve) -> the object dicts of
    stage 2 and the mover list of stage 8.  The kind of procedural signature is picked
    from the type text first, then from the class and the box proportions:
    class 6 wider than 5 m -> aircraft, otherwise vehicle; class 5 -> building
    (hangar: gabled, shelter: arched, round tank, tower when much taller than wide).
    For known model names the per-category default box is replaced by a typical size
    (the painted footprint is kept as paint_length / paint_width for un-painting)."""
    boxes, movers = [], []
    for o in objects or ():
        g = (lambda k, dflt=0.0: (o.get(k, dflt) if isinstance(o, dict) else getattr(o, k, dflt)))
        text = g("type", "")
        if isinstance(text, bytes):
            text = text.split(b"\0")[0].decode("ascii", "ignore")
        text = str(text).lower()
        L, W, Ht = float(g("length")), float(g("width")), float(g("height"))
        cls = int(g("kind", METAL))
        b = dict(n=float(g("n")), e=float(g("e")), yaw_deg=math.degrees(float(g("yaw"))),
                 paint_length=L, paint_width=W)
        if g("moving", False):
            movers.append(dict(n=b["n"], e=b["e"], vn=float(g("vn")), ve=float(g("ve")), length=L, width=W,
                               height=Ht, rcs=4.0 * L * W, paint_length=L, paint_width=W, yaw_deg=b["yaw_deg"]))
            continue
        kind = None
        for words, (k, tl, tw, th) in _TYPE_TABLE:
            if any(w in text for w in words) and (k == "aircraft") == (cls == METAL):
                kind, L, W, Ht = k, tl, tw, th
                break
        if kind is None:
            if cls == METAL:
                kind = "aircraft" if (W > 5.0 and L > 7.0) else "vehicle"
            else:
                kind = "tower" if Ht > 1.6 * max(L, W) else "building"
        b.update(length=L, width=W, height=Ht, kind=kind)
        if kind == "hangar":
            b.update(kind="building", roof="gable", height=0.7 * Ht, ridge=0.3 * Ht)
        elif kind == "shelter":
            b.update(roof="arch", height=0.18 * Ht, ridge=0.82 * Ht, roof_mat="rough")
        elif kind == "building" and min(L, W) < 13.0 and Ht < 9.0 and _obj_rng(b, 7).random() < 0.6:
            b.update(roof="gable", height=0.6 * Ht, ridge=0.4 * Ht)
        boxes.append(b)
    return boxes, movers


def _area_resample(a, lo, step, n):
    """Area-average `a` along axis 0 onto n cells of `step` samples starting at sample
    position `lo` (running sum + linear interpolation of the sum).  [separable, exact]"""
    cs = np.concatenate([np.zeros((1,) + a.shape[1:], dtype=np.float64), np.cumsum(a, axis=0, dtype=np.float64)])
    edges = np.clip(lo + step * np.arange(n + 1), 0.0, a.shape[0])
    k = np.minimum(edges.astype(np.int64), a.shape[0] - 1)
    f = (edges - k).reshape((-1,) + (1,) * (a.ndim - 1))
    v = cs[k] * (1 - f) + cs[k + 1] * f
    width = np.maximum(np.diff(edges), 1e-9).reshape((-1,) + (1,) * (a.ndim - 1))
    return (v[1:] - v[:-1]) / width


def stage11_picture(S, img, size_m, out_px, knee, display_ref=None):
    """Crop the displayed square (centred in the grid), area-average it to the
    out_px x out_px picture (an extra multilook), and map to 8 bit with the soft knee.
    The grey level is anchored to nominal grass at the scene's incidence (clamped
    scene percentile), so successive maps do not pump.  Also returns the shadow mask
    and the ground height per picture pixel.  [separable running sums; per pixel]"""
    d, Ny, Nx = S.d, S.Ny, S.Nx
    step = size_m / out_px / d
    lo_r = (Ny - size_m / d) / 2.0
    lo_c = (Nx - size_m / d) / 2.0

    def resample(a):
        return _area_resample(_area_resample(a, lo_r, step, out_px).T, lo_c, step, out_px).T

    pic = resample(img[::-1])[::-1].astype(np.float32)   # img has far range first
    nominal = math.sqrt(SIGMA_TABLE[GRASS, 0] * math.sin(S.dep0) ** SIGMA_TABLE[GRASS, 1] / math.cos(S.dep0))
    if display_ref is None:
        scene_ref = float(np.sqrt(np.percentile(pic[::3, ::3], 60.0)))
        display_ref = min(max(scene_ref, 0.6 * nominal), 1.5 * nominal)
    u8 = to_display(pic, mode="sar", ref=display_ref, knee=knee)
    dark = ~S.lit if S.Tg is None else (~S.lit | (S.Tg < 0.3))
    shadow = (resample(dark.astype(np.float32))[::-1] > 0.5).astype(np.uint8)
    height = resample(S.Hr)[::-1].astype(np.float32)
    return u8, shadow, height, display_ref


def render_game_view(scene, res_m, looks=None, seed=0, out_px=1024, params=None, timings=None, display_ref=None):
    """GAME ENTRY - the path to port.  `scene` mirrors SarScene::SarSceneData (dict or
    object): grid, gsd, origin_n/e, range_n/e, cross_n/e, radar_n/e/alt, center_n/e,
    size_m, height / intensity / cls (grid*grid, row 0 nearest the radar, column 0
    leftmost), objects, movers.  Nothing else is read.

    Returns (picture uint8 out_px x out_px with the radar at the bottom, info).
    info['shadow'] / info['height'] are the per-pixel shadow mask and ground height."""
    g = (lambda k: (scene[k] if isinstance(scene, dict) else getattr(scene, k)))
    level = next(lv for lv in GAME_LEVELS if res_m >= lv[0])
    P = dict(GAME_PARAMS, nesz_db=level[4])
    P.update(params or {})
    S = _new_ctx(P, seed, timings)
    t0 = time.perf_counter()
    gsd, grid = float(g("gsd")), int(g("grid"))
    rn, re_ = float(g("range_n")), float(g("range_e"))
    ground_range = (float(g("center_n")) - float(g("radar_n"))) * rn + (float(g("center_e")) - float(g("radar_e"))) * re_
    stage1_frame_from_scene(S, g("height"), g("intensity"), g("cls"), gsd, ground_range, float(g("radar_alt")),
                            (rn, re_), (float(g("cross_n")), float(g("cross_e"))),
                            (float(g("center_n")), float(g("center_e"))))
    boxes, movers = boxes_from_objects(list(g("objects")) + list(g("movers")))
    lift_painted_objects(S, boxes + movers)
    for m in movers:
        m["base"] = float(S.Hr[S.index(*S.local(m["n"], m["e"]))])
    _tick(S, "1_frame", t0)
    rho = max(float(res_m), 2.0 * gsd)
    looks = level[2] if looks is None else looks
    img, info = _run_stages(S, boxes, movers, None, None, rho, looks, "ground", False, False)
    t0 = time.perf_counter()
    u8, shadow, height, ref = stage11_picture(S, img, float(g("size_m")), out_px, level[3], display_ref)
    _tick(S, "11_picture", t0)
    info.update(level=level[1], rho=rho, looks=looks, display_ref=ref, shadow=shadow, height=height,
                picture_pixel_m=float(g("size_m")) / out_px)
    return u8, info


# --------------------------------------------------------------------------- game capture loader

def classes_from_intensity(radar_intensity):
    """ADAPTER (placeholder thresholds): engine RadarOrtho intensity -> class map.

    The absolute scale of the engine channel is not characterised yet, so this only
    bands the value relative to its own median: far below -> water, below -> paved,
    well above -> forest, far above -> roof.  Runway polygons and object boxes should
    overwrite the result (rasterize_boxes) - retune once real captures exist."""
    v = np.nan_to_num(np.asarray(radar_intensity, dtype=np.float32))
    med = float(np.median(v[v > 0])) if (v > 0).any() else 1.0
    q = v / max(med, 1e-12)
    C = np.full(v.shape, GRASS, dtype=np.uint8)
    C[q < 0.35] = PAVED
    C[q < 0.08] = WATER
    C[q > 2.5] = FOREST
    C[q > 8.0] = ROOF
    return C


def _capture_viewer():
    """tools/view_radar_capture.py (owner of the capture format), or None."""
    import importlib
    import sys
    tools = str(Path(__file__).resolve().parents[1])
    if tools not in sys.path:
        sys.path.insert(0, tools)
    try:
        return importlib.import_module("view_radar_capture")
    except Exception:
        return None


def load_capture(folder, index=None, orientation="auto"):
    """Load one in-game ground-radar capture as sar_image() inputs.

    Follows tools/view_radar_capture.py: cap_<NNN>.json lists the textures
    (file / width / height / format) and the camera (position_exact.y, near, far);
    the footprint is a square of side far-near starting `near` ahead of the camera,
    canonical layout column = u (left..right), row 0 = far edge; height =
    11000 * depth - 1000.  Decoding, the 8-way orientation fit and the depth
    model are taken from that module so there is one definition of the format.  If it
    cannot be imported the tiles are read as raw square float32 in canonical layout.

    The result is in a LOCAL frame: "north" = the camera's horizontal heading, origin =
    footprint centre, so radar_pos = (-(near + side/2), 0, camera_y) and the image needs
    no rotation.  Returns dict(H, C, gsd, radar_pos, intensity, orientation, meta)."""
    folder = Path(folder)
    if index is None:
        reports = sorted(p for p in folder.glob("cap_*.json") if p.stem[4:].isdigit())
        if not reports:
            raise FileNotFoundError(f"no cap_<NNN>.json in {folder}")
        report_path = reports[-1]
    else:
        report_path = folder / f"cap_{int(index):03d}.json"
    stem = report_path.stem
    report = json.loads(report_path.read_text(encoding="utf-8"))
    viewer = _capture_viewer()
    entries = {e.get("name"): e for e in report.get("textures", [])}

    def read(name):
        entry = entries.get(name, {})
        path = folder / (entry.get("file") or f"{stem}_{name}.bin")
        if not path.exists():
            return None
        raw = path.read_bytes()
        if viewer is not None and entry.get("format") is not None:
            image = viewer.decode(raw, entry["width"], entry["height"], entry["format"])
            if image is not None:
                return image
        data = np.frombuffer(raw, dtype="<f4")
        side_px = int(math.isqrt(data.size))
        return data[:side_px * side_px].reshape(side_px, side_px)

    depth = read("RadarOrthoDepth")
    if depth is None:
        raise FileNotFoundError(f"{stem}: RadarOrthoDepth texture not found in {folder}")
    if depth.ndim == 3:
        depth = depth[..., 0]
    inten = read("RadarOrtho")
    if inten is not None and inten.ndim == 3:
        inten = inten[..., 0]
    camera = report.get("camera", {})
    exact = camera.get("position_exact") or camera.get("position") or {}
    camera_y, near, far = exact.get("y"), camera.get("near"), camera.get("far")
    if camera_y is None or near is None or far is None:
        raise ValueError(f"{stem}.json has no camera.position_exact.y / near / far")
    chosen = 0
    if viewer is not None:
        if orientation == "auto":
            points = viewer.grid_points(report) if hasattr(viewer, "grid_points") else []
            fits = viewer.fit_orientation(depth, points) if len(points) >= 3 else []
            fits = [f for f in fits if np.isfinite(f["rms"])]
            if fits:
                chosen = min(fits, key=lambda f: f["rms"])["orientation"]
        else:
            chosen = int(orientation)
        depth = viewer.orient(depth, chosen)
        inten = viewer.orient(inten, chosen) if inten is not None else None
        height = viewer.world_height(depth)
    else:
        height = depth.astype(np.float64) * 11000.0 - 1000.0
    side = float(far) - float(near)
    H = np.ascontiguousarray(height[::-1], dtype=np.float32)      # row index increasing with range
    inten = np.ascontiguousarray(inten[::-1]) if inten is not None else None
    C = classes_from_intensity(inten) if inten is not None else np.full(H.shape, GRASS, dtype=np.uint8)
    return dict(H=H, C=C, gsd=side / H.shape[0], radar_pos=(-(float(near) + side / 2.0), 0.0, float(camera_y)),
                intensity=inten, orientation=chosen, meta=report)
