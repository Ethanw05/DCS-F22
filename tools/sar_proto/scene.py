"""Synthetic airfield test scene for the SAR picture prototype (see sar_sim.py).

Everything is defined in metres about the patch centre, so the same layout comes
out at any `gsd` / `size_m` (a smaller size is simply a centred crop).

The scene is delivered the way the game will deliver it: a BARE-EARTH height map,
a surface class map, and separate lists of object boxes (with a kind and an
orientation), tree instances and track polylines.  Pass them on with
`sar_image(H, C, pos, gsd, **info["render_kwargs"])`.
"""
from __future__ import annotations

import math

import numpy as np

from sar_sim import CONCRETE, FOREST, GRASS, GRAVEL, PAVED, WATER, rasterize_boxes

RUNWAY_HEADING_DEG = 70.0
_TAXI_Y = 110.0           # runway-frame y of the parallel taxiway = patch centre


def _rw_to_world(x, y):
    """Runway frame (x along the runway, y towards the apron side) -> (north, east)."""
    h = math.radians(RUNWAY_HEADING_DEG)
    n0, e0 = _TAXI_Y * math.sin(h), -_TAXI_Y * math.cos(h)
    return n0 + x * math.cos(h) - y * math.sin(h), e0 + x * math.sin(h) + y * math.cos(h)


def _world_to_rw(n, e):
    h = math.radians(RUNWAY_HEADING_DEG)
    n0, e0 = _TAXI_Y * math.sin(h), -_TAXI_Y * math.cos(h)
    return (n - n0) * math.cos(h) + (e - e0) * math.sin(h), -(n - n0) * math.sin(h) + (e - e0) * math.cos(h)


def _box(x, y, length, width, height, yaw=0.0, kind="building", **kw):
    n, e = _rw_to_world(x, y)
    return dict(n=n, e=e, length=length, width=width, height=height,
                yaw_deg=RUNWAY_HEADING_DEG + yaw, kind=kind, **kw)


def _line(ax, ay, bx, by, height, kind="fence", **kw):
    """Line object (fence / wall / power line) between two runway-frame points."""
    return _box(0.5 * (ax + bx), 0.5 * (ay + by), math.hypot(bx - ax, by - ay), 0.2, height,
                yaw=math.degrees(math.atan2(by - ay, bx - ax)), kind=kind, **kw)


def _rect_d(xr, yr, x0, x1, y0, y1):
    return np.maximum(np.abs(xr - 0.5 * (x0 + x1)) - 0.5 * (x1 - x0),
                      np.abs(yr - 0.5 * (y0 + y1)) - 0.5 * (y1 - y0))


def _polyline_d(xr, yr, pts, reach=160.0):
    """Distance to a polyline, exact within `reach` metres of it (larger beyond)."""
    best = np.full(xr.shape, 1e9, dtype=np.float32)
    for (ax, ay), (bx, by) in zip(pts[:-1], pts[1:]):
        sel = ((xr >= min(ax, bx) - reach) & (xr <= max(ax, bx) + reach)
               & (yr >= min(ay, by) - reach) & (yr <= max(ay, by) + reach))
        if not sel.any():
            continue
        px, py = xr[sel], yr[sel]
        vx, vy = bx - ax, by - ay
        t = np.clip(((px - ax) * vx + (py - ay) * vy) / (vx * vx + vy * vy), 0.0, 1.0)
        best[sel] = np.minimum(best[sel], np.hypot(px - (ax + t * vx), py - (ay + t * vy)))
    return best


ROAD_PTS = [(-3600, 560), (-1900, 430), (-760, 372), (-330, 352), (38, 340), (150, 356), (300, 375), (520, 345),
            (1000, 420), (2100, 380), (3600, 610)]
SHELTERS = [(360, 190, 0.0), (430, 236, 40.0), (505, 196, 90.0)]      # hardened shelters: x, y, yaw
TANKS = [(-338, 262, 18.0, 11.0), (-338, 290, 18.0, 11.0), (-312, 276, 14.0, 9.0), (-316, 252, 10.0, 7.0)]


