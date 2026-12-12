"""Offline radar-capture viewer (tools/view_radar_capture.py) on a synthetic capture.

Builds a capture folder in the layout the native diagnostic writes (cap_NNN.json
plus raw .bin textures) from a known sloping terrain, then checks decoding,
automatic texture orientation, the documented depth-to-height formula, the
validation-point errors and the PNG outputs.
Run: python tests/test_radar_capture_viewer.py  (or pytest).
"""
import importlib.util
import json
import math
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("view_radar_capture", ROOT / "tools/view_radar_capture.py")
viewer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(viewer)

SIZE = 64
CAMERA = (1000.0, 5000.0, 2000.0)  # game x north, y up, z east
HEADING = math.radians(30)
NEAR, FAR = 19872.0, 20128.0


def terrain(north, east):
    return 300.0 + 0.2 * (north - 18000.0) + 0.1 * (east - 12000.0)


def ground(u, v):
    side = FAR - NEAR
    forward, right = NEAR + v * side, (u - 0.5) * side
    return (CAMERA[0] + forward * math.cos(HEADING) - right * math.sin(HEADING),
            CAMERA[2] + forward * math.sin(HEADING) + right * math.cos(HEADING))


def canonical_height():
    rows = np.empty((SIZE, SIZE))
    for row in range(SIZE):
        for col in range(SIZE):
            rows[row, col] = terrain(*ground((col + 0.5) / SIZE, 1 - (row + 0.5) / SIZE))
    return rows


def write_capture(folder, index, stored_orientation, missing=()):
    """Store textures so that viewer.orient(stored, stored_orientation) is canonical."""
    height = canonical_height()
    depth = ((height + 1000.0) / 11000.0).astype(np.float32)
    intensity = np.stack([np.linspace(1e-4, 2.0, SIZE * SIZE).reshape(SIZE, SIZE),
                          np.full((SIZE, SIZE), 0.25)], axis=-1).astype(np.float32)

    def stored(image):
        for candidate in range(8):  # inverse of the viewer's orientation
            if np.array_equal(viewer.orient(viewer.orient(image, candidate), stored_orientation), image):
                return np.ascontiguousarray(viewer.orient(image, candidate))
        raise AssertionError("no inverse orientation")

    shadow = np.linspace(0, 1, SIZE * SIZE, dtype=np.float32).reshape(SIZE, SIZE)
    picture = np.zeros((SIZE, SIZE, 4), np.uint8)
    picture[..., 1] = 200
    picture[..., 3] = 255
    data = {"RadarOrtho": (stored(intensity), 16, 8), "RadarOrthoDepth": (stored(depth), 39, 4),
            "RadarShadowmap0": (shadow, 41, 4), "mfd8": (picture, 28, 4)}
    textures = []
    for name, (image, fmt, bpp) in data.items():
        entry = {"name": name, "target": name.rstrip("0"), "status": "ok", "file": f"cap_{index:03d}_{name}.bin",
                 "width": SIZE, "height": SIZE, "format": fmt, "format_name": "TEST", "bytes_per_pixel": bpp,
                 "array_size": 1, "mip_levels": 1, "layer": 0, "bytes": image.nbytes}
        if name in missing:
            entry.update(status="missing", file=None, width=0, height=0, format=0, bytes=0)
        else:
            (folder / entry["file"]).write_bytes(image.tobytes())
        textures.append(entry)
    points = []
    for row in range(5):
        for col in range(5):
            u, v = col / 4, row / 4
            north, east = ground(u, v)
            name = {(2, 2): "centre", (0, 0): "near_left", (0, 4): "near_right", (4, 0): "far_left",
                    (4, 4): "far_right"}.get((row, col), "grid")
            points.append({"name": name, "u": u, "v": v, "north": north, "east": east, "height_valid": True,
                           "height": terrain(north, east), "latitude": None, "longitude": None})
    report = {"schema": 1, "index": index, "status": "ok", "model_time": 100.0,
              "sweep": {"active": False, "step": 1, "total": 1, "id": "live", "label": "live view"},
              "camera": {"valid": True, "position": {"x": CAMERA[0], "y": CAMERA[1], "z": CAMERA[2]},
                         "position_exact": {"x": CAMERA[0], "y": CAMERA[1], "z": CAMERA[2]},
                         "near": NEAR, "far": FAR, "heading": HEADING, "depression": 0.4},
              "footprint": {"near_m": NEAR, "far_m": FAR, "side_m": FAR - NEAR},
              "terrain": points, "textures": textures, "resources_file": None}
    (folder / f"cap_{index:03d}.json").write_text(json.dumps(report), encoding="utf-8")


