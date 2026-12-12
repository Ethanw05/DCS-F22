"""Offline viewer for the DIAG ground-radar texture captures (numpy + Pillow only).

Input: a folder written by the mod's "DIAG: Capture ground radar textures" /
"DIAG: Ground radar capture sweep" keybinds (Saved Games/DCS/Logs/F22RadarCapture):
cap_<NNN>.json plus cap_<NNN>_<RadarOrtho|RadarOrthoDepth|RadarShadowmap0|mfd8>.bin.

Output (default <folder>/png): per capture
  cap_NNN_intensity0.png / _intensity1.png  RadarOrtho channels, log scaled
  cap_NNN_compensated.png                   channel 0 * R_km^3 / sin(depression), log scaled
  cap_NNN_depth.png                         raw RadarOrthoDepth, linear grey
  cap_NNN_height.png                        depth as height in metres, colour map * hillshade
  cap_NNN_shadow0.png                       RadarShadowmap layer 0, linear grey
  cap_NNN_mfd8.png                          final MFD picture
and it prints per-image statistics and the height-vs-terrain-query error.

Geometry used (all of it is what the captures are meant to validate):

* Footprint. The json "footprint" is a square of side = far - near that starts
  `near` ahead of the camera along its horizontal heading. A point is addressed
  by u (0 left .. 1 right) and v (0 near .. 1 far).
* Texture layout. In the canonical layout column = u and row 0 = far edge. Which
  of the 8 flips/rotations of the stored texture is canonical is not known in
  advance: `--orientation auto` picks the one whose depth image best matches the
  25 terrain heights the cockpit queried (linear fit residual), and says so.
* Depth to height. The DCS 2.9.33 texture represents world height in metres,
  height_m = 11000*depth - 1000. Camera altitude is independent of this value.
  Use --height-model camera for the legacy camera-relative interpretation with
  adjustable P22/P32, or --height-model fit to use the terrain-grid fit.
* Range compensation. For each pixel: horizontal offset from the camera from
  (u, v), height from the height map (else the mean queried terrain height),
  R = slant range, sin(depression) = (camera_y - height) / R, and
  compensated = intensity * (R/1000)^3 / max(sin(depression), 0.01).

Usage: python tools/view_radar_capture.py <capture folder> [--out DIR] [--index N ...]
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

P22 = -1.0 / 11000.0
P32 = 1.0 / 11.0
VALIDATION = ("centre", "near_left", "near_right", "far_left", "far_right")


def decode(raw, width, height, fmt):
    """Raw texture bytes -> float/uint array (height, width[, channels]); None if unknown."""
    def shaped(dtype, channels):
        need = width * height * channels
        data = np.frombuffer(raw, dtype=dtype)
        if data.size < need:
            return None
        data = data[:need]
        return data.reshape(height, width, channels) if channels > 1 else data.reshape(height, width)

    if fmt in (15, 16):
        return shaped(np.float32, 2)
    if fmt in (39, 40, 41):
        return shaped(np.float32, 1)
    if fmt == 2:
        return shaped(np.float32, 4)
    if fmt in (27, 28, 29):
        return shaped(np.uint8, 4)
    if fmt in (87, 88, 90, 91, 92, 93):
        image = shaped(np.uint8, 4)
        return None if image is None else image[..., [2, 1, 0, 3]]
    if fmt in (9, 10):
        image = shaped(np.float16, 4)
        return None if image is None else image.astype(np.float32)
    if fmt in (33, 34):
        image = shaped(np.float16, 2)
        return None if image is None else image.astype(np.float32)
    if fmt in (53, 54):
        image = shaped(np.float16, 1)
        return None if image is None else image.astype(np.float32)
    if fmt in (55, 56):
        image = shaped(np.uint16, 1)
        return None if image is None else image.astype(np.float32) / 65535.0
    if fmt in (44, 45, 46):
        image = shaped(np.uint32, 1)
        return None if image is None else (image & 0xFFFFFF).astype(np.float32) / 16777215.0
    if fmt in (19, 20, 21, 22):
        image = shaped(np.float32, 2)
        return None if image is None else image[..., 0].copy()
    if fmt in (60, 61):
        return shaped(np.uint8, 1)
    if fmt == 26:
        packed = shaped(np.uint32, 1)
        if packed is None:
            return None

        def unpack(bits, mantissa):
            exponent = (bits >> mantissa).astype(np.int32)
            fraction = (bits & ((1 << mantissa) - 1)).astype(np.float32) / float(1 << mantissa)
            value = np.where(exponent == 0, fraction * 2.0 ** -14, (1 + fraction) * 2.0 ** (exponent - 15.0))
            return np.where(exponent == 31, 0, value).astype(np.float32)

        return np.stack([unpack(packed & 2047, 6), unpack((packed >> 11) & 2047, 6), unpack(packed >> 22, 5)], axis=-1)
    return None


def orient(image, orientation):
    """One of the 8 flips/rotations of a (rows, cols[, c]) image; 0 is identity."""
    turned = np.rot90(image, orientation % 4, axes=(0, 1))
    return turned[:, ::-1] if orientation >= 4 else turned


def sample(image, u, v):
    """Median of the 3x3 neighbourhood at canonical (u right, v far); row 0 = far."""
    rows, cols = image.shape[:2]
    row = int(np.clip(round((1 - v) * rows - 0.5), 0, rows - 1))
    col = int(np.clip(round(u * cols - 0.5), 0, cols - 1))
    window = image[max(0, row - 1):row + 2, max(0, col - 1):col + 2]
    window = window[np.isfinite(window)]
    return float(np.median(window)) if window.size else float("nan")


def statistics(name, image):
    values = np.asarray(image, dtype=np.float64).ravel()
    finite = values[np.isfinite(values)]
    if not finite.size:
        return {"name": name, "count": int(values.size), "finite": 0}
    p1, p50, p99 = np.percentile(finite, [1, 50, 99])
    return {"name": name, "count": int(values.size), "finite": int(finite.size), "min": float(finite.min()),
            "max": float(finite.max()), "mean": float(finite.mean()), "std": float(finite.std()),
            "p1": float(p1), "p50": float(p50), "p99": float(p99),
            "nonzero": float(np.count_nonzero(finite) / finite.size)}


def format_statistics(row):
    if not row.get("finite"):
        return f"  {row['name']:<22} no finite values"
    return (f"  {row['name']:<22} min {row['min']:<12.6g} max {row['max']:<12.6g} mean {row['mean']:<12.6g} "
            f"std {row['std']:<12.6g} p1 {row['p1']:<11.5g} p50 {row['p50']:<11.5g} p99 {row['p99']:<11.5g} "
            f"nonzero {100 * row['nonzero']:.1f}%")


def grey(image, low=None, high=None):
    values = np.asarray(image, dtype=np.float64)
    finite = values[np.isfinite(values)]
    if not finite.size:
        return np.zeros(values.shape, np.uint8)
    low = float(np.percentile(finite, 0.5)) if low is None else low
    high = float(np.percentile(finite, 99.5)) if high is None else high
    if high <= low:
        high = low + 1e-12
    return (np.clip((np.nan_to_num(values, nan=low) - low) / (high - low), 0, 1) * 255).astype(np.uint8)


def log_grey(image):
    values = np.asarray(image, dtype=np.float64)
    positive = values[np.isfinite(values) & (values > 0)]
    if not positive.size:
        return np.zeros(values.shape, np.uint8)
    floor = float(np.percentile(positive, 1))
    scaled = np.log10(np.maximum(np.nan_to_num(values, nan=0.0, posinf=float(positive.max())), floor))
    return grey(scaled, np.log10(floor), float(np.log10(np.percentile(positive, 99.9))))


COLOURS = np.array([[38, 70, 120], [44, 120, 110], [96, 160, 84], [190, 190, 100], [176, 124, 80], [240, 240, 240]],
                   dtype=np.float64)


def height_picture(height, pixel_m):
    """Colour-mapped height (blue low .. white high) multiplied by a NW hillshade."""
    filled = np.where(np.isfinite(height), height, np.nanmedian(height) if np.isfinite(height).any() else 0.0)
    low, high = np.percentile(filled, [1, 99])
    t = np.clip((filled - low) / max(high - low, 1e-9), 0, 1) * (len(COLOURS) - 1)
    index = np.minimum(t.astype(int), len(COLOURS) - 2)
    blend = (t - index)[..., None]
    colour = COLOURS[index] * (1 - blend) + COLOURS[index + 1] * blend
    # Canonical layout: +column is right, -row is forward.
    d_row, d_col = np.gradient(filled, pixel_m)
    slope = np.arctan(np.hypot(d_row, d_col))
    aspect = np.arctan2(d_row, -d_col)
    azimuth, altitude = np.radians(315.0), np.radians(45.0)
    shade = np.sin(altitude) * np.cos(slope) + np.cos(altitude) * np.sin(slope) * np.cos(azimuth - aspect)
    return (np.clip(colour * (0.35 + 0.65 * np.clip(shade, 0, 1))[..., None], 0, 255)).astype(np.uint8)


def world_height(depth):
    """Decode the normalized DCS texture in the same units as SarScene.h."""
    return np.asarray(depth, dtype=np.float64) * 11000.0 - 1000.0


def depth_to_height(depth, camera_y, p22=P22, p32=P32):
    """height_m = camera_y + (depth - P32) / P22 (see module docstring)."""
    return camera_y + (np.asarray(depth, dtype=np.float64) - p32) / p22


def grid_points(report):
    return [p for p in report.get("terrain", []) if p.get("height_valid") and p.get("height") is not None]


def fit_orientation(depth, points, slope_sign=1):
    """Per orientation: least-squares height = a*depth + b over the terrain grid."""
    results = []
    truth = np.array([p["height"] for p in points], dtype=np.float64)
    for orientation in range(8):
        canonical = orient(depth, orientation)
        samples = np.array([sample(canonical, p["u"], p["v"]) for p in points], dtype=np.float64)
        usable = np.isfinite(samples) & (samples > 0) & (samples < 1)
        if usable.sum() < 3 or np.ptp(samples[usable]) < 1e-9:
            results.append({"orientation": orientation, "rms": float("inf"), "a": float("nan"), "b": float("nan"),
                            "points": int(usable.sum())})
            continue
        a, b = np.polyfit(samples[usable], truth[usable], 1)
        # A nearly planar field can also fit after a 180 degree flip
        # with the height axis inverted. Respect the chosen texture format.
        residual = truth[usable] - (a * samples[usable] + b)
        if a * slope_sign < 0:
            residual = np.array([np.inf])
        results.append({"orientation": orientation, "rms": float(np.sqrt(np.mean(residual ** 2))), "a": float(a),
                        "b": float(b), "points": int(usable.sum())})
    return results


def load_texture(folder, entry):
    if entry.get("status") != "ok" or not entry.get("file"):
        return None
    path = folder / entry["file"]
    if not path.is_file():
        return None
    return decode(path.read_bytes(), entry["width"], entry["height"], entry["format"])


def process(folder, report_path, out, orientation="auto", height_model="world", p22=P22, p32=P32, echo=print):
    """Write the PNGs for one capture; returns a dict of everything printed."""
    report = json.loads(report_path.read_text(encoding="utf-8"))
    stem = report_path.stem
    sweep = report.get("sweep", {})
    echo(f"{stem}: status {report.get('status')}, t={report.get('model_time')}, "
         f"{'sweep ' + str(sweep.get('step')) + '/' + str(sweep.get('total')) + ' ' + str(sweep.get('id')) + ': ' + str(sweep.get('label')) if sweep.get('active') else 'live capture'}")
    textures = {entry["name"]: entry for entry in report.get("textures", [])}
    for name, entry in textures.items():
        echo(f"  {name:<16} {entry.get('status'):<18} {entry.get('width')}x{entry.get('height')} "
             f"format {entry.get('format')} ({entry.get('format_name')})")
    images = {name: load_texture(folder, entry) for name, entry in textures.items()}
    result = {"stem": stem, "status": report.get("status"), "statistics": [], "files": [], "orientation": None,
              "validation": [], "fits": [], "height_rms": None}

    def save(suffix, pixels):
        path = out / f"{stem}_{suffix}.png"
        Image.fromarray(pixels).save(path)
        result["files"].append(path.name)

    def stats(name, image):
        row = statistics(name, image)
        result["statistics"].append(row)
        echo(format_statistics(row))

    camera = report.get("camera", {})
    exact = camera.get("position_exact") or camera.get("position") or {}
    camera_y = exact.get("y")
    near_m, far_m = camera.get("near"), camera.get("far")
    side = (far_m - near_m) if near_m is not None and far_m is not None else None
    points = grid_points(report)

    depth = images.get("RadarOrthoDepth")
    chosen = 0 if orientation == "auto" else int(orientation)
    height = None
    if depth is not None and depth.ndim == 2:
        stats("RadarOrthoDepth", depth)
        if points:
            sign = np.sign(p22) if height_model == "camera" else 1
            fits = fit_orientation(depth, points, sign)
            result["fits"] = fits
            relief = float(np.ptp([p["height"] for p in points]))
            best = min(fits, key=lambda item: item["rms"])
            if orientation == "auto":
                if relief < 2.0 or not np.isfinite(best["rms"]):
                    echo(f"  orientation: undetermined (terrain relief {relief:.1f} m); using 0")
                else:
                    chosen = best["orientation"]
                    echo(f"  orientation: auto -> {chosen} (fit rms {best['rms']:.2f} m over {best['points']} points; "
                         f"others {', '.join(format(item['rms'], '.1f') for item in fits)})")
            fit = fits[chosen]
            model = "world a=11000 b=-1000"
            if height_model == "camera" and camera_y is not None:
                model = f"camera a={1 / p22:.1f} b={camera_y - p32 / p22:.1f}"
            echo(f"  depth->height fit: a={fit['a']:.1f} b={fit['b']:.1f} rms {fit['rms']:.2f} m; {model}")
        canonical_depth = orient(depth, chosen)
        if height_model == "fit" and result["fits"] and np.isfinite(result["fits"][chosen]["a"]):
            fit = result["fits"][chosen]
            height = fit["a"] * canonical_depth.astype(np.float64) + fit["b"]
        elif height_model != "camera":
            height = world_height(canonical_depth)
        elif camera_y is not None:
            height = depth_to_height(canonical_depth, camera_y, p22, p32)
        save("depth", grey(canonical_depth))
        if height is not None:
            height = np.where((canonical_depth > 0) & (canonical_depth < 1), height, np.nan)
            stats("height_m", height)
            save("height", height_picture(height, (side or height.shape[1]) / height.shape[1]))
            errors = []
            for point in points:
                error = sample(height, point["u"], point["v"]) - point["height"]
                errors.append(error)
                if point.get("name") in VALIDATION:
                    result["validation"].append({"name": point["name"], "terrain": point["height"],
                                                 "error": float(error)})
            if errors:
                finite = np.array([e for e in errors if np.isfinite(e)])
                echo(f"  height - terrain query [{height_model} model], metres:")
                for row in result["validation"]:
                    echo(f"    {row['name']:<11} terrain {row['terrain']:9.2f}  error {row['error']:+8.2f}")
                if finite.size:
                    result["height_rms"] = float(np.sqrt(np.mean(finite ** 2)))
                    echo(f"    grid of {finite.size}: mean {finite.mean():+.2f}  rms {result['height_rms']:.2f}  "
                         f"max |error| {np.abs(finite).max():.2f}")
    result["orientation"] = chosen

    ortho = images.get("RadarOrtho")
    if ortho is not None:
        channels = ortho if ortho.ndim == 3 else ortho[..., None]
        for channel in range(min(2, channels.shape[2])):
            canonical = orient(channels[..., channel], chosen)
            stats(f"RadarOrtho ch{channel}", canonical)
            save(f"intensity{channel}", log_grey(canonical))
        if camera_y is not None and side:
            intensity = orient(channels[..., 0], chosen).astype(np.float64)
            rows, cols = intensity.shape
            u = (np.arange(cols) + 0.5) / cols
            v = 1 - (np.arange(rows) + 0.5) / rows
            forward = near_m + v[:, None] * side
            right = (u[None, :] - 0.5) * side
            if height is not None and height.shape == intensity.shape:
                surface = np.where(np.isfinite(height), height, np.nanmean(height) if np.isfinite(height).any() else 0.0)
            else:
                surface = float(np.mean([p["height"] for p in points])) if points else 0.0
            drop = camera_y - surface
            slant = np.sqrt(forward ** 2 + right ** 2 + drop ** 2)
            sine = np.maximum(drop / slant, 0.01)
            compensated = intensity * (slant / 1000.0) ** 3 / sine
            stats("compensated ch0", compensated)
            save("compensated", log_grey(compensated))

    shadow = images.get("RadarShadowmap0")
    if shadow is not None:
        layer = shadow if shadow.ndim == 2 else shadow[..., 0]
        stats("RadarShadowmap0", layer)
        save("shadow0", grey(layer))
    picture = images.get("mfd8")
    if picture is not None:
        stats("mfd8", picture[..., :3] if picture.ndim == 3 else picture)
        if picture.ndim == 3 and picture.dtype == np.uint8:
            save("mfd8", np.ascontiguousarray(picture[..., :3]))
        elif picture.ndim == 3:
            save("mfd8", (np.clip(np.nan_to_num(picture[..., :3]), 0, 1) * 255).astype(np.uint8))
        else:
            save("mfd8", grey(picture))
    return result


def run(folder, out=None, indices=None, orientation="auto", height_model="world", p22=P22, p32=P32, echo=print):
    folder = Path(folder)
    out = Path(out) if out else folder / "png"
    out.mkdir(parents=True, exist_ok=True)
    reports = sorted(path for path in folder.glob("cap_*.json") if path.stem[4:].isdigit())
    if indices:
        reports = [path for path in reports if int(path.stem[4:]) in set(indices)]
    for listing in sorted(folder.glob("sweep_*.json")):
        sweep = json.loads(listing.read_text(encoding="utf-8"))
        echo(f"{listing.name}: {len(sweep.get('captures', []))}/{sweep.get('planned')} captures, "
             f"complete={sweep.get('complete')}")
    resources = sorted(folder.glob("cap_*_resources.txt"))
    if resources:
        echo(f"render-target inventory: {', '.join(path.name for path in resources)}")
    results = [process(folder, path, out, orientation, height_model, p22, p32, echo) for path in reports]
    echo(f"{len(results)} capture(s), PNGs in {out}")
    return results


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--out", type=Path, help="PNG folder (default <folder>/png)")
    parser.add_argument("--index", type=int, action="append", help="only this capture number (repeatable)")
    parser.add_argument("--orientation", default="auto", choices=["auto"] + [str(i) for i in range(8)],
                        help="texture layout: auto, or rot90 count 0-3 (+4 to mirror columns)")
    parser.add_argument("--height-model", default="world", choices=["world", "camera", "fit"],
                        help="world: DCS world height, camera: legacy projection, fit: terrain-grid fit")
    parser.add_argument("--p22", type=float, default=P22)
    parser.add_argument("--p32", type=float, default=P32)
    args = parser.parse_args(argv)
    if not args.folder.is_dir():
        parser.error(f"not a folder: {args.folder}")
    run(args.folder, args.out, args.index, args.orientation, args.height_model, args.p22, args.p32)
    return 0


if __name__ == "__main__":
    sys.exit(main())