def airfield_objects():
    """Object boxes (buildings, tanks, aircraft, vehicles, lights, fences) in world metres."""
    b = []
    # hangar line behind the apron: two gabled hangars, one arched, one rotated flat-roofed
    b.append(_box(-130, 244, 46, 34, 10, roof="gable", ridge=4.5))
    b.append(_box(-72, 244, 46, 34, 10, roof="gable", ridge=4.5))
    b.append(_box(-2, 247, 60, 40, 4, roof="arch", ridge=10))
    b.append(_box(78, 246, 36, 28, 9, yaw=20, roof_mat="rough"))
    # L-shaped blocks (two boxes each), one with wings of different height
    b.append(_box(150, 246, 44, 14, 7, roof_mat="rough"))
    b.append(_box(165, 266, 14, 26, 7, roof_mat="rough"))
    b.append(_box(-246, 262, 30, 12, 8, yaw=15))
    b.append(_box(-252.6, 276.5, 12, 18, 5, yaw=15))
    # control tower with its base building, a tall lattice-less tower, sheds
    b.append(_box(-192, 236, 9, 9, 24, kind="tower", roof_mat="rough"))
    b.append(_box(-192, 252, 22, 12, 5))
    b.append(_box(222, 306, 6, 6, 32, kind="tower"))
    for x, y, l, w, h, yaw in ((-160, 282, 10, 6, 3, 0), (40, 292, 16, 9, 4, -25), (205, 232, 12, 12, 7, 45),
                               (118, 292, 18, 7, 3.5, 10), (-40, 290, 8, 8, 5, 15)):
        b.append(_box(x, y, l, w, h, yaw=yaw))
    # gabled houses along the road
    for k, x in enumerate(range(-150, 121, 45)):
        b.append(_box(x + 6 * math.sin(k * 2.1), 316, 13, 9, 3.5, yaw=6 * math.sin(k * 1.3), roof="gable", ridge=2.6))
    # hardened aircraft shelters (arched concrete) east of the apron
    for x, y, yaw in SHELTERS:
        b.append(_box(x, y, 32, 22, 1.5, yaw=yaw, kind="shelter", roof="arch", ridge=7.5, roof_mat="rough"))
    # fuel tank farm with a low dike wall
    for x, y, dia, h in TANKS:
        b.append(_box(x, y, dia, dia, h, kind="tank"))
    for (ax, ay), (bx, by) in zip([(-356, 238), (-296, 238), (-296, 306), (-356, 306)],
                                  [(-296, 238), (-296, 306), (-356, 306), (-356, 238)]):
        b.append(_line(ax, ay, bx, by, 1.2, kind="wall"))
    # flight line: fighters, two small trainers, two transports of different size (nose towards the taxiway)
    for k, x in enumerate(range(-150, -45, 26)):
        b.append(_box(x, 168, 19, 13.5, 5.2, yaw=-90 + 4 * math.sin(k * 1.7), kind="aircraft"))
    for x in (-18, 2):
        b.append(_box(x, 172, 12.5, 10.5, 4.0, yaw=-90, kind="aircraft"))
    b.append(_box(44, 176, 30, 40, 11.6, yaw=-97, kind="aircraft"))
    b.append(_box(103, 178, 39, 42, 12.5, yaw=-82, kind="aircraft"))
    b.append(_box(-110, 30, 19, 13.5, 5.2, yaw=0, kind="aircraft"))           # one lined up on the runway
    # vehicles: flight-line trucks, a car park, traffic on the road
    for x, y, yaw in ((-150, 205, 0), (-100, 208, 8), (-20, 206, 90), (20, 150, 20), (128, 208, 0),
                      (-168, 140, 85), (150, 110, 0)):
        b.append(_box(x, y, 6.5, 2.5, 2.6, yaw=yaw, kind="vehicle"))
    for x, y, yaw in ((418, -78, 30), (447, -112, 100), (470, -70, 160), (-548, 262, 45)):     # out in the field
        b.append(_box(x, y, 6.8, 2.6, 2.4, yaw=yaw, kind="vehicle"))
    for k in range(9):
        b.append(_box(184 + 3.0 * k, 262, 4.5, 1.8, 1.5, yaw=90, kind="vehicle"))
    for k in range(6):
        b.append(_box(184 + 3.0 * k + (3.0 if k > 2 else 0.0), 276, 4.5, 1.8, 1.5, yaw=90, kind="vehicle"))
    for s, lane in ((0.08, 1.7), (0.21, -1.7), (0.36, 1.7), (0.52, -1.7), (0.70, 1.7), (0.88, -1.7)):
        k = min(int(s * 3), 2)
        (ax, ay), (bx, by) = ROAD_PTS[3 + k], ROAD_PTS[4 + k]
        f = s * 3 - k
        ang = math.atan2(by - ay, bx - ax)
        b.append(_box(ax + f * (bx - ax) - lane * math.sin(ang), ay + f * (by - ay) + lane * math.cos(ang),
                      5.0 if lane > 0 else 8.5, 2.0 if lane > 0 else 2.5, 1.6 if lane > 0 else 3.2,
                      yaw=math.degrees(ang), kind="vehicle"))
    # runway and taxiway edge lights (single point returns)
    for x in range(-1500, 1501, 60):
        for y in (-23.5, 23.5):
            b.append(_box(x, y, 0.5, 0.5, 0.5, kind="light"))
    for x in range(-1485, 1486, 45):
        for y in (_TAXI_Y - 12.5, _TAXI_Y + 12.5):
            if not (-176 < x < 136 and y > _TAXI_Y):
                b.append(_box(x, y, 0.5, 0.5, 0.5, kind="light"))
    # perimeter fence with posts, and a power line along the road
    fence = [(-372, 228), (-372, 330), (262, 330), (262, 150)]
    for (ax, ay), (bx, by) in zip(fence[:-1], fence[1:]):
        b.append(_line(ax, ay, bx, by, 2.4, kind="fence"))
    for (ax, ay), (bx, by) in zip([(322, 150), (322, 262), (548, 262), (548, 150)], [(322, 262), (548, 262), (548, 150), (322, 150)]):
        b.append(_line(ax, ay, bx, by, 2.4, kind="fence"))
    for (ax, ay), (bx, by) in zip(ROAD_PTS[2:-3], ROAD_PTS[3:-2]):
        b.append(_line(ax, ay + 14, bx, by + 14, 9.0, kind="powerline"))
    return b


