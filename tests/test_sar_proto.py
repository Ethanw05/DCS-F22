"""Invariants of the SAR-style ground picture prototype (tools/sar_proto/sar_sim.py).

Small synthetic scenes only (numpy + Pillow-free): shadows fall on the far side of a
box, taller boxes lay over towards the radar, pavement is darker than grass, the
picture is deterministic per seed, the look-aligned frame has no empty corners,
foliage shadows are soft, a mover's streak is displaced while its shadow stays, and
the game entry (render_game_view) shows a dark runway at all three display levels.
Run: python tests/test_sar_proto.py  (or pytest).
"""
import json
import sys
import tempfile
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "sar_proto"))

import sar_sim  # noqa: E402
from sar_sim import GRASS, PAVED, radar_pos_from, sar_image, sar_intensity  # noqa: E402

GSD = 0.5
N = 256


def flat(cls=GRASS):
    return np.zeros((N, N), np.float32), np.full((N, N), cls, np.uint8)


def rows(north_lo, north_hi):
    """Row slice of a north-up picture covering north_lo..north_hi metres."""
    to_row = lambda n: int(round((N - 1) / 2.0 - n / GSD))
    return slice(to_row(north_hi), to_row(north_lo) + 1)


def cols(east_lo, east_hi):
    to_col = lambda e: int(round(e / GSD + (N - 1) / 2.0))
    return slice(to_col(east_lo), to_col(east_hi) + 1)


def box_scene(height, looks=8):
    """20 x 20 m box at the centre, radar due south looking north, 30 deg depression."""
    H, C = flat()
    box = dict(n=0.0, e=0.0, length=20.0, width=20.0, height=height, kind="building")
    pos = radar_pos_from(0.0, 30.0, 8000.0)
    image, info = sar_intensity(H, C, pos, GSD, rho=1.0, looks=looks, seed=3, boxes=[box], north_up=True)
    return image, info


def test_shape_dtype_and_determinism():
    H, C = flat()
    pos = radar_pos_from(40.0, 20.0, 9000.0)
    first = sar_image(H, C, pos, GSD, rho=1.0, looks=2, seed=5)
    again = sar_image(H, C, pos, GSD, rho=1.0, looks=2, seed=5)
    other = sar_image(H, C, pos, GSD, rho=1.0, looks=2, seed=6)
    assert first.shape == (N, N) and first.dtype == np.uint8
    assert np.array_equal(first, again)
    assert not np.array_equal(first, other)
    for options in (dict(geometry="slant"), dict(north_up=True), dict(display="log"), dict(sidelobes=True)):
        picture = sar_image(H, C, pos, GSD, rho=3.0, looks=1, seed=5, **options)
        assert picture.shape == (N, N) and picture.dtype == np.uint8