def run_viewer(folder, **options):
    lines = []
    results = viewer.run(folder, echo=lines.append, **options)
    return results, "\n".join(lines)


def test_decode_formats():
    rg = np.arange(8, dtype=np.float32).tobytes()
    assert viewer.decode(rg, 2, 2, 16).shape == (2, 2, 2)
    assert viewer.decode(rg, 2, 2, 41).shape == (2, 2)
    bgra = bytes([10, 20, 30, 255])
    assert viewer.decode(bgra, 1, 1, 87).tolist() == [[[30, 20, 10, 255]]]
    assert viewer.decode(bgra, 1, 1, 28).tolist() == [[[10, 20, 30, 255]]]
    assert viewer.decode(bgra, 1, 1, 999) is None
    assert viewer.decode(bgra, 4, 4, 41) is None  # short file is refused, not misread


def test_depth_formula():
    assert abs(viewer.world_height(0.16696467) - 837.78) < 2.0
    assert abs(viewer.depth_to_height(0.0, 5000.0) - 6000.0) < 1e-6
    assert abs(viewer.depth_to_height(1.0, 5000.0) - (5000.0 - 10000.0)) < 1e-6
    assert abs(viewer.depth_to_height(1 / 11, 5000.0) - 5000.0) < 1e-6


def test_orientations_are_distinct_and_invertible():
    image = np.arange(12).reshape(3, 4)
    seen = {viewer.orient(image, o).tobytes() + bytes(viewer.orient(image, o).shape) for o in range(8)}
    assert len(seen) == 8


def test_synthetic_capture():
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        write_capture(folder, 0, stored_orientation=0)
        write_capture(folder, 1, stored_orientation=6)
        write_capture(folder, 2, stored_orientation=0, missing=("RadarOrthoDepth", "mfd8"))
        results, text = run_viewer(folder)
        assert [r["stem"] for r in results] == ["cap_000", "cap_001", "cap_002"]
        for result, expected in zip(results[:2], (0, 6)):
            assert result["orientation"] == expected, text
            assert [row["name"] for row in result["validation"]] == ["near_left", "near_right", "centre",
                                                                    "far_left", "far_right"]
            assert max(abs(row["error"]) for row in result["validation"]) < 1.0, text
            assert result["height_rms"] < 1.0, text
            fit = result["fits"][expected]
            # Edge points are sampled at pixel centres, so the free fit is only close.
            assert abs(fit["a"] - 11000.0) < 600 and abs(fit["b"] + 1000.0) < 320, fit
            assert set(result["files"]) == {f"{result['stem']}_{name}.png" for name in (
                "depth", "height", "intensity0", "intensity1", "compensated", "shadow0", "mfd8")}
            names = [row["name"] for row in result["statistics"]]
            assert "height_m" in names and "compensated ch0" in names
        height = next(row for row in results[0]["statistics"] if row["name"] == "height_m")
        truth = canonical_height()
        assert abs(height["min"] - truth.min()) < 0.5 and abs(height["max"] - truth.max()) < 0.5
        ortho = next(row for row in results[0]["statistics"] if row["name"] == "RadarOrtho ch0")
        assert abs(ortho["max"] - 2.0) < 1e-6 and ortho["nonzero"] == 1.0
        # Range compensation at the patch centre of a known pixel.
        compensated = next(row for row in results[0]["statistics"] if row["name"] == "compensated ch0")
        assert compensated["max"] > ortho["max"] * 20 ** 3  # R is about 20.6 km, sine < 1
        # Missing textures are skipped, the rest still render.
        assert set(results[2]["files"]) == {"cap_002_intensity0.png", "cap_002_intensity1.png",
                                             "cap_002_compensated.png", "cap_002_shadow0.png"}
        assert "missing" in text and "height - terrain query" in text
        with Image.open(folder / "png" / "cap_000_height.png") as picture:
            assert picture.size == (SIZE, SIZE) and picture.mode == "RGB"
        with Image.open(folder / "png" / "cap_000_mfd8.png") as picture:
            assert picture.getpixel((3, 3)) == (0, 200, 0)
        # A wrong fixed orientation is visibly worse than the detected one.
        forced, _ = run_viewer(folder, indices=[1], orientation="0", out=folder / "forced")
        assert forced[0]["height_rms"] > 5 * results[1]["height_rms"] + 1.0
        fitted, _ = run_viewer(folder, indices=[0], height_model="fit", out=folder / "fitted")
        assert fitted[0]["height_rms"] < 1.0


if __name__ == "__main__":
    test_decode_formats()
    test_depth_formula()
    test_orientations_are_distinct_and_invertible()
    test_synthetic_capture()
    print("radar capture viewer: ok")