TRACKS_RW = [   # (runway-frame polyline, width, strength)
    ([(38, 345), (60, 420), (20, 520), (-90, 640), (-200, 720)], 3.0, 0.9),                     # dirt road north
    ([(-420, 99), (-520, -40), (-470, -150), (-300, -190), (-60, -170), (40, -120)], 1.8, 0.55),  # round the far side
    ([(140, -35), (190, -70), (200, -140), (150, -185), (60, -175)], 1.8, 0.55),                  # lake shore track
    ([(262, 240), (300, 300), (300, 372)], 1.8, 0.55),
    ([(548, 205), (640, 215), (760, 180)], 1.8, 0.55),
] + [([(cx + rad * math.cos(t), cy + rad * math.sin(t)) for t in np.linspace(0.3, 5.6, 28)], 1.6, 0.45)
     for cx, cy, rad in ((420, -80, 38.0), (455, -95, 55.0), (-560, 250, 45.0))]                 # turning circles
FOREST_BLOCKS = ((-250, 470, 105), (330, -230, 70), (-520, -260, 120), (470, 560, 115), (700, 60, 90), (-720, 520, 110),
                 (-1500, -420, 260), (1350, -520, 220), (1650, 620, 300), (-1250, 900, 240), (200, -900, 280),
                 (-400, 1250, 200), (900, 1300, 260), (-2100, 300, 230), (2300, -100, 250), (-1900, -1300, 320),
                 (1500, -1500, 300))


def airfield_tracks():
    """Faint vehicle tracks / dirt roads over the grass (world metres)."""
    return [dict(points=[_rw_to_world(px, py) for px, py in pts], width=width, strength=strength)
            for pts, width, strength in TRACKS_RW]


def _terrain(nn, ee, seed):
    """Bare terrain as a sum of plane waves (identical at any sampling): (low, detail)."""
    rng = np.random.default_rng(seed)
    low = np.zeros(np.broadcast(nn, ee).shape, dtype=np.float32)
    detail = np.zeros_like(low)
    for lam in np.geomspace(900.0, 5.0, 40):
        ang = rng.uniform(0, 2 * math.pi)
        ph = rng.uniform(0, 2 * math.pi)
        amp = 3.0e-4 * lam ** 1.4 * rng.uniform(0.6, 1.2)   # rms slope of a few percent in total
        k = 2 * math.pi / lam
        wave = np.sin((k * math.cos(ang)) * nn + (k * math.sin(ang)) * ee + ph).astype(np.float32)
        wave *= np.float32(amp)
        if lam > 300.0:
            low += wave
        else:
            detail += wave
    return low, detail