def test_paved_darker_than_grass():
    H, C = flat()
    C[:, : N // 2] = PAVED
    for depression in (10.0, 30.0):
        image, _ = sar_intensity(H, C, radar_pos_from(0.0, depression, 9000.0), GSD, rho=1.0, looks=4, seed=1,
                                 north_up=True)
        paved = image[20:-20, 10: N // 2 - 10].mean()
        grass = image[20:-20, N // 2 + 10: -10].mean()
        assert paved < 0.25 * grass, (depression, paved, grass)
    picture = sar_image(H, C, radar_pos_from(0.0, 30.0, 9000.0), GSD, rho=1.0, looks=4, seed=1, north_up=True)
    assert picture[20:-20, 10: N // 2 - 10].mean() + 30 < picture[20:-20, N // 2 + 10: -10].mean()


def test_shadow_is_dark_and_on_far_side():
    image, info = box_scene(10.0)
    grass = image[rows(-60, -40), cols(-50, 50)].mean()
    # 10 m tall at 30 deg -> 17 m of shadow north of the far wall (north = +10 m)
    shadow = image[rows(12, 24), cols(-7, 7)].mean()
    near_side = image[rows(-30, -20), cols(-7, 7)].mean()
    assert shadow < 0.1 * grass, (shadow, grass)
    assert shadow < 3.0 * info["noise_floor"]
    assert near_side > 0.6 * grass
    assert image[rows(35, 50), cols(-7, 7)].mean() > 0.6 * grass          # shadow ends


def test_shadow_follows_the_look_direction():
    H, C = flat()
    box = dict(n=0.0, e=0.0, length=20.0, width=20.0, height=10.0, kind="building")
    image, _ = sar_intensity(H, C, radar_pos_from(90.0, 30.0, 8000.0), GSD, rho=1.0, looks=8, seed=3,
                             boxes=[box], north_up=True)                   # radar in the west, looking east
    grass = image[rows(-60, -40), cols(-50, 50)].mean()
    assert image[rows(-7, 7), cols(12, 24)].mean() < 0.1 * grass           # east of the box: shadow
    assert image[rows(-7, 7), cols(-30, -20)].mean() > 0.6 * grass         # west of the box: lit


def onset_north(image):
    """Northing where the box return starts, coming from the radar (south)."""
    grass = image[rows(-60, -40), cols(-50, 50)].mean()
    profile = image[:, cols(-8, 8)].mean(axis=1)[::-1]                     # index increasing north
    index = np.arange(N)
    north = (index - (N - 1) / 2.0) * GSD
    hits = np.nonzero((profile > 2.5 * grass) & (north > -40))[0]
    assert hits.size
    return north[hits[0]]


def test_taller_box_lays_over_towards_radar():
    short, tall = onset_north(box_scene(6.0)[0]), onset_north(box_scene(18.0)[0])
    assert tall < short - 3.0, (short, tall)          # h * tan(30 deg): about 3.5 m vs 10.4 m before the wall
    assert -24.0 < tall < -10.0 and short < -9.0


def test_wall_base_is_bright():
    image, _ = box_scene(10.0)
    grass = image[rows(-60, -40), cols(-50, 50)].mean()
    assert image[rows(-11, -9), cols(-8, 8)].mean(axis=1).max() > 8 * grass            # double-bounce line at the wall foot


def test_mover_is_displaced_in_cross_range():
    H, C = flat(PAVED)
    pos = radar_pos_from(0.0, 30.0, 8000.0)
    mover = dict(n=0.0, e=0.0, vn=1.0, ve=0.0, rcs=200.0)                  # receding at 1 m/s
    image, info = sar_intensity(H, C, pos, GSD, rho=1.0, looks=4, seed=2, movers=[mover], north_up=True)
    shift = info["movers"][0]["shift_m"]
    assert 20.0 < abs(shift) < 40.0                                        # R * v_r / v_platform ~ 28 m
    background = np.median(image)
    there = image[rows(-4, 4), cols(shift - 6, shift + 6)].max()
    here = image[rows(-2, 2), cols(-2, 2)].max()
    assert there > 20 * background and here < 0.2 * there


def test_load_capture_matches_viewer_layout():
    size, near, far, camera_y = 64, 1000.0, 1640.0, 3000.0
    height = np.zeros((size, size), np.float32)
    height[:8, :] = 50.0                                                   # canonical row 0 = far edge
    depth = ((height + 1000.0) / 11000.0).astype("<f4")
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        depth.tofile(folder / "cap_001_RadarOrthoDepth.bin")
        np.full((size, size), 0.2, "<f4").tofile(folder / "cap_001_RadarOrtho.bin")
        report = {"status": "ok", "camera": {"position_exact": {"y": camera_y}, "near": near, "far": far},
                  "textures": [{"name": name, "status": "ok", "file": f"cap_001_{name}.bin", "width": size,
                                "height": size, "format": 41} for name in ("RadarOrthoDepth", "RadarOrtho")]}
        (folder / "cap_001.json").write_text(json.dumps(report), encoding="utf-8")
        capture = sar_sim.load_capture(folder, orientation=0)
    assert capture["H"].shape == (size, size) and capture["gsd"] == 10.0
    assert abs(capture["H"][-1, 0] - 50.0) < 0.5 and abs(capture["H"][0, 0]) < 0.5   # far rows last
    assert capture["radar_pos"] == (-1320.0, 0.0, camera_y)
    picture = sar_image(capture["H"], capture["C"], capture["radar_pos"], capture["gsd"], rho=10.0)
    assert picture.shape == (size, size)


def test_look_aligned_fill_frame_has_no_empty_corners():
    H, C = flat()
    pos = radar_pos_from(35.0, 25.0, 9000.0)
    patch, _ = sar_intensity(H, C, pos, GSD, rho=1.0, looks=2, seed=4)
    filled, info = sar_intensity(H, C, pos, GSD, rho=1.0, looks=2, seed=4, frame="fill")
    side = int(N / (abs(np.cos(np.radians(35.0))) + abs(np.sin(np.radians(35.0)))))
    assert (patch[:8, :8] == 0).all() and (patch[-8:, -8:] == 0).all()      # the rotated square leaves corners
    assert filled.shape == (side, side) and (filled > 0).all()
    assert abs(info["size_m"][0] - sar_sim.fill_size(N * GSD, 35.0)) <= GSD
    north_up, _ = sar_intensity(H, C, pos, GSD, rho=1.0, looks=2, seed=4, north_up=True)
    assert north_up.shape == (N, N) and (north_up > 0).all()


def test_tree_shadow_is_soft_not_black():
    H, C = flat()
    tree = dict(n=0.0, e=0.0, height=12.0, radius=4.0)
    image, info = sar_intensity(H, C, radar_pos_from(0.0, 30.0, 8000.0), GSD, rho=1.0, looks=8, seed=3,
                                trees=[tree], north_up=True)
    grass = image[rows(-60, -40), cols(-50, 50)].mean()
    shadow = image[rows(7, 15), cols(-1.5, 1.5)].mean()                    # behind the crown, 12 m / tan 30 = 21 m long
    assert shadow < 0.5 * grass, (shadow, grass)
    assert shadow > 1.2 * info["noise_floor"], (shadow, info["noise_floor"])
    box = dict(n=0.0, e=0.0, length=8.0, width=8.0, height=12.0, kind="building")
    solid, _ = sar_intensity(H, C, radar_pos_from(0.0, 30.0, 8000.0), GSD, rho=1.0, looks=8, seed=3,
                             boxes=[box], north_up=True)
    assert shadow > 1.3 * solid[rows(7, 15), cols(-1.5, 1.5)].mean()        # foliage lets some ground through
    assert image[rows(-12, 2), cols(-4, 4)].mean() > 1.5 * grass            # crown: bright, laid over towards the radar


def test_mover_shadow_stays_at_true_position():
    H, C = flat()
    pos = radar_pos_from(0.0, 30.0, 8000.0)
    mover = dict(n=0.0, e=0.0, vn=1.0, ve=0.0, length=6.0, width=3.0, height=3.0, rcs=300.0)
    image, info = sar_intensity(H, C, pos, GSD, rho=1.0, looks=8, seed=2, movers=[mover], north_up=True)
    shift = info["movers"][0]["shift_m"]
    grass = image[rows(-60, -40), cols(-50, 50)].mean()
    assert 20.0 < abs(shift) < 40.0
    assert image[rows(3.5, 7.0), cols(-0.75, 0.75)].mean() < 0.4 * grass   # 3 m / tan 30 = 5 m of shadow behind the body
    assert image[rows(-3, 3), cols(-1.5, 1.5)].max() < 6.0 * grass         # no return where the vehicle really is
    streak = image[rows(-3, 3), cols(shift - 8, shift + 8)]
    assert streak.max() > 15.0 * grass                                     # the return sits displaced in cross-range
    assert streak.max(axis=0).argmax() != 0 and (streak.max(axis=0) > 4.0 * grass).sum() >= 4   # a streak, not a dot


GAME_LEVELS = (("WIDE", 3.0, 2.148), ("MED", 1.0, 0.645), ("FINE", 0.3, 0.215))     # level, requested res, scene gsd


def game_scene(gsd, grid=256, with_object=False):
    """Flat grass with a paved strip across the middle, shaped like SarScene::SarSceneData."""
    cls = np.full((grid, grid), GRASS, np.uint8)
    strip = slice(grid // 2 - grid // 10, grid // 2 + grid // 10)
    cls[strip, :] = PAVED
    height = np.full((grid, grid), 100.0, np.float32)
    intensity = np.where(cls == PAVED, 0.02, 0.55).astype(np.float32)
    objects = []
    if with_object:
        row, col = grid // 2, grid // 2
        half = max(1, int(round(3.5 / gsd)))
        cls[row - half: row + half + 1, col - half: col + half + 1] = 6     # painted like Assembler::paint_box
        height[row - half: row + half + 1, col - half: col + half + 1] += 2.6
        objects.append(dict(id=1, n=0.0, e=0.0, alt=100.0, yaw=0.3, length=7.0, width=7.0, height=2.6, vn=0.0, ve=0.0,
                            kind=6, moving=False, type="M 818"))
    footprint = grid * gsd
    return dict(grid=grid, gsd=gsd, origin_n=-footprint / 2, origin_e=-footprint / 2, range_n=1.0, range_e=0.0,
                cross_n=0.0, cross_e=1.0, radar_n=-40000.0, radar_e=0.0, radar_alt=9100.0, center_n=0.0, center_e=0.0,
                size_m=footprint / 1.1, height=height.ravel(), intensity=intensity.ravel(), cls=cls.ravel(),
                objects=objects, movers=[])


def test_game_runway_is_dark_at_all_three_levels():
    for name, res, gsd in GAME_LEVELS:
        picture, info = sar_sim.render_game_view(game_scene(gsd), res, seed=5, out_px=256)
        assert info["level"] == name and picture.shape == (256, 256) and picture.dtype == np.uint8
        runway = picture[118:138, 20:-20].astype(float)
        grass = np.concatenate([picture[20:80, 20:-20], picture[-80:-20, 20:-20]]).astype(float)
        assert runway.mean() + 30 < grass.mean(), (name, runway.mean(), grass.mean())
        assert runway.mean() < 0.55 * grass.mean(), (name, runway.mean(), grass.mean())
        assert 60 < grass.mean() < 130, (name, grass.mean())                 # mid-grey ground
        assert grass.std() < 0.35 * grass.mean(), (name, grass.std())        # not dominated by speckle
        assert picture.min() < 40 and (picture[:4] > 0).any() and (picture[-4:] > 0).any()   # frame is filled


def test_game_view_is_deterministic_and_uses_only_scene_inputs():
    scene = game_scene(0.645, with_object=True)
    before = {key: np.array(scene[key], copy=True) for key in ("height", "intensity", "cls")}
    first, info = sar_sim.render_game_view(scene, 1.0, seed=7, out_px=256)
    again, _ = sar_sim.render_game_view(scene, 1.0, seed=7, out_px=256)
    other, _ = sar_sim.render_game_view(scene, 1.0, seed=8, out_px=256)
    assert np.array_equal(first, again) and not np.array_equal(first, other)
    assert all(np.array_equal(before[key], scene[key]) for key in before)   # inputs are not modified
    assert info["shadow"].shape == (256, 256) and info["height"].shape == (256, 256)
    assert abs(float(info["height"][10, 10]) - 100.0) < 0.01
    assert first[100:150, 100:150].max() > 200                              # the vehicle's point returns
    assert info["shadow"][96:128, 118:138].any()                            # its shadow, on the far side
    assert not info["shadow"][160:, :].any()
    try:
        sar_sim.render_game_view(dict(scene, cls=np.full_like(scene["cls"], 9)), 1.0)
    except ValueError:
        pass
    else:
        raise AssertionError("classes outside 0..6 must be rejected")


if __name__ == "__main__":
    for name, function in sorted(globals().items()):
        if name.startswith("test_") and callable(function):
            function()
            print("ok", name)