def airfield_fields(nn, ee, seed=7):
    """Bare-earth height, 9-class surface map and helper distance fields at arbitrary
    world points (arrays of any common shape), so the same airfield can be sampled on
    a north-east grid or directly on a look-aligned grid."""
    nn = np.asarray(nn, dtype=np.float32)
    ee = np.asarray(ee, dtype=np.float32)
    low, detail = _terrain(nn, ee, seed)
    h = math.radians(RUNWAY_HEADING_DEG)
    n0, e0 = _TAXI_Y * math.sin(h), -_TAXI_Y * math.cos(h)
    xr = ((nn - n0) * math.cos(h) + (ee - e0) * math.sin(h)).astype(np.float32)
    yr = (-(nn - n0) * math.sin(h) + (ee - e0) * math.cos(h)).astype(np.float32)

    runway = _rect_d(xr, yr, -1500, 1500, -30, 30)          # 45 m runway + 7.5 m paved shoulders
    asphalt = runway.copy()
    asphalt = np.minimum(asphalt, _rect_d(xr, yr, -1500, 1500, _TAXI_Y - 11.5, _TAXI_Y + 11.5))
    for cx in (-1488, -900, -420, -210, 0, 210, 420, 900, 1488):
        asphalt = np.minimum(asphalt, _rect_d(xr, yr, cx - 11.5, cx + 11.5, 25, _TAXI_Y))
    asphalt = np.minimum(asphalt, _rect_d(xr, yr, 34, 42, 214, 340))                # hangar lane to the road
    asphalt = np.minimum(asphalt, _rect_d(xr, yr, 178, 216, 256, 282))              # car park
    asphalt = np.minimum(asphalt, _polyline_d(xr, yr, [(135, 180), (330, 180), (505, 180)]) - 6.0)   # shelter taxi track
    asphalt = np.minimum(asphalt, _polyline_d(xr, yr, [(430, 180), (430, 222)]) - 6.0)
    asphalt = np.minimum(asphalt, _polyline_d(xr, yr, ROAD_PTS) - 3.5)
    concrete = _rect_d(xr, yr, -175, 135, _TAXI_Y + 10, 216)                        # apron
    concrete = np.minimum(concrete, _rect_d(xr, yr, -1500, -1410, -30, 30))         # runway end slabs
    for x, y, yaw in SHELTERS:
        concrete = np.minimum(concrete, np.hypot(xr - x, yr - y) - 26.0)
    paved = np.minimum(asphalt, concrete)

    C = np.full(paved.shape, GRASS, dtype=np.uint8)
    C[paved < 3.5] = GRAVEL                # graded shoulder beside all pavement
    C[asphalt < 0.0] = PAVED
    C[concrete < 0.0] = CONCRETE
    blend = np.clip(paved / 30.0, 0.0, 1.0)
    blend = blend * blend * (3 - 2 * blend)
    H = low + detail * blend
    H -= 0.012 * np.clip(-runway, 0, 30)   # slight grading towards the runway edge

    # lake: water level a little below the terrain, smooth shore (no bank ring)
    lx, ly, la, lb = 110.0, -95.0, 55.0, 32.0
    lake = (np.hypot((xr - lx) / la, (yr - ly) / lb) - 1.0) * lb     # ~metres from the shore
    ln_, le_ = _rw_to_world(lx, ly)
    level = float(_terrain(np.float32(ln_), np.float32(le_), seed)[0]) - 1.0
    sm = np.clip(lake / 40.0, 0.0, 1.0)
    sm = sm * sm * (3 - 2 * sm)
    H = np.where(lake < 0, level, level + 0.1 + (H - level - 0.1) * sm).astype(np.float32)
    C[lake < 0] = WATER

    # forest blocks (class only; the renderer grows the crowns)
    free = (paved > 9.0) & (lake > 4.0)
    rng = np.random.default_rng([seed, 1])
    for cx, cy, rad in FOREST_BLOCKS:
        ang = np.arctan2(yr - cy, xr - cx)
        ph = rng.uniform(0, 2 * math.pi, 3)
        edge = rad * (1.0 + 0.18 * np.sin(2 * ang + ph[0]) + 0.12 * np.sin(3 * ang + ph[1]) + 0.07 * np.sin(7 * ang + ph[2]))
        C[(np.hypot(xr - cx, (yr - cy) / 0.75) < edge) & free] = FOREST
    return dict(H=H, C=C, xr=xr, yr=yr, paved=paved, asphalt=asphalt, concrete=concrete, runway=runway, lake=lake)


def airfield_trees(seed=7):
    """Tree instances (world metres): a tree line across the runway from the apron,
    scattered singles, ornamental trees, low bushes out in the fields."""
    rng = np.random.default_rng([seed, 2])
    cand = []
    for x in np.arange(-430, -60, 6.5):
        ht = rng.uniform(8.0, 16.0)
        cand.append((x + rng.uniform(-2, 2), -78 + rng.uniform(-7, 7), ht, ht * rng.uniform(0.3, 0.48)))
    for _ in range(420):
        ht = rng.uniform(5.0, 15.0)
        cand.append((rng.uniform(-1000, 1000), rng.uniform(-900, 1000), ht, ht * rng.uniform(0.3, 0.5)))
    for _ in range(900):                                       # sparser, further out
        ht = rng.uniform(5.0, 16.0)
        cand.append((rng.uniform(-3000, 3000), rng.uniform(-3000, 3000), ht, ht * rng.uniform(0.3, 0.5)))
    for cx, cy in ((-60, 352), (10, 318), (128, 318), (240, 240), (-300, 322), (-205, 300)):    # ornamental
        cand.append((cx, cy, rng.uniform(7.0, 11.0), rng.uniform(3.0, 4.5)))
    for _ in range(700):                                       # low bushes out in the fields
        ht = rng.uniform(0.7, 1.8)
        cand.append((rng.uniform(250, 700) if rng.random() < 0.6 else rng.uniform(-900, 900),
                     rng.uniform(-320, 20) if rng.random() < 0.6 else rng.uniform(-800, -60), ht, ht * rng.uniform(0.6, 1.1)))
    cand = np.array(cand)
    tn, te = _rw_to_world(cand[:, 0], cand[:, 1])
    f = airfield_fields(tn, te, seed)
    tx, ty, rad = cand[:, 0], cand[:, 1], cand[:, 3]
    keep = (f["C"] == GRASS) & (f["paved"] >= 9.0 + rad) & ~((-70 < ty) & (ty <= 300) & (-385 < tx) & (tx < 560))
    return [dict(n=float(a), e=float(b), height=float(c), radius=float(d_))
            for a, b, c, d_ in zip(tn[keep], te[keep], cand[keep, 2], rad[keep])]


def make_airfield_scene(gsd=0.5, size_m=1024.0, seed=7, objects=True, centre_rw=None):
    """DEV scene on a north-east grid: (H float32 bare earth, C uint8 0..8, info).
    Row index increases NORTH, column EAST; the grid is centred on the runway-frame
    point `centre_rw` (default: the patch origin) and all lists are relative to it.  info['render_kwargs'] holds boxes / trees /
    tracks / params for sar_image().  The game-shaped scene is make_game_scene()."""
    N = int(round(size_m / gsd))
    ax = ((np.arange(N) - (N - 1) / 2.0) * gsd).astype(np.float32)
    dn, de = _rw_to_world(*centre_rw) if centre_rw is not None else (0.0, 0.0)   # grid centre (world)
    f = airfield_fields(dn + ax[:, None] + 0 * ax[None, :], de + ax[None, :] + 0 * ax[:, None], seed)
    H, C = f["H"], f["C"]
    half = size_m / 2.0 + 60.0
    near = lambda o: abs(o["n"] - dn) < half + o.get("length", 0) and abs(o["e"] - de) < half + o.get("length", 0)
    trees = [dict(t, n=t["n"] - dn, e=t["e"] - de) for t in airfield_trees(seed) if near(t)]
    boxes = [dict(b, n=b["n"] - dn, e=b["e"] - de) for b in airfield_objects() if near(b)] if objects else []
    tracks = [dict(t, points=[(pn - dn, pe - de) for pn, pe in t["points"]]) for t in airfield_tracks()]
    params = dict(pavement_heading_deg=RUNWAY_HEADING_DEG, forest_height=13.0)
    info = dict(gsd=gsd, size_m=size_m, boxes=boxes, trees=trees, tracks=tracks, params=params,
                render_kwargs=dict(boxes=boxes, trees=trees, tracks=tracks, params=params),
                runway_heading_deg=RUNWAY_HEADING_DEG, rw_to_world=lambda x, y: tuple(np.subtract(_rw_to_world(x, y), (dn, de))))
    return H, C, info


# --------------------------------------------------------------------------- game-shaped scene

TILE_PIXELS, MAXIMUM_TILES, FOOTPRINT_MARGIN, MINIMUM_GSD = 512, 4, 1.10, 0.25    # SarScene.h
GAME_NOMINAL = (0.0, 0.02, 0.55, 0.87, 0.69, 3.0, 3.0)                              # SarScene::nominal_intensity
CATEGORY_BOX = {"air": (16.0, 12.0, 4.5), "ground": (7.0, 3.0, 2.6), "static": (12.0, 10.0, 6.0)}   # SarSceneHost.h

# units / statics the game would report as objects: (runway-frame x, y, yaw, category, type text)
_UNITS = ([(x, 168, -90 + 4 * math.sin(k * 1.7), "air", "F-16C_50") for k, x in enumerate(range(-150, -45, 26))]
          + [(-18, 172, -90, "air", "L-39C"), (2, 172, -90, "air", "L-39C"),
             (44, 176, -97, "air", "C-130"), (103, 178, -82, "air", "IL-76MD"), (-110, 30, 0, "air", "F-16C_50")]
          + [(x, y, yaw, "ground", t) for x, y, yaw, t in (
              (-150, 205, 0, "M 818"), (-100, 208, 8, "Ural-375"), (-20, 206, 90, "M978 HEMTT Tanker"),
              (20, 150, 20, "Hummer"), (128, 208, 0, "M 818"), (-168, 140, 85, "Ural-4320T"), (150, 110, 0, "Hummer"),
              (418, -78, 30, "M-113"), (447, -112, 100, "M-113"), (470, -70, 160, "M 818"), (-548, 262, 45, "Ural-375"))]
          + [(360, 190, 0.0, "static", "Shelter"), (-338, 262, 0.0, "static", "Fuel tank"),
             (-338, 290, 0.0, "static", "Fuel tank"), (222, 306, 0.0, "static", "TV tower")])
_UNIT_SPOTS = {(round(x), round(y)) for x, y, *_ in _UNITS}


def game_plan(size_m, res_m):
    """(footprint, grid, gsd) as SarScene::plan() computes them."""
    footprint = size_m * FOOTPRINT_MARGIN
    target = max(res_m / 2.0, MINIMUM_GSD)
    tiles = min(max(int(math.ceil(footprint / (TILE_PIXELS * target) - 1e-9)), 1), MAXIMUM_TILES)
    return footprint, tiles * TILE_PIXELS, footprint / tiles / TILE_PIXELS


def make_game_scene(centre_rw=(0.0, 0.0), size_m=4000.0, res_m=3.0, look_az_deg=340.0, ground_range_m=40000.0,
                    radar_alt_m=9000.0, seed=7, movers=(), grid=None):
    """The airfield exactly as the game hands a scene to the image builder
    (SarScene::SarSceneData): look-aligned grids (row 0 nearest the radar, column 0
    leftmost) of height, range-compensated intensity and class 0..6, the radar
    position, and object records with per-category default boxes and a type text.

    What goes where (assumptions about the game data are marked A):
      * terrain -> height; runway / taxiways / apron / roads -> class 1 (A: the apron's
        concrete and the paved runway shoulders are a little brighter in intensity);
      * scenery buildings (hangars, houses, shelters, tanks) -> burned into the height
        grid with class 5 (A: the game's top-down depth sees them); no object record;
      * forest blocks and single trees -> class 3 only, bare-earth height;
      * tracks, field parcels, graded shoulders -> intensity only;
      * aircraft, vehicles, a few statics -> object records (category default box,
        painted into height / class like SarScene::Assembler::paint_box) + type text;
      * `movers`: (runway x, y, speed m/s along the runway heading, type text) ->
        moving object records.
    Fences, power lines, edge lights and bushes do not exist in the game inputs.
    centre_rw = runway-frame point at the centre of the displayed square."""
    footprint, n, gsd = game_plan(size_m, res_m)
    if grid is not None:                                   # smaller grids for benchmarks
        n, gsd = int(grid), footprint / int(grid)
    az = math.radians(look_az_deg)
    look = (math.cos(az), math.sin(az))
    right = (-look[1], look[0])
    cn, ce = _rw_to_world(*centre_rw)
    ax = ((np.arange(n) + 0.5) * gsd - footprint / 2.0).astype(np.float32)
    yy, xx = ax[:, None], ax[None, :]
    f = airfield_fields(cn + yy * look[0] + xx * right[0], ce + yy * look[1] + xx * right[1], seed)
    H, C9, xr, yr = f["H"], f["C"], f["xr"], f["yr"]
    rng = np.random.default_rng([seed, 3])

    def to_local(wn, we):
        return (wn - cn) * look[0] + (we - ce) * look[1], (wn - cn) * right[0] + (we - ce) * right[1]

    def local_box(b, **kw):
        yl, xl = to_local(b["n"], b["e"])
        return dict(b, n=yl, e=xl, yaw_deg=b.get("yaw_deg", 0.0) - look_az_deg, **kw)

    # ---- class 0..6 and the intensity channel
    cls = C9.copy()
    cls[C9 == CONCRETE] = PAVED
    cls[C9 == GRAVEL] = GRASS
    inten = np.asarray(GAME_NOMINAL, dtype=np.float32)[cls]
    ca, sa = math.cos(0.45), math.sin(0.45)                # field parcels: a rotated lattice of tones
    pu = np.floor((xr * ca + yr * sa) / 420.0)
    pv = np.floor((-xr * sa + yr * ca) / 260.0 + 0.37 * pu)
    tone = 0.40 + 0.70 * np.modf(np.abs(np.sin(pu * 127.1 + pv * 311.7)) * 43758.5453)[0]
    tone = np.where(f["paved"] < 140.0, 0.92, tone)        # mown airfield grass: one even tone
    grass = cls == GRASS
    inten[grass] *= tone[grass].astype(np.float32)
    inten[C9 == GRAVEL] = 0.36
    for pts, width, strength in TRACKS_RW:
        inten[(_polyline_d(xr, yr, pts, 8.0) < 0.5 * width + 0.5 * gsd) & grass] *= 0.55
    inten[C9 == CONCRETE] = 0.036
    inten[(C9 == PAVED) & (f["runway"] < 0) & (np.abs(yr) > 22.5)] = 0.027       # paved runway shoulders
    inten *= (1.0 + 0.10 * rng.standard_normal(inten.shape, dtype=np.float32))    # residual hash speckle
    np.clip(inten, 0.0, None, out=inten)

    # ---- trees -> class 3 discs (bushes are below the classifier)
    half = footprint / 2.0
    for t in airfield_trees(seed):
        if t["radius"] < 2.0:
            continue
        yl, xl = to_local(t["n"], t["e"])
        if abs(yl) > half + 8 or abs(xl) > half + 8:
            continue
        rad = max(t["radius"], 0.8 * gsd)
        i0, i1 = np.searchsorted(ax, [yl - rad, yl + rad])
        j0, j1 = np.searchsorted(ax, [xl - rad, xl + rad])
        disc = ((ax[i0:i1, None] - yl) ** 2 + (ax[None, j0:j1] - xl) ** 2 <= rad * rad) & (cls[i0:i1, j0:j1] == GRASS)
        cls[i0:i1, j0:j1][disc] = FOREST
        inten[i0:i1, j0:j1][disc] = 0.9

    # ---- scenery buildings: straight into height + class 5
    scenery = []
    for b in airfield_objects():
        kind = b.get("kind", "building")
        if kind not in ("building", "tower", "shelter", "tank"):
            continue
        x, y = _world_to_rw(b["n"], b["e"])
        if (round(x), round(y)) in _UNIT_SPOTS:
            continue
        scenery.append(local_box(b))
    rasterize_boxes(H, cls, scenery, gsd)                 # rows = range, columns = cross-range
    inten[cls == 5] = 3.0

    # ---- object records
    objects, moving = [], []

    def record(x, y, yaw_rw, category, text, speed=0.0):
        wn, we = _rw_to_world(x, y)
        yl, xl = to_local(wn, we)
        if abs(yl) > half or abs(xl) > half:
            return
        L, W, Ht = CATEGORY_BOX[category]
        yaw = math.radians(RUNWAY_HEADING_DEG + yaw_rw)
        hd = math.radians(RUNWAY_HEADING_DEG)
        i = min(max(int((yl + half) / gsd), 0), n - 1)
        j = min(max(int((xl + half) / gsd), 0), n - 1)
        o = dict(id=len(objects) + len(moving) + 1, n=wn, e=we, alt=float(H[i, j]), yaw=yaw, length=L, width=W,
                 height=Ht, vn=speed * math.cos(hd), ve=speed * math.sin(hd), kind=5 if category == "static" else 6,
                 moving=abs(speed) > 1.0, type=text)
        (moving if o["moving"] else objects).append(o)
        painted = dict(n=yl, e=xl, length=L, width=W, height=Ht, yaw_deg=math.degrees(yaw) - look_az_deg,
                       kind="building", cls=o["kind"])
        rasterize_boxes(H, cls, [painted], gsd)

    for x, y, yaw, category, text in _UNITS:
        record(x, y, yaw, category, text)
    for x, y, speed, text in movers:
        record(x, y, 0.0 if speed >= 0 else 180.0, "ground", text, speed)
    inten[cls >= 5] = 3.0
    g0 = float(ground_range_m)
    return dict(grid=n, gsd=gsd, origin_n=cn + ax[0] * (look[0] + right[0]), origin_e=ce + ax[0] * (look[1] + right[1]),
                range_n=look[0], range_e=look[1], cross_n=right[0], cross_e=right[1],
                radar_n=cn - g0 * look[0], radar_e=ce - g0 * look[1], radar_alt=float(np.median(H)) + float(radar_alt_m),
                center_n=cn, center_e=ce, size_m=float(size_m),
                height=H.astype(np.float32).ravel(), intensity=inten.ravel(), cls=cls.astype(np.uint8).ravel(),
                objects=objects, movers=moving, res_m=float(res_m), look_az_deg=float(look_az_deg))


def crop_scene(H, C, info, centre_n, centre_e, size_m):
    """Square sub-scene of side `size_m` centred on (centre_n, centre_e): arrays are
    sliced and every object / tree / track is translated so the new origin is the crop
    centre.  Use size = fill_size-inverse of the displayed square to feed frame='fill'."""
    gsd = info["gsd"]
    n = int(round(size_m / gsd))
    i0 = int(round(centre_n / gsd + (H.shape[0] - 1) / 2.0 - (n - 1) / 2.0))
    j0 = int(round(centre_e / gsd + (H.shape[1] - 1) / 2.0 - (n - 1) / 2.0))
    i0 = min(max(i0, 0), H.shape[0] - n)
    j0 = min(max(j0, 0), H.shape[1] - n)
    dn = (i0 + (n - 1) / 2.0 - (H.shape[0] - 1) / 2.0) * gsd
    de = (j0 + (n - 1) / 2.0 - (H.shape[1] - 1) / 2.0) * gsd
    half = size_m / 2.0 + 60.0
    near = lambda o: abs(o["n"] - dn) < half + o.get("length", 0) and abs(o["e"] - de) < half + o.get("length", 0)
    boxes = [dict(b, n=b["n"] - dn, e=b["e"] - de) for b in info["boxes"] if near(b)]
    trees = [dict(t, n=t["n"] - dn, e=t["e"] - de) for t in info["trees"] if near(t)]
    tracks = [dict(t, points=[(pn - dn, pe - de) for pn, pe in t["points"]]) for t in info["tracks"]]
    out = dict(info, size_m=n * gsd, boxes=boxes, trees=trees, tracks=tracks, origin=(dn, de),
               render_kwargs=dict(boxes=boxes, trees=trees, tracks=tracks, params=info["params"]))
    return H[i0:i0 + n, j0:j0 + n], C[i0:i0 + n, j0:j0 + n], out


def reference_height(H, C, info):
    """Height map with the solid objects and crude tree bumps burned in (north-east grid),
    for the hillshade / class reference pictures only."""
    H2, C2 = H.copy(), C.copy()
    rasterize_boxes(H2, C2, info["boxes"], info["gsd"])
    tree_boxes = [dict(n=t["n"], e=t["e"], length=2 * t["radius"], width=2 * t["radius"], height=t["height"],
                       kind="tank", cls=FOREST) for t in info["trees"]]
    rasterize_boxes(H2, C2, tree_boxes, info["gsd"])
    H2[C == FOREST] += info["params"]["forest_height"]
    return H2, C2


def hillshade(H, gsd, az_deg=315.0, alt_deg=40.0):
    """uint8 hillshaded height map, north up (for reference pictures)."""
    gn, ge = np.gradient(H.astype(np.float32), gsd)
    az, al = math.radians(az_deg), math.radians(alt_deg)
    lz, ln, le = math.sin(al), math.cos(al) * math.cos(az), math.cos(al) * math.sin(az)
    shade = (lz - gn * ln - ge * le) / np.sqrt(1 + gn * gn + ge * ge)
    hn = (H - H.min()) / max(float(H.max() - H.min()), 1e-6)
    img = np.clip(0.75 * np.clip(shade, 0, 1) + 0.25 * hn, 0, 1)
    return (img[::-1] * 255).astype(np.uint8)


CLASS_COLOURS = np.array([[40, 80, 200], [90, 90, 90], [110, 170, 80], [20, 100, 30],
                          [215, 195, 140], [200, 60, 50], [250, 230, 40], [150, 150, 150],
                          [190, 170, 120]], dtype=np.uint8)


def class_picture(C):
    """RGB picture of the class map, north up."""
    return CLASS_COLOURS[np.minimum(C, 8)][::-1]
